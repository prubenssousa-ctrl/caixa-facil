/// Regras puras do painel da loja (dashboard, produtos, fila de cobrança),
/// sem banco de dados, para poder testar. Dinheiro sempre em centavos.
library;

typedef DataRow = Map<String, Object?>;

int _i(DataRow r, String k) => (r[k] as num?)?.toInt() ?? 0;

/// Estoque baixo: quantidade menor ou igual ao mínimo (padrão 5).
bool isLowStock(int stock, {int minStock = 5}) => stock <= minStock;

/// Lucro estimado: só vendas com custo conhecido entram (vendas antigas,
/// sem custo, não inventam lucro nem quebram a conta).
int estimatedProfitCents(Iterable<DataRow> sales) {
  var total = 0;
  for (final s in sales) {
    final cost = s['cost_cents'] as num?;
    if (cost != null) total += _i(s, 'total_cents') - cost.toInt();
  }
  return total;
}

class DashboardTotals {
  final int faturamentoCents;
  final int recebidoCents;
  final int aReceberCents;
  final int emAtrasoCents;
  final int despesasCents;
  final int saldoCaixaCents;
  final int lucroEstimadoCents;
  final int filaCobrancaCount;
  const DashboardTotals({
    required this.faturamentoCents,
    required this.recebidoCents,
    required this.aReceberCents,
    required this.emAtrasoCents,
    required this.despesasCents,
    required this.saldoCaixaCents,
    required this.lucroEstimadoCents,
    required this.filaCobrancaCount,
  });
}

/// Calcula os cartões do Início a partir das linhas já lidas do banco.
/// [today] no formato yyyy-MM-dd.
DashboardTotals computeDashboard({
  required List<DataRow> sales,
  required List<DataRow> installments,
  required List<DataRow> transactions,
  required String today,
}) {
  // Entrada paga na hora da compra já é dinheiro recebido (não é parcela).
  var recebido = sales.fold(0, (s, r) => s + _i(r, 'down_payment_cents'));
  var aReceber = 0, emAtraso = 0, fila = 0;
  for (final p in installments) {
    if (p['status'] == 'paid') {
      recebido += (p['paid_cents'] as num?)?.toInt() ?? _i(p, 'amount_cents');
    } else if (p['status'] == 'open') {
      aReceber += _i(p, 'amount_cents');
      final due = p['due_date'] as String? ?? '';
      if (due.compareTo(today) < 0) emAtraso += _i(p, 'amount_cents');
      if (due.compareTo(today) <= 0) fila++;
    }
  }
  var entradas = 0, despesas = 0;
  for (final t in transactions) {
    if (t['transaction_type'] == 'income') {
      entradas += _i(t, 'amount_cents');
    } else {
      despesas += _i(t, 'amount_cents');
    }
  }
  return DashboardTotals(
    faturamentoCents: sales.fold(0, (s, r) => s + _i(r, 'total_cents')),
    recebidoCents: recebido,
    aReceberCents: aReceber,
    emAtrasoCents: emAtraso,
    despesasCents: despesas,
    saldoCaixaCents: entradas - despesas,
    lucroEstimadoCents: estimatedProfitCents(sales),
    filaCobrancaCount: fila,
  );
}

class MonthlyClosing {
  final int recebidoCents;
  final int despesasCents;
  final int saldoCents;
  final int vendasCount;
  final int faturamentoCents;
  final int lucroEstimadoCents;

  /// Recebido no mês por forma de pagamento ('pix', 'cartao', 'dinheiro';
  /// '' = sem forma informada, ex.: venda antiga). Entrada conta pela
  /// forma da entrada; parcela, pela forma registrada ao receber.
  final Map<String, int> recebidoPorForma;
  const MonthlyClosing({
    required this.recebidoCents,
    required this.despesasCents,
    required this.saldoCents,
    required this.vendasCount,
    required this.faturamentoCents,
    required this.lucroEstimadoCents,
    this.recebidoPorForma = const {},
  });
}

/// Fechamento de um mês (yyyy-MM): recebido no mês, despesas, saldo do
/// caixa no mês e vendas feitas no mês.
MonthlyClosing computeMonthlyClosing({
  required String month,
  required List<DataRow> sales,
  required List<DataRow> installments,
  required List<DataRow> transactions,
}) {
  bool inMonth(Object? d) => d is String && d.startsWith(month);
  final monthSales = sales.where((s) => inMonth(s['sold_on'])).toList();
  // Entrada conta no mês da venda; parcela, no mês do pagamento.
  var recebido = monthSales.fold(0, (s, r) => s + _i(r, 'down_payment_cents'));
  final porForma = <String, int>{};
  void somaForma(String forma, int cents) {
    if (cents != 0) porForma[forma] = (porForma[forma] ?? 0) + cents;
  }

  for (final s in monthSales) {
    // Forma da entrada; venda antiga sem ela usa a forma da venda se for
    // recebimento (Pix/cartão/dinheiro), senão fica sem forma.
    var forma = (s['down_payment_method'] as String?) ?? '';
    if (forma.isEmpty) {
      final venda = (s['payment_method'] as String?) ?? '';
      forma = const {'pix', 'cartao', 'dinheiro'}.contains(venda) ? venda : '';
    }
    somaForma(forma, _i(s, 'down_payment_cents'));
  }
  for (final p in installments) {
    if (p['status'] == 'paid' && inMonth(p['paid_on'])) {
      final cents = (p['paid_cents'] as num?)?.toInt() ?? _i(p, 'amount_cents');
      recebido += cents;
      somaForma((p['payment_method'] as String?) ?? '', cents);
    }
  }
  var entradas = 0, despesas = 0;
  for (final t in transactions) {
    if (!inMonth(t['occurred_on'])) continue;
    if (t['transaction_type'] == 'income') {
      entradas += _i(t, 'amount_cents');
    } else {
      despesas += _i(t, 'amount_cents');
    }
  }
  return MonthlyClosing(
    recebidoCents: recebido,
    despesasCents: despesas,
    saldoCents: entradas - despesas,
    vendasCount: monthSales.length,
    faturamentoCents: monthSales.fold(0, (s, r) => s + _i(r, 'total_cents')),
    lucroEstimadoCents: estimatedProfitCents(monthSales),
    recebidoPorForma: porForma,
  );
}

/// Status de uma venda para os filtros/selos: quitada, atrasada ou pendente.
String saleStatus({required int openCents, required int overdueCount}) {
  if (openCents <= 0) return 'quitada';
  if (overdueCount > 0) return 'atrasada';
  return 'pendente';
}

/// Filtra vendas (linhas com open_cents/overdue_count) por
/// 'todas' | 'pendentes' | 'atrasadas' | 'quitadas'.
List<DataRow> filterSales(List<DataRow> sales, String filter) {
  if (filter == 'todas') return List.of(sales);
  final wanted = switch (filter) {
    'pendentes' => 'pendente',
    'atrasadas' => 'atrasada',
    'quitadas' => 'quitada',
    _ => filter,
  };
  return sales
      .where(
        (s) =>
            saleStatus(
              openCents: _i(s, 'open_cents'),
              overdueCount: _i(s, 'overdue_count'),
            ) ==
            wanted,
      )
      .toList();
}

/// Dias de atraso de um vencimento (yyyy-MM-dd) em relação a hoje.
/// Vencendo hoje = 0; ainda não vencida = negativo.
int daysOverdue(String dueDate, DateTime today) {
  final due = DateTime.parse(dueDate);
  final t = DateTime(today.year, today.month, today.day);
  return t.difference(DateTime(due.year, due.month, due.day)).inDays;
}

/// Fila de cobrança do dia: parcelas em aberto vencidas ou vencendo hoje,
/// da mais atrasada para a mais recente (desempate pelo maior valor).
List<DataRow> collectionQueue(List<DataRow> installments, DateTime today) {
  final todayStr =
      '${today.year.toString().padLeft(4, '0')}-${today.month.toString().padLeft(2, '0')}-${today.day.toString().padLeft(2, '0')}';
  final rows = installments
      .where(
        (p) =>
            p['status'] == 'open' &&
            ((p['due_date'] as String?) ?? '9999').compareTo(todayStr) <= 0,
      )
      .toList();
  rows.sort((a, b) {
    final byDue = (a['due_date'] as String).compareTo(b['due_date'] as String);
    if (byDue != 0) return byDue;
    return _i(b, 'amount_cents').compareTo(_i(a, 'amount_cents'));
  });
  return rows;
}

/// Link do WhatsApp com mensagem pronta. Retorna null sem telefone válido.
/// Aceita telefone com ou sem DDD/código do país; 10-11 dígitos ganham 55.
String? whatsappLink(String? phone, String message) {
  final digits = (phone ?? '').replaceAll(RegExp(r'\D'), '');
  if (digits.length < 10) return null;
  final full = digits.length <= 11 ? '55$digits' : digits;
  return 'https://wa.me/$full?text=${Uri.encodeComponent(message)}';
}

/// Descrição amigável da movimentação no Caixa: "Cliente — produto".
/// Converte o formato antigo "Parcela 3/12 · Produto (Cliente)".
String cashDescription(String description) {
  final m = RegExp(
    r'^Parcela \d+/\d+ · (.+) \((.+)\)$',
  ).firstMatch(description);
  if (m != null) return '${m.group(2)} — ${m.group(1)}';
  return description;
}
