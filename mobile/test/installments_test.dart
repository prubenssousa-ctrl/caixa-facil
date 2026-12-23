import 'package:caixa_facil/data/installments.dart';
import 'package:caixa_facil/data/notifications.dart';
import 'package:caixa_facil/data/repo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

void main() {
  setUpAll(() async {
    await initializeDateFormatting('pt_BR');
    Intl.defaultLocale = 'pt_BR';
  });

  group('divisão do total em parcelas', () {
    test('exemplo da ficha: R\$ 2.400,00 em 12x de R\$ 200,00', () {
      final parts = splitInstallments(240000, 12);
      expect(parts, List.filled(12, 20000));
      expect(parts.fold<int>(0, (s, v) => s + v), 240000);
    });

    test('atalhos 6x e 8x dividem exato quando dá', () {
      expect(splitInstallments(120000, 6), List.filled(6, 20000));
      expect(splitInstallments(120000, 8), List.filled(8, 15000));
    });

    test('centavos que sobram vão para as primeiras parcelas', () {
      // R$ 100,00 em 3x = 33,34 + 33,33 + 33,33
      expect(splitInstallments(10000, 3), [3334, 3333, 3333]);
      // R$ 1.000,00 em 6x = 166,67 x4 + 166,66 x2
      expect(splitInstallments(100000, 6),
          [16667, 16667, 16667, 16667, 16666, 16666]);
    });

    test('soma das parcelas é sempre o total', () {
      for (final (total, count) in [
        (99999, 7),
        (123456, 12),
        (50000, 8),
        (1, 1),
        (100, 60),
      ]) {
        final parts = splitInstallments(total, count);
        expect(parts.length, count);
        expect(parts.fold<int>(0, (s, v) => s + v), total,
            reason: 'total $total em ${count}x');
      }
    });

    test('rejeita parcelas inválidas', () {
      expect(() => splitInstallments(10000, 0), throwsArgumentError);
      expect(() => splitInstallments(10000, -1), throwsArgumentError);
      expect(() => splitInstallments(5, 12), throwsArgumentError);
    });
  });

  group('vencimentos mensais', () {
    test('mesmo dia todo mês, como na ficha (dia 10)', () {
      final dates = installmentDueDates(DateTime(2026, 10, 10), 12);
      expect(dates.first, DateTime(2026, 10, 10));
      expect(dates[1], DateTime(2026, 11, 10));
      expect(dates[2], DateTime(2026, 12, 10));
      expect(dates[3], DateTime(2027, 1, 10));
      expect(dates.last, DateTime(2027, 9, 10));
    });

    test('dia 31 ajusta em fevereiro e volta ao 31 depois', () {
      final dates = installmentDueDates(DateTime(2027, 1, 31), 4);
      expect(dates, [
        DateTime(2027, 1, 31),
        DateTime(2027, 2, 28),
        DateTime(2027, 3, 31),
        DateTime(2027, 4, 30),
      ]);
    });

    test('ano bissexto: 29/02', () {
      final dates = installmentDueDates(DateTime(2028, 1, 31), 2);
      expect(dates.last, DateTime(2028, 2, 29));
    });
  });

  group('plano completo e totais', () {
    test('planInstallments numera, divide e agenda', () {
      final plan = planInstallments(
          totalCents: 240000, count: 12, firstDue: DateTime(2026, 10, 10));
      expect(plan.length, 12);
      expect(plan.first.number, 1);
      expect(plan.first.amountCents, 20000);
      expect(plan.first.dueDate, DateTime(2026, 10, 10));
      expect(plan.last.number, 12);
      expect(plan.last.dueDate, DateTime(2027, 9, 10));
    });

    test('total pago usa o valor efetivamente pago; aberto soma pendentes', () {
      final parts = <DbRow>[
        {'status': 'paid', 'amount_cents': 20000, 'paid_cents': 20000},
        {'status': 'paid', 'amount_cents': 20000, 'paid_cents': 15000},
        {'status': 'open', 'amount_cents': 20000, 'paid_cents': null},
        {'status': 'open', 'amount_cents': 20000, 'paid_cents': null},
      ];
      expect(paidInstallmentsTotal(parts), 35000);
      expect(openInstallmentsTotal(parts), 40000);
    });
  });

  test('parcela pendente entra no lembrete de vencimento (conta a receber)', () {
    // A parcela vira uma conta a receber com esta descrição; o lembrete
    // existente (1 dia antes e no dia, 9h) cobre a parcela.
    final bill = <String, Object?>{
      'client_id': 'parcela-3',
      'kind': 'receivable',
      'description': 'Parcela 3/12 · Tv 43 (Rafael Pintor)',
      'amount_cents': 20000,
      'due_date': '2026-12-30',
      'status': 'open',
      'deleted': 0,
    };
    final r = billReminders(bill, DateTime(2026, 12, 23, 10));
    expect(r.length, 2);
    expect(r[0].$2, DateTime(2026, 12, 29, 9));
    expect(r[0].$3, 'Recebimento amanhã');
    expect(r[0].$4, contains('Parcela 3/12'));
    expect(r[0].$4, contains('Rafael Pintor'));
    expect(r[1].$2, DateTime(2026, 12, 30, 9));
    expect(r[1].$3, 'Recebimento hoje');
  });
}
