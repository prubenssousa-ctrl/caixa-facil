import 'package:intl/intl.dart';

/// Valores em dinheiro são sempre guardados em CENTAVOS (int), nunca em double,
/// para evitar erros de arredondamento.
final NumberFormat _brl = NumberFormat.currency(locale: 'pt_BR', symbol: 'R\$');

/// Maior valor aceito pelo servidor (DecimalField max_digits=14, decimal_places=2).
const int maxAmountCents = 99999999999999;

String formatCents(int cents) => _brl.format(cents / 100);

/// "12550" -> "125.50" (formato que a API espera, sem passar por double).
String centsToDecimalString(int cents) =>
    '${cents ~/ 100}.${(cents % 100).toString().padLeft(2, '0')}';

/// "125.50" (formato da API) -> 12550. Estrito: sem separador de milhar nem vírgula.
int? decimalStringToCents(String value) {
  final m = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$').firstMatch(value.trim());
  if (m == null) return null;
  return int.parse(m.group(1)!) * 100 + int.parse((m.group(2) ?? '').padRight(2, '0'));
}

/// Converte o texto digitado em centavos. Aceita vírgula OU ponto como decimal:
/// "125,50", "125.50", "1.250,00", "1,250.00", "1250", "R$ 7,5".
/// Regra: o ÚLTIMO separador seguido de 1 ou 2 dígitos é o decimal; os demais
/// são separadores de milhar ("1.250" = mil duzentos e cinquenta).
/// Retorna null se o texto não for um valor válido.
int? parseAmountToCents(String input) {
  final s = input.replaceAll(RegExp(r'[R$\s]'), '');
  if (s.isEmpty || !RegExp(r'^[0-9.,]+$').hasMatch(s)) return null;

  var intPart = s;
  var decPart = '';
  final lastSep = s.lastIndexOf(RegExp(r'[.,]'));
  if (lastSep >= 0) {
    final after = s.substring(lastSep + 1);
    if (after.length <= 2) {
      intPart = s.substring(0, lastSep);
      decPart = after;
    }
  }
  intPart = intPart.replaceAll(RegExp(r'[.,]'), '');
  if (intPart.isEmpty && decPart.isEmpty) return null;
  if (intPart.length > 12) return null; // evita estouro e respeita o limite do servidor

  final reais = int.tryParse(intPart.isEmpty ? '0' : intPart);
  if (reais == null) return null;
  final cents = int.parse(decPart.padRight(2, '0'));
  return reais * 100 + cents;
}
