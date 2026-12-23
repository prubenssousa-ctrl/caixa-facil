// Pode ser trocado sem editar o código:
//   flutter run --dart-define=API_BASE_URL=http://192.168.0.10:8000
// Nunca use HTTP sem TLS em produção.
const String apiBaseUrl = String.fromEnvironment('API_BASE_URL', defaultValue: 'http://10.0.2.2:8000');
