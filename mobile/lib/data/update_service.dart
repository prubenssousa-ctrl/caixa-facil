import 'dart:convert';

import 'package:http/http.dart' as http;

import 'backup.dart';

/// Aviso de atualização: consulta a última Release do Caixa Fácil no
/// GitHub e, se houver versão mais nova, o app avisa com botão para baixar
/// o APK. Nunca baixa nem instala sozinho — só com o toque da pessoa.
/// Falha de rede é silenciosa (o app funciona offline).
class UpdateService {
  /// Versão deste APK (manter igual ao pubspec.yaml).
  static const currentVersion = '1.3.0';

  static const _latestReleaseUrl =
      'https://api.github.com/repos/prubenssousa-ctrl/caixa-facil/releases/latest';

  /// Devolve os dados da atualização se houver versão mais nova; senão null.
  static Future<AppUpdate?> checkForUpdate() async {
    try {
      final response = await http.get(
        Uri.parse(_latestReleaseUrl),
        headers: const {'Accept': 'application/vnd.github+json'},
      ).timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return null;
      return parseRelease(jsonDecode(response.body));
    } catch (_) {
      return null;
    }
  }

  /// Interpreta a resposta da API do GitHub (puro e testável).
  static AppUpdate? parseRelease(Object? json) {
    if (json is! Map<String, dynamic>) return null;
    final tag = '${json['tag_name'] ?? ''}';
    if (tag.isEmpty) return null;
    if (compareVersions(tag, currentVersion) <= 0) return null;
    String? apkUrl;
    final assets = json['assets'];
    if (assets is List) {
      for (final asset in assets) {
        if (asset is Map<String, dynamic> &&
            '${asset['name']}'.toLowerCase().endsWith('.apk')) {
          apkUrl = '${asset['browser_download_url'] ?? ''}';
          break;
        }
      }
    }
    final pageUrl = '${json['html_url'] ?? ''}';
    final downloadUrl = (apkUrl != null && apkUrl.isNotEmpty) ? apkUrl : pageUrl;
    if (downloadUrl.isEmpty) return null;
    return AppUpdate(
      version: tag.replaceFirst(RegExp(r'^[vV]'), ''),
      downloadUrl: downloadUrl,
      notes: '${json['body'] ?? ''}'.trim(),
    );
  }
}

class AppUpdate {
  final String version;
  final String downloadUrl;
  final String notes;
  const AppUpdate({
    required this.version,
    required this.downloadUrl,
    required this.notes,
  });
}
