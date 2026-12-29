# Caixa Fácil — código recuperado e análise

Recuperado em 23/12/2026 do `app-debug.apk` (Flutter debug) enviado pelo Pedro.
O `kernel_blob.bin` de um build debug guarda o código-fonte Dart embutido; os 19 arquivos
de `mobile/lib/` foram extraídos na íntegra (2.970 linhas), preservando a estrutura original.

**O que NÃO veio no APK** (precisa recriar ou pedir a pasta original): `pubspec.yaml`,
pasta `android/` (ícone, nome, permissões), testes, e todo o backend Django
(só temos o `manage.py`; settings `config.settings`).

Dependências inferidas dos imports: flutter_localizations, intl, sqflite, path, uuid,
http, flutter_secure_storage, connectivity_plus.

## O que o app faz

Controle de caixa offline-first para pequeno negócio/autônomo, em português, Material 3 verde:

- **Início:** saldo total, entradas/saídas do mês, contas vencidas e vencendo em 7 dias,
  a receber/a pagar em aberto, últimos 5 lançamentos, botões nova entrada/saída.
- **Lançamentos:** lista por mês, busca por descrição/categoria, filtro entrada/saída,
  criar/editar/excluir, categoria com sugestões, contato opcional, observações.
- **Contas:** a pagar e a receber, em aberto/quitadas, quitar (gera o lançamento),
  desfazer pagamento, vencimento com destaque.
- **Relatórios:** entradas/saídas/resultado do mês, gráfico de barras dos últimos 6 meses,
  totais por categoria, contas do mês pagas/abertas. Gráficos próprios (sem biblioteca).
- **Mais:** clientes e fornecedores (nome, CPF/CNPJ, telefone, e-mail, saldo com o contato,
  busca), despesas/receitas fixas (dia do mês, início/fim, pausar, lançar automaticamente),
  entrar/criar conta e sincronizar.
- **Login opcional:** sem conta o app funciona 100% offline no aparelho; com conta,
  sincroniza entre aparelhos via backend Django (JWT).

## Modelo de dados (SQLite local, `caixa_facil.db`, versão 4)

Valores sempre em **centavos inteiros** (sem erro de ponto flutuante). 4 tabelas sincronizadas,
todas com `client_id` UUID, `updated_at`, `deleted` (exclusão lógica), `sync_status`, `sync_error`:

- `transactions_local` — descrição, valor, tipo, data, categoria, conta, contato, notas
- `contacts_local` — nome, tipo (cliente/fornecedor/ambos), documento, telefone, e-mail
- `recurring_local` — fixa mensal: valor, tipo, dia, início/fim, auto_post, ativa
- `bills_local` — conta a pagar/receber: vencimento, status, pago em, vínculo com fixa e lançamento
- `sync_meta` — cursores de download por entidade

Migrações v1→v4 tratadas (inclusive REAL→centavos). Contas de fixas usam UUID v5 determinístico
(mesma fixa+mês = mesma conta em qualquer aparelho, sem duplicar ao sincronizar), geradas até
31 dias à frente e retroativas até 36 meses; auto_post quita no vencimento.

## Sincronização com o Django

- Auth JWT: `POST /api/token/`, `/api/token/refresh/`, `/api/register/`; tokens no
  flutter_secure_storage; renovação automática em 401; timeout 15s; trata 429.
- Sync em duas etapas por entidade (contatos → fixas → lançamentos → contas):
  envio da fila pendente em lotes de 200 para `POST /api/sync/<entidade>/`
  (resposta 200/207 com `synced`, `errors`, `server_versions`), depois download paginado
  por cursor `GET /api/sync/<entidade>/?cursor=...` gravado na mesma transação.
- Conflito: vence a edição mais recente (`client_updated_at`); edição local pendente
  não é sobrescrita pelo download.
- **URL padrão é `http://10.0.2.2:8000`** (emulador Android) via `--dart-define=API_BASE_URL`.
  No celular real, sem rebuild com a URL certa, login/sync não funcionam.

## Pontos fortes

Offline-first de verdade; dinheiro em centavos; exclusão lógica sincronizável; IDs
determinísticos anti-duplicidade; conflito bem resolvido; tokens em armazenamento seguro;
código comentado em português e organizado (data/ + ui/); desfazer pagamento/excluir
lançamento reabre a conta (integridade cuidada).

## Problemas e riscos

1. **Sem o projeto completo não dá pra compilar**: falta pubspec, android/ e o backend.
   Recriar o esqueleto Flutter é viável (dependências conhecidas), mas ícone/assinatura serão novos.
2. **API em HTTP sem TLS** por padrão — em produção precisa HTTPS (o próprio código avisa).
3. **Sair da conta não apaga os dados locais** (decisão consciente, avisada na tela):
   outro usuário no mesmo aparelho vê e pode sincronizar os dados do anterior.
4. **Conta única implícita** ("Minha carteira"): `account_name` existe no banco/API,
   mas a UI não deixa escolher/criar contas (banco, Pix, dinheiro).
5. **Sem notificações** de vencimento — o alerta só aparece abrindo o app.
6. **Sem backup/exportação** (CSV/PDF/compartilhar) nem restauração manual.
7. **Busca com LIKE sem escapar %/_** e sem acento-insensível (SQLite LIKE é parcial).
8. **Erros de sync pouco visíveis**: `sync_error` existe, mas a UI só mostra "Recusado pelo servidor".
9. **APK debug de 164 MB** (todas as arquiteturas + kernel): release com split por ABI cai drasticamente.
10. Sem testes recuperados; `useTestDatabase` indica que existiam.

## Melhorias sugeridas (para o Pedro escolher)

**Primeiro, destravar o projeto**
1. Recriar o esqueleto Flutter (pubspec + android/) com o código recuperado, compilar e gerar APK release leve.
2. Conseguir/recriar o backend Django (models + endpoints /api/token, /api/register, /api/sync/*) e apontar o app para ele com HTTPS.

**Valor rápido no app**
3. Notificações locais de contas vencendo/vencidas.
4. Exportar relatório do mês em CSV/PDF e compartilhar (WhatsApp).
5. Múltiplas contas/carteiras (Pix, banco, dinheiro) com saldo por conta.
6. Backup/restauração do banco local e tela de pendências de sincronização com o motivo do erro.
7. Busca sem acento e filtros por categoria/contato/período nos lançamentos.
8. Parcelamento de conta (ex.: 3x) e foto do comprovante no lançamento.
9. Tema escuro, ícone/logo próprios e nome de exibição final.
10. PIN/biometria para abrir o app e opção de apagar dados ao sair da conta.

**Portfólio (mesmo esquema do HemoPlus)**
11. Subir no GitHub com README, screenshots e licença; Jira/Confluence/Figma se ele quiser.
12. Post no Instagram contando o projeto (segundo app, agora Flutter + Django).

## Notificações de contas vencendo — implementado em 23/12/2026

Pedido do Pedro: "Implementa notificações de contas vencendo".

**Esqueleto recriado** em `mobile/`: `pubspec.yaml` (versão 1.1.0+2; dependências inferidas + `flutter_local_notifications` ^22.3.3 e `timezone`), pasta `android/` (nome "Caixa Fácil", ícone novo verde com carteira/R$, permissões `POST_NOTIFICATIONS`/`RECEIVE_BOOT_COMPLETED`, receivers para os lembretes sobreviverem a reinício do aparelho) e assinatura própria (`caixa-facil.keystore` + `android/key.properties` — **nunca subir para o GitHub**). O pacote novo é `br.caixafacil.caixa_facil`, diferente do debug original (`com.example.caixa_facil`): o APK novo **instala ao lado** do Caixa Fácil atual, com banco local vazio — os dados do app antigo não migram sozinhos.

**Como as notificações funcionam** (`lib/data/notifications.dart`):
- Para cada conta em aberto (a pagar ou a receber): lembrete **1 dia antes às 9h** ("Conta vence amanhã" / "Recebimento amanhã") e **no dia do vencimento às 9h** ("Conta vence hoje" / "Recebimento hoje"), com descrição, valor em R$ e data.
- Conta já vencida: aviso "Conta vencida" na manhã seguinte, repetindo 1x/dia até quitar.
- Reagendamento total ao abrir o app e a cada alteração (criar/editar/quitar/excluir conta, gerar fixas, sincronizar) — quitar cancela os lembretes daquela conta.
- Alarme inexato ("por volta das 9h"), sem permissão de alarme exato; limite das 100 contas mais próximas.
- Na primeira abertura, convite amigável para ativar a permissão de notificação (Android 13+); a escolha é lembrada e não pergunta toda vez.

**APK release gerado e verificado**: `~/workspace/caixa-facil/CaixaFacil.apk` (arm64, 22.747.680 bytes ≈ 21,7 MB, SHA-256 `d508085648e50667b1d56f619d87c493b9b5cd619c0bf06c202909637313b97a`), assinatura v2 verificada com `apksigner`, pacote/versão/permissões conferidos com `aapt2` (versão 1.1.0, versionCode 2002, minSdk 24, targetSdk 36). Também saíram os APKs armeabi-v7a (20,7 MB) e x86_64 (24,0 MB) em `mobile/build/app/outputs/flutter-apk/`. Testes da regra de lembretes: 4/4 passando (`mobile/test/notifications_test.dart`); `flutter analyze` sem erros.

Observações: minificação/shrink de recursos ficaram desligados nesta build; o backend Django continua faltando (só o `manage.py`), então o app segue 100% offline no aparelho.

## Vendas parceladas por cliente — implementado em 23/12/2026 (v1.2.0)

Pedido do Pedro (áudio + imagem da "Ficha do cliente"): lista de clientes,
em cada cliente as vendas separadas (duas compras = duas vendas), cada venda
parcelada em 6x/8x/12x etc., com total, pago e parcelas numeradas com
vencimento, selo pago/pendente e check para marcar paga.

**Modelo (SQLite v5, migração sem perder dados):** tabelas novas
`sales_local` (cliente, produto, quantidade, total em centavos, data da
venda, nº de parcelas, primeiro vencimento/dia) e `installments_local`
(número, valor, vencimento, status, pago em, valor pago, vínculos).
Cada parcela também gera uma **conta a receber** ligada (`bill_id`):
é ela que aparece na aba Contas, entra nos lembretes de vencimento
existentes (1 dia antes e no dia, 9h) e, ao quitar, gera o lançamento de
entrada no caixa. Pagar/desfazer/excluir pela ficha ou pela aba Contas
mantém parcela, conta e lançamento coerentes (hooks em `payBill`,
`reopenBill`, `deleteBill`, `deleteTransaction`, `saveBill`).
Vendas/parcelas ainda **não sincronizam** (backend Django sem essas
entidades); contas e lançamentos gerados sincronizam como antes.

**Regra do parcelamento** (`lib/data/installments.dart`, pura e testável):
divisão em centavos inteiros com os centavos restantes nas primeiras
parcelas (soma = total exato); vencimentos mensais no mesmo dia, ajustando
para o último dia em meses curtos (31/01 → 28/02 → 31/03).

**Telas:** Mais → "Clientes e vendas" (lista com busca, a receber, parcelas
vencidas e próxima parcela) → ficha do cliente (totais vendido/pago/a
receber e cada venda separada) → detalhe da venda no modelo da imagem
(TOTAL DA VENDA / PAGO, PARCELAS numeradas, selo pago/pendente, check
verde para marcar paga com data/valor, desfazer e excluir venda).
Formulário de nova venda: cliente (com cadastro rápido de novo cliente),
produto, quantidade, valor total, atalhos 1x/2x/3x/6x/8x/10x/12x + número
livre (até 60), prévia das parcelas, data da venda e primeiro vencimento.
Na lista de contatos, tocar num cliente também abre a ficha.

**Testes:** `mobile/test/installments_test.dart` (11 testes: divisão 12x/6x/8x,
centavos, soma exata, vencimentos mensais/fim de mês/bissexto, totais
pago/aberto e lembrete da parcela). Valores esperados conferidos.

O código novo também foi copiado para `~/workspace/caixa-facil-repo/`
(README atualizado), sem subir ao GitHub.

**Build 1.2.0 concluída em 23/12/2026** (autorização explícita do Pedro para
rodar o build): `flutter test` **15/15 passando** (11 de parcelamento + 4 de
notificações), `flutter analyze` sem erros (18 infos de deprecação de
`material.dart`, iguais em todo o projeto). APK release arm64 gerado e
verificado: `~/workspace/caixa-facil/CaixaFacil.apk` (22.879.204 bytes
≈ 21,8 MB, SHA-256 `ce9eb72c6e03bc71684bc77c4c858416a57b6a5df9a5569d6019f934096723ee`),
assinatura v2 verificada com `apksigner`, pacote `br.caixafacil.caixa_facil`,
versão 1.2.0 (versionCode 2003), minSdk 24, targetSdk 36, permissões de
notificação/boot presentes (`aapt2`). Também saíram armeabi-v7a (20,8 MB) e
x86_64 (24,2 MB) em `mobile/build/app/outputs/flutter-apk/`. Instala por cima
do 1.1.0 preservando os dados (migração SQLite v5).

## Backup automático + aviso de atualização — v1.3.0 (23/12/2026)

Backup JSON versionado completo (clientes, vendas, parcelas, contas,
lançamentos, fixas), automático ao abrir se >24h e após alterações,
em `Android/data/br.caixafacil.caixa_facil/files/backups/` (10 mais
recentes), com tela Mais → "Backup e atualização": fazer agora,
compartilhar (WhatsApp/Drive) e restaurar com validação + backup de
segurança prévio. Aviso de atualização consulta a Release mais recente
do GitHub (`prubenssousa-ctrl/caixa-facil`) ao abrir e oferece baixar
o APK; sem internet, silêncio. Testes 24/24, analyze sem erros.

**Logo oficial** enviada pelo Pedro aplicada como ícone do app
(launcher em todas as densidades + adaptive icon, fundo azul-marinho)
e no README do repo preparado.

**APK 1.3.0 gerado e verificado** (autorização explícita do Pedro):
`~/workspace/caixa-facil/CaixaFacil.apk` (arm64, 24.108.294 bytes
≈ 23,0 MB, SHA-256
`66ec470cbfed626cf78a31f2e00d96939eb282059293297601816a86cc6ce28e`),
assinatura v2 verificada, pacote `br.caixafacil.caixa_facil`, versão
1.3.0 (versionCode 2004), minSdk 24, targetSdk 36. Também saíram
armeabi-v7a (22,0 MB) e x86_64 (25,4 MB). Arquivos Gradle restaurados
limpos (sem espelho local) e repo preparado atualizado sem segredos.
