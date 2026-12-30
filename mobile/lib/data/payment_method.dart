/// Formas de pagamento (pedido do Pedro em 30/12/2026): cartão, Pix ou
/// a prazo — e dinheiro, que a loja também recebe.
///
/// A forma fica em três lugares, sem complicar a tela:
/// - na venda (como a compra foi combinada: a prazo, Pix, cartão...);
/// - na entrada (como o cliente pagou na hora);
/// - em cada parcela, registrada ao receber (check de pago), com padrão
///   herdado da venda.
/// Vendas antigas ficam com forma vazia ('' = não informada), sem inventar.
library;

/// Formas da venda, na ordem dos chips: (valor gravado, rótulo).
const salePaymentMethods = <(String, String)>[
  ('a_prazo', 'A prazo'),
  ('pix', 'Pix'),
  ('cartao', 'Cartão'),
  ('dinheiro', 'Dinheiro'),
];

/// Formas de recebimento (entrada e parcela paga): "a prazo" não é
/// recebimento, então não entra aqui.
const receiptPaymentMethods = <(String, String)>[
  ('pix', 'Pix'),
  ('cartao', 'Cartão'),
  ('dinheiro', 'Dinheiro'),
];

bool isReceiptMethod(String? method) =>
    receiptPaymentMethods.any((m) => m.$1 == method);

bool isSaleMethod(String? method) =>
    salePaymentMethods.any((m) => m.$1 == method);

/// Rótulo para mostrar na tela; ''/desconhecida vira '' (não mostra nada).
String paymentMethodLabel(String? method) {
  for (final m in salePaymentMethods) {
    if (m.$1 == method) return m.$2;
  }
  return '';
}

/// Padrão ao receber entrada/parcela: herda a forma da venda quando ela é
/// um recebimento (Pix/cartão/dinheiro); venda a prazo ou antiga cai no
/// Pix, que é o recebimento mais comum — dá para trocar no diálogo.
String defaultReceiptMethod(String? saleMethod) =>
    isReceiptMethod(saleMethod) ? saleMethod! : 'pix';
