/// Parser do texto lido por OCR numa nota de venda (puro e testável).
///
/// Extrai o que der — cliente, produto, quantidade, total, entrada,
/// parcelas e datas — sem inventar: campo não reconhecido fica nulo e a
/// tela de conferência destaca para o Pedro preencher. Nada é lançado
/// no sistema sem ele conferir e confirmar.
class ParsedNote {
  final String? customerName;
  final String? phone;
  final String? address;
  final String? product;
  final int? quantity;
  final int? totalCents;
  final int? downPaymentCents;
  final int? installmentsCount;
  final int? installmentCents;
  final DateTime? soldOn;
  final DateTime? firstDue;
  final String rawText;

  const ParsedNote({
    this.customerName,
    this.phone,
    this.address,
    this.product,
    this.quantity,
    this.totalCents,
    this.downPaymentCents,
    this.installmentsCount,
    this.installmentCents,
    this.soldOn,
    this.firstDue,
    required this.rawText,
  });

  /// Campos importantes que o OCR não reconheceu (para destacar na tela).
  List<String> get missing => [
        if (customerName == null) 'cliente',
        if (product == null) 'produto',
        if (totalCents == null) 'valor total',
        if (installmentsCount == null) 'número de parcelas',
      ];
}

String _norm(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r'[áàâãä]'), 'a')
    .replaceAll(RegExp(r'[éèêë]'), 'e')
    .replaceAll(RegExp(r'[íìîï]'), 'i')
    .replaceAll(RegExp(r'[óòôõö]'), 'o')
    .replaceAll(RegExp(r'[úùûü]'), 'u')
    .replaceAll('ç', 'c');

/// "1.234,56" / "1234,56" / "1.234" / "850" -> centavos. Null se inválido.
int? moneyToCents(String raw) {
  var s = raw.replaceAll(RegExp(r'[^0-9.,]'), '');
  if (s.isEmpty) return null;
  if (s.contains(',')) {
    s = s.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(s)) {
    s = s.replaceAll('.', '');
  }
  final v = double.tryParse(s);
  if (v == null || v <= 0) return null;
  return (v * 100).round();
}

final _moneyRe = RegExp(r'(?:R\$\s*)?(\d{1,3}(?:\.\d{3})*(?:,\d{2})|\d+(?:,\d{2})?)');
final _dateRe = RegExp(r'(\d{1,2})[/\-.](\d{1,2})[/\-.](\d{2,4})');

DateTime? _parseDate(String s) {
  final m = _dateRe.firstMatch(s);
  if (m == null) return null;
  var year = int.parse(m.group(3)!);
  if (year < 100) year += 2000;
  final d = DateTime(year, int.parse(m.group(2)!), int.parse(m.group(1)!));
  // Rejeita datas impossíveis que o DateTime "corrigiria" (ex.: 31/02).
  if (d.day != int.parse(m.group(1)!) || d.month != int.parse(m.group(2)!)) {
    return null;
  }
  return d;
}

int? _moneyAfter(String line) {
  final matches = _moneyRe.allMatches(line).toList();
  if (matches.isEmpty) return null;
  return moneyToCents(matches.last.group(1)!);
}

ParsedNote parseNoteText(String text) {
  final lines = text
      .split('\n')
      .map((l) => l.trim())
      .where((l) => l.isNotEmpty)
      .toList();

  String? customer, phone, address, product;
  int? quantity, total, downPayment, installments, installmentValue;
  DateTime? soldOn, firstDue;

  for (var i = 0; i < lines.length; i++) {
    final line = lines[i];
    final n = _norm(line);

    String? valueAfterLabel(List<String> labels) {
      for (final label in labels) {
        final idx = n.indexOf(label);
        if (idx >= 0) {
          final rest = line.substring(idx + label.length).replaceFirst(RegExp(r'^[\s:\-]+'), '').trim();
          if (rest.isNotEmpty) return rest;
          if (i + 1 < lines.length) return lines[i + 1];
        }
      }
      return null;
    }

    customer ??= valueAfterLabel(['cliente', 'comprador', 'nome']);
    if (customer != null && RegExp(r'^\d+$').hasMatch(customer)) customer = null;
    address ??= valueAfterLabel(['endereco', 'rua']);
    product ??= valueAfterLabel(['produto', 'mercadoria', 'descricao', 'item']);

    if (phone == null) {
      final m = RegExp(r'\(?\d{2}\)?\s?9?\d{4}[- ]?\d{4}').firstMatch(line);
      if (m != null && (n.contains('tel') || n.contains('fone') || n.contains('cel') || n.contains('whats'))) {
        phone = m.group(0);
      }
    }

    if (quantity == null) {
      final m = RegExp(r'(?:qtd|quantidade|quant)\D{0,3}(\d{1,3})').firstMatch(n) ??
          RegExp(r'^(\d{1,3})\s*[xX]\s+\D').firstMatch(line);
      if (m != null) quantity = int.tryParse(m.group(1)!);
    }

    // Parcelas: "12x de R$ 150,00", "em 12 parcelas", "12 parcelas de 150"
    if (installments == null) {
      final m = RegExp(r'(\d{1,2})\s*[xX]\s*(?:de\s*)?(?:R\$\s*)?([\d.,]+)?').firstMatch(line) ??
          RegExp(r'(\d{1,2})\s*parcelas?(?:\s*de\s*(?:R\$\s*)?([\d.,]+))?').firstMatch(n);
      if (m != null) {
        final count = int.tryParse(m.group(1)!);
        // "1x Sofá" é quantidade do produto, não parcela: 1x só conta
        // como parcela se vier valor junto ("1x de R$ 500").
        if (count != null && count >= 1 && count <= 60 &&
            (count > 1 || m.group(2) != null)) {
          installments = count;
          if (m.group(2) != null) installmentValue = moneyToCents(m.group(2)!);
        }
      }
    }

    if (downPayment == null &&
        (n.contains('entrada') || n.contains('sinal') || n.contains('a vista') && n.contains('pag'))) {
      downPayment = _moneyAfter(line);
    }

    if (total == null &&
        (n.contains('total') || n.contains('valor da venda') || n.contains('valor total'))) {
      total = _moneyAfter(line);
    }

    if (soldOn == null &&
        (n.contains('data') && !n.contains('venc')) || n.contains('venda em') || n.contains('emitid')) {
      soldOn = _parseDate(line);
    }
    if (firstDue == null &&
        (n.contains('vencimento') || n.contains('primeira parcela') || n.contains('1a parcela') || n.contains('1ª parcela'))) {
      firstDue = _parseDate(line);
    }
  }

  // Sem rótulo de total: maior valor monetário da nota costuma ser o total,
  // desde que não seja o valor da parcela nem a entrada.
  if (total == null) {
    int? biggest;
    for (final line in lines) {
      for (final m in _moneyRe.allMatches(line)) {
        if (!line.contains('R\$') && !m.group(1)!.contains(',')) continue;
        // Número de parcelas/quantidade ("10x de...") não é valor.
        final after = line.substring(m.end).trimLeft();
        if (after.startsWith('x') || after.startsWith('X')) continue;
        if (!m.group(1)!.contains(',') &&
            !line.substring(0, m.start).trimRight().endsWith('R\$')) {
          continue;
        }
        final cents = moneyToCents(m.group(1)!);
        if (cents == null) continue;
        if (cents == installmentValue || cents == downPayment) continue;
        if (biggest == null || cents > biggest) biggest = cents;
      }
    }
    total = biggest;
  }

  // Total a partir de parcelas: 12x de 150 (+ entrada) quando não há total.
  if (total == null && installments != null && installmentValue != null) {
    total = installments * installmentValue + (downPayment ?? 0);
  }
  // Parcelas a partir de total/entrada/valor da parcela.
  if (installments == null && total != null && installmentValue != null && installmentValue > 0) {
    final rest = total - (downPayment ?? 0);
    if (rest > 0) installments = (rest / installmentValue).round();
  }

  // Produto sem rótulo: linha com "Nx <texto>" (ex.: "1x Sofá 3 lugares").
  if (product == null) {
    for (final line in lines) {
      final m = RegExp(r'^\d{1,3}\s*[xX]\s+(.+)$').firstMatch(line);
      if (m != null && m.group(1)!.trim().length >= 3) {
        product = m.group(1)!.trim();
        break;
      }
    }
  }
  if (product != null) {
    // Remove valor colado no fim da linha do produto.
    product = product.replaceAll(RegExp(r'\s*R\$\s*[\d.,]+\s*$'), '').trim();
    if (product.isEmpty) product = null;
  }
  if (customer != null) {
    customer = customer.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (customer.length < 3) customer = null;
  }

  return ParsedNote(
    customerName: customer,
    phone: phone,
    address: address,
    product: product,
    quantity: quantity ?? 1,
    totalCents: total,
    downPaymentCents: downPayment,
    installmentsCount: installments,
    installmentCents: installmentValue,
    soldOn: soldOn,
    firstDue: firstDue,
    rawText: text,
  );
}

/// Semelhança simples de nomes para oferecer o cliente já cadastrado
/// em vez de duplicar (comparação sem acento/caixa, por palavras).
bool namesSimilar(String a, String b) {
  final wa = _norm(a).split(RegExp(r'\s+')).where((w) => w.length > 2).toSet();
  final wb = _norm(b).split(RegExp(r'\s+')).where((w) => w.length > 2).toSet();
  if (wa.isEmpty || wb.isEmpty) return false;
  final common = wa.intersection(wb).length;
  return common >= 2 || (common == 1 && (wa.length == 1 || wb.length == 1));
}
