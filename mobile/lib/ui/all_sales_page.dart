import 'package:flutter/material.dart';
import '../data/dashboard.dart';
import '../data/payment_method.dart';
import '../data/repo.dart';
import '../money.dart';
import 'note_scans.dart';
import 'sale_form.dart';
import 'sales_page.dart';
import 'widgets.dart';

/// Lista geral de vendas com filtros Todas/Pendentes/Atrasadas/Quitadas.
class AllSalesPage extends StatefulWidget {
  final bool embedded;
  const AllSalesPage({super.key, this.embedded = false});
  @override
  State<AllSalesPage> createState() => _AllSalesPageState();
}

class _AllSalesPageState extends State<AllSalesPage> {
  String filter = 'todas';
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
    final data = await Repo.instance.allSales(filter: filter);
    if (mounted) setState(() => rows = data);
  }

  @override
  Widget build(BuildContext context) {
    final body = ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
      children: [
        const ScanNoteButton(),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final f in const [
              ('todas', 'Todas'),
              ('pendentes', 'Pendentes'),
              ('atrasadas', 'Atrasadas'),
              ('quitadas', 'Quitadas'),
            ])
              ChoiceChip(
                label: Text(f.$2),
                selected: filter == f.$1,
                onSelected: (_) {
                  filter = f.$1;
                  _load();
                },
              ),
          ],
        ),
        const SizedBox(height: 8),
        if (rows.isEmpty)
          const EmptyState(
            icon: Icons.receipt_long_outlined,
            title: 'Nenhuma venda aqui',
            subtitle: 'Toque em "+" para registrar uma venda parcelada.',
          ),
        for (final s in rows) _SaleRow(sale: s),
      ],
    );
    return Scaffold(
      appBar: widget.embedded ? null : AppBar(title: const Text('Vendas')),
      floatingActionButton: FloatingActionButton(
        onPressed: () => Navigator.push(
          context,
          MaterialPageRoute(builder: (_) => const SaleForm()),
        ),
        tooltip: 'Nova venda',
        child: const Icon(Icons.add),
      ),
      body: body,
    );
  }
}

class _SaleRow extends StatelessWidget {
  final DbRow sale;
  const _SaleRow({required this.sale});

  @override
  Widget build(BuildContext context) {
    final status = saleStatus(
      openCents: sale['open_cents'] as int? ?? 0,
      overdueCount: sale['overdue_count'] as int? ?? 0,
    );
    final chip = switch (status) {
      'quitada' => StatusChip.paid('quitada'),
      'atrasada' => StatusChip.overdue(),
      _ => StatusChip.pending(),
    };
    return Card(
      child: ListTile(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => SaleDetailPage(saleId: sale['client_id'] as String),
          ),
        ),
        leading: CircleAvatar(
          child: Text(
            ((sale['contact_name'] as String?) ?? '?').characters.first
                .toUpperCase(),
          ),
        ),
        title: Text((sale['contact_name'] as String?) ?? 'Cliente'),
        subtitle: Text(
          [
            '${sale['quantity']}x ${sale['description']}',
            formatDate(sale['sold_on'] as String),
            if (paymentMethodLabel(
              sale['payment_method'] as String?,
            ).isNotEmpty)
              paymentMethodLabel(sale['payment_method'] as String?),
          ].join(' · '),
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              formatCents(sale['total_cents'] as int),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            chip,
          ],
        ),
      ),
    );
  }
}
