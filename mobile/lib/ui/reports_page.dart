import 'package:flutter/material.dart';
import '../data/repo.dart';
import '../money.dart';
import 'charts.dart';
import 'widgets.dart';

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});
  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  String categoryType = 'expense';
  MonthTotals totals = const MonthTotals(0, 0);
  List<MapEntry<String, MonthTotals>> series = [];
  List<MapEntry<String, int>> categories = [];
  Map<String, int> bills = {};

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
    final m = ym(month);
    final t = await repo.monthTotals(m);
    final s = await repo.monthlySeries(month);
    final c = await repo.byCategory(m, categoryType);
    final b = await repo.billsInMonth(m);
    if (mounted) setState(() { totals = t; series = s; categories = c; bills = b; });
  }

  Widget _section(String title, Widget child) => Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: 12),
            child,
          ]),
        ),
      );

  Widget _billLine(String label, int cents) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 3),
        child: Row(children: [Expanded(child: Text(label)), Text(formatCents(cents))]),
      );

  @override
  Widget build(BuildContext context) => ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 24), children: [
        MonthSelector(month: month, onChanged: (m) { month = m; _load(); }),
        Row(children: [
          Expanded(child: StatTile(label: 'Entradas', cents: totals.income, valueColor: positiveText)),
          Expanded(child: StatTile(label: 'Saídas', cents: totals.expense, valueColor: negativeText)),
          Expanded(child: StatTile(label: 'Resultado', cents: totals.net,
              valueColor: totals.net >= 0 ? positiveText : negativeText)),
        ]),
        _section('Evolução — últimos 6 meses', MonthlyBarChart(data: series)),
        _section(
          'Por categoria',
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'expense', label: Text('Saídas')),
                ButtonSegment(value: 'income', label: Text('Entradas')),
              ],
              selected: {categoryType},
              onSelectionChanged: (s) { categoryType = s.first; _load(); },
            ),
            const SizedBox(height: 8),
            CategoryBars(data: categories, color: categoryType == 'expense' ? expenseColor : incomeColor),
          ]),
        ),
        _section(
          'Contas com vencimento no mês',
          Column(children: [
            _billLine('A pagar — pagas', bills['payable:paid'] ?? 0),
            _billLine('A pagar — em aberto', bills['payable:open'] ?? 0),
            const Divider(),
            _billLine('A receber — recebidas', bills['receivable:paid'] ?? 0),
            _billLine('A receber — em aberto', bills['receivable:open'] ?? 0),
          ]),
        ),
      ]);
}
