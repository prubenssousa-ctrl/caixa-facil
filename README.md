# Caixa Fácil

Sistema de crediário para loja de móveis, feito para não perder nenhuma informação: clientes, vendas parceladas, parcelas e vencimentos, produtos e estoque, caixa, cobrança e backup.

Versão atual do app: **1.7.0**.

## Novidade da 1.7.0 — forma de pagamento

- Forma de pagamento na venda: **Pix, Cartão, A prazo ou Dinheiro**.
- Forma da entrada (quando há entrada paga na compra) e forma de cada parcela ao receber ("Recebeu como?"), herdando a forma da venda.
- A forma aparece no detalhe da venda, na ficha do cliente, na lista de vendas e na fila de cobrança.
- Fechamento mensal com o recebido separado por forma de pagamento (Pix/Cartão/Dinheiro).
- Migração do banco sem perder dados: vendas antigas ficam sem forma informada.

## O que tem aqui

- `mobile/` — app Flutter (Android), offline-first, com scanner de notas de venda (OCR com conferência obrigatória antes de lançar cliente, venda e parcelas no sistema).
- `server/` — backend Django de sincronização entre aparelhos (ainda sem deploy; até a hospedagem, cada aparelho guarda os próprios dados e o backup é a ponte).

## Segurança

A chave de assinatura do Android, as senhas e os dados da loja **não** ficam neste repositório — o `.gitignore` barra esses arquivos.
