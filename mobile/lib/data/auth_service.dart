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

/// Login, cadastro e chamadas autenticadas. Tokens ficam no armazenamento seguro
/// do sistema (Keystore/Keychain), não em SharedPreferences (texto puro).
class AuthService {
  AuthService._();
  static final AuthService instance = AuthService._();

  static const _storage = FlutterSecureStorage();
  static const _accessKey = 'access_token';
  static const _refreshKey = 'refresh_token';
  static const _timeout = Duration(seconds: 15);
  static const _jsonHeaders = {'Content-Type': 'application/json'};

  Uri _uri(String path) => Uri.parse('$apiBaseUrl$path');

  /// A API responde JSON sem charset; decodifica como UTF-8 para não quebrar acentos.
  static dynamic decodeBody(http.Response r) => jsonDecode(utf8.decode(r.bodyBytes));

  Future<bool> isLoggedIn() async => (await _storage.read(key: _refreshKey)) != null;

  Future<void> login(String username, String password) async {
    final r = await http
        .post(_uri('/api/token/'), headers: _jsonHeaders,
            body: jsonEncode({'username': username, 'password': password}))
        .timeout(_timeout);
    if (r.statusCode == 429) throw ApiException('Muitas tentativas. Aguarde um minuto.');
    if (r.statusCode != 200) throw ApiException('Usuário ou senha incorretos.');
    final body = decodeBody(r) as Map<String, dynamic>;
    await _storage.write(key: _accessKey, value: body['access'] as String);
    await _storage.write(key: _refreshKey, value: body['refresh'] as String);
  }

  Future<void> register(String username, String email, String password) async {
    final r = await http
        .post(_uri('/api/register/'), headers: _jsonHeaders,
            body: jsonEncode({'username': username, 'email': email, 'password': password}))
        .timeout(_timeout);
    if (r.statusCode == 201) return;
    if (r.statusCode == 429) throw ApiException('Muitas tentativas. Aguarde um minuto.');
    throw ApiException(_firstError(r) ?? 'Não foi possível criar a conta.');
  }

  Future<void> logout() async {
    await _storage.delete(key: _accessKey);
    await _storage.delete(key: _refreshKey);
  }

  Future<bool> _refreshAccess() async {
    final refresh = await _storage.read(key: _refreshKey);
    if (refresh == null) return false;
    final r = await http
        .post(_uri('/api/token/refresh/'), headers: _jsonHeaders, body: jsonEncode({'refresh': refresh}))
        .timeout(_timeout);
    if (r.statusCode != 200) {
      await logout(); // refresh expirado/inválido: precisa entrar de novo
      return false;
    }
    final body = decodeBody(r) as Map<String, dynamic>;
    await _storage.write(key: _accessKey, value: body['access'] as String);
    return true;
  }

  Future<http.Response> authorizedPost(String path, Object body) =>
      _withAuth((headers) => http.post(_uri(path), headers: headers, body: jsonEncode(body)));

  Future<http.Response> authorizedGet(String path, [Map<String, String>? query]) {
    final uri = (query == null || query.isEmpty) ? _uri(path) : _uri(path).replace(queryParameters: query);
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
