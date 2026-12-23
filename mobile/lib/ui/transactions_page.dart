import 'package:flutter/material.dart';
import '../data/repo.dart';
import '../money.dart';
import 'transaction_form.dart';
import 'widgets.dart';

Future<void> openTransactionForm(BuildContext context, {DbRow? existing, String type = 'expense'}) =>
    Navigator.push(context, MaterialPageRoute(builder: (_) => TransactionForm(existing: existing, initialType: type)));

/// Item de lista de um lançamento (usado aqui e na tela inicial).
class TransactionTile extends StatelessWidget {
  final DbRow row;
  final String? contactName;
  const TransactionTile({super.key, required this.row, this.contactName});

  @override
  Widget build(BuildContext context) {
    final income = row['transaction_type'] == 'income';
    final details = [
      row['category_name'],
      formatDate(row['occurred_on'] as String),
      if (contactName != null) contactName,
      if (row['sync_status'] != 'synced') syncLabel(row),
    ].join(' • ');
    return Card(
      child: ListTile(
        onTap: () => openTransactionForm(context, existing: row),
        leading: CircleAvatar(
          backgroundColor: (income ? incomeColor : expenseColor).withValues(alpha: 0.15),
          child: Icon(income ? Icons.arrow_downward : Icons.arrow_upward, color: income ? incomeColor : expenseColor),
        ),
        title: Text(row['description'] as String),
        subtitle: Text(details),
        trailing: Text('${income ? '+' : '-'}${formatCents(row['amount_cents'] as int)}',
            style: TextStyle(fontWeight: FontWeight.bold, color: income ? positiveText : negativeText)),
      ),
    );
  }
}

class TransactionsPage extends StatefulWidget {
  const TransactionsPage({super.key});
  @override
  State<TransactionsPage> createState() => _TransactionsPageState();
}

class _TransactionsPageState extends State<TransactionsPage> {
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  String? type;
  String search = '';
  List<DbRow> rows = [];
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
    final data = await Repo.instance.transactions(month: ym(month), type: type, search: search);
    final names = await Repo.instance.contactNames();
    if (mounted) setState(() { rows = data; contactNames = names; });
  }

  @override
  Widget build(BuildContext context) {
    var income = 0, expense = 0;
    for (final r in rows) {
      if (r['transaction_type'] == 'income') {
        income += r['amount_cents'] as int;
      } else {
        expense += r['amount_cents'] as int;
      }
    }
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => openTransactionForm(context),
        icon: const Icon(Icons.add),
        label: const Text('Lançamento'),
      ),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 4, 12, 96), children: [
        MonthSelector(month: month, onChanged: (m) { month = m; _load(); }),
        Wrap(spacing: 8, children: [
          for (final f in const [(null, 'Todos'), ('income', 'Entradas'), ('expense', 'Saídas')])
            ChoiceChip(
              label: Text(f.$2),
              selected: type == f.$1,
              onSelected: (_) { type = f.$1; _load(); },
            ),
        ]),
        const SizedBox(height: 8),
        TextField(
          decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search), hintText: 'Buscar descrição ou categoria', border: OutlineInputBorder(), isDense: true),
          onChanged: (v) { search = v; _load(); },
        ),
        const SizedBox(height: 8),
        Row(children: [
          Expanded(child: StatTile(label: 'Entradas', cents: income, valueColor: positiveText)),
          Expanded(child: StatTile(label: 'Saídas', cents: expense, valueColor: negativeText)),
          Expanded(child: StatTile(label: 'Resultado', cents: income - expense,
              valueColor: income - expense >= 0 ? positiveText : negativeText)),
        ]),
        if (rows.isEmpty)
          const EmptyState(icon: Icons.receipt_long, title: 'Nenhum lançamento neste mês',
              subtitle: 'Toque em "Lançamento" para registrar uma entrada ou saída.')
        else
          for (final r in rows) TransactionTile(row: r, contactName: contactNames[r['contact_id']]),
      ]),
    );
  }
}
