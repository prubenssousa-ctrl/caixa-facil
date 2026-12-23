import 'package:flutter/material.dart';
import '../data/repo.dart';
import '../money.dart';
import 'bill_form.dart';
import 'recurring_page.dart';
import 'widgets.dart';

/// Situação do vencimento em texto (nunca só cor).
String dueLabel(DbRow bill, DateTime today) {
  if (bill['status'] == 'paid') {
    return '${bill['kind'] == 'payable' ? 'Paga' : 'Recebida'} em ${formatDate(bill['paid_on'] as String?)}';
  }
  final due = DateTime.parse(bill['due_date'] as String);
  final days = due.difference(today).inDays;
  if (days < 0) return 'Vencida há ${-days} dia(s)';
  if (days == 0) return 'Vence hoje';
  if (days == 1) return 'Vence amanhã';
  return 'Vence em ${formatDate(bill['due_date'] as String)}';
}

class BillTile extends StatelessWidget {
  final DbRow bill;
  final String? contactName;
  const BillTile({super.key, required this.bill, this.contactName});

  @override
  Widget build(BuildContext context) {
    final today = dateOnly(DateTime.now());
    final open = bill['status'] == 'open';
    final overdue = open && DateTime.parse(bill['due_date'] as String).isBefore(today);
    final details = [
      dueLabel(bill, today),
      if (contactName != null) contactName,
      if (bill['recurring_id'] != null) 'Fixa',
    ].join(' • ');
    return Card(
      child: ListTile(
        onTap: () => _actions(context),
        leading: Icon(
          open ? (overdue ? Icons.error_outline : Icons.schedule) : Icons.check_circle_outline,
          color: overdue ? negativeText : (open ? null : positiveText),
        ),
        title: Text(bill['description'] as String),
        subtitle: Text(details, style: overdue ? const TextStyle(color: negativeText, fontWeight: FontWeight.w600) : null),
        trailing: Text(formatCents(bill['amount_cents'] as int), style: const TextStyle(fontWeight: FontWeight.bold)),
      ),
    );
  }

  Future<void> _actions(BuildContext context) async {
    final open = bill['status'] == 'open';
    final receivable = bill['kind'] == 'receivable';
    final choice = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          ListTile(title: Text(bill['description'] as String), subtitle: Text(formatCents(bill['amount_cents'] as int))),
          if (open)
            ListTile(
                leading: const Icon(Icons.check),
                title: Text(receivable ? 'Registrar recebimento' : 'Registrar pagamento'),
                onTap: () => Navigator.pop(ctx, 'pay')),
          if (!open)
            ListTile(
                leading: const Icon(Icons.undo),
                title: const Text('Desfazer pagamento'),
                subtitle: const Text('Exclui o lançamento gerado'),
                onTap: () => Navigator.pop(ctx, 'reopen')),
          ListTile(leading: const Icon(Icons.edit_outlined), title: const Text('Editar'), onTap: () => Navigator.pop(ctx, 'edit')),
          ListTile(leading: const Icon(Icons.delete_outline), title: const Text('Excluir'), onTap: () => Navigator.pop(ctx, 'delete')),
        ]),
      ),
    );
    if (!context.mounted) return;
    switch (choice) {
      case 'pay':
        if (await showPayBillDialog(context, bill) && context.mounted) {
          showMessage(context, receivable ? 'Recebimento registrado.' : 'Pagamento registrado.');
        }
      case 'reopen':
        await Repo.instance.reopenBill(bill);
      case 'edit':
        await Navigator.push(context, MaterialPageRoute(builder: (_) => BillForm(existing: bill)));
      case 'delete':
        final msg = open ? 'A conta será excluída.' : 'A conta e o lançamento do pagamento serão excluídos.';
        if (await confirm(context, 'Excluir conta?', msg)) await Repo.instance.deleteBill(bill);
    }
  }
}

class BillsPage extends StatefulWidget {
  const BillsPage({super.key});
  @override
  State<BillsPage> createState() => _BillsPageState();
}

class _BillsPageState extends State<BillsPage> with SingleTickerProviderStateMixin {
  late final TabController tabs = TabController(length: 2, vsync: this);
  String status = 'open';
  List<DbRow> rows = [];
  Map<String, String> contactNames = {};

  String get kind => tabs.index == 0 ? 'payable' : 'receivable';

  @override
  void initState() {
    super.initState();
    tabs.addListener(() { if (!tabs.indexIsChanging) _load(); });
    Repo.instance.changes.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    Repo.instance.changes.removeListener(_load);
    tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final data = await Repo.instance.bills(kind: kind, status: status);
    final names = await Repo.instance.contactNames();
    if (mounted) setState(() { rows = data; contactNames = names; });
  }

  @override
  Widget build(BuildContext context) {
    final total = rows.fold<int>(0, (s, r) => s + (r['amount_cents'] as int));
    return Scaffold(
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => Navigator.push(context, MaterialPageRoute(builder: (_) => BillForm(initialKind: kind))),
        icon: const Icon(Icons.add),
        label: const Text('Conta'),
      ),
      body: Column(children: [
        TabBar(controller: tabs, tabs: const [Tab(text: 'A pagar'), Tab(text: 'A receber')]),
        Expanded(
          child: ListView(padding: const EdgeInsets.fromLTRB(12, 8, 12, 96), children: [
            Row(children: [
              Expanded(
                child: SegmentedButton<String>(
                  segments: [
                    const ButtonSegment(value: 'open', label: Text('Em aberto')),
                    ButtonSegment(value: 'paid', label: Text(kind == 'payable' ? 'Pagas' : 'Recebidas')),
                  ],
                  selected: {status},
                  onSelectionChanged: (s) { status = s.first; _load(); },
                ),
              ),
            ]),
            const SizedBox(height: 8),
            Card(
              child: ListTile(
                leading: const Icon(Icons.event_repeat),
                title: const Text('Despesas e receitas fixas'),
                subtitle: const Text('Geram as contas do mês automaticamente'),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => const RecurringPage())),
              ),
            ),
            if (rows.isNotEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
                child: Text('${rows.length} conta(s) • Total ${formatCents(total)}',
                    style: Theme.of(context).textTheme.titleSmall),
              ),
            if (rows.isEmpty)
              EmptyState(
                icon: Icons.event_available,
                title: status == 'open' ? 'Nenhuma conta em aberto' : 'Nenhuma conta quitada ainda',
                subtitle: status == 'open' ? 'Toque em "Conta" para cadastrar.' : null,
              )
            else
              for (final b in rows) BillTile(bill: b, contactName: contactNames[b['contact_id']]),
          ]),
        ),
      ]),
    );
  }
}
