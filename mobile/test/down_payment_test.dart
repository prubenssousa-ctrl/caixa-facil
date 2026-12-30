import 'dart:io';

import 'package:caixa_facil/data/backup.dart';
import 'package:caixa_facil/data/dashboard.dart';
import 'package:caixa_facil/data/installments.dart';
import 'package:caixa_facil/data/local_db.dart';
import 'package:caixa_facil/data/repo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Entrada paga na hora da compra (pedido do Pedro em 26/12/2026):
/// cliente paga a entrada e só o restante é parcelado. Dados fictícios.
void main() {
  group('plano com entrada (puro)', () {
    test('entrada + parcelas somam exatamente o total', () {
      final plan = planSaleInstallments(
        totalCents: 100000, // R$ 1.000,00
        downPaymentCents: 30000, // entrada R$ 300,00
        count: 3,
        firstDue: DateTime(2027, 1, 10),
      );
      final sum = plan.fold<int>(0, (s, e) => s + e.amountCents);
      expect(30000 + sum, 100000);
      expect(plan.map((e) => e.amountCents), [23334, 23333, 23333]);
    });

    test('entrada igual ao total é à vista: zero parcelas', () {
      final plan = planSaleInstallments(
        totalCents: 50000,
        downPaymentCents: 50000,
        count: 12,
        firstDue: DateTime(2027, 1, 10),
      );
      expect(plan, isEmpty);
    });

    test('entrada maior que o total é recusada', () {
      expect(
        () => planSaleInstallments(
          totalCents: 50000,
          downPaymentCents: 50001,
          count: 2,
          firstDue: DateTime(2027, 1, 10),
        ),
        throwsArgumentError,
      );
    });
  });

  group('dashboard e fechamento contam a entrada', () {
    final sales = [
      {
        'total_cents': 100000,
        'down_payment_cents': 30000,
        'sold_on': '2026-12-26',
        'cost_cents': null,
      },
    ];
    final installments = [
      {
        'status': 'paid',
        'paid_cents': 23334,
        'amount_cents': 23334,
        'due_date': '2027-01-10',
        'paid_on': '2027-01-10',
      },
      {
        'status': 'open',
        'amount_cents': 46666,
        'due_date': '2027-02-10',
      },
    ];
    final transactions = [
      {
        'transaction_type': 'income',
        'amount_cents': 30000,
        'occurred_on': '2026-12-26',
      },
    ];

    test('recebido = entrada + parcelas pagas; fila só tem parcela', () {
      final t = computeDashboard(
        sales: sales,
        installments: installments,
        transactions: transactions,
        today: '2026-12-26',
      );
      expect(t.recebidoCents, 53334);
      expect(t.aReceberCents, 46666);
      expect(t.saldoCaixaCents, 30000);
      expect(t.filaCobrancaCount, 0);
    });

    test('fechamento: entrada no mês da venda', () {
      final dez = computeMonthlyClosing(
        month: '2026-12',
        sales: sales,
        installments: installments,
        transactions: transactions,
      );
      expect(dez.recebidoCents, 30000);
      expect(dez.saldoCents, 30000);
      final jan = computeMonthlyClosing(
        month: '2027-01',
        sales: sales,
        installments: installments,
        transactions: transactions,
      );
      expect(jan.recebidoCents, 23334);
    });
  });

  group('banco real', () {
    late Directory tmp;

    setUpAll(() async {
      sqfliteFfiInit();
      databaseFactory = databaseFactoryFfi;
      tmp = await Directory.systemTemp.createTemp('caixa_facil_entrada_test');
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

    test('venda com entrada: caixa, parcelas do restante e status',
        () async {
      final saleId = await Repo.instance.createSale(
        contactId: 'c1',
        contactName: 'Cliente Exemplo',
        description: 'Sofá Exemplo',
        quantity: 1,
        totalCents: 120000,
        downPaymentCents: 20000,
        installmentsCount: 10,
        soldOn: DateTime(2026, 12, 26),
        firstDue: DateTime(2027, 1, 26),
      );
      final sale = await Repo.instance.saleById(saleId);
      expect(sale!['down_payment_cents'], 20000);
      expect(sale['paid_cents'], 20000); // pago = entrada (parcelas abertas)
      expect(sale['open_cents'], 100000); // falta = restante parcelado

      final parts = await Repo.instance.installmentsOf(saleId);
      expect(parts.length, 10);
      expect(parts.fold<int>(0, (s, e) => s + (e['amount_cents'] as int)),
          100000);

      // Entrada no caixa na data da venda, identificada, sem virar cobrança.
      final txs = await Repo.instance.transactions(search: 'Entrada');
      expect(txs.length, 1);
      expect(txs.single['amount_cents'], 20000);
      expect(txs.single['occurred_on'], '2026-12-26');
      expect(txs.single['description'],
          'Entrada — Cliente Exemplo — Sofá Exemplo');
      final queue = await Repo.instance
          .collectionQueueRows(now: DateTime(2026, 12, 26));
      expect(queue, isEmpty);

      final dash = await Repo.instance.dashboard(now: DateTime(2026, 12, 26));
      expect(dash.recebidoCents, 20000);
      expect(dash.aReceberCents, 100000);
      expect(dash.saldoCaixaCents, 20000);

      // Ficha do cliente: pago inclui a entrada.
      final customers = await Repo.instance.customersWithSales();
      final c = customers.firstWhere((r) => r['client_id'] == 'c1');
      expect(c['paid_cents'], 20000);
      expect(c['open_cents'], 100000);

      // Paga todas as parcelas -> quitada, pago = total.
      for (final part in parts) {
        await Repo.instance
            .payInstallment(part, paidOn: DateTime(2027, 2, 1));
      }
      final done = await Repo.instance.saleById(saleId);
      expect(done!['paid_cents'], 120000);
      expect(done['open_cents'], 0);
      final quitadas = await Repo.instance.allSales(filter: 'quitadas');
      expect(quitadas.map((r) => r['client_id']), contains(saleId));
    });

    test('à vista (entrada = total) nasce quitada, sem parcelas', () async {
      final saleId = await Repo.instance.createSale(
        contactId: 'c1',
        contactName: 'Cliente Exemplo',
        description: 'Cadeira Exemplo',
        quantity: 2,
        totalCents: 30000,
        downPaymentCents: 30000,
        installmentsCount: 12,
        soldOn: DateTime(2026, 12, 26),
        firstDue: DateTime(2027, 1, 26),
      );
      final sale = await Repo.instance.saleById(saleId);
      expect(sale!['installments_count'], 0);
      expect(sale['paid_cents'], 30000);
      expect(sale['open_cents'], 0);
      expect(await Repo.instance.installmentsOf(saleId), isEmpty);
    });

    test('excluir venda estorna a entrada uma única vez', () async {
      final saleId = await Repo.instance.createSale(
        contactId: 'c1',
        contactName: 'Cliente Exemplo',
        description: 'Mesa Exemplo',
        quantity: 1,
        totalCents: 80000,
        downPaymentCents: 10000,
        installmentsCount: 7,
        soldOn: DateTime(2026, 12, 26),
        firstDue: DateTime(2027, 1, 26),
      );
      final before = await Repo.instance.balance();
      await Repo.instance.deleteSale(saleId);
      expect(await Repo.instance.balance(), before - 10000);
      // Excluir de novo não estorna outra vez.
      await Repo.instance.deleteSale(saleId);
      expect(await Repo.instance.balance(), before - 10000);
      expect(await Repo.instance.saleById(saleId), isNull);
    });

    test('backup guarda a entrada e backup antigo restaura com 0', () {
      final backup = BackupData(
        version: BackupData.currentVersion,
        createdAt: DateTime.utc(2026, 12, 26),
        appVersion: '1.4.0',
        data: {
          'sales_local': [
            {
              'client_id': 's1',
              'total_cents': 120000,
              'down_payment_cents': 20000,
              'down_payment_transaction_id': 'tx1',
            },
          ],
        },
      );
      final restored = BackupData.decode(backup.encode());
      expect(restored.data['sales_local']!.single['down_payment_cents'],
          20000);

      const old = '{"format":"caixa-facil-backup","version":3,'
          '"created_at":"2026-12-26T12:00:00Z","app_version":"1.4.0",'
          '"tables":{"sales_local":[{"client_id":"s0","total_cents":50000}]}}';
      final oldRestored = BackupData.decode(old);
      expect(oldRestored.data['sales_local']!.single['down_payment_cents'],
          0);
      expect(
          oldRestored.data['sales_local']!.single[
              'down_payment_transaction_id'],
          isNull);
    });

    test('migração v7 -> v8 preserva vendas com entrada 0', () async {
      final path = p.join(tmp.path, 'v7.db');
      final old = await openDatabase(path, version: 7,
          onCreate: (db, version) async {
        await db.execute('''
          CREATE TABLE sales_local(
            client_id TEXT PRIMARY KEY,
            contact_id TEXT NOT NULL,
            description TEXT NOT NULL,
            total_cents INTEGER NOT NULL,
            deleted INTEGER NOT NULL DEFAULT 0
          )''');
        await db.execute(
            'CREATE TABLE installments_local(client_id TEXT PRIMARY KEY)');
        await db.execute(
            'CREATE TABLE bills_local(client_id TEXT PRIMARY KEY)');
        await db.insert('sales_local', {
          'client_id': 'old-sale',
          'contact_id': 'c1',
          'description': 'Venda Antiga Exemplo',
          'total_cents': 90000,
        });
      });
      await old.close();

      LocalDb.instance.useTestDatabase(path);
      final db = await LocalDb.instance.database;
      final version =
          (await db.rawQuery('PRAGMA user_version')).single.values.single;
      expect(version, 10);
      final rows = await db.query(LocalDb.sales);
      expect(rows.single['description'], 'Venda Antiga Exemplo');
      expect(rows.single['total_cents'], 90000);
      expect(rows.single['down_payment_cents'], 0);
      expect(rows.single['down_payment_transaction_id'], isNull);
    });
  });
}
