import 'dart:math';
import 'package:flutter/material.dart';
import '../data/repo.dart';
import '../money.dart';
import 'widgets.dart';

class _LegendItem extends StatelessWidget {
  final Color color;
  final String label;
  const _LegendItem(this.color, this.label);

  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        Container(width: 12, height: 12, decoration: BoxDecoration(color: color, borderRadius: BorderRadius.circular(3))),
        const SizedBox(width: 6),
        Text(label, style: Theme.of(context).textTheme.bodySmall),
      ]);
}

/// Entradas x saídas por mês (barras agrupadas). Toque numa barra para ver o valor.
/// Acompanha uma tabela com os números, para leitura sem depender de cor.
class MonthlyBarChart extends StatelessWidget {
  final List<MapEntry<String, MonthTotals>> data;
  const MonthlyBarChart({super.key, required this.data});

  static const _height = 150.0;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    final grid = theme.colorScheme.outlineVariant;
    final maxV = data.fold<int>(0, (m, e) => max(m, max(e.value.income, e.value.expense)));

    Widget bar(int value, Color color, String label) {
      final h = maxV == 0 || value == 0 ? 0.0 : max(2.0, _height * value / maxV);
      // Área de toque com a altura toda da coluna, maior que a barra.
      return Tooltip(
        message: '$label: ${formatCents(value)}',
        triggerMode: TooltipTriggerMode.tap,
        child: SizedBox(
          width: 16,
          height: _height,
          child: Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              width: 12,
              height: h,
              decoration: BoxDecoration(
                  color: color, borderRadius: const BorderRadius.vertical(top: Radius.circular(4))),
            ),
          ),
        ),
      );
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      const Wrap(spacing: 16, children: [
        _LegendItem(incomeColor, 'Entradas'),
        _LegendItem(expenseColor, 'Saídas'),
      ]),
      const SizedBox(height: 8),
      Text(maxV == 0 ? 'Sem lançamentos no período' : 'Linha superior = ${formatCents(maxV)}', style: small),
      const SizedBox(height: 4),
      Container(
        height: _height,
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: grid.withValues(alpha: 0.6)), bottom: BorderSide(color: grid)),
        ),
        child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          for (final e in data)
            Expanded(
              child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
                bar(e.value.income, incomeColor, 'Entradas ${monthShort(e.key)}'),
                const SizedBox(width: 2),
                bar(e.value.expense, expenseColor, 'Saídas ${monthShort(e.key)}'),
              ]),
            ),
        ]),
      ),
      const SizedBox(height: 4),
      Row(children: [
        for (final e in data) Expanded(child: Text(monthShort(e.key), textAlign: TextAlign.center, style: small)),
      ]),
      const SizedBox(height: 16),
      Table(
        columnWidths: const {0: FlexColumnWidth(1.1)},
        defaultVerticalAlignment: TableCellVerticalAlignment.middle,
        children: [
          TableRow(
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: grid))),
            children: [
              for (final h in const ['Mês', 'Entradas', 'Saídas', 'Resultado'])
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 6),
                  child: Text(h, style: small?.copyWith(fontWeight: FontWeight.bold),
                      textAlign: h == 'Mês' ? TextAlign.left : TextAlign.right),
                ),
            ],
          ),
          for (final e in data)
            TableRow(children: [
              Padding(padding: const EdgeInsets.symmetric(vertical: 4), child: Text(monthShort(e.key), style: small)),
              Text(formatCents(e.value.income), style: small, textAlign: TextAlign.right),
              Text(formatCents(e.value.expense), style: small, textAlign: TextAlign.right),
              Text(formatCents(e.value.net),
                  style: small?.copyWith(color: e.value.net >= 0 ? positiveText : negativeText),
                  textAlign: TextAlign.right),
            ]),
        ],
      ),
    ]);
  }
}

/// Barras horizontais por categoria, da maior para a menor, com valor e % escritos.
/// Até 7 categorias; o resto vira "Outras".
class CategoryBars extends StatelessWidget {
  final List<MapEntry<String, int>> data;
  final Color color;
  const CategoryBars({super.key, required this.data, required this.color});

  @override
  Widget build(BuildContext context) {
    if (data.isEmpty) {
      return const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('Nada lançado neste mês.'));
    }
    final items = data.length <= 8
        ? data
        : [...data.take(7), MapEntry('Outras', data.skip(7).fold<int>(0, (s, e) => s + e.value))];
    final total = items.fold<int>(0, (s, e) => s + e.value);
    final maxV = items.map((e) => e.value).reduce(max);
    final small = Theme.of(context).textTheme.bodySmall;
    return Column(children: [
      for (final e in items)
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(e.key, overflow: TextOverflow.ellipsis)),
              Text('${formatCents(e.value)} • ${(e.value * 100 / total).round()}%', style: small),
            ]),
            const SizedBox(height: 4),
            LayoutBuilder(
              builder: (context, c) => Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  height: 10,
                  width: max(2.0, c.maxWidth * e.value / maxV),
                  decoration: BoxDecoration(
                      color: color, borderRadius: const BorderRadius.horizontal(right: Radius.circular(4))),
                ),
              ),
            ),
          ]),
        ),
    ]);
  }
}
