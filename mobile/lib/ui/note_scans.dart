import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:share_plus/share_plus.dart';

import '../data/note_parser.dart';
import '../data/note_scans.dart';
import '../data/payment_method.dart';
import '../data/repo.dart';
import '../money.dart';
import 'widgets.dart';

/// Seção "Notas digitalizadas" (ficha do cliente ou detalhe da venda).
/// Digitalizar lê a nota com OCR e abre a conferência para lançar as
/// informações no sistema; a imagem fica como anexo.

/// Fluxo de digitalizar nota a partir de qualquer tela (Clientes, Vendas,
/// Mais, ficha ou detalhe). Sem cliente selecionado, o OCR extrai o cliente
/// da nota e a conferência cria cliente/venda ao confirmar.
Future<void> startNoteScan(
  BuildContext context, {
  String? contactId,
  String? saleId,
  String? contactName,
}) async {
  final source = await showModalBottomSheet<ImageSource>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.document_scanner_outlined),
            title: const Text('Digitalizar com a câmera'),
            subtitle: const Text('Fotografe a nota de venda do cliente'),
            onTap: () => Navigator.pop(ctx, ImageSource.camera),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Importar da galeria'),
            onTap: () => Navigator.pop(ctx, ImageSource.gallery),
          ),
        ],
      ),
    ),
  );
  if (source == null || !context.mounted) return;
  final picked = await ImagePicker().pickImage(
    source: source,
    maxWidth: 2200,
    imageQuality: 92,
  );
  if (picked == null || !context.mounted) return;
  final bytes = await picked.readAsBytes();
  if (!context.mounted) return;
  showMessage(context, 'Lendo a nota...');
  var text = '';
  final recognizer = TextRecognizer(script: TextRecognitionScript.latin);
  try {
    final result = await recognizer.processImage(
      InputImage.fromFilePath(picked.path),
    );
    text = result.text;
  } catch (_) {
    text = '';
  } finally {
    await recognizer.close();
  }
  if (!context.mounted) return;
  await Navigator.push(
    context,
    MaterialPageRoute(
      builder: (_) => NoteReviewPage(
        parsed: parseNoteText(text),
        imageBytes: bytes,
        contactId: contactId,
        saleId: saleId,
        contactName: contactName,
      ),
    ),
  );
}

/// Botão grande e visível de digitalizar nota, para o topo das abas.
class ScanNoteButton extends StatelessWidget {
  const ScanNoteButton({super.key});
  @override
  Widget build(BuildContext context) => SizedBox(
    width: double.infinity,
    child: FilledButton.icon(
      onPressed: () => startNoteScan(context),
      icon: const Icon(Icons.document_scanner_outlined),
      label: const Text('Digitalizar nota de venda'),
      style: FilledButton.styleFrom(
        padding: const EdgeInsets.symmetric(vertical: 14),
      ),
    ),
  );
}

class NoteScansSection extends StatefulWidget {
  final String? contactId;
  final String? saleId;
  final String? contactName;
  const NoteScansSection({
    super.key,
    this.contactId,
    this.saleId,
    this.contactName,
  });

  @override
  State<NoteScansSection> createState() => _NoteScansSectionState();
}

class _NoteScansSectionState extends State<NoteScansSection> {
  List<DbRow> scans = [];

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
    final data = widget.saleId != null
        ? await NoteScans.instance.ofSale(widget.saleId!)
        : await NoteScans.instance.ofContact(widget.contactId!);
    if (mounted) setState(() => scans = data);
  }

  Future<void> _scan() => startNoteScan(
    context,
    contactId: widget.contactId,
    saleId: widget.saleId,
    contactName: widget.contactName,
  );

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 16),
        Row(
          children: [
            Expanded(
              child: Text(
                'Notas digitalizadas',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ),
            FilledButton.tonalIcon(
              onPressed: _scan,
              icon: const Icon(Icons.document_scanner_outlined),
              label: const Text('Digitalizar nota'),
            ),
          ],
        ),
        if (scans.isEmpty)
          const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'Nenhuma nota ainda. Digitalize a nota do cliente: o app lê as informações e você confere antes de lançar.',
            ),
          ),
        for (final s in scans) _ScanTile(scan: s),
      ],
    );
  }
}

class _ScanTile extends StatelessWidget {
  final DbRow scan;
  const _ScanTile({required this.scan});

  @override
  Widget build(BuildContext context) {
    final title = (scan['title'] as String?) ?? '';
    return Card(
      child: ListTile(
        leading: FutureBuilder<File>(
          future: NoteScans.instance.fileFor(scan['file_name'] as String),
          builder: (ctx, snap) {
            final file = snap.data;
            if (file == null || !file.existsSync()) {
              return const Icon(Icons.image_not_supported_outlined, size: 40);
            }
            return ClipRRect(
              borderRadius: BorderRadius.circular(6),
              child: Image.file(file, width: 48, height: 48, fit: BoxFit.cover),
            );
          },
        ),
        title: Text(title.isEmpty ? 'Nota de venda' : title),
        subtitle: Text(
          'digitalizada em ${formatDate((scan['created_at'] as String?)?.substring(0, 10))}',
        ),
        trailing: PopupMenuButton<String>(
          onSelected: (v) async {
            final file = await NoteScans.instance.fileFor(
              scan['file_name'] as String,
            );
            if (v == 'share' && await file.exists()) {
              await SharePlus.instance.share(
                ShareParams(files: [XFile(file.path)]),
              );
            } else if (v == 'delete') {
              if (!context.mounted) return;
              if (await confirm(
                context,
                'Excluir nota digitalizada?',
                'A imagem e o registro da nota serão excluídos. A venda e as parcelas continuam no sistema.',
              )) {
                await NoteScans.instance.delete(scan);
              }
            }
          },
          itemBuilder: (_) => const [
            PopupMenuItem(value: 'share', child: Text('Compartilhar imagem')),
            PopupMenuItem(value: 'delete', child: Text('Excluir nota')),
          ],
        ),
        onTap: () async {
          final file = await NoteScans.instance.fileFor(
            scan['file_name'] as String,
          );
          if (!context.mounted) return;
          if (!await file.exists()) {
            showMessage(
              context,
              'Imagem não está neste aparelho (só os dados sincronizaram).',
            );
            return;
          }
          if (!context.mounted) return;
          await Navigator.push(
            context,
            MaterialPageRoute(builder: (_) => _ScanViewPage(file: file)),
          );
        },
      ),
    );
  }
}

class _ScanViewPage extends StatelessWidget {
  final File file;
  const _ScanViewPage({required this.file});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: const Text('Nota digitalizada'),
      actions: [
        IconButton(
          tooltip: 'Compartilhar',
          icon: const Icon(Icons.share_outlined),
          onPressed: () =>
              SharePlus.instance.share(ShareParams(files: [XFile(file.path)])),
        ),
      ],
    ),
    body: InteractiveViewer(
      minScale: 0.5,
      maxScale: 5,
      child: Center(child: Image.file(file)),
    ),
  );
}

/// Conferência obrigatória: campos lidos pelo OCR, editáveis, com os não
/// reconhecidos destacados. Só ao confirmar lança cliente/venda/parcelas.
class NoteReviewPage extends StatefulWidget {
  final ParsedNote parsed;
  final Uint8List imageBytes;
  final String? contactId;
  final String? saleId;
  final String? contactName;
  const NoteReviewPage({
    super.key,
    required this.parsed,
    required this.imageBytes,
    this.contactId,
    this.saleId,
    this.contactName,
  });

  @override
  State<NoteReviewPage> createState() => _NoteReviewPageState();
}

class _NoteReviewPageState extends State<NoteReviewPage> {
  final _formKey = GlobalKey<FormState>();
  late final customer = TextEditingController(
    text: widget.parsed.customerName ?? widget.contactName ?? '',
  );
  late final phone = TextEditingController(text: widget.parsed.phone ?? '');
  late final address = TextEditingController(text: widget.parsed.address ?? '');
  late final product = TextEditingController(text: widget.parsed.product ?? '');
  late final quantity = TextEditingController(
    text: '${widget.parsed.quantity ?? 1}',
  );
  late final total = TextEditingController(
    text: widget.parsed.totalCents == null
        ? ''
        : centsToInput(widget.parsed.totalCents!),
  );
  late final downPayment = TextEditingController(
    text: widget.parsed.downPaymentCents == null
        ? ''
        : centsToInput(widget.parsed.downPaymentCents!),
  );
  late final installments = TextEditingController(
    text: widget.parsed.installmentsCount == null
        ? ''
        : '${widget.parsed.installmentsCount}',
  );
  late DateTime soldOn = widget.parsed.soldOn ?? DateTime.now();
  late DateTime firstDue =
      widget.parsed.firstDue ??
      DateTime(soldOn.year, soldOn.month + 1, soldOn.day);
  bool enhance = true;
  bool saving = false;

  /// Forma de pagamento escolhida na conferência (a nota nem sempre diz).
  String paymentMethod = 'a_prazo';
  String downPaymentMethod = 'pix';
  DbRow? existingCustomer;
  bool useExisting = true;

  @override
  void initState() {
    super.initState();
    downPayment.addListener(() {
      if (mounted) setState(() {});
    });
    _findExisting();
  }

  Future<void> _findExisting() async {
    if (widget.contactId != null) return;
    final name = customer.text.trim();
    if (name.isEmpty) return;
    final all = await Repo.instance.customersWithSales();
    for (final c in all) {
      if (namesSimilar(name, c['name'] as String)) {
        if (mounted) setState(() => existingCustomer = c);
        return;
      }
    }
  }

  InputDecoration _dec(String label, bool recognized) => InputDecoration(
    labelText: label,
    border: const OutlineInputBorder(),
    helperText: recognized
        ? 'lido da nota — confira'
        : 'não reconhecido — preencha',
    helperStyle: TextStyle(color: recognized ? null : negativeText),
  );

  Future<void> _confirm() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => saving = true);
    try {
      final totalCents = parseAmountToCents(total.text) ?? 0;
      final downCents = downPayment.text.trim().isEmpty
          ? 0
          : (parseAmountToCents(downPayment.text) ?? 0);
      final count = int.tryParse(installments.text.trim()) ?? 0;

      String contactId;
      if (widget.contactId != null) {
        contactId = widget.contactId!;
      } else if (existingCustomer != null && useExisting) {
        contactId = existingCustomer!['client_id'] as String;
      } else {
        contactId = newId();
        await Repo.instance.saveContact({
          'client_id': contactId,
          'name': customer.text.trim(),
          'kind': 'customer',
          'phone': phone.text.trim(),
          'address': address.text.trim(),
        });
      }

      // Produto cadastrado com nome parecido: baixa o estoque.
      String? productId;
      int? costCents;
      final qty = int.tryParse(quantity.text.trim()) ?? 1;
      for (final p in await Repo.instance.products()) {
        if (namesSimilar(product.text.trim(), p['name'] as String)) {
          productId = p['client_id'] as String;
          costCents = (p['cost_cents'] as int? ?? 0) * qty;
          break;
        }
      }

      final saleId =
          widget.saleId ??
          await Repo.instance.createSale(
            contactId: contactId,
            contactName: customer.text.trim(),
            description: product.text.trim(),
            quantity: qty,
            totalCents: totalCents,
            installmentsCount: count,
            soldOn: soldOn,
            firstDue: firstDue,
            notes: 'Lançado a partir de nota digitalizada (OCR conferido).',
            productId: productId,
            costCents: costCents,
            downPaymentCents: downCents,
            paymentMethod: paymentMethod,
            downPaymentMethod: downPaymentMethod,
          );

      final bytes = enhance
          ? NoteScans.enhance(widget.imageBytes)
          : widget.imageBytes;
      await NoteScans.instance.add(
        contactId: contactId,
        saleId: saleId,
        imageBytes: bytes,
        title: product.text.trim(),
      );
      if (mounted) {
        showMessage(context, 'Nota lançada no sistema com sucesso.');
        Navigator.pop(context, true);
      }
    } catch (e) {
      if (mounted) {
        setState(() => saving = false);
        showMessage(context, 'Não foi possível lançar: $e');
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.parsed;
    return Scaffold(
      appBar: AppBar(title: const Text('Confira a nota lida')),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 32),
          children: [
            if (p.missing.isNotEmpty)
              Card(
                color: const Color(0xFFFFF4D6),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Text(
                    'O leitor não reconheceu: ${p.missing.join(', ')}. Preencha abaixo antes de lançar.',
                  ),
                ),
              ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(
                widget.imageBytes,
                height: 220,
                fit: BoxFit.cover,
              ),
            ),
            SwitchListTile(
              title: const Text('Realçar imagem guardada'),
              subtitle: const Text(
                'Preto e branco com contraste, para ler melhor',
              ),
              value: enhance,
              onChanged: (v) => setState(() => enhance = v),
            ),
            const SizedBox(height: 8),
            TextFormField(
              controller: customer,
              decoration: _dec(
                'Cliente',
                p.customerName != null || widget.contactName != null,
              ),
              validator: (v) => (v == null || v.trim().length < 3)
                  ? 'Informe o cliente'
                  : null,
            ),
            if (existingCustomer != null && widget.contactId == null)
              SwitchListTile(
                title: Text(
                  'Usar cliente já cadastrado: ${existingCustomer!['name']}',
                ),
                subtitle: const Text('Desligue para cadastrar um cliente novo'),
                value: useExisting,
                onChanged: (v) => setState(() => useExisting = v),
              ),
            const SizedBox(height: 12),
            TextFormField(
              controller: phone,
              decoration: _dec('Telefone', p.phone != null),
              keyboardType: TextInputType.phone,
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: address,
              decoration: _dec('Endereço', p.address != null),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: product,
              decoration: _dec('Produto', p.product != null),
              validator: (v) =>
                  (v == null || v.trim().isEmpty) ? 'Informe o produto' : null,
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                Expanded(
                  child: TextFormField(
                    controller: quantity,
                    decoration: _dec('Quantidade', p.quantity != null),
                    keyboardType: TextInputType.number,
                    validator: (v) => (int.tryParse(v ?? '') ?? 0) < 1
                        ? 'Quantidade inválida'
                        : null,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextFormField(
                    controller: installments,
                    decoration: _dec(
                      'Parcelas (0 = à vista)',
                      p.installmentsCount != null,
                    ),
                    keyboardType: TextInputType.number,
                    validator: (v) {
                      final n = int.tryParse(v ?? '');
                      return (n == null || n < 0 || n > 60)
                          ? 'Informe as parcelas'
                          : null;
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            AmountField(controller: total, label: 'Valor total da venda'),
            const SizedBox(height: 12),
            AmountField(
              controller: downPayment,
              label: 'Entrada paga na hora (se houver)',
              allowZero: true,
            ),
            const SizedBox(height: 12),
            PaymentMethodChips(
              label: 'Forma de pagamento',
              value: paymentMethod,
              onChanged: (v) => setState(() {
                paymentMethod = v;
                if (isReceiptMethod(v)) downPaymentMethod = v;
              }),
            ),
            if ((parseAmountToCents(downPayment.text) ?? 0) > 0) ...[
              const SizedBox(height: 12),
              PaymentMethodChips(
                label: 'Forma da entrada',
                value: downPaymentMethod,
                receiptOnly: true,
                onChanged: (v) => setState(() => downPaymentMethod = v),
              ),
            ],
            const SizedBox(height: 12),
            DateField(
              label: 'Data da venda',
              value: soldOn,
              onChanged: (d) => setState(() => soldOn = d),
            ),
            DateField(
              label: 'Vencimento da 1ª parcela',
              value: firstDue,
              onChanged: (d) => setState(() => firstDue = d),
            ),
            if (p.rawText.trim().isNotEmpty) ...[
              const SizedBox(height: 12),
              ExpansionTile(
                title: const Text('Texto lido da nota'),
                children: [
                  Padding(
                    padding: const EdgeInsets.all(12),
                    child: SelectableText(p.rawText),
                  ),
                ],
              ),
            ],
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: saving ? null : _confirm,
              icon: const Icon(Icons.check),
              label: Text(
                saving ? 'Lançando...' : 'Confirmar e lançar no sistema',
              ),
            ),
            const Padding(
              padding: EdgeInsets.only(top: 8),
              child: Text(
                'Nada é lançado sem você confirmar. As parcelas viram contas a receber e a entrada entra no caixa.',
                textAlign: TextAlign.center,
              ),
            ),
          ],
        ),
      ),
    );
  }
}
