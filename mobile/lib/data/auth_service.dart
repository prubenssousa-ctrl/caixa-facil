import 'dart:convert';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:http/http.dart' as http;
import '../config.dart';

class ApiException implements Exception {
  final String message;
  ApiException(this.message);
  @override
  String toString() => message;
}

/// Conta logada neste aparelho (para conferir se os dois aparelhos estão
/// na mesma conta antes de sincronizar).
class AccountInfo {
  final String? username;
  final String? email;
  const AccountInfo({this.username, this.email});

  bool get isKnown =>
      (username != null && username!.isNotEmpty) ||
      (email != null && email!.isNotEmpty);

  /// Texto honesto: sem inventar quando a sessão antiga não guardou os dados.
  String get label {
    if (!isKnown) return 'Conta logada (entre novamente para identificar)';
    final parts = [
      if (username != null && username!.isNotEmpty) username!,
      if (email != null && email!.isNotEmpty) email!,
    ];
    return 'Conta: ${parts.join(' · ')}';
  }
}

/// Login, cadastro e chamadas autenticadas. Tokens ficam no armazenamento seguro
/// do sistema (Keystore/Keychain), não em SharedPreferences (texto puro).
class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  static const _storage = FlutterSecureStorage();
  static const _accessKey = 'access_token';
  static const _refreshKey = 'refresh_token';
  static const _serverKey = 'server_url';
  static const _usernameKey = 'account_username';
  static const _emailKey = 'account_email';
  static const _timeout = Duration(seconds: 15);
  static const _jsonHeaders = {'Content-Type': 'application/json'};

  /// Endereço do servidor: o que foi salvo na tela de entrada, ou o padrão
  /// de compilação (--dart-define=API_BASE_URL=...). Em produção, HTTPS.
  Future<String> serverUrl() async =>
      (await _storage.read(key: _serverKey)) ?? apiBaseUrl;

  Future<void> setServerUrl(String url) async {
    final clean = url.trim().replaceAll(RegExp(r'/+$'), '');
    if (clean.isEmpty) {
      await _storage.delete(key: _serverKey);
    } else {
      await _storage.write(key: _serverKey, value: clean);
    }
  }

  Future<Uri> _uri(String path) async => Uri.parse('${await serverUrl()}$path');

  /// A API responde JSON sem charset; decodifica como UTF-8 para não quebrar acentos.
  static dynamic decodeBody(http.Response r) => jsonDecode(utf8.decode(r.bodyBytes));

  Future<bool> isLoggedIn() async => (await _storage.read(key: _refreshKey)) != null;

  Future<AccountInfo> accountInfo() async => AccountInfo(
        username: await _storage.read(key: _usernameKey),
        email: await _storage.read(key: _emailKey),
      );

  Future<void> _saveAccount(String? username, String? email) async {
    if (username != null && username.trim().isNotEmpty) {
      await _storage.write(key: _usernameKey, value: username.trim());
    }
    if (email != null && email.trim().isNotEmpty) {
      await _storage.write(key: _emailKey, value: email.trim());
    }
  }

  /// Sessão antiga (sem usuário/e-mail guardados): pergunta ao servidor
  /// quem é a conta do token atual e guarda. Sem internet/servidor antigo,
  /// devolve o que tiver (label honesto na tela).
  Future<AccountInfo> refreshAccountInfo() async {
    final current = await accountInfo();
    if ((current.username != null && current.email != null) || !await isLoggedIn()) return current;
    try {
      final r = await authorizedGet('/api/me/');
      if (r.statusCode == 200) {
        final body = decodeBody(r) as Map<String, dynamic>;
        await _saveAccount(body['username'] as String?, body['email'] as String?);
      }
    } catch (_) {}
    return accountInfo();
  }

  Future<void> login(String username, String password) async {
    final r = await http
        .post(await _uri('/api/token/'), headers: _jsonHeaders,
            body: jsonEncode({'username': username, 'password': password}))
        .timeout(_timeout);
    if (r.statusCode == 429) throw ApiException('Muitas tentativas. Aguarde um minuto.');
    if (r.statusCode != 200) throw ApiException('Usuário ou senha incorretos.');
    final body = decodeBody(r) as Map<String, dynamic>;
    await _storage.write(key: _accessKey, value: body['access'] as String);
    await _storage.write(key: _refreshKey, value: body['refresh'] as String);
    await _saveAccount(username, body['email'] as String?);
    // Login não informa e-mail: busca no servidor (se ele suportar).
    if ((await accountInfo()).email == null) await refreshAccountInfo();
  }

  Future<void> register(String username, String email, String password) async {
    final r = await http
        .post(await _uri('/api/register/'), headers: _jsonHeaders,
            body: jsonEncode({'username': username, 'email': email, 'password': password}))
        .timeout(_timeout);
    if (r.statusCode == 201) { await _saveAccount(username, email); return; }
    if (r.statusCode == 429) throw ApiException('Muitas tentativas. Aguarde um minuto.');
    throw ApiException(_firstError(r) ?? 'Não foi possível criar a conta.');
  }

  Future<void> logout() async {
    await _storage.delete(key: _accessKey);
    await _storage.delete(key: _refreshKey);
    await _storage.delete(key: _usernameKey);
    await _storage.delete(key: _emailKey);
  }

  Future<bool> _refreshAccess() async {
    final refresh = await _storage.read(key: _refreshKey);
    if (refresh == null) return false;
    final r = await http
        .post(await _uri('/api/token/refresh/'), headers: _jsonHeaders, body: jsonEncode({'refresh': refresh}))
        .timeout(_timeout);
    if (r.statusCode != 200) {
      await logout(); // refresh expirado/inválido: precisa entrar de novo
      return false;
    }
    final body = decodeBody(r) as Map<String, dynamic>;
    await _storage.write(key: _accessKey, value: body['access'] as String);
    return true;
  }

  Future<http.Response> authorizedPost(String path, Object body) async {
    final uri = await _uri(path);
    return _withAuth((headers) => http.post(uri, headers: headers, body: jsonEncode(body)));
  }

  Future<http.Response> authorizedGet(String path, [Map<String, String>? query]) async {
    final base = await _uri(path);
    final uri = (query == null || query.isEmpty) ? base : base.replace(queryParameters: query);
    return _withAuth((headers) => http.get(uri, headers: headers));
  }

  /// Envia com o token de acesso. Se ele expirou (401), renova uma vez e repete.
  Future<http.Response> _withAuth(
      Future<http.Response> Function(Map<String, String> headers) request) async {
    Future<http.Response> send() async {
      final token = await _storage.read(key: _accessKey);
      return request({..._jsonHeaders, if (token != null) 'Authorization': 'Bearer $token'})
          .timeout(_timeout);
    }

    var r = await send();
    if (r.statusCode == 401 && await _refreshAccess()) r = await send();
    return r;
  }

  /// Extrai a primeira mensagem de erro de uma resposta de validação do DRF.
  static String? _firstError(http.Response r) {
    try {
      final data = decodeBody(r);
      if (data is Map && data.isNotEmpty) {
        final value = data.values.first;
        if (value is List && value.isNotEmpty) return value.first.toString();
        return value.toString();
      }
    } catch (_) {}
    return null;
  }
}
