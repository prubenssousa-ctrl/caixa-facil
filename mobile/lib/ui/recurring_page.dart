import 'package:flutter/material.dart';
import '../data/repo.dart';
import '../money.dart';
import 'widgets.dart';

/// Despesas (e receitas) fixas: geram uma conta por mês automaticamente.
class RecurringPage extends StatefulWidget {
  const RecurringPage({super.key});
  @override
  State<RecurringPage> createState() => _RecurringPageState();
}

class _RecurringPageState extends State<RecurringPage> {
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
    final data = await Repo.instance.recurringList();
    if (mounted) setState(() => rows = data);
  }

  void _open([DbRow? existing]) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => RecurringForm(existing: existing)));

  @override
  Widget build(BuildContext context) {
    final monthly = rows
        .where((r) => r['active'] == 1 && r['transaction_type'] == 'expense')
        .fold<int>(0, (s, r) => s + (r['amount_cents'] as int));
    return Scaffold(
      appBar: AppBar(title: const Text('Fixas')),
      floatingActionButton: FloatingActionButton.extended(
          onPressed: _open, icon: const Icon(Icons.add), label: const Text('Despesa fixa')),
      body: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 96), children: [
        if (rows.isNotEmpty)
          Padding(
            padding: const EdgeInsets.all(4),
            child: Text('Despesas fixas ativas: ${formatCents(monthly)} por mês',
                style: Theme.of(context).textTheme.titleSmall),
          ),
        if (rows.isEmpty)
          const EmptyState(
              icon: Icons.event_repeat,
              title: 'Nenhuma despesa fixa',
              subtitle: 'Cadastre aluguel, internet, salário... O app cria a conta de cada mês sozinho.'),
        for (final r in rows)
          Card(
            child: ListTile(
              onTap: () => _open(r),
              leading: Icon(r['transaction_type'] == 'income' ? Icons.arrow_downward : Icons.arrow_upward,
                  color: r['transaction_type'] == 'income' ? incomeColor : expenseColor),
              title: Text(r['description'] as String),
              subtitle: Text([
                'Todo dia ${r['day_of_month']}',
                r['category_name'],
                if (r['auto_post'] == 1) 'Lança automaticamente',
                if (r['active'] != 1) 'Pausada',
              ].join(' • ')),
              trailing: Text(formatCents(r['amount_cents'] as int),
                  style: const TextStyle(fontWeight: FontWeight.bold)),
            ),
          ),
      ]),
    );
  }
}

class RecurringForm extends StatefulWidget {
  final DbRow? existing;
  const RecurringForm({super.key, this.existing});
  @override
  State<RecurringForm> createState() => _RecurringFormState();
}

class _RecurringFormState extends State<RecurringForm> {
  final formKey = GlobalKey<FormState>();
  final description = TextEditingController();
  final amount = TextEditingController();
  final category = TextEditingController();
  String type = 'expense';
  int day = DateTime.now().day;
  DateTime start = DateTime(DateTime.now().year, DateTime.now().month);
  DateTime? end;
  bool autoPost = false;
  bool active = true;
  String? contactId;
  List<String> categories = [];
  List<DbRow> contacts = [];
  bool saving = false;

  bool get editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      type = e['transaction_type'] as String;
      description.text = e['description'] as String;
      amount.text = centsToInput(e['amount_cents'] as int);
      category.text = e['category_name'] as String;
      day = e['day_of_month'] as int;
      start = DateTime.parse(e['start_date'] as String);
      final endRaw = e['end_date'] as String?;
      end = endRaw == null || endRaw.isEmpty ? null : DateTime.parse(endRaw);
      autoPost = e['auto_post'] == 1;
      active = e['active'] == 1;
      contactId = e['contact_id'] as String?;
    }
    _loadOptions();
  }

  Future<void> _loadOptions() async {
    try {
      final cats = await Repo.instance.categoryNames(type);
      final cts = await Repo.instance.contacts();
      if (mounted) setState(() { categories = cats; contacts = cts; });
    } catch (_) {}
  }

  @override
  void dispose() {
    description.dispose();
    amount.dispose();
    category.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!formKey.currentState!.validate()) return;
    if (end != null && end!.isBefore(start)) {
      showMessage(context, 'A data final deve ser depois do início.');
      return;
    }
    setState(() => saving = true);
    try {
      await Repo.instance.saveRecurring({
        ...?widget.existing,
        'client_id': widget.existing?['client_id'] ?? newId(),
        'description': description.text.trim(),
        'amount_cents': parseAmountToCents(amount.text)!,
        'transaction_type': type,
        'account_name': widget.existing?['account_name'] ?? defaultAccount,
        'category_name': category.text.trim(),
        'contact_id': contactId,
        'day_of_month': day,
        'start_date': ymd(start),
        'end_date': end == null ? null : ymd(end!),
        'auto_post': autoPost ? 1 : 0,
        'active': active ? 1 : 0,
        'notes': widget.existing?['notes'] ?? '',
      });
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() => saving = false);
      showMessage(context, 'Não foi possível salvar.');
    }
  }

  Future<void> _delete() async {
    if (!await confirm(context, 'Excluir despesa fixa?',
        'As próximas contas em aberto geradas por ela também serão excluídas. As já pagas continuam.')) {
      return;
    }
    await Repo.instance.deleteRecurring(widget.existing!['client_id'] as String);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(editing ? 'Editar fixa' : 'Nova despesa fixa'),
          actions: [
            if (editing) IconButton(tooltip: 'Excluir', onPressed: _delete, icon: const Icon(Icons.delete_outline)),
          ],
        ),
        body: Form(
          key: formKey,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'expense', label: Text('Despesa')),
                ButtonSegment(value: 'income', label: Text('Receita')),
              ],
              selected: {type},
              onSelectionChanged: (s) {
                setState(() => type = s.first);
                _loadOptions();
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
                controller: description,
                maxLength: 180,
                decoration: const InputDecoration(
                    labelText: 'Descrição', hintText: 'Ex.: Aluguel', border: OutlineInputBorder()),
                validator: (v) => v == null || v.trim().isEmpty ? 'Informe a descrição' : null),
            const SizedBox(height: 4),
            AmountField(controller: amount),
            const SizedBox(height: 12),
            DropdownButtonFormField<int>(
              initialValue: day,
              decoration: const InputDecoration(labelText: 'Dia do vencimento', border: OutlineInputBorder()),
              items: [for (var d = 1; d <= 31; d++) DropdownMenuItem(value: d, child: Text('Dia $d'))],
              onChanged: (v) => setState(() => day = v ?? day),
            ),
            if (day > 28)
              const Padding(
                padding: EdgeInsets.only(top: 4, left: 4),
                child: Text('Em meses mais curtos, vence no último dia do mês.'),
              ),
            const SizedBox(height: 12),
            CategoryField(controller: category, suggestions: categories),
            const SizedBox(height: 4),
            ContactDropdown(contacts: contacts, value: contactId, onChanged: (v) => setState(() => contactId = v)),
            const SizedBox(height: 12),
            DateField(label: 'Começa em', value: start, onChanged: (d) => setState(() => start = d)),
            const SizedBox(height: 8),
            DateField(
                label: 'Termina em (opcional)',
                value: end,
                onChanged: (d) => setState(() => end = d),
                onClear: () => setState(() => end = null)),
            const SizedBox(height: 8),
            SwitchListTile(
              value: autoPost,
              onChanged: (v) => setState(() => autoPost = v),
              title: const Text('Lançar automaticamente'),
              subtitle: const Text('No vencimento, registra como paga sem precisar confirmar (ex.: débito automático).'),
            ),
            SwitchListTile(
              value: active,
              onChanged: (v) => setState(() => active = v),
              title: const Text('Ativa'),
              subtitle: const Text('Pausar remove as próximas contas em aberto.'),
            ),
            const SizedBox(height: 12),
            FilledButton(onPressed: saving ? null : _save, child: Text(saving ? 'Salvando...' : 'Salvar')),
          ]),
        ),
      );
}
