import 'package:flutter/material.dart';
import '../data/repo.dart';
import '../money.dart';
import 'widgets.dart';

/// Cria ou edita uma conta a pagar / a receber.
class BillForm extends StatefulWidget {
  final DbRow? existing;
  final String initialKind;
  const BillForm({super.key, this.existing, this.initialKind = 'payable'});

  @override
  State<BillForm> createState() => _BillFormState();
}

class _BillFormState extends State<BillForm> {
  final formKey = GlobalKey<FormState>();
  final description = TextEditingController();
  final amount = TextEditingController();
  final category = TextEditingController();
  final notes = TextEditingController();
  late String kind;
  DateTime due = DateTime.now();
  String? contactId;
  List<String> categories = [];
  List<DbRow> contacts = [];
  bool saving = false;

  bool get editing => widget.existing != null;
  String get ttype => kind == 'payable' ? 'expense' : 'income';

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    kind = (e?['kind'] as String?) ?? widget.initialKind;
    if (e != null) {
      description.text = e['description'] as String;
      amount.text = centsToInput(e['amount_cents'] as int);
      category.text = e['category_name'] as String;
      notes.text = (e['notes'] as String?) ?? '';
      due = DateTime.parse(e['due_date'] as String);
      contactId = e['contact_id'] as String?;
    }
    _loadOptions();
  }

  Future<void> _loadOptions() async {
    try {
      final cats = await Repo.instance.categoryNames(ttype);
      final cts = await Repo.instance.contacts(
        kind: kind == 'payable' ? 'supplier' : 'customer',
      );
      if (mounted)
        setState(() {
          categories = cats;
          contacts = cts;
        });
    } catch (_) {}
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
      await Repo.instance.saveBill({
        'transaction_id': null,
        'recurring_id': null,
        'status': 'open',
        'paid_on': null,
        ...?widget.existing,
        'client_id': widget.existing?['client_id'] ?? newId(),
        'kind': kind,
        'description': description.text.trim(),
        'amount_cents': parseAmountToCents(amount.text)!,
        'due_date': ymd(due),
        'category_name': category.text.trim(),
        'contact_id': contactId,
        'notes': notes.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() => saving = false);
      showMessage(context, 'Não foi possível salvar a conta.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final paid = widget.existing?['status'] == 'paid';
    return Scaffold(
      appBar: AppBar(title: Text(editing ? 'Editar conta' : 'Nova conta')),
      body: Form(
        key: formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'payable', label: Text('A pagar')),
                ButtonSegment(value: 'receivable', label: Text('A receber')),
              ],
              selected: {kind},
              onSelectionChanged: paid
                  ? null
                  : (s) {
                      setState(() => kind = s.first);
                      _loadOptions();
                    },
            ),
            if (widget.existing?['recurring_id'] != null)
              const Padding(
                padding: EdgeInsets.only(top: 12),
                child: Text(
                  'Gerada por uma despesa fixa. Alterações aqui valem só para esta conta.',
                ),
              ),
            const SizedBox(height: 16),
            TextFormField(
              controller: description,
              maxLength: 180,
              decoration: const InputDecoration(
                labelText: 'Descrição',
                border: OutlineInputBorder(),
              ),
              validator: (v) =>
                  v == null || v.trim().isEmpty ? 'Informe a descrição' : null,
            ),
            const SizedBox(height: 4),
            AmountField(controller: amount),
            const SizedBox(height: 12),
            DateField(
              label: 'Vencimento',
              value: due,
              onChanged: (d) => setState(() => due = d),
            ),
            const SizedBox(height: 12),
            CategoryField(controller: category, suggestions: categories),
            const SizedBox(height: 4),
            ContactDropdown(
              contacts: contacts,
              value: contactId,
              label: kind == 'payable'
                  ? 'Fornecedor (opcional)'
                  : 'Cliente (opcional)',
              onChanged: (v) => setState(() => contactId = v),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: notes,
              maxLines: 3,
              decoration: const InputDecoration(
                labelText: 'Observações (opcional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: saving ? null : _save,
              child: Text(saving ? 'Salvando...' : 'Salvar'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Pergunta data, valor e forma do pagamento e quita a conta (gera o lançamento).
Future<bool> showPayBillDialog(BuildContext context, DbRow bill) async {
  final amount = TextEditingController(
    text: centsToInput(bill['amount_cents'] as int),
  );
  final formKey = GlobalKey<FormState>();
  var date = DateTime.now();
  var method = 'pix';
  final receivable = bill['kind'] == 'receivable';
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        title: Text(
          receivable ? 'Registrar recebimento' : 'Registrar pagamento',
        ),
        content: Form(
          key: formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(bill['description'] as String),
              const SizedBox(height: 12),
              AmountField(controller: amount, label: 'Valor pago'),
              const SizedBox(height: 12),
              PaymentMethodChips(
                label: receivable ? 'Recebeu como?' : 'Pagou como?',
                value: method,
                receiptOnly: true,
                onChanged: (v) => setLocal(() => method = v),
              ),
              const SizedBox(height: 12),
              DateField(
                label: 'Data',
                value: date,
                onChanged: (d) => setLocal(() => date = d),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () {
              if (formKey.currentState!.validate()) Navigator.pop(ctx, true);
            },
            child: const Text('Confirmar'),
          ),
        ],
      ),
    ),
  );
  if (ok == true) {
    await Repo.instance.payBill(
      bill,
      paidOn: date,
      amountCents: parseAmountToCents(amount.text),
      paymentMethod: method,
    );
  }
  // O controller não é descartado aqui: a animação de fechamento do diálogo ainda o usa.
  return ok == true;
}
