# Forma de pagamento (30/12/2026): venda, entrada, parcela e conta.
# Registros antigos ficam com forma vazia (não informada).

from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ('syncapi', '0002_notescan'),
    ]

    operations = [
        migrations.AddField(
            model_name='bill',
            name='payment_method',
            field=models.CharField(blank=True, default='', max_length=20),
        ),
        migrations.AddField(
            model_name='sale',
            name='payment_method',
            field=models.CharField(blank=True, default='', max_length=20),
        ),
        migrations.AddField(
            model_name='sale',
            name='down_payment_method',
            field=models.CharField(blank=True, default='', max_length=20),
        ),
        migrations.AddField(
            model_name='installment',
            name='payment_method',
            field=models.CharField(blank=True, default='', max_length=20),
        ),
    ]
