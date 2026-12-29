# Caixa Fácil

Sistema de crediário para loja de móveis, feito para não perder nenhuma informação: clientes, vendas parceladas, parcelas e vencimentos, produtos e estoque, caixa, cobrança e backup.

Versão atual do app: **1.6.1**.

## O que tem aqui

- `mobile/` — app Flutter (Android), offline-first, com scanner de notas de venda (OCR com conferência obrigatória antes de lançar cliente, venda e parcelas no sistema).
- `server/` — backend Django de sincronização entre aparelhos (ainda sem deploy; até a hospedagem, cada aparelho guarda os próprios dados e o backup é a ponte).

## Segurança

A chave de assinatura do Android, as senhas e os dados da loja **não** ficam neste repositório — o `.gitignore` barra esses arquivos.
