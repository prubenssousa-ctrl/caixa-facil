"""Testes com dados fictícios: push/pull, conflito, isolamento e exclusão lógica."""
from django.contrib.auth.models import User
from django.test import TestCase
from rest_framework.test import APIClient

STAMP_OLD = "2026-12-26T10:00:00+00:00"
STAMP_NEW = "2026-12-26T11:00:00+00:00"
STAMP_NEWER = "2026-12-26T12:00:00+00:00"


def contact(client_id="c1", stamp=STAMP_NEW, **extra):
    return {"client_id": client_id, "client_updated_at": stamp, "deleted": False,
            "name": "Cliente Fictício", "kind": "customer", "document": "",
            "phone": "00000000000", "address": "Rua de Teste, 1",
            "email": "", "notes": "", **extra}


def sale(client_id="s1", stamp=STAMP_NEW, **extra):
    return {"client_id": client_id, "client_updated_at": stamp, "deleted": False,
            "contact_id": "c1", "description": "Sofá de teste", "quantity": 1,
            "total": "1200.00", "sold_on": "2026-12-26", "installments_count": 6,
            "first_due_date": "2027-01-26", "due_day": 26,
            "account_name": "Caixa", "category_name": "Vendas", "notes": "",
            "product_id": "p1", "cost": "700.00", "down_payment": "200.00",
            "down_payment_transaction_id": "t1", "payment_method": "a_prazo",
            "down_payment_method": "pix", **extra}


class SyncTests(TestCase):
    def setUp(self):
        self.user = User.objects.create_user("loja", password="senha-de-teste-123")
        self.other = User.objects.create_user("outra", password="senha-de-teste-456")
        self.client = APIClient()
        self.client.force_authenticate(self.user)

    def push(self, entity, items, client=None):
        return (client or self.client).post(f"/api/sync/{entity}/", {"items": items}, format="json")

    def pull(self, entity, client=None, **params):
        return (client or self.client).get(f"/api/sync/{entity}/", params)

    def test_register_login_refresh(self):
        anon = APIClient()
        r = anon.post("/api/register/", {"username": "nova-loja",
                      "email": "loja@exemplo.com", "password": "senha-forte-789"}, format="json")
        self.assertEqual(r.status_code, 201)
        r = anon.post("/api/token/", {"username": "nova-loja", "password": "senha-forte-789"}, format="json")
        self.assertEqual(r.status_code, 200)
        refresh = r.data["refresh"]
        r = anon.post("/api/token/refresh/", {"refresh": refresh}, format="json")
        self.assertEqual(r.status_code, 200)
        self.assertIn("access", r.data)

    def test_push_pull_roundtrip_all_entities(self):
        payloads = {
            "contacts": contact(),
            "products": {"client_id": "p1", "client_updated_at": STAMP_NEW, "deleted": False,
                         "name": "Sofá de teste", "cost": "700.00", "price": "1200.00",
                         "stock": 3, "min_stock": 1, "notes": ""},
            "recurring-expenses": {"client_id": "r1", "client_updated_at": STAMP_NEW, "deleted": False,
                         "description": "Aluguel", "amount": "1500.00", "transaction_type": "expense",
                         "account_name": "Caixa", "category_name": "Loja", "contact_id": None,
                         "day_of_month": 10, "start_date": "2026-12-10", "end_date": None,
                         "auto_post": True, "active": True, "notes": ""},
            "transactions": {"client_id": "t1", "client_updated_at": STAMP_NEW, "deleted": False,
                         "description": "Entrada — Cliente Fictício — Sofá de teste",
                         "amount": "200.00", "transaction_type": "income",
                         "occurred_on": "2026-12-26", "account_name": "Caixa",
                         "category_name": "Vendas", "contact_id": "c1", "notes": "",
                         "created_at": STAMP_NEW},
            "bills": {"client_id": "b1", "client_updated_at": STAMP_NEW, "deleted": False,
                         "kind": "receivable", "description": "Parcela 1/6", "amount": "166.67",
                         "due_date": "2027-01-26", "account_name": "Caixa",
                         "category_name": "Vendas", "contact_id": "c1", "recurring_id": None,
                         "transaction_id": None, "status": "open", "paid_on": None, "notes": "",
                         "payment_method": ""},
            "sales": sale(),
            "installments": {"client_id": "i1", "client_updated_at": STAMP_NEW, "deleted": False,
                         "sale_id": "s1", "contact_id": "c1", "number": 1, "amount": "166.67",
                         "due_date": "2027-01-26", "status": "open", "paid_on": None,
                         "paid": None, "bill_id": "b1", "transaction_id": None,
                         "payment_method": ""},
        }
        for entity, item in payloads.items():
            r = self.push(entity, [item])
            self.assertEqual(r.status_code, 200, (entity, r.data))
            self.assertEqual(r.data["synced"], [item["client_id"]])
            r = self.pull(entity)
            self.assertEqual(r.status_code, 200)
            self.assertEqual(len(r.data["items"]), 1, entity)
            self.assertEqual(r.data["items"][0]["client_id"], item["client_id"])
        # Entrada e custo da venda voltam certinhos.
        got = self.pull("sales").data["items"][0]
        self.assertEqual(got["down_payment"], "200.00")
        self.assertEqual(got["cost"], "700.00")
        # Forma de pagamento da venda/entrada volta certinha.
        self.assertEqual(got["payment_method"], "a_prazo")
        self.assertEqual(got["down_payment_method"], "pix")

    def test_cursor_pagination(self):
        for n in range(3):
            self.push("contacts", [contact(f"c{n}")])
        first = self.pull("contacts").data
        self.assertEqual(len(first["items"]), 3)
        second = self.pull("contacts", cursor=first["cursor"]).data
        self.assertEqual(second["items"], [])
        self.assertFalse(second["has_more"])
        self.push("contacts", [contact("c9", stamp=STAMP_NEWER)])
        third = self.pull("contacts", cursor=first["cursor"]).data
        self.assertEqual([i["client_id"] for i in third["items"]], ["c9"])

    def test_conflict_newest_wins_and_server_version_returned(self):
        self.push("contacts", [contact(name="Nome novo", stamp=STAMP_NEW)])
        r = self.push("contacts", [contact(name="Nome velho", stamp=STAMP_OLD)])
        self.assertEqual(r.data["synced"], ["c1"])
        self.assertEqual(r.data["server_versions"][0]["name"], "Nome novo")
        r = self.push("contacts", [contact(name="Nome mais novo", stamp=STAMP_NEWER)])
        self.assertEqual(r.data["server_versions"], [])
        self.assertEqual(self.pull("contacts").data["items"][0]["name"], "Nome mais novo")

    def test_soft_delete_travels(self):
        self.push("contacts", [contact()])
        r = self.push("contacts", [contact(stamp=STAMP_NEWER, deleted=True)])
        self.assertEqual(r.status_code, 200)
        items = self.pull("contacts").data["items"]
        self.assertEqual(len(items), 1)  # não some do servidor: viaja como excluído
        self.assertTrue(items[0]["deleted"])

    def test_isolation_between_users(self):
        self.push("contacts", [contact()])
        other_client = APIClient()
        other_client.force_authenticate(self.other)
        self.assertEqual(self.pull("contacts", client=other_client).data["items"], [])
        # Mesmo client_id em outra conta é outro registro, sem misturar.
        self.push("contacts", [contact(name="Outra loja")], client=other_client)
        self.assertEqual(self.pull("contacts").data["items"][0]["name"], "Cliente Fictício")
        self.assertEqual(
            self.pull("contacts", client=other_client).data["items"][0]["name"], "Outra loja")

    def test_invalid_item_reported_others_synced(self):
        bad = contact("c2")
        del bad["name"]
        r = self.push("contacts", [contact("c1"), bad])
        self.assertEqual(r.status_code, 207)
        self.assertEqual(r.data["synced"], ["c1"])
        self.assertEqual(r.data["errors"][0]["client_id"], "c2")

    def test_requires_auth_and_known_entity(self):
        self.assertEqual(APIClient().get("/api/sync/contacts/").status_code, 401)
        self.assertEqual(self.pull("desconhecida").status_code, 404)
        self.assertEqual(APIClient().get("/api/health/").status_code, 200)

    def test_me_returns_logged_account(self):
        r = self.client.get("/api/me/")
        self.assertEqual(r.status_code, 200)
        self.assertEqual(r.data["username"], self.user.username)
        self.assertEqual(r.data["email"], self.user.email)
        self.assertEqual(APIClient().get("/api/me/").status_code, 401)
