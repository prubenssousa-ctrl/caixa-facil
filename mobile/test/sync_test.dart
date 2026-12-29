import 'package:caixa_facil/data/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('todas as entidades sincronizam, na ordem de dependência', () {
    expect(syncEndpointsForTest, [
      'contacts',
      'products',
      'recurring-expenses',
      'transactions',
      'bills',
      'sales',
      'note-scans',
      'installments',
    ]);
  });

  test('venda com entrada e custo: centavos viram decimal e voltam', () {
    final e = syncEntityForTest('sales');
    final payload = e.toPayload({
      'client_id': 's1',
      'updated_at': '2026-12-26T11:00:00.000Z',
      'deleted': 0,
      'contact_id': 'c1',
      'description': 'Sofá de teste',
      'quantity': 1,
      'total_cents': 120000,
      'sold_on': '2026-12-26',
      'installments_count': 6,
      'first_due_date': '2027-01-26',
      'due_day': 26,
      'account_name': 'Caixa',
      'category_name': 'Vendas',
      'notes': '',
      'product_id': 'p1',
      'cost_cents': 70000,
      'down_payment_cents': 20000,
      'down_payment_transaction_id': 't1',
    });
    expect(payload['total'], '1200.00');
    expect(payload['cost'], '700.00');
    expect(payload['down_payment'], '200.00');
    expect(payload['deleted'], false);

    final row = e.fromPayload({
      ...payload,
      'client_updated_at': '2026-12-26T11:00:00+00:00',
    });
    expect(row['total_cents'], 120000);
    expect(row['cost_cents'], 70000);
    expect(row['down_payment_cents'], 20000);
    expect(row['sync_status'], 'synced');
  });

  test('custo desconhecido e parcela não paga viajam como null', () {
    final sale = syncEntityForTest('sales');
    final payload = sale.toPayload({
      'client_id': 's2', 'updated_at': null, 'deleted': 1,
      'contact_id': 'c1', 'description': 'Mesa', 'quantity': 1,
      'total_cents': 50000, 'sold_on': '2026-12-26', 'installments_count': 0,
      'first_due_date': '2026-12-26', 'due_day': 26, 'account_name': 'Caixa',
      'category_name': 'Vendas', 'notes': '', 'product_id': null,
      'cost_cents': null, 'down_payment_cents': 50000,
      'down_payment_transaction_id': 't2',
    });
    expect(payload['cost'], isNull);
    expect(payload['deleted'], true);

    final inst = syncEntityForTest('installments');
    final row = inst.fromPayload({
      'client_id': 'i1', 'client_updated_at': '2026-12-26T11:00:00+00:00',
      'deleted': false, 'sale_id': 's1', 'contact_id': 'c1', 'number': 1,
      'amount': '166.67', 'due_date': '2027-01-26', 'status': 'open',
      'paid_on': null, 'paid': null, 'bill_id': 'b1', 'transaction_id': null,
    });
    expect(row['amount_cents'], 16667);
    expect(row['paid_cents'], isNull);
  });

  test('produto: custo/preço em decimal, estoque inteiro', () {
    final e = syncEntityForTest('products');
    final payload = e.toPayload({
      'client_id': 'p1', 'updated_at': null, 'deleted': 0,
      'name': 'Sofá de teste', 'cost_cents': 70000, 'price_cents': 120000,
      'stock': 3, 'min_stock': 1, 'notes': '',
    });
    expect(payload['cost'], '700.00');
    expect(payload['price'], '1200.00');
    expect(payload['stock'], 3);
  });
}
