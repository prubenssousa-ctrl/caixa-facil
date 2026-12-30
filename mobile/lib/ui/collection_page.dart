import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import '../data/dashboard.dart';
import '../data/payment_method.dart';
import '../data/repo.dart';
import '../money.dart';
import 'widgets.dart';

/// Fila de cobrança do dia: parcelas vencidas e vencendo hoje, com botão
/// de WhatsApp (mensagem pronta) quando o cliente tem telefone.
class CollectionPage extends StatefulWidget {
  const CollectionPage({super.key});
  @override
  State<CollectionPage> createState() => _CollectionPageState();
}

class _CollectionPageState extends State<CollectionPage> {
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
    final data = await Repo.instance.collectionQueueRows();
    if (mounted) setState(() => rows = data);
  }

  Future<void> _whatsapp(DbRow p) async {
    final name = (p['contact_name'] as String?) ?? 'cliente';
    final product = (p['product'] as String?) ?? 'sua compra';
    final amount = formatCents(p['amount_cents'] as int);
    final due = formatDate(p['due_date'] as String);
    final message =
        'Olá, $name! Tudo bem? Passando para lembrar da parcela '
        '${p['number']} de $product, no valor de $amount, com vencimento em $due. '
        'Qualquer dúvida, é só chamar. Obrigado!';
    final link = whatsappLink(p['contact_phone'] as String?, message);
    if (link == null) {
      showMessage(context, 'Cliente sem telefone cadastrado.');
      return;
    }
    final ok = await launchUrl(
      Uri.parse(link),
      mode: LaunchMode.externalApplication,
    );
    if (!ok && mounted)
      showMessage(context, 'Não foi possível abrir o WhatsApp.');
  }

  @override
  Widget build(BuildContext context) {
    final total = rows.fold<int>(
      0,
      (s, r) => s + (r['amount_cents'] as int? ?? 0),
    );
    return Scaffold(
      appBar: AppBar(title: const Text('Fila de cobrança do dia')),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 32),
        children: [
          if (rows.isNotEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 4),
              child: Text(
                '${rows.length} parcela(s) para cobrar · ${formatCents(total)}',
                style: Theme.of(context).textTheme.titleSmall,
              ),
            ),
          if (rows.isEmpty)
            const EmptyState(
              icon: Icons.celebration_outlined,
              title: 'Nada para cobrar hoje',
              subtitle: 'Nenhuma parcela vencida ou vencendo hoje.',
            ),
          for (final p in rows)
            _QueueRow(row: p, onWhatsapp: () => _whatsapp(p)),
        ],
      ),
    );
  }
}

class _QueueRow extends StatelessWidget {
  final DbRow row;
  final VoidCallback onWhatsapp;
  const _QueueRow({required this.row, required this.onWhatsapp});

  @override
  Widget build(BuildContext context) {
    final days = daysOverdue(row['due_date'] as String, DateTime.now());
    final phone = (row['contact_phone'] as String?) ?? '';
    final when = days > 0
        ? '$days dia(s) de atraso · venceu ${formatDate(row['due_date'] as String)}'
        : 'vence hoje';
    return Card(
      child: ListTile(
        leading: CircleAvatar(
          backgroundColor: days > 0
              ? const Color(0xFFFDECEA)
              : const Color(0xFFFFF4D6),
          child: Icon(
            Icons.schedule,
            color: days > 0 ? negativeText : const Color(0xFF8A6D00),
          ),
        ),
        title: Text((row['contact_name'] as String?) ?? 'Cliente'),
        subtitle: Text(
          [
            '${row['quantity'] ?? 1}x ${row['product'] ?? 'venda'} · parcela ${row['number']}'
                '${paymentMethodLabel(row['sale_payment_method'] as String?).isEmpty ? '' : ' · ${paymentMethodLabel(row['sale_payment_method'] as String?)}'}',
            when,
            if (phone.isEmpty) 'sem telefone',
          ].join('\n'),
        ),
        isThreeLine: true,
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              formatCents(row['amount_cents'] as int),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            if (phone.isNotEmpty)
              IconButton(
                tooltip: 'Cobrar no WhatsApp',
                onPressed: onWhatsapp,
                icon: const Icon(Icons.chat, color: positiveText),
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
      ),
    );
  }
}
