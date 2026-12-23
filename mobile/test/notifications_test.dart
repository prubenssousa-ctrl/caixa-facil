import 'package:caixa_facil/data/notifications.dart';
import 'package:caixa_facil/data/repo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';

DbRow bill(String due, {String kind = 'payable'}) => {
      'client_id': 'abc',
      'kind': kind,
      'description': 'Aluguel',
      'amount_cents': 120000,
      'due_date': due,
      'status': 'open',
      'deleted': 0,
    };

void main() {
  setUpAll(() async {
    await initializeDateFormatting('pt_BR');
    Intl.defaultLocale = 'pt_BR';
  });

  test('conta futura: avisa na véspera e no dia, às 9h', () {
    final r = billReminders(bill('2026-12-30'), DateTime(2026, 12, 23, 10));
    expect(r.length, 2);
    expect(r[0].$2, DateTime(2026, 12, 29, 9));
    expect(r[0].$3, 'Conta vence amanhã');
    expect(r[0].$4, contains('Aluguel'));
    expect(r[1].$2, DateTime(2026, 12, 30, 9));
    expect(r[1].$3, 'Conta vence hoje');
  });

  test('vence amanhã de manhã cedo: só o aviso do dia (véspera já passou)', () {
    final r = billReminders(bill('2026-12-24'), DateTime(2026, 12, 23, 10));
    expect(r.length, 1);
    expect(r.single.$3, 'Conta vence hoje');
  });

  test('conta vencida: cobra na manhã seguinte', () {
    final r = billReminders(bill('2026-12-20'), DateTime(2026, 12, 23, 10));
    expect(r.length, 1);
    expect(r.single.$2, DateTime(2026, 12, 24, 9));
    expect(r.single.$3, contains('vencida'));
    expect(r.single.$4, contains('há 3 dias'));
  });

  test('a receber usa texto de recebimento', () {
    final r = billReminders(
        bill('2026-12-30', kind: 'receivable'), DateTime(2026, 12, 23, 10));
    expect(r.first.$3, 'Recebimento amanhã');
    expect(r.first.$4, contains('a receber'));
  });
}
