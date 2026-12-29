import 'package:caixa_facil/data/backup.dart';
import 'package:caixa_facil/data/dashboard.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Dados fictícios (nenhum dado real da loja).
  final sales = <Map<String, Object?>>[
    {'total_cents': 120000, 'cost_cents': 70000, 'sold_on': '2026-12-10'},
    {
      'total_cents': 60000,
      'cost_cents': null,
      'sold_on': '2026-12-20',
    }, // antiga, sem custo
    {'total_cents': 30000, 'cost_cents': 10000, 'sold_on': '2026-11-05'},
  ];
  final installments = <Map<String, Object?>>[
    {
      'status': 'paid',
      'amount_cents': 10000,
      'paid_cents': 10000,
      'due_date': '2026-12-01',
      'paid_on': '2026-12-02',
    },
    {
      'status': 'paid',
      'amount_cents': 10000,
      'paid_cents': null,
      'due_date': '2026-11-01',
      'paid_on': '2026-11-03',
    },
    {
      'status': 'open',
      'amount_cents': 15000,
      'due_date': '2026-12-20',
    }, // vencida
    {
      'status': 'open',
      'amount_cents': 5000,
      'due_date': '2026-12-26',
    }, // vence hoje
    {
      'status': 'open',
      'amount_cents': 8000,
      'due_date': '2027-01-10',
    }, // futura
  ];
  final transactions = <Map<String, Object?>>[
    {
      'transaction_type': 'income',
      'amount_cents': 20000,
      'occurred_on': '2026-12-02',
    },
    {
      'transaction_type': 'expense',
      'amount_cents': 3000,
      'occurred_on': '2026-12-05',
    },
    {
      'transaction_type': 'expense',
      'amount_cents': 2000,
      'occurred_on': '2026-11-05',
    },
  ];

  group('dashboard', () {
    test('cartões do Início', () {
      final t = computeDashboard(
        sales: sales,
        installments: installments,
        transactions: transactions,
        today: '2026-12-26',
      );
      expect(t.faturamentoCents, 210000);
      expect(t.recebidoCents, 20000);
      expect(t.aReceberCents, 28000);
      expect(t.emAtrasoCents, 15000);
      expect(t.despesasCents, 5000);
      expect(t.saldoCaixaCents, 15000);
      expect(t.filaCobrancaCount, 2);
    });

    test('lucro estimado ignora venda antiga sem custo', () {
      expect(estimatedProfitCents(sales), 50000 + 20000);
      expect(estimatedProfitCents(const []), 0);
    });

    test('fechamento mensal', () {
      final c = computeMonthlyClosing(
        month: '2026-12',
        sales: sales,
        installments: installments,
        transactions: transactions,
      );
      expect(c.recebidoCents, 10000);
      expect(c.despesasCents, 3000);
      expect(c.saldoCents, 17000);
      expect(c.vendasCount, 2);
      expect(c.faturamentoCents, 180000);
      expect(c.lucroEstimadoCents, 50000);
    });
  });

  group('produtos', () {
    test('estoque baixo até o mínimo', () {
      expect(isLowStock(0), isTrue);
      expect(isLowStock(5), isTrue);
      expect(isLowStock(6), isFalse);
      expect(isLowStock(67), isFalse);
      expect(isLowStock(3, minStock: 2), isFalse);
    });
  });

  group('vendas', () {
    final rows = <Map<String, Object?>>[
      {'open_cents': 0, 'overdue_count': 0},
      {'open_cents': 1000, 'overdue_count': 1},
      {'open_cents': 2000, 'overdue_count': 0},
    ];
    test('status e filtros', () {
      expect(saleStatus(openCents: 0, overdueCount: 0), 'quitada');
      expect(saleStatus(openCents: 100, overdueCount: 2), 'atrasada');
      expect(saleStatus(openCents: 100, overdueCount: 0), 'pendente');
      expect(filterSales(rows, 'todas').length, 3);
      expect(filterSales(rows, 'quitadas').length, 1);
      expect(filterSales(rows, 'atrasadas').length, 1);
      expect(filterSales(rows, 'pendentes').length, 1);
    });
  });

  group('fila de cobrança', () {
    test('vencidas + vencendo hoje, mais atrasada primeiro', () {
      final queue = collectionQueue(installments, DateTime(2026, 12, 26));
      expect(queue.length, 2);
      expect(queue.first['due_date'], '2026-12-20');
      expect(queue.last['due_date'], '2026-12-26');
      expect(daysOverdue('2026-12-20', DateTime(2026, 12, 26)), 6);
      expect(daysOverdue('2026-12-26', DateTime(2026, 12, 26)), 0);
    });

    test('link do WhatsApp com mensagem pronta', () {
      final link = whatsappLink('89 99999-0000', 'Olá! Parcela de R\$ 100,00.');
      expect(link, startsWith('https://wa.me/5589999990000?text='));
      expect(whatsappLink('', 'oi'), isNull);
      expect(whatsappLink(null, 'oi'), isNull);
      expect(whatsappLink('123', 'oi'), isNull);
    });
  });

  group('caixa e backup', () {
    test('descrição antiga vira cliente — produto', () {
      expect(
        cashDescription('Parcela 3/12 · Fogão 5 bocas (Maria Exemplo)'),
        'Maria Exemplo — Fogão 5 bocas',
      );
      expect(cashDescription('Aluguel da loja'), 'Aluguel da loja');
    });

    test('backup inclui produtos e lê backup antigo sem produtos', () {
      final backup = BackupData(
        version: BackupData.currentVersion,
        createdAt: DateTime.utc(2026, 12, 26),
        appVersion: '1.4.0',
        data: {
          'products_local': [
            {'client_id': 'p1', 'name': 'Cadeira exemplo', 'stock': 4},
          ],
        },
      );
      final restored = BackupData.decode(backup.encode());
      expect(
        restored.data['products_local']!.single['name'],
        'Cadeira exemplo',
      );

      const old =
          '{"format":"caixa-facil-backup","version":1,'
          '"created_at":"2026-12-23T12:00:00Z","app_version":"1.3.0",'
          '"tables":{"contacts_local":[{"client_id":"c1","name":"Exemplo"}]}}';
      final oldRestored = BackupData.decode(old);
      expect(oldRestored.data['products_local'], isEmpty);
      expect(oldRestored.data['contacts_local']!.length, 1);
    });
  });
}
