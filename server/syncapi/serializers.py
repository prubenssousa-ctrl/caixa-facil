from django.contrib.auth.models import User
from django.contrib.auth.password_validation import validate_password
from rest_framework import serializers

from . import models


class RegisterSerializer(serializers.ModelSerializer):
    password = serializers.CharField(write_only=True)

    class Meta:
        model = User
        fields = ["username", "email", "password"]

    def validate_password(self, value):
        validate_password(value)
        return value

    def create(self, validated):
        return User.objects.create_user(**validated)


def _sync_serializer(model, fields):
    meta = type("Meta", (), {"model": model,
                             "fields": ["client_id", "client_updated_at", "deleted"] + fields})
    return type(f"{model.__name__}SyncSerializer", (serializers.ModelSerializer,), {"Meta": meta})


SERIALIZERS = {
    "contacts": _sync_serializer(models.Contact,
        ["name", "kind", "document", "phone", "address", "email", "notes"]),
    "products": _sync_serializer(models.Product,
        ["name", "cost", "price", "stock", "min_stock", "notes"]),
    "recurring-expenses": _sync_serializer(models.RecurringExpense,
        ["description", "amount", "transaction_type", "account_name", "category_name",
         "contact_id", "day_of_month", "start_date", "end_date", "auto_post", "active", "notes"]),
    "transactions": _sync_serializer(models.Transaction,
        ["description", "amount", "transaction_type", "occurred_on", "account_name",
         "category_name", "contact_id", "notes", "created_at"]),
    "bills": _sync_serializer(models.Bill,
        ["kind", "description", "amount", "due_date", "account_name", "category_name",
         "contact_id", "recurring_id", "transaction_id", "status", "paid_on", "notes",
         "payment_method"]),
    "sales": _sync_serializer(models.Sale,
        ["contact_id", "description", "quantity", "total", "sold_on", "installments_count",
         "first_due_date", "due_day", "account_name", "category_name", "notes",
         "product_id", "cost", "down_payment", "down_payment_transaction_id",
         "payment_method", "down_payment_method"]),
    "note-scans": _sync_serializer(models.NoteScan,
        ["contact_id", "sale_id", "file_name", "title", "notes", "created_at"]),
    "installments": _sync_serializer(models.Installment,
        ["sale_id", "contact_id", "number", "amount", "due_date", "status",
         "paid_on", "paid", "bill_id", "transaction_id", "payment_method"]),
}

MODELS = {
    "contacts": models.Contact,
    "products": models.Product,
    "recurring-expenses": models.RecurringExpense,
    "transactions": models.Transaction,
    "bills": models.Bill,
    "sales": models.Sale,
    "note-scans": models.NoteScan,
    "installments": models.Installment,
}
