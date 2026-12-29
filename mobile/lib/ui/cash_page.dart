import 'package:flutter/material.dart';
import '../data/dashboard.dart';
import '../data/repo.dart';
import '../money.dart';
import 'transactions_page.dart';
import 'widgets.dart';

/// Caixa: total de entradas e saídas, registrar despesa e movimentações.
class CashPage extends StatefulWidget {
  final bool embedded;
  const CashPage({super.key, this.embedded = false});
  @override
  State<CashPage> createState() => _CashPageState();
}

class _CashPageState extends State<CashPage> {
  MonthTotals totals = const MonthTotals(0, 0);
  List<DbRow> rows = [];

  @override
  void initState() {
    super.initState();
    Repo.instance.changes.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    Repo.instance.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final t = await Repo.instance.cashTotals();
    final data = await Repo.instance.transactions();
    if (mounted)
      setState(() {
        totals = t;
        rows = data;
      });
  }

  @override
  Widget build(BuildContext context) {
    final body = ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
      children: [
        Row(
          children: [
            Expanded(
              child: StatTile(
                label: 'TOTAL ENTRADAS',
                cents: totals.income,
                valueColor: positiveText,
              ),
            ),
            Expanded(
              child: StatTile(
                label: 'TOTAL SAÍDAS',
                cents: totals.expense,
                valueColor: negativeText,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          onPressed: () => openTransactionForm(context, type: 'expense'),
          icon: const Icon(Icons.add),
          label: const Text('Registrar despesa'),
        ),
        const SizedBox(height: 16),
        const Text(
          'MOVIMENTAÇÕES',
          style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1.2),
        ),
        const SizedBox(height: 4),
        if (rows.isEmpty)
          const EmptyState(
            icon: Icons.account_balance_wallet_outlined,
            title: 'Nenhuma movimentação ainda',
            subtitle: 'Recebimentos de parcelas e despesas aparecem aqui.',
          ),
        for (final r in rows) _CashRow(row: r),
      ],
    );
    return Scaffold(
      appBar: widget.embedded ? null : AppBar(title: const Text('Caixa')),
      floatingActionButton: FloatingActionButton(
        onPressed: () => openTransactionForm(context),
        tooltip: 'Novo lançamento',
        child: const Icon(Icons.add),
      ),
      body: body,
    );
  }
}

class _CashRow extends StatelessWidget {
  final DbRow row;
  const _CashRow({required this.row});

  @override
  Widget build(BuildContext context) {
    final income = row['transaction_type'] == 'income';
    return Card(
      child: ListTile(
        onTap: () => openTransactionForm(context, existing: row),
        leading: CircleAvatar(
          backgroundColor: income
              ? const Color(0xFFE3F4E5)
              : const Color(0xFFFDECEA),
          child: Icon(
            income ? Icons.arrow_downward : Icons.arrow_upward,
            color: income ? positiveText : negativeText,
          ),
        ),
        title: Text(cashDescription(row['description'] as String)),
        subtitle: Text(formatDate(row['occurred_on'] as String)),
        trailing: Text(
          '${income ? '+' : '-'} ${formatCents(row['amount_cents'] as int)}',
          style: TextStyle(
            fontWeight: FontWeight.bold,
            color: income ? positiveText : negativeText,
          ),
        ),
      ),
    );
  }
}
