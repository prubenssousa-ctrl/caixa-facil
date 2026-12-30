import 'package:flutter/material.dart';
import '../data/payment_method.dart';
import '../data/repo.dart';
import '../money.dart';
import 'contacts_page.dart';
import 'note_scans.dart';
import 'sale_form.dart';
import 'widgets.dart';

const _navy = Color(0xFF102A43);

/// Lista de clientes com o resumo das vendas parceladas de cada um.
/// Toque abre a ficha do cliente (vendas separadas, parcela a parcela).
class SalesClientsPage extends StatefulWidget {
  final bool embedded;
  const SalesClientsPage({super.key, this.embedded = false});
  @override
  State<SalesClientsPage> createState() => _SalesClientsPageState();
}

class _SalesClientsPageState extends State<SalesClientsPage> {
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
    final data = await Repo.instance.customersWithSales(search: search);
    if (mounted) setState(() => rows = data);
  }

  @override
  Widget build(BuildContext context) {
    final openTotal = rows.fold<int>(
      0,
      (s, r) => s + (r['open_cents'] as int? ?? 0),
    );
    return Scaffold(
      appBar: widget.embedded ? null : AppBar(title: const Text('Clientes')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const SaleForm()),
        ),
        icon: const Icon(Icons.add_shopping_cart),
        label: const Text('Nova venda'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
        children: [
          const ScanNoteButton(),
          const SizedBox(height: 8),
          TextField(
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'Buscar por nome, telefone ou endereço...',
              border: OutlineInputBorder(),
              isDense: true,
            ),
            onChanged: (v) {
              search = v;
              _load();
            },
          ),
          const SizedBox(height: 8),
          if (rows.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
              child: Text(
                '${rows.length} cliente(s) • A receber nas parcelas: ${formatCents(openTotal)}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
          if (rows.isEmpty)
            const EmptyState(
              icon: Icons.people_outline,
              title: 'Nenhum cliente ainda',
              subtitle:
                  'Toque em "Nova venda" para cadastrar o cliente e a primeira venda parcelada.',
            ),
          for (final c in rows) _ClientTile(client: c),
        ],
      ),
    );
  }
}

class _ClientTile extends StatelessWidget {
  final DbRow client;
  const _ClientTile({required this.client});

  @override
  Widget build(BuildContext context) {
    final open = client['open_cents'] as int? ?? 0;
    final overdue = client['overdue_count'] as int? ?? 0;
    final sales = client['sales_count'] as int? ?? 0;
    final phone = (client['phone'] as String?) ?? '';
    final address = (client['address'] as String?) ?? '';
    final chip = overdue > 0
        ? StatusChip.overdue()
        : open > 0
        ? StatusChip.open()
        : sales > 0
        ? StatusChip.paid('quitado')
        : null;
    return Card(
      child: ListTile(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => ClientFilePage(contact: client)),
        ),
        leading: CircleAvatar(
          child: Text(
            (client['name'] as String).characters.first.toUpperCase(),
          ),
        ),
        title: Text(client['name'] as String),
        subtitle: Text(
          '${phone.isEmpty ? 'sem telefone' : phone}\n'
          '${address.isEmpty ? 'sem endereço' : address}',
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              formatCents(open),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            ?chip,
          ],
        ),
      ),
    );
  }
}

/// Ficha do cliente: dados, totais e cada venda separada.
/// Toque numa venda abre o detalhe com as parcelas.
class ClientFilePage extends StatefulWidget {
  final DbRow contact;
  const ClientFilePage({super.key, required this.contact});
  @override
  State<ClientFilePage> createState() => _ClientFilePageState();
}

class _ClientFilePageState extends State<ClientFilePage> {
  List<DbRow> sales = [];
  DbRow? summary;

  String get contactId => widget.contact['client_id'] as String;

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
    final data = await Repo.instance.salesOf(contactId);
    final all = await Repo.instance.customersWithSales();
    final matches = all.where((c) => c['client_id'] == contactId).toList();
    final mine = matches.isEmpty ? null : matches.first;
    if (mounted) {
      setState(() {
        sales = data;
        summary = mine;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final name =
        (summary?['name'] as String?) ?? widget.contact['name'] as String;
    final phone =
        (summary?['phone'] as String?) ??
        widget.contact['phone'] as String? ??
        '';
    final address =
        (summary?['address'] as String?) ??
        widget.contact['address'] as String? ??
        '';
    final sold = summary?['sold_cents'] as int? ?? 0;
    final paid = summary?['paid_cents'] as int? ?? 0;
    final open = summary?['open_cents'] as int? ?? 0;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ficha do cliente'),
        actions: [
          IconButton(
            tooltip: 'Editar cliente',
            icon: const Icon(Icons.edit_outlined),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(
                builder: (_) =>
                    ContactForm(existing: summary ?? widget.contact),
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => SaleForm(initialContact: summary ?? widget.contact),
          ),
        ),
        icon: const Icon(Icons.add_shopping_cart),
        label: const Text('Nova venda'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
        children: [
          Card(
            color: _navy,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 22,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  Text(
                    phone.isEmpty ? 'sem telefone' : phone,
                    style: const TextStyle(color: Colors.white70),
                  ),
                  Text(
                    address.isEmpty ? 'sem endereço' : address,
                    style: const TextStyle(color: Colors.white70),
                  ),
                ],
              ),
            ),
          ),
          Row(
            children: [
              Expanded(
                child: StatTile(label: 'Total vendido', cents: sold),
              ),
              Expanded(
                child: StatTile(
                  label: 'Pago',
                  cents: paid,
                  valueColor: positiveText,
                ),
              ),
              Expanded(
                child: StatTile(label: 'A receber', cents: open),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text('Vendas', style: Theme.of(context).textTheme.titleMedium),
          if (sales.isEmpty)
            const EmptyState(
              icon: Icons.shopping_bag_outlined,
              title: 'Nenhuma venda para este cliente',
              subtitle:
                  'Toque em "Nova venda" para registrar a primeira compra parcelada.',
            ),
          for (final s in sales) _SaleTile(sale: s),
          NoteScansSection(contactId: contactId, contactName: name),
        ],
      ),
    );
  }
}

class _SaleTile extends StatelessWidget {
  final DbRow sale;
  const _SaleTile({required this.sale});

  @override
  Widget build(BuildContext context) {
    final total = sale['total_cents'] as int;
    final paid = sale['paid_cents'] as int? ?? 0;
    final open = sale['open_cents'] as int? ?? 0;
    final count = sale['installments_count'] as int;
    final paidCount = sale['paid_count'] as int? ?? 0;
    final nextDue = sale['next_due'] as String?;
    final done = open == 0;
    return Card(
      child: ListTile(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => SaleDetailPage(saleId: sale['client_id'] as String),
          ),
        ),
        leading: Icon(
          done ? Icons.check_circle : Icons.shopping_bag_outlined,
          color: done ? positiveText : null,
        ),
        title: Text('${sale['quantity']}x ${sale['description']}'),
        subtitle: Text(
          [
            'vendido em ${formatDate(sale['sold_on'] as String)}',
            if (paymentMethodLabel(
              sale['payment_method'] as String?,
            ).isNotEmpty)
              paymentMethodLabel(sale['payment_method'] as String?),
            if ((sale['down_payment_cents'] as int? ?? 0) > 0)
              'entrada ${formatCents(sale['down_payment_cents'] as int)}',
            if (count == 0) 'à vista' else '$paidCount/$count parcelas pagas',
            if (done) 'quitado' else 'a receber ${formatCents(open)}',
            if (nextDue != null) 'próxima ${formatDate(nextDue)}',
          ].join(' • '),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              formatCents(total),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            Text(
              'pago ${formatCents(paid)}',
              style: const TextStyle(color: positiveText, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }
}

/// Detalhe da venda no modelo da ficha: total, pago e parcelas numeradas
/// com selo pago/pendente e botão de check para marcar paga/desfazer.
class SaleDetailPage extends StatefulWidget {
  final String saleId;
  const SaleDetailPage({super.key, required this.saleId});
  @override
  State<SaleDetailPage> createState() => _SaleDetailPageState();
}

class _SaleDetailPageState extends State<SaleDetailPage> {
  DbRow? sale;
  List<DbRow> installments = [];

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
    final s = await Repo.instance.saleById(widget.saleId);
    final parts = await Repo.instance.installmentsOf(widget.saleId);
    if (mounted) {
      setState(() {
        sale = s;
        installments = parts;
      });
    }
  }

  Future<void> _pay(DbRow p) async {
    final amount = TextEditingController(
      text: centsToInput(p['amount_cents'] as int),
    );
    final formKey = GlobalKey<FormState>();
    var date = DateTime.now();
    // Padrão herdado da venda (Pix se a venda é a prazo/antiga).
    var method = defaultReceiptMethod(sale?['payment_method'] as String?);
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: Text('Parcela ${p['number']} paga'),
          content: Form(
            key: formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                AmountField(controller: amount, label: 'Valor recebido'),
                const SizedBox(height: 12),
                PaymentMethodChips(
                  label: 'Recebeu como?',
                  value: method,
                  receiptOnly: true,
                  onChanged: (v) => setLocal(() => method = v),
                ),
                const SizedBox(height: 12),
                DateField(
                  label: 'Data do pagamento',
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
      await Repo.instance.payInstallment(
        p,
        paidOn: date,
        amountCents: parseAmountToCents(amount.text),
        paymentMethod: method,
      );
      if (mounted)
        showMessage(context, 'Parcela ${p['number']} registrada como paga.');
    }
  }

  Future<void> _undo(DbRow p) async {
    if (!await confirm(
      context,
      'Desfazer pagamento?',
      'A parcela ${p['number']} volta para pendente e o lançamento de entrada é excluído.',
      action: 'Desfazer',
    )) {
      return;
    }
    await Repo.instance.reopenInstallment(p);
  }

  Future<void> _deleteSale() async {
    if (!await confirm(
      context,
      'Excluir venda?',
      'A venda, as parcelas, as contas a receber e os lançamentos das parcelas pagas serão excluídos.',
    )) {
      return;
    }
    await Repo.instance.deleteSale(widget.saleId);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    final s = sale;
    return Scaffold(
      appBar: AppBar(
        title: const Text('Ficha do cliente'),
        actions: [
          if (s != null)
            IconButton(
              tooltip: 'Excluir venda',
              onPressed: _deleteSale,
              icon: const Icon(Icons.delete_outline),
            ),
        ],
      ),
      body: s == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
              children: [
                Text(
                  (s['contact_name'] as String?) ?? 'Cliente',
                  style: Theme.of(context).textTheme.headlineSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 4),
                Text(
                  [
                    '${s['quantity']}x ${s['description']}',
                    'vendido em ${formatDate(s['sold_on'] as String)}',
                    if (paymentMethodLabel(
                      s['payment_method'] as String?,
                    ).isNotEmpty)
                      paymentMethodLabel(s['payment_method'] as String?),
                  ].join(' · '),
                  style: Theme.of(context).textTheme.bodyMedium,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: _TotalCard(
                        label: 'TOTAL DA VENDA',
                        cents: s['total_cents'] as int,
                        accent: _navy,
                      ),
                    ),
                    Expanded(
                      child: _TotalCard(
                        label: 'PAGO',
                        cents: s['paid_cents'] as int? ?? 0,
                        accent: positiveText,
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 4, left: 4),
                  child: Text(
                    [
                      if ((s['down_payment_cents'] as int? ?? 0) > 0)
                        'Entrada paga na compra: ${formatCents(s['down_payment_cents'] as int)}'
                            '${paymentMethodLabel(s['down_payment_method'] as String?).isEmpty ? '' : ' no ${paymentMethodLabel(s['down_payment_method'] as String?)}'}',
                      if ((s['open_cents'] as int? ?? 0) > 0)
                        'Falta receber: ${formatCents(s['open_cents'] as int)}'
                      else
                        'Quitado',
                    ].join(' · '),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  installments.isEmpty ? 'SEM PARCELAS (À VISTA)' : 'PARCELAS',
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1.2,
                  ),
                ),
                const SizedBox(height: 4),
                for (final p in installments)
                  _InstallmentTile(
                    installment: p,
                    onPay: () => _pay(p),
                    onUndo: () => _undo(p),
                  ),
                NoteScansSection(
                  contactId: s['contact_id'] as String?,
                  saleId: widget.saleId,
                  contactName: s['contact_name'] as String?,
                ),
              ],
            ),
    );
  }
}

class _TotalCard extends StatelessWidget {
  final String label;
  final int cents;
  final Color accent;
  const _TotalCard({
    required this.label,
    required this.cents,
    required this.accent,
  });

  @override
  Widget build(BuildContext context) => Card(
    child: Container(
      decoration: BoxDecoration(
        border: Border(left: BorderSide(color: accent, width: 4)),
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              letterSpacing: 0.8,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            formatCents(cents),
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 20),
          ),
        ],
      ),
    ),
  );
}

class _InstallmentTile extends StatelessWidget {
  final DbRow installment;
  final VoidCallback onPay;
  final VoidCallback onUndo;
  const _InstallmentTile({
    required this.installment,
    required this.onPay,
    required this.onUndo,
  });

  @override
  Widget build(BuildContext context) {
    final p = installment;
    final paid = p['status'] == 'paid';
    final today = dateOnly(DateTime.now());
    final due = DateTime.parse(p['due_date'] as String);
    final overdue = !paid && due.isBefore(today);
    final paidMethod = paymentMethodLabel(p['payment_method'] as String?);
    final dueText = paid
        ? 'vence ${formatDate(p['due_date'] as String)} · pago em ${formatDate(p['paid_on'] as String?)}${paidMethod.isEmpty ? '' : ' no $paidMethod'}'
        : 'vence ${formatDate(p['due_date'] as String)}${overdue ? ' · vencida' : ''}';
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: paid
              ? const Color(0xFFE3F4E5)
              : (overdue ? const Color(0xFFFDECEA) : null),
          child: Text(
            '${p['number']}',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: paid ? positiveText : (overdue ? negativeText : null),
            ),
          ),
        ),
        title: Text(
          formatCents(p['amount_cents'] as int),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        subtitle: Text(
          dueText,
          style: overdue
              ? const TextStyle(
                  color: negativeText,
                  fontWeight: FontWeight.w600,
                )
              : null,
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Chip(
              label: Text(paid ? 'pago' : 'pendente'),
              backgroundColor: paid
                  ? const Color(0xFFE3F4E5)
                  : const Color(0xFFFFF4D6),
              labelStyle: TextStyle(
                color: paid ? positiveText : const Color(0xFF8A6D00),
                fontWeight: FontWeight.w600,
              ),
              side: BorderSide.none,
            ),
            const SizedBox(width: 8),
            paid
                ? IconButton.filled(
                    tooltip: 'Desfazer pagamento',
                    onPressed: onUndo,
                    style: IconButton.styleFrom(backgroundColor: positiveText),
                    icon: const Icon(Icons.check, color: Colors.white),
                  )
                : IconButton.outlined(
                    tooltip: 'Marcar como paga',
                    onPressed: onPay,
                    icon: const Icon(Icons.check),
                  ),
          ],
        ),
      ),
    );
  }
}
