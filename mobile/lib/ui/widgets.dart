import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../data/payment_method.dart';
import '../data/repo.dart';
import '../money.dart';

/// Cores das séries nos gráficos (par categórico validado: azul / laranja).
/// Verde e vermelho ficam para status nos textos (positivo/negativo, vencido).
const incomeColor = Color(0xFF257DE0);
const expenseColor = Color(0xFFF47230);
const positiveText = Color(0xFF1B7F3B);
const negativeText = Color(0xFFC62828);

String formatDate(String? isoDate) {
  if (isoDate == null || isoDate.isEmpty) return '';
  return DateFormat('dd/MM/yyyy').format(DateTime.parse(isoDate));
}

String monthLabel(String month) {
  final d = DateTime.parse('$month-01');
  final s = DateFormat('MMMM \'de\' y', 'pt_BR').format(d);
  return s[0].toUpperCase() + s.substring(1);
}

String monthShort(String month) =>
    DateFormat('MMM/yy', 'pt_BR').format(DateTime.parse('$month-01'));

Future<bool> confirm(
  BuildContext context,
  String title,
  String message, {
  String action = 'Excluir',
}) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(title),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancelar'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, true),
          child: Text(action),
        ),
      ],
    ),
  );
  return ok == true;
}

void showMessage(BuildContext context, String message) => ScaffoldMessenger.of(
  context,
).showSnackBar(SnackBar(content: Text(message)));

/// "< Novembro de 2026 >"
class MonthSelector extends StatelessWidget {
  final DateTime month;
  final ValueChanged<DateTime> onChanged;
  const MonthSelector({
    super.key,
    required this.month,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) => Row(
    children: [
      IconButton(
        tooltip: 'Mês anterior',
        onPressed: () => onChanged(DateTime(month.year, month.month - 1)),
        icon: const Icon(Icons.chevron_left),
      ),
      Expanded(
        child: Text(
          monthLabel(ym(month)),
          textAlign: TextAlign.center,
          style: Theme.of(context).textTheme.titleMedium,
        ),
      ),
      IconButton(
        tooltip: 'Próximo mês',
        onPressed: () => onChanged(DateTime(month.year, month.month + 1)),
        icon: const Icon(Icons.chevron_right),
      ),
    ],
  );
}

/// Campo de valor em reais: aceita "125,50" ou "125.50".
class AmountField extends StatelessWidget {
  final TextEditingController controller;
  final String label;
  final bool allowZero;
  const AmountField({
    super.key,
    required this.controller,
    this.label = 'Valor (ex.: 125,50)',
    this.allowZero = false,
  });

  @override
  Widget build(BuildContext context) => TextFormField(
    controller: controller,
    keyboardType: const TextInputType.numberWithOptions(decimal: true),
    decoration: InputDecoration(
      labelText: label,
      prefixText: 'R\$ ',
      border: const OutlineInputBorder(),
    ),
    validator: (v) {
      final cents = parseAmountToCents(v ?? '');
      if (cents == null || cents < 0 || (cents == 0 && !allowZero))
        return 'Informe um valor válido';
      if (cents > maxAmountCents) return 'Valor muito alto';
      return null;
    },
  );
}

String centsToInput(int cents) =>
    '${cents ~/ 100},${(cents % 100).toString().padLeft(2, '0')}';

/// Categoria com sugestões das categorias já usadas.
class CategoryField extends StatefulWidget {
  final TextEditingController controller;
  final List<String> suggestions;
  const CategoryField({
    super.key,
    required this.controller,
    required this.suggestions,
  });

  @override
  State<CategoryField> createState() => _CategoryFieldState();
}

class _CategoryFieldState extends State<CategoryField> {
  final _focus = FocusNode();

  @override
  void dispose() {
    _focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => RawAutocomplete<String>(
    textEditingController: widget.controller,
    focusNode: _focus,
    optionsBuilder: (value) {
      final q = value.text.trim().toLowerCase();
      return widget.suggestions.where(
        (s) => s.toLowerCase().contains(q) && s.toLowerCase() != q,
      );
    },
    fieldViewBuilder: (context, ctrl, focus, onSubmit) => TextFormField(
      controller: ctrl,
      focusNode: focus,
      maxLength: 80,
      decoration: const InputDecoration(
        labelText: 'Categoria',
        hintText: 'Ex.: Alimentação',
        border: OutlineInputBorder(),
      ),
      validator: (v) =>
          v == null || v.trim().isEmpty ? 'Informe a categoria' : null,
    ),
    optionsViewBuilder: (context, onSelected, options) => Align(
      alignment: Alignment.topLeft,
      child: Material(
        elevation: 4,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxHeight: 220, maxWidth: 320),
          child: ListView(
            padding: EdgeInsets.zero,
            shrinkWrap: true,
            children: [
              for (final o in options)
                ListTile(
                  dense: true,
                  title: Text(o),
                  onTap: () => onSelected(o),
                ),
            ],
          ),
        ),
      ),
    ),
  );
}

class DateField extends StatelessWidget {
  final String label;
  final DateTime? value;
  final ValueChanged<DateTime> onChanged;
  final VoidCallback? onClear;
  const DateField({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.onClear,
  });

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: OutlinedButton.icon(
          onPressed: () async {
            final picked = await showDatePicker(
              context: context,
              initialDate: value ?? DateTime.now(),
              firstDate: DateTime(2000),
              lastDate: DateTime(2100),
            );
            if (picked != null) onChanged(picked);
          },
          icon: const Icon(Icons.calendar_month),
          label: Text(
            '$label: ${value == null ? '—' : DateFormat('dd/MM/yyyy').format(value!)}',
          ),
        ),
      ),
      if (onClear != null && value != null)
        IconButton(
          tooltip: 'Limpar',
          onPressed: onClear,
          icon: const Icon(Icons.clear),
        ),
    ],
  );
}

/// Escolha opcional de cliente/fornecedor.
class ContactDropdown extends StatelessWidget {
  final List<DbRow> contacts;
  final String? value;
  final ValueChanged<String?> onChanged;
  final String label;
  const ContactDropdown({
    super.key,
    required this.contacts,
    required this.value,
    required this.onChanged,
    this.label = 'Cliente/fornecedor',
  });

  @override
  Widget build(BuildContext context) {
    final ids = contacts.map((c) => c['client_id'] as String).toSet();
    return DropdownButtonFormField<String?>(
      initialValue: ids.contains(value) ? value : null,
      isExpanded: true,
      decoration: InputDecoration(
        labelText: label,
        border: const OutlineInputBorder(),
      ),
      items: [
        const DropdownMenuItem<String?>(value: null, child: Text('Nenhum')),
        for (final c in contacts)
          DropdownMenuItem<String?>(
            value: c['client_id'] as String,
            child: Text(c['name'] as String),
          ),
      ],
      onChanged: onChanged,
    );
  }
}

/// Bloco de valor com rótulo (ex.: "Entradas  R$ 1.200,00").
class StatTile extends StatelessWidget {
  final String label;
  final int cents;
  final Color? valueColor;
  final VoidCallback? onTap;
  const StatTile({
    super.key,
    required this.label,
    required this.cents,
    this.valueColor,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) => Card(
    child: InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(label, style: Theme.of(context).textTheme.bodySmall),
            const SizedBox(height: 6),
            Text(
              formatCents(cents),
              style: TextStyle(
                fontWeight: FontWeight.bold,
                fontSize: 16,
                color: valueColor,
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? subtitle;
  const EmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
  });

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 48, horizontal: 24),
    child: Column(
      children: [
        Icon(icon, size: 48, color: Theme.of(context).colorScheme.outline),
        const SizedBox(height: 12),
        Text(
          title,
          style: Theme.of(context).textTheme.titleMedium,
          textAlign: TextAlign.center,
        ),
        if (subtitle != null) ...[
          const SizedBox(height: 4),
          Text(
            subtitle!,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ],
    ),
  );
}

/// Rótulo de sincronização mostrado nas listas.
String syncLabel(DbRow row) {
  if (row['sync_error'] != null) return 'Recusado pelo servidor';
  return row['sync_status'] == 'synced' ? 'Sincronizado' : 'Pendente';
}

/// Selo de status (em aberto, atrasado, quitada, estoque baixo...).
class StatusChip extends StatelessWidget {
  final String label;
  final Color background;
  final Color foreground;
  const StatusChip({
    super.key,
    required this.label,
    required this.background,
    required this.foreground,
  });

  factory StatusChip.open() => const StatusChip(
    label: 'em aberto',
    background: Color(0xFFFFF4D6),
    foreground: Color(0xFF8A6D00),
  );
  factory StatusChip.overdue() => const StatusChip(
    label: 'atrasado',
    background: Color(0xFFFDECEA),
    foreground: negativeText,
  );
  factory StatusChip.paid(String label) => StatusChip(
    label: label,
    background: const Color(0xFFE3F4E5),
    foreground: positiveText,
  );
  factory StatusChip.pending() => const StatusChip(
    label: 'pendente',
    background: Color(0xFFFFF4D6),
    foreground: Color(0xFF8A6D00),
  );

  @override
  Widget build(BuildContext context) => Chip(
    label: Text(label),
    backgroundColor: background,
    labelStyle: TextStyle(
      color: foreground,
      fontSize: 11,
      fontWeight: FontWeight.w600,
    ),
    side: BorderSide.none,
    visualDensity: VisualDensity.compact,
  );
}

/// Chips de forma de pagamento (A prazo/Pix/Cartão/Dinheiro, ou só as de
/// recebimento com [receiptOnly]). Um toque escolhe; sem complicar a tela.
class PaymentMethodChips extends StatelessWidget {
  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final bool receiptOnly;
  const PaymentMethodChips({
    super.key,
    required this.label,
    required this.value,
    required this.onChanged,
    this.receiptOnly = false,
  });

  @override
  Widget build(BuildContext context) {
    final options = receiptOnly ? receiptPaymentMethods : salePaymentMethods;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          children: [
            for (final m in options)
              ChoiceChip(
                label: Text(m.$2),
                selected: value == m.$1,
                onSelected: (_) => onChanged(m.$1),
              ),
          ],
        ),
      ],
    );
  }
}
