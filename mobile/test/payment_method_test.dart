import 'dart:io';

import 'package:caixa_facil/data/backup.dart';
import 'package:caixa_facil/data/dashboard.dart';
import 'package:caixa_facil/data/local_db.dart';
import 'package:caixa_facil/data/payment_method.dart';
import 'package:caixa_facil/data/repo.dart';
import 'package:caixa_facil/data/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Forma de pagamento (pedido do Pedro em 30/12/2026): cartão, Pix,
/// a prazo ou dinheiro — na venda, na entrada e ao receber cada parcela.
/// Dados fictícios.
void main() {
  group('formas (puro)', () {
    test('rótulos e padrão herdado da venda', () {
      expect(paymentMethodLabel('a_prazo'), 'A prazo');
      expect(paymentMethodLabel('pix'), 'Pix');
      expect(paymentMethodLabel('cartao'), 'Cartão');
      expect(paymentMethodLabel('dinheiro'), 'Dinheiro');
      expect(paymentMethodLabel(''), '');
      expect(paymentMethodLabel(null), '');
      // Recebimento herda Pix/cartão/dinheiro da venda; a prazo cai no Pix.
      expect(defaultReceiptMethod('cartao'), 'cartao');
      expect(defaultReceiptMethod('dinheiro'), 'dinheiro');
      expect(defaultReceiptMethod('a_prazo'), 'pix');
      expect(defaultReceiptMethod(''), 'pix');
    });

    test('fechamento soma recebido por forma', () {
      final closing = computeMonthlyClosing(
        month: '2027-01',
        sales: [
          {
            'total_cents': 100000,
            'down_payment_cents': 20000,
            'sold_on': '2027-01-05',
            'cost_cents': null,
            'payment_method': 'a_prazo',
            'down_payment_method': 'pix',
          },
          {
            // Venda antiga, sem forma: entra em "sem forma informada".
            'total_cents': 50000,
            'down_payment_cents': 50000,
            'sold_on': '2027-01-06',
            'cost_cents': null,
          },
        ],
        installments: [
          {
            'status': 'paid',
            'paid_cents': 10000,
            'amount_cents': 10000,
            'paid_on': '2027-01-20',
            'payment_method': 'cartao',
          },
          {
            'status': 'paid',
            'paid_cents': 10000,
            'amount_cents': 10000,
            'paid_on': '2027-01-21',
            'payment_method': 'dinheiro',
          },
          {'status': 'open', 'amount_cents': 70000, 'due_date': '2027-02-05'},
        ],
        transactions: const [],
      );
      expect(closing.recebidoCents, 90000);
      expect(closing.recebidoPorForma, {
        'pix': 20000,
        'cartao': 10000,
        'dinheiro': 10000,
        '': 50000,
      });
    });

    test('sync leva a forma e servidor antigo devolve vazia', () {
      final sales = syncEntityForTest('sales');
      final payload = sales.toPayload({
        'client_id': 's1',
        'updated_at': '2027-01-01T00:00:00Z',
        'deleted': 0,
        'total_cents': 100000,
        'cost_cents': null,
        'down_payment_cents': 20000,
        'payment_method': 'a_prazo',
        'down_payment_method': 'pix',
      });
      expect(payload['payment_method'], 'a_prazo');
      expect(payload['down_payment_method'], 'pix');

      final fromOldServer = sales.fromPayload({
        'client_id': 's1',
        'total': '1000.00',
        'cost': null,
        'down_payment': '200.00',
      });
      expect(fromOldServer['payment_method'], '');
      expect(fromOldServer['down_payment_method'], '');
    });
  });

  group('banco real', () {
    late Directory tmp;

    setUpAll(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      tmp = await Directory.systemTemp.createTemp('caixa_facil_forma_test');
      LocalDb.instance.useTestDatabase(p.join(tmp.path, 'fresh.db'));
      await Repo.instance.saveContact({
        'client_id': 'c1',
        'name': 'Cliente Exemplo',
        'kind': 'customer',
        'document': '',
        'phone': '89999990000',
        'address': '',
        'email': '',
        'notes': '',
      });
    });

    tearDownAll(() async {
      try {
        await tmp.delete(recursive: true);
      } catch (_) {}
    });

    test('venda a prazo com entrada no Pix e parcela no cartão', () async {
      final saleId = await Repo.instance.createSale(
        contactId: 'c1',
        contactName: 'Cliente Exemplo',
        description: 'Sofá Exemplo',
        quantity: 1,
        totalCents: 120000,
        downPaymentCents: 20000,
        installmentsCount: 10,
        soldOn: DateTime(2026, 12, 30),
        firstDue: DateTime(2027, 1, 30),
        paymentMethod: 'a_prazo',
        downPaymentMethod: 'pix',
      );
      final sale = await Repo.instance.saleById(saleId);
      expect(sale!['payment_method'], 'a_prazo');
      expect(sale['down_payment_method'], 'pix');

      final parts = await Repo.instance.installmentsOf(saleId);
      expect(parts.first['payment_method'], '');

      await Repo.instance.payInstallment(
        parts.first,
        paidOn: DateTime(2027, 1, 30),
        paymentMethod: 'cartao',
      );
      final after = await Repo.instance.installmentsOf(saleId);
      expect(after.first['status'], 'paid');
      expect(after.first['payment_method'], 'cartao');
      // A conta a receber ligada guarda a mesma forma.
      final bill = await LocalDb.instance.byId(
        LocalDb.bills,
        after.first['bill_id'] as String,
      );
      expect(bill!['payment_method'], 'cartao');

      // Desfazer limpa a forma junto com o pagamento.
      await Repo.instance.reopenInstallment(after.first);
      final reopened = await Repo.instance.installmentsOf(saleId);
      expect(reopened.first['status'], 'open');
      expect(reopened.first['payment_method'], '');
    });

    test('venda no Pix à vista: entrada herda a forma da venda', () async {
      final saleId = await Repo.instance.createSale(
        contactId: 'c1',
        contactName: 'Cliente Exemplo',
        description: 'Cadeira Exemplo',
        quantity: 1,
        totalCents: 30000,
        downPaymentCents: 30000,
        installmentsCount: 12,
        soldOn: DateTime(2026, 12, 30),
        firstDue: DateTime(2027, 1, 30),
        paymentMethod: 'pix',
      );
      final sale = await Repo.instance.saleById(saleId);
      expect(sale!['payment_method'], 'pix');
      expect(sale['down_payment_method'], 'pix');
      expect(sale['open_cents'], 0);
    });

    test('venda no cartão e em dinheiro guardam a forma', () async {
      for (final method in ['cartao', 'dinheiro']) {
        final saleId = await Repo.instance.createSale(
          contactId: 'c1',
          contactName: 'Cliente Exemplo',
          description: 'Mesa Exemplo $method',
          quantity: 1,
          totalCents: 40000,
          downPaymentCents: 40000,
          installmentsCount: 1,
          soldOn: DateTime(2026, 12, 30),
          firstDue: DateTime(2027, 1, 30),
          paymentMethod: method,
        );
        final sale = await Repo.instance.saleById(saleId);
        expect(sale!['payment_method'], method);
        expect(sale['down_payment_method'], method);
      }
      // Lista de vendas e ficha trazem a forma para mostrar na tela.
      final all = await Repo.instance.allSales();
      expect(
        all.map((r) => r['payment_method']),
        containsAll(['a_prazo', 'pix', 'cartao', 'dinheiro']),
      );
    });

    test('receber pela aba Contas grava a forma na parcela', () async {
      final saleId = await Repo.instance.createSale(
        contactId: 'c1',
        contactName: 'Cliente Exemplo',
        description: 'Guarda-roupa Exemplo',
        quantity: 1,
        totalCents: 60000,
        installmentsCount: 6,
        soldOn: DateTime(2026, 12, 30),
        firstDue: DateTime(2027, 1, 30),
        paymentMethod: 'a_prazo',
      );
      final parts = await Repo.instance.installmentsOf(saleId);
      final bill = await LocalDb.instance.byId(
        LocalDb.bills,
        parts.first['bill_id'] as String,
      );
      await Repo.instance.payBill(
        bill!,
        paidOn: DateTime(2027, 1, 30),
        paymentMethod: 'dinheiro',
      );
      final after = await Repo.instance.installmentsOf(saleId);
      expect(after.first['status'], 'paid');
      expect(after.first['payment_method'], 'dinheiro');
    });

    test('backup guarda a forma e backup antigo restaura vazia', () {
      final backup = BackupData(
        version: BackupData.currentVersion,
        createdAt: DateTime.utc(2026, 12, 30),
        appVersion: '1.7.0',
        data: {
          'sales_local': [
            {
              'client_id': 's1',
              'total_cents': 120000,
              'payment_method': 'a_prazo',
              'down_payment_method': 'pix',
            },
          ],
          'installments_local': [
            {'client_id': 'p1', 'payment_method': 'cartao'},
          ],
          'bills_local': [
            {'client_id': 'b1', 'payment_method': 'dinheiro'},
          ],
        },
      );
      expect(backup.version, 6);
      final restored = BackupData.decode(backup.encode());
      expect(restored.data['sales_local']!.single['payment_method'], 'a_prazo');
      expect(
        restored.data['sales_local']!.single['down_payment_method'],
        'pix',
      );
      expect(
        restored.data['installments_local']!.single['payment_method'],
        'cartao',
      );
      expect(
        restored.data['bills_local']!.single['payment_method'],
        'dinheiro',
      );

      const old =
          '{"format":"caixa-facil-backup","version":5,'
          '"created_at":"2026-12-30T12:00:00Z","app_version":"1.6.1",'
          '"tables":{"sales_local":[{"client_id":"s0","total_cents":50000}],'
          '"installments_local":[{"client_id":"p0"}],'
          '"bills_local":[{"client_id":"b0"}]}}';
      final oldRestored = BackupData.decode(old);
      expect(oldRestored.data['sales_local']!.single['payment_method'], '');
      expect(
        oldRestored.data['sales_local']!.single['down_payment_method'],
        '',
      );
      expect(
        oldRestored.data['installments_local']!.single['payment_method'],
        '',
      );
      expect(oldRestored.data['bills_local']!.single['payment_method'], '');
    });

    test('migração v9 -> v10 preserva vendas e cria forma vazia', () async {
      final path = p.join(tmp.path, 'v9.db');
      final old = await openDatabase(
        path,
        version: 9,
        onCreate: (db, version) async {
          await db.execute('''
          CREATE TABLE sales_local(
            client_id TEXT PRIMARY KEY,
            contact_id TEXT NOT NULL,
            description TEXT NOT NULL,
            total_cents INTEGER NOT NULL,
            down_payment_cents INTEGER NOT NULL DEFAULT 0
          )''');
          await db.execute('''
          CREATE TABLE installments_local(
            client_id TEXT PRIMARY KEY,
            sale_id TEXT NOT NULL,
            amount_cents INTEGER NOT NULL,
            status TEXT NOT NULL DEFAULT 'open'
          )''');
          await db.execute('''
          CREATE TABLE bills_local(
            client_id TEXT PRIMARY KEY,
            kind TEXT NOT NULL,
            amount_cents INTEGER NOT NULL,
            status TEXT NOT NULL DEFAULT 'open'
          )''');
          await db.insert('sales_local', {
            'client_id': 's-old',
            'contact_id': 'c1',
            'description': 'Sofá Antigo Exemplo',
            'total_cents': 90000,
            'down_payment_cents': 10000,
          });
          await db.insert('installments_local', {
            'client_id': 'p-old',
            'sale_id': 's-old',
            'amount_cents': 80000,
            'status': 'paid',
          });
          await db.insert('bills_local', {
            'client_id': 'b-old',
            'kind': 'receivable',
            'amount_cents': 80000,
            'status': 'paid',
          });
        },
      );
      await old.close();

      LocalDb.instance.useTestDatabase(path);
      final db = await LocalDb.instance.database;
      final version = (await db.rawQuery(
        'PRAGMA user_version',
      )).single.values.single;
      expect(version, 10);
      final sales = await db.query(LocalDb.sales);
      expect(sales.single['description'], 'Sofá Antigo Exemplo');
      expect(sales.single['total_cents'], 90000);
      expect(sales.single['payment_method'], '');
      expect(sales.single['down_payment_method'], '');
      final parts = await db.query(LocalDb.installments);
      expect(parts.single['amount_cents'], 80000);
      expect(parts.single['payment_method'], '');
      final bills = await db.query(LocalDb.bills);
      expect(bills.single['payment_method'], '');
    });
  });
}
