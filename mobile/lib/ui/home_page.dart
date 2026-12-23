import 'package:flutter/material.dart';
import '../data/repo.dart';
import '../money.dart';
import 'transactions_page.dart';
import 'widgets.dart';

class HomePage extends StatefulWidget {
  final ValueChanged<int> onNavigate;
  final String syncMessage;
  const HomePage({super.key, required this.onNavigate, required this.syncMessage});
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int balance = 0;
  MonthTotals month = const MonthTotals(0, 0);
  BillsOverview? bills;
  List<DbRow> recent = [];
  Map<String, String> contactNames = {};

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
    final repo = Repo.instance;
    final b = await repo.balance();
    final m = await repo.monthTotals(ym(DateTime.now()));
    final o = await repo.billsOverview();
    final r = (await repo.transactions()).take(5).toList();
    final names = await repo.contactNames();
    if (mounted) setState(() { balance = b; month = m; bills = o; recent = r; contactNames = names; });
  }

  @override
  Widget build(BuildContext context) {
    final o = bills;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(padding: const EdgeInsets.all(12), children: [
        Container(
          padding: const EdgeInsets.all(20),
          decoration: BoxDecoration(color: const Color(0xFF126B45), borderRadius: BorderRadius.circular(22)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const Text('Saldo', style: TextStyle(color: Colors.white70)),
            const SizedBox(height: 8),
            Text(formatCents(balance),
                style: const TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(widget.syncMessage, style: const TextStyle(color: Colors.white70)),
          ]),
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: StatTile(label: 'Entradas do mês', cents: month.income, valueColor: positiveText,
              onTap: () => widget.onNavigate(1))),
          Expanded(child: StatTile(label: 'Saídas do mês', cents: month.expense, valueColor: negativeText,
              onTap: () => widget.onNavigate(1))),
        ]),
        if (o != null && (o.overdueCount > 0 || o.dueSoonCount > 0))
          Card(
            child: Column(children: [
              if (o.overdueCount > 0)
                ListTile(
                  leading: const Icon(Icons.error_outline, color: negativeText),
                  title: Text('${o.overdueCount} conta(s) vencida(s)'),
                  subtitle: Text(formatCents(o.overdueCents)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => widget.onNavigate(2),
                ),
              if (o.dueSoonCount > 0)
                ListTile(
                  leading: const Icon(Icons.schedule),
                  title: Text('${o.dueSoonCount} conta(s) vencem nos próximos 7 dias'),
                  subtitle: Text(formatCents(o.dueSoonCents)),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => widget.onNavigate(2),
                ),
            ]),
          ),
        if (o != null)
          Row(children: [
            Expanded(child: StatTile(label: 'A receber (em aberto)', cents: o.receivableOpenCents,
                onTap: () => widget.onNavigate(2))),
            Expanded(child: StatTile(label: 'A pagar (em aberto)', cents: o.payableOpenCents,
                onTap: () => widget.onNavigate(2))),
          ]),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(
              child: FilledButton.icon(
                  onPressed: () => openTransactionForm(context, type: 'income'),
                  icon: const Icon(Icons.add),
                  label: const Text('Nova entrada'))),
          const SizedBox(width: 10),
          Expanded(
              child: FilledButton.tonalIcon(
                  onPressed: () => openTransactionForm(context, type: 'expense'),
                  icon: const Icon(Icons.remove),
                  label: const Text('Nova saída'))),
        ]),
        const SizedBox(height: 16),
        Row(children: [
          Expanded(child: Text('Últimos lançamentos', style: Theme.of(context).textTheme.titleMedium)),
          TextButton(onPressed: () => widget.onNavigate(1), child: const Text('Ver todos')),
        ]),
        if (recent.isEmpty)
          const EmptyState(icon: Icons.receipt_long, title: 'Nenhum lançamento ainda',
              subtitle: 'Adicione sua primeira entrada ou saída.')
        else
          for (final r in recent) TransactionTile(row: r, contactName: contactNames[r['contact_id']]),
      ]),
    );
  }
}
