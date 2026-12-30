import 'package:flutter/material.dart';
import '../data/dashboard.dart';
import '../data/payment_method.dart';
import '../data/repo.dart';
import '../money.dart';
import 'collection_page.dart';
import 'sales_page.dart';
import 'widgets.dart';

/// Início: visão geral do negócio (modelo das fotos da loja).
/// Alternância Geral | Fechamento mensal.
class HomePage extends StatefulWidget {
  final ValueChanged<int> onNavigate;
  final String syncMessage;
  const HomePage({
    super.key,
    required this.onNavigate,
    required this.syncMessage,
  });
  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  bool monthly = false;
  DateTime month = DateTime(DateTime.now().year, DateTime.now().month);
  DashboardTotals? totals;
  MonthlyClosing? closing;
  List<DbRow> overdue = [];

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
    final t = await repo.dashboard();
    final c = await repo.monthlyClosing(ym(month));
    final o = await repo.overdueCustomers();
    if (mounted)
      setState(() {
        totals = t;
        closing = c;
        overdue = o;
      });
  }

  Widget _card(
    String label,
    int cents, {
    Color? accent,
    Color? valueColor,
    VoidCallback? onTap,
  }) => Expanded(
    child: Card(
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          decoration: BoxDecoration(
            border: accent == null
                ? null
                : Border(left: BorderSide(color: accent, width: 4)),
            borderRadius: BorderRadius.circular(12),
          ),
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                  letterSpacing: 0.6,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                formatCents(cents),
                style: TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 17,
                  color: valueColor,
                ),
              ),
            ],
          ),
        ),
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final t = totals;
    final c = closing;
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.all(12),
        children: [
          SegmentedButton<bool>(
            segments: const [
              ButtonSegment(value: false, label: Text('Geral')),
              ButtonSegment(value: true, label: Text('Fechamento mensal')),
            ],
            selected: {monthly},
            onSelectionChanged: (s) => setState(() => monthly = s.first),
          ),
          const SizedBox(height: 12),
          if (!monthly && t != null) ...[
            Row(
              children: [
                _card(
                  'FATURAMENTO TOTAL',
                  t.faturamentoCents,
                  onTap: () => widget.onNavigate(2),
                ),
                _card(
                  'RECEBIDO',
                  t.recebidoCents,
                  accent: positiveText,
                  onTap: () => widget.onNavigate(4),
                ),
              ],
            ),
            Row(
              children: [
                _card(
                  'A RECEBER',
                  t.aReceberCents,
                  accent: const Color(0xFF8A6D00),
                  onTap: () => widget.onNavigate(2),
                ),
                _card(
                  'EM ATRASO',
                  t.emAtrasoCents,
                  accent: negativeText,
                  valueColor: t.emAtrasoCents > 0 ? negativeText : null,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => const CollectionPage()),
                  ),
                ),
              ],
            ),
            Row(
              children: [
                _card(
                  'DESPESAS',
                  t.despesasCents,
                  onTap: () => widget.onNavigate(4),
                ),
                _card(
                  'SALDO EM CAIXA',
                  t.saldoCaixaCents,
                  accent: positiveText,
                  onTap: () => widget.onNavigate(4),
                ),
              ],
            ),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'LUCRO ESTIMADO (FATURAMENTO − CUSTO)',
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(
                        letterSpacing: 0.6,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      formatCents(t.lucroEstimadoCents),
                      style: const TextStyle(
                        fontWeight: FontWeight.bold,
                        fontSize: 24,
                        color: positiveText,
                      ),
                    ),
                    const Text(
                      'Só das vendas com produto/custo conhecido.',
                      style: TextStyle(fontSize: 12),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: () => Navigator.push(
                context,
                MaterialPageRoute(builder: (_) => const CollectionPage()),
              ),
              child: Text(
                'Ver fila de cobrança do dia (${t.filaCobrancaCount})',
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'CLIENTES EM ATRASO',
              style: TextStyle(fontWeight: FontWeight.bold, letterSpacing: 1.2),
            ),
            const SizedBox(height: 4),
            if (overdue.isEmpty)
              const EmptyState(
                icon: Icons.celebration_outlined,
                title: 'Ninguém em atraso',
                subtitle: 'Todas as parcelas estão em dia.',
              ),
            for (final o in overdue)
              Card(
                child: ListTile(
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute(
                      builder: (_) => ClientFilePage(contact: o),
                    ),
                  ),
                  leading: CircleAvatar(
                    child: Text(
                      (o['name'] as String).characters.first.toUpperCase(),
                    ),
                  ),
                  title: Text(o['name'] as String),
                  subtitle: Text(
                    (o['product'] as String?) ?? 'venda parcelada',
                  ),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        formatCents(o['overdue_cents'] as int? ?? 0),
                        style: const TextStyle(fontWeight: FontWeight.bold),
                      ),
                      StatusChip.overdue(),
                    ],
                  ),
                ),
              ),
          ],
          if (monthly && c != null) ...[
            MonthSelector(
              month: month,
              onChanged: (m) {
                month = m;
                _load();
              },
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                _card('RECEBIDO NO MÊS', c.recebidoCents, accent: positiveText),
                _card('DESPESAS NO MÊS', c.despesasCents, accent: negativeText),
              ],
            ),
            Row(
              children: [
                _card(
                  'SALDO DO MÊS',
                  c.saldoCents,
                  valueColor: c.saldoCents >= 0 ? positiveText : negativeText,
                ),
                _card('FATURAMENTO DO MÊS', c.faturamentoCents),
              ],
            ),
            Card(
              child: ListTile(
                leading: const Icon(Icons.shopping_bag_outlined),
                title: Text('${c.vendasCount} venda(s) no mês'),
                subtitle: Text(
                  'Lucro estimado do mês: ${formatCents(c.lucroEstimadoCents)}',
                ),
              ),
            ),
            if (c.recebidoPorForma.isNotEmpty)
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'RECEBIDO POR FORMA DE PAGAMENTO',
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          letterSpacing: 0.6,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      for (final m in receiptPaymentMethods)
                        if ((c.recebidoPorForma[m.$1] ?? 0) != 0)
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 2),
                            child: Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(m.$2),
                                Text(
                                  formatCents(c.recebidoPorForma[m.$1]!),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                      if ((c.recebidoPorForma[''] ?? 0) != 0)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 2),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              const Text('Sem forma informada'),
                              Text(
                                formatCents(c.recebidoPorForma['']!),
                                style: const TextStyle(
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ),
          ],
          const SizedBox(height: 12),
          Text(
            widget.syncMessage,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}
