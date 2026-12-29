// Endereço padrão do servidor de sincronização. Pode ser trocado sem
// recompilar, na tela de entrada do app (campo "Servidor"), ou na compilação:
//   flutter build apk --dart-define=API_BASE_URL=https://caixa.exemplo.com
// O padrão abaixo é só para desenvolvimento no emulador Android.
// Nunca use HTTP sem TLS em produção: senha e dados da loja trafegam aqui.
const String apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:8000');
