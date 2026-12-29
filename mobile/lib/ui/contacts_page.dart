import 'package:flutter/material.dart';
import '../data/repo.dart';
import 'sales_page.dart';
import 'widgets.dart';

const kindLabels = {'customer': 'Cliente', 'supplier': 'Fornecedor', 'both': 'Cliente e fornecedor'};

class ContactsPage extends StatefulWidget {
  const ContactsPage({super.key});
  @override
  State<ContactsPage> createState() => _ContactsPageState();
}

class _ContactsPageState extends State<ContactsPage> {
  String? kind;
  String search = '';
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
    final data = await Repo.instance.contacts(kind: kind, search: search);
    if (mounted) setState(() => rows = data);
  }

  void _open([DbRow? existing]) =>
      Navigator.push(context, MaterialPageRoute(builder: (_) => ContactForm(existing: existing)));

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Clientes e fornecedores')),
        floatingActionButton: FloatingActionButton.extended(
            onPressed: _open, icon: const Icon(Icons.person_add_alt), label: const Text('Contato')),
        body: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 96), children: [
          Wrap(spacing: 8, children: [
            for (final f in const [(null, 'Todos'), ('customer', 'Clientes'), ('supplier', 'Fornecedores')])
              ChoiceChip(label: Text(f.$2), selected: kind == f.$1, onSelected: (_) { kind = f.$1; _load(); }),
          ]),
          const SizedBox(height: 8),
          TextField(
            decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search), hintText: 'Buscar nome, CPF/CNPJ, telefone ou endereço', border: OutlineInputBorder(), isDense: true),
            onChanged: (v) { search = v; _load(); },
          ),
          const SizedBox(height: 8),
          if (rows.isEmpty)
            const EmptyState(icon: Icons.people_outline, title: 'Nenhum contato',
                subtitle: 'Cadastre clientes e fornecedores para ligar a lançamentos e contas.'),
          for (final c in rows)
            Card(
              child: ListTile(
                // Cliente abre a ficha (vendas e parcelas); fornecedor, o cadastro.
                onTap: () => c['kind'] == 'supplier'
                    ? _open(c)
                    : Navigator.push(context,
                        MaterialPageRoute(builder: (_) => ClientFilePage(contact: c))),
                leading: CircleAvatar(child: Text((c['name'] as String).characters.first.toUpperCase())),
                title: Text(c['name'] as String),
                subtitle: Text([
                  kindLabels[c['kind']] ?? '',
                  if ((c['phone'] as String).isNotEmpty) c['phone'],
                  ((c['address'] as String?) ?? '').isEmpty
                      ? 'sem endereço'
                      : c['address'],
                ].join(' • ')),
              ),
            ),
        ]),
      );
}

class ContactForm extends StatefulWidget {
  final DbRow? existing;
  const ContactForm({super.key, this.existing});
  @override
  State<ContactForm> createState() => _ContactFormState();
}

class _ContactFormState extends State<ContactForm> {
  final formKey = GlobalKey<FormState>();
  final name = TextEditingController();
  final document = TextEditingController();
  final phone = TextEditingController();
  final address = TextEditingController();
  final email = TextEditingController();
  final notes = TextEditingController();
  String kind = 'customer';
  MonthTotals? totals;
  int openBills = 0;
  bool saving = false;

  bool get editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      name.text = e['name'] as String;
      kind = e['kind'] as String;
      document.text = e['document'] as String;
      phone.text = e['phone'] as String;
      address.text = (e['address'] as String?) ?? '';
      email.text = e['email'] as String;
      notes.text = e['notes'] as String;
      _loadSummary(e['client_id'] as String);
    }
  }

  Future<void> _loadSummary(String id) async {
    final t = await Repo.instance.contactTotals(id);
    final bills = await Repo.instance.bills(status: 'open', contactId: id);
    final open = bills.fold<int>(0, (s, b) => s + (b['amount_cents'] as int));
    if (mounted) setState(() { totals = t; openBills = open; });
  }

  @override
  void dispose() {
    for (final c in [name, document, phone, address, email, notes]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!formKey.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      await Repo.instance.saveContact({
        ...?widget.existing,
        'client_id': widget.existing?['client_id'] ?? newId(),
        'name': name.text.trim(),
        'kind': kind,
        'document': document.text.trim(),
        'phone': phone.text.trim(),
        'address': address.text.trim(),
        'email': email.text.trim(),
        'notes': notes.text.trim(),
      });
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() => saving = false);
      showMessage(context, 'Não foi possível salvar o contato.');
    }
  }

  Future<void> _delete() async {
    if (!await confirm(context, 'Excluir contato?', 'Lançamentos e contas ligados a ele continuam, sem o contato.')) {
      return;
    }
    await Repo.instance.deleteContact(widget.existing!['client_id'] as String);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: Text(editing ? 'Editar contato' : 'Novo contato'),
          actions: [
            if (editing) IconButton(tooltip: 'Excluir', onPressed: _delete, icon: const Icon(Icons.delete_outline)),
          ],
        ),
        body: Form(
          key: formKey,
          child: ListView(padding: const EdgeInsets.all(16), children: [
            if (totals != null)
              Row(children: [
                Expanded(child: StatTile(label: 'Recebido dele', cents: totals!.income, valueColor: positiveText)),
                Expanded(child: StatTile(label: 'Pago a ele', cents: totals!.expense, valueColor: negativeText)),
                Expanded(child: StatTile(label: 'Contas em aberto', cents: openBills)),
              ]),
            const SizedBox(height: 8),
            SegmentedButton<String>(
              segments: const [
                ButtonSegment(value: 'customer', label: Text('Cliente')),
                ButtonSegment(value: 'supplier', label: Text('Fornecedor')),
                ButtonSegment(value: 'both', label: Text('Ambos')),
              ],
              selected: {kind},
              onSelectionChanged: (s) => setState(() => kind = s.first),
            ),
            const SizedBox(height: 16),
            TextFormField(
                controller: name,
                maxLength: 120,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(labelText: 'Nome', border: OutlineInputBorder()),
                validator: (v) => v == null || v.trim().isEmpty ? 'Informe o nome' : null),
            const SizedBox(height: 4),
            TextFormField(
                controller: document,
                maxLength: 20,
                keyboardType: TextInputType.number,
                decoration: const InputDecoration(labelText: 'CPF/CNPJ (opcional)', border: OutlineInputBorder())),
            const SizedBox(height: 4),
            TextFormField(
                controller: phone,
                maxLength: 30,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(labelText: 'Telefone (opcional)', border: OutlineInputBorder())),
            const SizedBox(height: 4),
            TextFormField(
                controller: address,
                maxLength: 200,
                maxLines: 2,
                textCapitalization: TextCapitalization.words,
                decoration: const InputDecoration(
                    labelText: 'Endereço (opcional)',
                    hintText: 'Rua, número, bairro, cidade',
                    border: OutlineInputBorder())),
            const SizedBox(height: 4),
            TextFormField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                decoration: const InputDecoration(labelText: 'E-mail (opcional)', border: OutlineInputBorder()),
                validator: (v) => v != null && v.trim().isNotEmpty && !v.contains('@') ? 'E-mail inválido' : null),
            const SizedBox(height: 12),
            TextFormField(
                controller: notes,
                maxLines: 3,
                decoration: const InputDecoration(labelText: 'Observações (opcional)', border: OutlineInputBorder())),
            const SizedBox(height: 20),
            FilledButton(onPressed: saving ? null : _save, child: Text(saving ? 'Salvando...' : 'Salvar')),
          ]),
        ),
      );
}
