import 'dart:math';

/// Regra pura do parcelamento de uma venda (sem banco, testável).
///
/// Dinheiro sempre em centavos inteiros: o total é dividido igualmente e os
/// centavos que sobram vão para as primeiras parcelas, de modo que a soma
/// das parcelas é exatamente o total da venda.
/// Ex.: R$ 100,00 em 3x -> 33,34 + 33,33 + 33,33.
List<int> splitInstallments(int totalCents, int count) {
  if (count <= 0) {
    throw ArgumentError.value(count, 'count', 'número de parcelas deve ser positivo');
  }
  if (totalCents < count) {
    throw ArgumentError.value(
        totalCents, 'totalCents', 'total menor que 1 centavo por parcela');
  }
  final base = totalCents ~/ count;
  final remainder = totalCents % count;
  return [for (var i = 0; i < count; i++) base + (i < remainder ? 1 : 0)];
}

/// Vencimentos mensais a partir do primeiro vencimento, mantendo o dia do
/// mês e ajustando para o último dia nos meses mais curtos.
/// Ex.: primeiro em 31/01 -> 31/01, 28/02, 31/03, 30/04...
List<DateTime> installmentDueDates(DateTime firstDue, int count) {
  if (count <= 0) {
    throw ArgumentError.value(count, 'count', 'número de parcelas deve ser positivo');
  }
  final day = firstDue.day;
  return [
    for (var i = 0; i < count; i++)
      DateTime(
        firstDue.year,
        firstDue.month + i,
        min(day, DateTime(firstDue.year, firstDue.month + i + 1, 0).day),
      ),
  ];
}

/// Uma parcela calculada: número (1-based), valor em centavos e vencimento.
typedef PlannedInstallment = ({int number, int amountCents, DateTime dueDate});

/// Plano completo de parcelas de uma venda.
List<PlannedInstallment> planInstallments({
  required int totalCents,
  required int count,
  required DateTime firstDue,
}) {
  final amounts = splitInstallments(totalCents, count);
  final dates = installmentDueDates(firstDue, count);
  return [
    for (var i = 0; i < count; i++)
      (number: i + 1, amountCents: amounts[i], dueDate: dates[i]),
  ];
}

/// Total já pago de uma venda a partir das parcelas (só as pagas contam;
/// usa o valor efetivamente pago, que pode diferir do valor da parcela).
int paidInstallmentsTotal(Iterable<Map<String, Object?>> installments) {
  var total = 0;
  for (final p in installments) {
    if (p['status'] == 'paid') {
      total += (p['paid_cents'] as int?) ?? (p['amount_cents'] as int? ?? 0);
    }
  }
  return total;
}

/// Total ainda em aberto (parcelas pendentes) de uma venda.
int openInstallmentsTotal(Iterable<Map<String, Object?>> installments) {
  var total = 0;
  for (final p in installments) {
    if (p['status'] == 'open') total += (p['amount_cents'] as int? ?? 0);
  }
  return total;
}

/// Plano de uma venda com entrada: a entrada é paga na hora e só o
/// restante (total − entrada) é parcelado. Entrada + parcelas somam
/// exatamente o total. Entrada igual ao total = venda à vista (0 parcelas).
List<PlannedInstallment> planSaleInstallments({
  required int totalCents,
  required int downPaymentCents,
  required int count,
  required DateTime firstDue,
}) {
  if (downPaymentCents < 0 || downPaymentCents > totalCents) {
    throw ArgumentError.value(
        downPaymentCents, 'downPaymentCents', 'entrada fora do total da venda');
  }
  final remaining = totalCents - downPaymentCents;
  if (remaining == 0) return const [];
  return planInstallments(
      totalCents: remaining, count: count, firstDue: firstDue);
}
