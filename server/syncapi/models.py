"""Modelos do servidor: espelham as tabelas locais do app (SQLite v10).

Cada registro pertence a um usuário (a conta da loja). Os dois aparelhos
entram com o MESMO usuário/senha e enxergam os mesmos dados; contas
diferentes nunca se misturam. Referências entre entidades guardam o
client_id (UUID gerado no aparelho), igual ao banco local.
Dinheiro: Decimal com 2 casas na API (o app converte de/para centavos).
"""
from django.conf import settings
from django.db import models

MONEY = dict(max_digits=14, decimal_places=2)


class SyncBase(models.Model):
    user = models.ForeignKey(settings.AUTH_USER_MODEL, on_delete=models.CASCADE,
                             related_name="%(class)s_set")
    client_id = models.CharField(max_length=64)
    client_updated_at = models.DateTimeField(null=True, blank=True)
    deleted = models.BooleanField(default=False)
    server_updated_at = models.DateTimeField(auto_now=True, db_index=True)

    class Meta:
        abstract = True
        constraints = [models.UniqueConstraint(
            fields=["user", "client_id"], name="uniq_%(class)s_user_client")]
        ordering = ["server_updated_at", "id"]


class Contact(SyncBase):
    name = models.CharField(max_length=200)
    kind = models.CharField(max_length=20, default="customer")
    document = models.CharField(max_length=40, blank=True, default="")
    phone = models.CharField(max_length=40, blank=True, default="")
    address = models.CharField(max_length=300, blank=True, default="")
    email = models.EmailField(blank=True, default="")
    notes = models.TextField(blank=True, default="")


class Product(SyncBase):
    name = models.CharField(max_length=200)
    cost = models.DecimalField(default=0, **MONEY)
    price = models.DecimalField(default=0, **MONEY)
    stock = models.IntegerField(default=0)
    min_stock = models.IntegerField(default=5)
    notes = models.TextField(blank=True, default="")


class RecurringExpense(SyncBase):
    description = models.CharField(max_length=200)
    amount = models.DecimalField(**MONEY)
    transaction_type = models.CharField(max_length=10, default="expense")
    account_name = models.CharField(max_length=100)
    category_name = models.CharField(max_length=100)
    contact_id = models.CharField(max_length=64, null=True, blank=True)
    day_of_month = models.PositiveSmallIntegerField()
    start_date = models.DateField()
    end_date = models.DateField(null=True, blank=True)
    auto_post = models.BooleanField(default=False)
    active = models.BooleanField(default=True)
    notes = models.TextField(blank=True, default="")


class Transaction(SyncBase):
    description = models.CharField(max_length=200)
    amount = models.DecimalField(**MONEY)
    transaction_type = models.CharField(max_length=10)
    occurred_on = models.DateField()
    account_name = models.CharField(max_length=100)
    category_name = models.CharField(max_length=100)
    contact_id = models.CharField(max_length=64, null=True, blank=True)
    notes = models.TextField(blank=True, default="")
    created_at = models.DateTimeField(null=True, blank=True)


class Bill(SyncBase):
    kind = models.CharField(max_length=20)
    description = models.CharField(max_length=300)
    amount = models.DecimalField(**MONEY)
    due_date = models.DateField()
    account_name = models.CharField(max_length=100)
    category_name = models.CharField(max_length=100)
    contact_id = models.CharField(max_length=64, null=True, blank=True)
    recurring_id = models.CharField(max_length=64, null=True, blank=True)
    transaction_id = models.CharField(max_length=64, null=True, blank=True)
    status = models.CharField(max_length=20, default="open")
    paid_on = models.DateField(null=True, blank=True)
    notes = models.TextField(blank=True, default="")
    # Forma do recebimento/pagamento: pix, cartao, dinheiro ("" = antiga).
    payment_method = models.CharField(max_length=20, blank=True, default="")


class Sale(SyncBase):
    contact_id = models.CharField(max_length=64)
    description = models.CharField(max_length=300)
    quantity = models.PositiveIntegerField(default=1)
    total = models.DecimalField(**MONEY)
    sold_on = models.DateField()
    installments_count = models.PositiveIntegerField(default=0)
    first_due_date = models.DateField()
    due_day = models.PositiveSmallIntegerField()
    account_name = models.CharField(max_length=100)
    category_name = models.CharField(max_length=100, default="Vendas")
    notes = models.TextField(blank=True, default="")
    product_id = models.CharField(max_length=64, null=True, blank=True)
    cost = models.DecimalField(null=True, blank=True, **MONEY)
    down_payment = models.DecimalField(default=0, **MONEY)
    down_payment_transaction_id = models.CharField(max_length=64, null=True, blank=True)
    # Forma da venda (a_prazo, pix, cartao, dinheiro) e da entrada.
    payment_method = models.CharField(max_length=20, blank=True, default="")
    down_payment_method = models.CharField(max_length=20, blank=True, default="")


class Installment(SyncBase):
    sale_id = models.CharField(max_length=64)
    contact_id = models.CharField(max_length=64)
    number = models.PositiveIntegerField()
    amount = models.DecimalField(**MONEY)
    due_date = models.DateField()
    status = models.CharField(max_length=20, default="open")
    paid_on = models.DateField(null=True, blank=True)
    paid = models.DecimalField(null=True, blank=True, **MONEY)
    bill_id = models.CharField(max_length=64, null=True, blank=True)
    transaction_id = models.CharField(max_length=64, null=True, blank=True)
    # Forma registrada ao receber a parcela (pix, cartao, dinheiro).
    payment_method = models.CharField(max_length=20, blank=True, default="")


class NoteScan(SyncBase):
    """Nota de venda digitalizada: metadados sincronizam; a imagem fica
    no aparelho (e no backup) por enquanto."""
    contact_id = models.CharField(max_length=64)
    sale_id = models.CharField(max_length=64, null=True, blank=True)
    file_name = models.CharField(max_length=120)
    title = models.CharField(max_length=200, blank=True, default="")
    notes = models.TextField(blank=True, default="")
    created_at = models.DateTimeField(null=True, blank=True)
