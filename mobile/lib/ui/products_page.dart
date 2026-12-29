import 'package:flutter/material.dart';
import '../data/dashboard.dart';
import '../data/repo.dart';
import '../money.dart';
import 'widgets.dart';

/// Produtos da loja: estoque, custo e preço de venda (modelo das fotos).
class ProductsPage extends StatefulWidget {
  final bool embedded;
  const ProductsPage({super.key, this.embedded = false});
  @override
  State<ProductsPage> createState() => _ProductsPageState();
}

class _ProductsPageState extends State<ProductsPage> {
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
    final data = await Repo.instance.products(search: search);
    if (mounted) setState(() => rows = data);
  }

  void _open([DbRow? existing]) => Navigator.push(
    context,
    MaterialPageRoute(builder: (_) => ProductForm(existing: existing)),
  );

  @override
  Widget build(BuildContext context) {
    final body = ListView(
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
      children: [
        TextField(
          decoration: const InputDecoration(
            prefixIcon: Icon(Icons.search),
            hintText: 'Buscar por nome...',
            border: OutlineInputBorder(),
            isDense: true,
          ),
          onChanged: (v) {
            search = v;
            _load();
          },
        ),
        const SizedBox(height: 8),
        if (rows.isEmpty)
          const EmptyState(
            icon: Icons.inventory_2_outlined,
            title: 'Nenhum produto cadastrado',
            subtitle: 'Toque em "+" para cadastrar com custo, preço e estoque.',
          ),
        for (final p in rows) _ProductTile(product: p, onTap: () => _open(p)),
      ],
    );
    return Scaffold(
      appBar: widget.embedded ? null : AppBar(title: const Text('Produtos')),
      floatingActionButton: FloatingActionButton(
        onPressed: () => _open(),
        tooltip: 'Novo produto',
        child: const Icon(Icons.add),
      ),
      body: body,
    );
  }
}

class _ProductTile extends StatelessWidget {
  final DbRow product;
  final VoidCallback onTap;
  const _ProductTile({required this.product, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final stock = product['stock'] as int? ?? 0;
    final minStock = product['min_stock'] as int? ?? 5;
    final low = isLowStock(stock, minStock: minStock);
    return Card(
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          backgroundColor: low
              ? const Color(0xFFFDECEA)
              : const Color(0xFFE3F4E5),
          child: Text(
            '$stock',
            style: TextStyle(
              fontWeight: FontWeight.bold,
              color: low ? negativeText : positiveText,
            ),
          ),
        ),
        title: Text(product['name'] as String),
        subtitle: Text(
          'custo ${formatCents(product['cost_cents'] as int? ?? 0)} · venda ${formatCents(product['price_cents'] as int? ?? 0)}',
        ),
        trailing: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              '$stock un.',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            if (low)
              const Chip(
                label: Text('estoque baixo'),
                backgroundColor: Color(0xFFFDECEA),
                labelStyle: TextStyle(
                  color: negativeText,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                ),
                side: BorderSide.none,
                visualDensity: VisualDensity.compact,
              ),
          ],
        ),
      ),
    );
  }
}

class ProductForm extends StatefulWidget {
  final DbRow? existing;
  const ProductForm({super.key, this.existing});
  @override
  State<ProductForm> createState() => _ProductFormState();
}

class _ProductFormState extends State<ProductForm> {
  final formKey = GlobalKey<FormState>();
  final name = TextEditingController();
  final cost = TextEditingController();
  final price = TextEditingController();
  final stock = TextEditingController(text: '0');
  final minStock = TextEditingController(text: '5');
  bool saving = false;

  bool get editing => widget.existing != null;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    if (e != null) {
      name.text = e['name'] as String;
      cost.text = centsToInput(e['cost_cents'] as int? ?? 0);
      price.text = centsToInput(e['price_cents'] as int? ?? 0);
      stock.text = '${e['stock'] as int? ?? 0}';
      minStock.text = '${e['min_stock'] as int? ?? 5}';
    }
  }

  @override
  void dispose() {
    for (final c in [name, cost, price, stock, minStock]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!formKey.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      await Repo.instance.saveProduct({
        'client_id': widget.existing?['client_id'] ?? newId(),
        'name': name.text.trim(),
        'cost_cents': parseAmountToCents(cost.text) ?? 0,
        'price_cents': parseAmountToCents(price.text) ?? 0,
        'stock': int.tryParse(stock.text.trim()) ?? 0,
        'min_stock': int.tryParse(minStock.text.trim()) ?? 5,
        'notes': widget.existing?['notes'] ?? '',
      });
      if (mounted) Navigator.pop(context, true);
    } catch (_) {
      if (!mounted) return;
      setState(() => saving = false);
      showMessage(context, 'Não foi possível salvar o produto.');
    }
  }

  Future<void> _delete() async {
    if (!await confirm(
      context,
      'Excluir produto?',
      'Ele sai da lista e das próximas vendas. Vendas já feitas continuam.',
    )) {
      return;
    }
    await Repo.instance.deleteProduct(widget.existing!['client_id'] as String);
    if (mounted) Navigator.pop(context, true);
  }

  String? _intValidator(String? v, {bool allowZero = true}) {
    final n = int.tryParse((v ?? '').trim());
    if (n == null || n < 0 || (!allowZero && n == 0)) return 'Número inválido';
    return null;
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(editing ? 'Editar produto' : 'Novo produto'),
      actions: [
        if (editing)
          IconButton(
            tooltip: 'Excluir',
            onPressed: _delete,
            icon: const Icon(Icons.delete_outline),
          ),
      ],
    ),
    body: Form(
      key: formKey,
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          TextFormField(
            controller: name,
            maxLength: 120,
            textCapitalization: TextCapitalization.sentences,
            decoration: const InputDecoration(
              labelText: 'Nome do produto',
              border: OutlineInputBorder(),
            ),
            validator: (v) =>
                v == null || v.trim().isEmpty ? 'Informe o nome' : null,
          ),
          const SizedBox(height: 4),
          Row(
            children: [
              Expanded(
                child: AmountField(
                  controller: cost,
                  label: 'Custo (unidade)',
                  allowZero: true,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: AmountField(
                  controller: price,
                  label: 'Preço de venda',
                  allowZero: true,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: stock,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Estoque (unidades)',
                    border: OutlineInputBorder(),
                  ),
                  validator: _intValidator,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: TextFormField(
                  controller: minStock,
                  keyboardType: TextInputType.number,
                  decoration: const InputDecoration(
                    labelText: 'Avisar estoque baixo até',
                    border: OutlineInputBorder(),
                  ),
                  validator: _intValidator,
                ),
              ),
            ],
          ),
          const SizedBox(height: 20),
          FilledButton(
            onPressed: saving ? null : _save,
            child: Text(saving ? 'Salvando...' : 'Salvar produto'),
          ),
        ],
      ),
    ),
  );
}
