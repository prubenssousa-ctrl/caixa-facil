import 'package:flutter/material.dart';
import '../data/repo.dart';
import '../money.dart';
import 'widgets.dart';

/// Cria ou edita um lançamento (entrada ou saída).
class TransactionForm extends StatefulWidget {
  final DbRow? existing;
  final String initialType;
  const TransactionForm({super.key, this.existing, this.initialType = 'expense'});

  @override
  State<TransactionForm> createState() => _TransactionFormState();
}

class _TransactionFormState extends State<TransactionForm> {
  final formKey = GlobalKey<FormState>();
  final description = TextEditingController();
  final amount = TextEditingController();
  final category = TextEditingController();
  final notes = TextEditingController();
  late String type;
  DateTime date = DateTime.now();
  String? contactId;
  List<String> categories = [];
  List<DbRow> contacts = [];
  bool saving = false;

  bool get editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    type = (e?['transaction_type'] as String?) ?? widget.initialType;
    if (e != null) {
      description.text = e['description'] as String;
      amount.text = centsToInput(e['amount_cents'] as int);
      category.text = e['category_name'] as String;
      notes.text = (e['notes'] as String?) ?? '';
      date = DateTime.parse(e['occurred_on'] as String);
      contactId = e['contact_id'] as String?;
    }
    _loadOptions();
  }

  Future<void> _loadOptions() async {
    try {
      final cats = await Repo.instance.categoryNames(type);
      final cts = await Repo.instance.contacts();
      if (mounted) setState(() { categories = cats; contacts = cts; });
    } catch (_) {
      // Sem sugestões: o formulário continua funcionando.
    }
  }

  @override
  void dispose() {
    description.dispose();
    amount.dispose();
    category.dispose();
    notes.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!formKey.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      await Repo.instance.saveTransaction({
        ...?widget.existing,
        'client_id': widget.existing?['client_id'] ?? newId(),
        'description': description.text.trim(),
        'amount_cents': parseAmountToCents(amount.text)!,
        'transaction_type': type,
        'occurred_on': ymd(date),
        'category_name': category.text.trim(),
        'contact_id': contactId,
        'notes': notes.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() => saving = false);
      showMessage(context, 'Não foi possível salvar o lançamento. Tente novamente.');
    }
  }

  Future<void> _delete() async {
    if (!await confirm(context, 'Excluir lançamento?',
        'Se ele quitou uma conta, a conta volta a ficar em aberto.')) {
      return;
    }
    await Repo.instance.deleteTransaction(widget.existing!['client_id'] as String);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(editing ? 'Editar lançamento' : (type == 'income' ? 'Nova entrada' : 'Nova saída')),
          actions: [
            if (editing) IconButton(tooltip: 'Excluir', onPressed: _delete, icon: const Icon(Icons.delete_outline)),
          ],
        ),
        body: Form(
          key: formKey,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'income', label: Text('Entrada'), icon: Icon(Icons.arrow_downward)),
                ButtonSegment(value: 'expense', label: Text('Saída'), icon: Icon(Icons.arrow_upward)),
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
                decoration: const InputDecoration(labelText: 'Descrição', border: OutlineInputBorder()),
                validator: (v) => v == null || v.trim().isEmpty ? 'Informe a descrição' : null),
            const SizedBox(height: 4),
            AmountField(controller: amount),
            const SizedBox(height: 12),
            CategoryField(controller: category, suggestions: categories),
            const SizedBox(height: 4),
            ContactDropdown(
                contacts: contacts,
                value: contactId,
                label: type == 'income' ? 'Cliente (opcional)' : 'Fornecedor (opcional)',
                onChanged: (v) => setState(() => contactId = v)),
            const SizedBox(height: 12),
            DateField(label: 'Data', value: date, onChanged: (d) => setState(() => date = d)),
            const SizedBox(height: 12),
            TextFormField(
                controller: notes,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Observações (opcional)', border: OutlineInputBorder())),
            const SizedBox(height: 20),
            FilledButton(onPressed: saving ? null : _save, child: Text(saving ? 'Salvando...' : 'Salvar')),
            const SizedBox(height: 8),
            Text('Fica salvo no aparelho mesmo sem internet e vai para a sua conta ao sincronizar.',
                style: Theme.of(context).textTheme.bodySmall),
          ]),
        ),
      );
}
