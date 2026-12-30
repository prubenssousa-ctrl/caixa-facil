import 'dart:convert';

/// Backup completo do Caixa Fácil em JSON versionado (puro e testável).
///
/// O arquivo guarda TODAS as tabelas de dados (clientes, vendas, parcelas,
/// contas, lançamentos, fixas e produtos), inclusive registros excluídos logicamente,
/// para a restauração devolver o aparelho exatamente ao estado do backup.
class BackupData {
  static const format = 'caixa-facil-backup';
  // v3: endereço do cliente em contacts_local. Backups v1/v2 (sem o
  // campo) continuam restauráveis; o endereço entra vazio.
  // v4: entrada da venda em sales_local (down_payment_cents). Backups
  // anteriores restauram com entrada 0.
  // v5: notas digitalizadas (note_scans_local) + imagens em base64
  // no campo "files". Backups anteriores restauram sem notas.
  // v6: forma de pagamento (venda, entrada, parcela e conta). Backups
  // anteriores restauram com forma vazia (não informada).
  static const currentVersion = 6;

  /// Tabelas incluídas no backup, na ordem de restauração.
  static const tables = [
    'contacts_local',
    'recurring_local',
    'transactions_local',
    'bills_local',
    'sales_local',
    'installments_local',
    'products_local',
    'note_scans_local',
  ];

  final int version;
  final DateTime createdAt;
  final String appVersion;
  final Map<String, List<Map<String, Object?>>> data;

  /// Imagens das notas digitalizadas: nome do arquivo -> base64.
  final Map<String, String> files;

  const BackupData({
    required this.version,
    required this.createdAt,
    required this.appVersion,
    required this.data,
    this.files = const {},
  });

  int get totalRecords => data.values.fold(0, (sum, rows) => sum + rows.length);

  Map<String, Object?> toJson() => {
    'format': format,
    'version': version,
    'created_at': createdAt.toUtc().toIso8601String(),
    'app_version': appVersion,
    'tables': data,
    if (files.isNotEmpty) 'files': files,
  };

  String encode() => const JsonEncoder.withIndent('  ').convert(toJson());

  /// Lê e valida um backup. Lança [FormatException] com mensagem amigável
  /// se o arquivo estiver malformado — nada é alterado nesse caso.
  static BackupData decode(String text) {
    Object? root;
    try {
      root = jsonDecode(text);
    } on FormatException {
      throw const FormatException(
        'Este arquivo não é um backup válido do Caixa Fácil.',
      );
    }
    if (root is! Map<String, dynamic>) {
      throw const FormatException(
        'Este arquivo não é um backup válido do Caixa Fácil.',
      );
    }
    if (root['format'] != format) {
      throw const FormatException(
        'Este arquivo não é um backup do Caixa Fácil.',
      );
    }
    final version = root['version'];
    if (version is! int || version < 1 || version > currentVersion) {
      throw const FormatException(
        'Este backup foi feito por uma versão mais nova do Caixa Fácil. '
        'Atualize o app antes de restaurar.',
      );
    }
    final createdAt = DateTime.tryParse('${root['created_at']}');
    if (createdAt == null) {
      throw const FormatException('Backup sem data válida.');
    }
    final tablesJson = root['tables'];
    if (tablesJson is! Map<String, dynamic>) {
      throw const FormatException('Backup sem os dados das tabelas.');
    }
    final data = <String, List<Map<String, Object?>>>{};
    for (final table in tables) {
      final rows = tablesJson[table];
      if (rows == null) {
        data[table] = const [];
        continue;
      }
      if (rows is! List) {
        throw FormatException('Backup com dados inválidos em "$table".');
      }
      final parsed = <Map<String, Object?>>[];
      for (final row in rows) {
        if (row is! Map<String, dynamic>) {
          throw FormatException('Backup com registro inválido em "$table".');
        }
        for (final value in row.values) {
          if (value != null && value is! String && value is! num) {
            throw FormatException('Backup com valor inválido em "$table".');
          }
        }
        if (row['client_id'] is! String ||
            (row['client_id'] as String).isEmpty) {
          throw FormatException(
            'Backup com registro sem identificação em "$table".',
          );
        }
        final clean = Map<String, Object?>.from(row);
        // Backup antigo, de antes do endereço do cliente: completa vazio
        // para a restauração não depender do padrão da coluna.
        if (table == 'contacts_local' && clean['address'] == null) {
          clean['address'] = '';
        }
        // Backup antigo, de antes da entrada: completa 0/sem lançamento.
        if (table == 'sales_local') {
          clean['down_payment_cents'] ??= 0;
          clean['down_payment_transaction_id'] ??= null;
          // Backup antigo, de antes da forma de pagamento: vazia.
          clean['payment_method'] ??= '';
          clean['down_payment_method'] ??= '';
        }
        if (table == 'installments_local' || table == 'bills_local') {
          clean['payment_method'] ??= '';
        }
        parsed.add(clean);
      }
      data[table] = parsed;
    }
    final files = <String, String>{};
    final filesJson = root['files'];
    if (filesJson != null) {
      if (filesJson is! Map<String, dynamic>) {
        throw const FormatException('Backup com imagens inválidas.');
      }
      for (final e in filesJson.entries) {
        if (e.value is! String) {
          throw const FormatException('Backup com imagem inválida.');
        }
        try {
          base64Decode(e.value as String);
        } on FormatException {
          throw const FormatException('Backup com imagem corrompida.');
        }
        files[e.key] = e.value as String;
      }
    }
    return BackupData(
      files: files,
      version: version,
      createdAt: createdAt,
      appVersion: '${root['app_version'] ?? ''}',
      data: data,
    );
  }
}

/// Compara versões "1.2.3" (com ou sem "v" na frente).
/// Retorna > 0 se [a] é mais nova que [b], < 0 se mais antiga, 0 se iguais.
int compareVersions(String a, String b) {
  List<int> parse(String v) {
    final clean = v.trim().replaceFirst(RegExp(r'^[vV]'), '');
    final main = clean.split(RegExp(r'[-+]')).first;
    return main
        .split('.')
        .map(
          (part) => int.tryParse(part.replaceAll(RegExp(r'[^0-9]'), '')) ?? 0,
        )
        .toList();
  }

  final pa = parse(a);
  final pb = parse(b);
  final length = pa.length > pb.length ? pa.length : pb.length;
  for (var i = 0; i < length; i++) {
    final va = i < pa.length ? pa[i] : 0;
    final vb = i < pb.length ? pb[i] : 0;
    if (va != vb) return va.compareTo(vb);
  }
  return 0;
}
