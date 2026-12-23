# 💰 Caixa Fácil

<p align="center"><img src="mobile/assets/icone-1024.png" width="180" alt="Logo Caixa Fácil"></p>

Controle de caixa **offline-first** para pequeno negócio e autônomo, em português.
O app funciona 100% no aparelho, sem internet e sem cadastro — e, com conta,
sincroniza entre aparelhos.

![Flutter](https://img.shields.io/badge/Flutter-Android-02569B?logo=flutter)
![Offline-first](https://img.shields.io/badge/offline--first-SQLite-2E7D32)
![Licença](https://img.shields.io/badge/licen%C3%A7a-MIT-blue)

## 📱 Baixar o app

O APK instalável fica na página de **Releases** deste repositório:
[Baixar o CaixaFacil.apk](../../releases/latest)

> Ao abrir pela primeira vez, toque em **“Ativar lembretes”** para permitir
> as notificações de contas vencendo.

## ✨ Funcionalidades

- **Início** — saldo total, entradas e saídas do mês, contas vencidas e
  vencendo em 7 dias, a receber/a pagar em aberto e últimos lançamentos.
- **Lançamentos** — entradas e saídas por mês, busca por descrição/categoria,
  filtro por tipo, categoria com sugestões, contato opcional e observações.
- **Clientes e vendas parceladas** — lista de clientes, ficha com cada venda
  separada (cliente com duas compras tem duas vendas) e parcelas mensais
  (6x, 8x, 12x ou livre) com selo pago/pendente e botão para marcar paga.
  Cada parcela vira uma conta a receber: entra nos lembretes de vencimento
  e, ao ser paga, gera o lançamento de entrada no caixa.
- **Contas a pagar e a receber** — em aberto/quitadas, quitar gera o
  lançamento automaticamente, desfazer pagamento e destaque de vencimento.
- **🔔 Notificações de vencimento** — lembrete 1 dia antes e no dia do
  vencimento, por volta das 9h, com descrição e valor; conta vencida avisa
  toda manhã até quitar. Quitar cancela os lembretes.
- **Despesas e receitas fixas** — dia do mês, início/fim, pausar e
  lançamento automático no vencimento.
- **Clientes e fornecedores** — nome, CPF/CNPJ, telefone, e-mail, busca e
  saldo com cada contato.
- **Relatórios** — resultado do mês, gráfico de barras dos últimos 6 meses,
  totais por categoria e contas do mês pagas/abertas.
- **Login opcional e sincronização** — sem conta, tudo fica no aparelho;
  com conta, os dados sincronizam via backend Django (JWT), com fila de
  pendências e conflito resolvido pela edição mais recente.

## 🛠️ Tecnologias

- **Flutter / Dart** (Material 3), Android
- **SQLite** local (`sqflite`), valores sempre em **centavos inteiros**
- `flutter_local_notifications` para os lembretes de vencimento
- `flutter_secure_storage` para os tokens de acesso
- Backend de sincronização em **Django** (JWT) — em evolução, ver abaixo

## 🗂️ Estrutura

```
mobile/
├── lib/
│   ├── main.dart            # entrada do app e navegação
│   ├── config.dart          # URL da API (via --dart-define)
│   ├── money.dart           # dinheiro em centavos, formatação em R$
│   ├── data/
│   │   ├── local_db.dart    # SQLite local e migrações
│   │   ├── repo.dart        # regras de negócio e consultas
│   │   ├── installments.dart # regra do parcelamento (divisão e vencimentos)
│   │   ├── auth_service.dart
│   │   ├── sync_service.dart
│   │   └── notifications.dart  # lembretes de contas vencendo
│   └── ui/                  # telas: início, lançamentos, contas,
│                            # relatórios, clientes/vendas, contatos, fixas, login
├── test/                    # testes de lembretes e parcelamento
└── android/                 # projeto Android
```

## ▶️ Como compilar

Pré-requisitos: [Flutter](https://docs.flutter.dev/get-started/install) instalado.

```bash
cd mobile
flutter pub get
flutter test
flutter build apk --release --split-per-abi
```

Para apontar a sincronização para um servidor:

```bash
flutter build apk --release --dart-define=API_BASE_URL=https://seu-servidor
```

> ⚠️ **Assinatura:** builds release usam `android/key.properties` +
> arquivo `.keystore`, que **não** vão para o Git. Sem eles, configure sua
> própria chave ou compile em modo debug.

## 📌 Estado do projeto

- ✅ App Android completo e funcional **offline** (v1.3.0, com notificações,
  vendas parceladas por cliente, backup automático/restauração e aviso de
  atualização)
- 🚧 Backend Django de sincronização: o cliente já fala a API
  (`/api/token/`, `/api/register/`, `/api/sync/...`), mas o servidor ainda
  será publicado — até lá, o app roda 100% no aparelho
- 🔭 Próximos passos: exportar relatório (CSV/PDF), múltiplas carteiras
  e foto de comprovante

## 👤 Autor

**Pedro Rubem de Sousa Oliveira** — estudante de TADS no IFPI Floriano

- GitHub: [@prubenssousa-ctrl](https://github.com/prubenssousa-ctrl)
- LinkedIn: [pedro-rubem-dev](https://www.linkedin.com/in/pedro-rubem-dev)
- Instagram: [@pedrubem](https://www.instagram.com/pedrubem)

## 📄 Licença

[MIT](LICENSE) — uso livre, mantendo o aviso de copyright.
