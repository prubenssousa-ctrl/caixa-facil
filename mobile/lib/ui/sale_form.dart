import 'package:flutter/material.dart';
import '../data/installments.dart';
import '../data/payment_method.dart';
import '../data/repo.dart';
import '../money.dart';
import 'widgets.dart';

/// Nova venda parcelada para um cliente.
///
/// Cliente, produto, quantidade, valor total, número de parcelas
/// (atalhos 6x/8x/12x ou livre), data da venda e primeiro vencimento.
/// As parcelas seguintes vencem de mês em mês no mesmo dia.
class SaleForm extends StatefulWidget {
  /// Cliente já escolhido (quando vem da ficha do cliente).
  final DbRow? initialContact;
  const SaleForm({super.key, this.initialContact});

  @override
  State<SaleForm> createState() => _SaleFormState();
}

class _SaleFormState extends State<SaleForm> {
  final formKey = GlobalKey<FormState>();
  final description = TextEditingController();
  final quantity = TextEditingController(text: '1');
  final total = TextEditingController();
  final downPayment = TextEditingController();
  final installments = TextEditingController(text: '12');
  final notes = TextEditingController();
  String? contactId;
  String? productId;
  int? unitCostCents;
  List<DbRow> contacts = [];
  List<DbRow> products = [];
  DateTime soldOn = dateOnly(DateTime.now());
  late DateTime firstDue;
  bool saving = false;

  /// Forma da venda (padrão: a prazo, o crediário da loja) e da entrada.
  String paymentMethod = 'a_prazo';
  String downPaymentMethod = 'pix';

  @override
  void initState() {
    super.initState();
    firstDue = _plusOneMonth(soldOn);
    contactId = widget.initialContact?['client_id'] as String?;
    total.addListener(() {
      if (mounted) setState(() {});
    });
    downPayment.addListener(() {
      if (mounted) setState(() {});
    });
    quantity.addListener(() {
      if (mounted) setState(() {});
    });
    _loadContacts();
    _loadProducts();
  }

  static DateTime _plusOneMonth(DateTime d) {
    final next = DateTime(d.year, d.month + 2, 0).day;
    return DateTime(d.year, d.month + 1, d.day <= next ? d.day : next);
  }

  Future<void> _loadProducts() async {
    final rows = await Repo.instance.products();
    if (mounted) setState(() => products = rows);
  }

  void _pickProduct(String? id) {
    setState(() {
      productId = id;
      if (id == null) {
        unitCostCents = null;
        return;
      }
      final matches = products.where((p) => p['client_id'] == id).toList();
      if (matches.isEmpty) return;
      final product = matches.first;
      description.text = product['name'] as String;
      unitCostCents = product['cost_cents'] as int? ?? 0;
      final qty = int.tryParse(quantity.text.trim()) ?? 1;
      total.text = centsToInput((product['price_cents'] as int? ?? 0) * qty);
    });
  }

  Future<void> _loadContacts() async {
    final rows = await Repo.instance.contacts(kind: 'customer');
    if (mounted) setState(() => contacts = rows);
  }

  @override
  void dispose() {
    for (final c in [
      description,
      quantity,
      total,
      downPayment,
      installments,
      notes,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  int? get _totalCents => parseAmountToCents(total.text);

  /// Entrada paga na hora (opcional): vazio = sem entrada.
  int get _downCents => downPayment.text.trim().isEmpty
      ? 0
      : (parseAmountToCents(downPayment.text) ?? -1);
  int? get _count => int.tryParse(installments.text.trim());

  String? get _preview {
    final cents = _totalCents;
    final count = _count;
    final down = _downCents;
    if (cents == null || cents <= 0) return null;
    if (down < 0) return 'Entrada inválida.';
    if (down > cents) return 'Entrada maior que o valor total da venda.';
    if (down == cents) {
      return 'Entrada de ${formatCents(down)} cobre o total: venda à vista, sem parcelas.';
    }
    if (count == null || count <= 0) return null;
    final remaining = cents - down;
    if (remaining < count) {
      return 'Restante menor que 1 centavo por parcela.';
    }
    final parts = splitInstallments(remaining, count);
    final first = formatCents(parts.first);
    final last = formatCents(parts.last);
    final dates = installmentDueDates(firstDue, count);
    final lastDue =
        '${dates.last.day.toString().padLeft(2, '0')}/${dates.last.month.toString().padLeft(2, '0')}/${dates.last.year}';
    final parcelas = parts.first == parts.last
        ? '$count parcelas de $first · última vence em $lastDue'
        : '$count parcelas de $last a $first (centavos nas primeiras) · última vence em $lastDue';
    return down > 0
        ? 'Entrada de ${formatCents(down)} na hora + $parcelas'
        : parcelas;
  }

  Future<void> _newCustomer() async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final address = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Novo cliente'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Nome',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: phone,
              keyboardType: TextInputType.phone,
              decoration: const InputDecoration(
                labelText: 'Telefone (opcional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: address,
              maxLines: 2,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                labelText: 'Endereço (opcional)',
                hintText: 'Rua, número, bairro, cidade',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancelar'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Salvar'),
          ),
        ],
      ),
    );
    if (ok != true || name.text.trim().isEmpty) return;
    final id = newId();
    await Repo.instance.saveContact({
      'client_id': id,
      'name': name.text.trim(),
      'kind': 'customer',
      'document': '',
      'phone': phone.text.trim(),
      'address': address.text.trim(),
      'email': '',
      'notes': '',
    });
    await _loadContacts();
    if (mounted) setState(() => contactId = id);
  }

  Future<void> _save() async {
    if (!formKey.currentState!.validate()) return;
    if (contactId == null) {
      showMessage(context, 'Escolha o cliente da venda.');
      return;
    }
    final matches = contacts.where((c) => c['client_id'] == contactId).toList();
    final contact = matches.isEmpty ? null : matches.first;
    setState(() => saving = true);
    try {
      await Repo.instance.createSale(
        contactId: contactId!,
        contactName:
            (contact?['name'] as String?) ??
            (widget.initialContact?['name'] as String? ?? ''),
        description: description.text.trim(),
        quantity: int.parse(quantity.text.trim()),
        totalCents: _totalCents!,
        installmentsCount: _count!,
        soldOn: soldOn,
        firstDue: firstDue,
        notes: notes.text.trim(),
        downPaymentCents: _downCents,
        paymentMethod: paymentMethod,
        downPaymentMethod: downPaymentMethod,
        productId: productId,
        costCents: unitCostCents == null
            ? null
            : unitCostCents! * int.parse(quantity.text.trim()),
      );
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() => saving = false);
      showMessage(context, 'Não foi possível salvar a venda.');
    }
  }

  @override
  Widget build(BuildContext context) {
    final preview = _preview;
    return Scaffold(
      appBar: AppBar(title: const Text('Nova venda parcelada')),
      body: Form(
        key: formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue:
                        contacts.any((c) => c['client_id'] == contactId)
                        ? contactId
                        : null,
                    isExpanded: true,
                    decoration: const InputDecoration(
                      labelText: 'Cliente',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final c in contacts)
                        DropdownMenuItem<String>(
                          value: c['client_id'] as String,
                          child: Text(c['name'] as String),
                        ),
                    ],
                    onChanged: (v) => setState(() => contactId = v),
                    validator: (v) => v == null ? 'Escolha o cliente' : null,
                  ),
                ),
                IconButton(
                  tooltip: 'Novo cliente',
                  onPressed: _newCustomer,
                  icon: const Icon(Icons.person_add_alt),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (products.isNotEmpty) ...[
              DropdownButtonFormField<String?>(
                initialValue: products.any((p) => p['client_id'] == productId)
                    ? productId
                    : null,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Produto cadastrado (opcional)',
                  helperText: 'Preenche nome e preço e baixa do estoque',
                  border: OutlineInputBorder(),
                ),
                items: [
                  const DropdownMenuItem<String?>(
                    value: null,
                    child: Text('Digitar produto manualmente'),
                  ),
                  for (final p in products)
                    DropdownMenuItem<String?>(
                      value: p['client_id'] as String,
                      child: Text(
                        '${p['name']} · ${p['stock']} un. · ${formatCents(p['price_cents'] as int? ?? 0)}',
                      ),
                    ),
                ],
                onChanged: _pickProduct,
              ),
              const SizedBox(height: 16),
            ],
            TextFormField(
              controller: description,
              maxLength: 120,
              textCapitalization: TextCapitalization.sentences,
              decoration: const InputDecoration(
                labelText: 'Produto',
                hintText: 'Ex.: Tv 43',
                border: OutlineInputBorder(),
              ),
              validator: (v) =>
                  v == null || v.trim().isEmpty ? 'Informe o produto' : null,
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: quantity,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Quantidade',
                      border: OutlineInputBorder(),
                    ),
                    validator: (v) {
                      final q = int.tryParse((v ?? '').trim());
                      return q == null || q <= 0 ? 'Quantidade inválida' : null;
                    },
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: AmountField(
                    controller: total,
                    label: 'Valor total da venda',
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: downPayment,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'Entrada (paga na hora, opcional)',
                helperText:
                    'Cliente paga agora e só o restante é parcelado. Entra no caixa hoje.',
                prefixText: 'R\$ ',
                border: OutlineInputBorder(),
              ),
              validator: (v) {
                if (v == null || v.trim().isEmpty) return null;
                final cents = parseAmountToCents(v);
                if (cents == null || cents < 0) return 'Entrada inválida';
                final totalCents = _totalCents;
                if (totalCents != null && cents > totalCents) {
                  return 'Entrada maior que o valor total da venda';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            PaymentMethodChips(
              label: 'Forma de pagamento',
              value: paymentMethod,
              onChanged: (v) => setState(() {
                paymentMethod = v;
                // Entrada herda a forma da venda quando ela é recebimento.
                if (isReceiptMethod(v)) downPaymentMethod = v;
              }),
            ),
            if (_downCents > 0) ...[
              const SizedBox(height: 12),
              PaymentMethodChips(
                label: 'Forma da entrada',
                value: downPaymentMethod,
                receiptOnly: true,
                onChanged: (v) => setState(() => downPaymentMethod = v),
              ),
            ],
            const SizedBox(height: 16),
            const Text(
              'Parcelas',
              style: TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                for (final n in const [1, 2, 3, 6, 8, 10, 12])
                  ChoiceChip(
                    label: Text('${n}x'),
                    selected: _count == n,
                    onSelected: (_) => setState(() => installments.text = '$n'),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: installments,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Número de parcelas',
                border: OutlineInputBorder(),
              ),
              onChanged: (_) => setState(() {}),
              validator: (v) {
                final cents = _totalCents;
                // Entrada cobrindo o total: à vista, parcelas não importam.
                if (cents != null && _downCents == cents && cents > 0) {
                  return null;
                }
                final n = int.tryParse((v ?? '').trim());
                if (n == null || n <= 0) return 'Informe as parcelas';
                if (n > 60) return 'Máximo de 60 parcelas';
                if (cents != null && cents - _downCents < n) {
                  return 'Restante menor que 1 centavo por parcela';
                }
                return null;
              },
            ),
            if (preview != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Card(
                  child: ListTile(
                    leading: const Icon(Icons.receipt_long_outlined),
                    title: Text(preview),
                    subtitle: const Text(
                      'Cada parcela vira uma conta a receber e avisa no vencimento.',
                    ),
                  ),
                ),
              ),
            const SizedBox(height: 16),
            DateField(
              label: 'Data da venda',
              value: soldOn,
              onChanged: (d) => setState(() {
                soldOn = d;
                if (firstDue.isBefore(d)) firstDue = _plusOneMonth(d);
              }),
            ),
            const SizedBox(height: 12),
            DateField(
              label: 'Primeiro vencimento',
              value: firstDue,
              onChanged: (d) => setState(() => firstDue = d),
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: notes,
              maxLines: 2,
              decoration: const InputDecoration(
                labelText: 'Observações (opcional)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 20),
            FilledButton(
              onPressed: saving ? null : _save,
              child: Text(saving ? 'Salvando...' : 'Salvar venda'),
            ),
          ],
        ),
      ),
    );
  }
}
