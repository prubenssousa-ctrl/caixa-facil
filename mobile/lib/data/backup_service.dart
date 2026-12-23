import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqflite/sqflite.dart';

import 'backup.dart';
import 'local_db.dart';
import 'repo.dart';
import 'update_service.dart';

/// Backup automático e restauração dos dados do Caixa Fácil.
///
/// - Gera um arquivo JSON completo numa pasta acessível do aparelho
///   (Android/data/br.caixafacil.caixa_facil/files/backups), que dá para
///   achar pelo app Arquivos e compartilhar (WhatsApp, Drive etc.).
/// - Automático: ao abrir o app, se o último backup tiver mais de 24h;
///   e após alterações nos dados (agrupando rajadas, no máximo 1 por minuto).
/// - Mantém os 10 backups mais recentes.
/// - Restauração valida o arquivo inteiro ANTES de tocar no banco e troca
///   tudo numa única transação: arquivo malformado não perde nada.
class BackupService {
  BackupService._();
  static final BackupService instance = BackupService._();

  static const _lastAtKey = 'backup:last_at';
  static const _lastPathKey = 'backup:last_path';
  static const _keepFiles = 10;

  Timer? _debounce;
  DateTime? _lastAutoAt;
  bool _running = false;

  Future<Directory> _backupDir() async {
    Directory base;
    try {
      base = await getExternalStorageDirectory() ??
          await getApplicationDocumentsDirectory();
    } catch (_) {
      base = await getApplicationDocumentsDirectory();
    }
    final dir = Directory(p.join(base.path, 'backups'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<String?> _meta(String key) async {
    final db = await LocalDb.instance.database;
    final rows =
        await db.query('sync_meta', where: 'key = ?', whereArgs: [key]);
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  Future<void> _setMeta(String key, String value) async {
    final db = await LocalDb.instance.database;
    await db.insert('sync_meta', {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Quando foi o último backup (null se nunca).
  Future<DateTime?> lastBackupAt() async {
    final value = await _meta(_lastAtKey);
    return value == null ? null : DateTime.tryParse(value);
  }

  Future<File?> lastBackupFile() async {
    final path = await _meta(_lastPathKey);
    if (path == null) return null;
    final file = File(path);
    return await file.exists() ? file : null;
  }

  /// Monta o backup a partir do banco atual (sem gravar arquivo).
  Future<BackupData> buildBackup() async {
    final db = await LocalDb.instance.database;
    final data = <String, List<Map<String, Object?>>>{};
    for (final table in BackupData.tables) {
      data[table] = await db.query(table);
    }
    return BackupData(
      version: BackupData.currentVersion,
      createdAt: DateTime.now(),
      appVersion: UpdateService.currentVersion,
      data: data,
    );
  }

  /// Gera o arquivo de backup agora e devolve o arquivo criado.
  Future<File> createBackup() async {
    final backup = await buildBackup();
    final dir = await _backupDir();
    final stamp = backup.createdAt
        .toIso8601String()
        .replaceAll(RegExp(r'[:.]'), '-')
        .substring(0, 19);
    final file = File(p.join(dir.path, 'caixa-facil-backup-$stamp.json'));
    await file.writeAsString(backup.encode(), flush: true);
    await _setMeta(_lastAtKey, backup.createdAt.toIso8601String());
    await _setMeta(_lastPathKey, file.path);
    await _pruneOld(dir);
    return file;
  }

  Future<void> _pruneOld(Directory dir) async {
    try {
      final files = await dir
          .list()
          .where((e) =>
              e is File && p.basename(e.path).startsWith('caixa-facil-backup-'))
          .cast<File>()
          .toList();
      files.sort((a, b) => b.path.compareTo(a.path));
      for (final old in files.skip(_keepFiles)) {
        await old.delete();
      }
    } catch (_) {
      // Limpeza é só organização; nunca pode quebrar o backup.
    }
  }

  /// Ao abrir o app: backup automático se o último tiver mais de 24h
  /// (ou se nunca houve backup e já existem dados).
  Future<void> maybeAutoBackupOnStart() async {
    try {
      final last = await lastBackupAt();
      if (last != null &&
          DateTime.now().difference(last) < const Duration(hours: 24)) {
        return;
      }
      await createBackup();
      _lastAutoAt = DateTime.now();
    } catch (_) {
      // Backup automático nunca pode travar a abertura do app.
    }
  }

  /// Após alterações nos dados: agenda um backup agrupando rajadas
  /// (no máximo um por minuto), para não perder informação da loja.
  void scheduleAutoBackup() {
    _debounce?.cancel();
    _debounce = Timer(const Duration(seconds: 8), () async {
      if (_running) return;
      final last = _lastAutoAt;
      if (last != null &&
          DateTime.now().difference(last) < const Duration(minutes: 1)) {
        return;
      }
      _running = true;
      try {
        await createBackup();
        _lastAutoAt = DateTime.now();
      } catch (_) {
        // Silencioso: a tela de backup mostra o último horário.
      } finally {
        _running = false;
      }
    });
  }

  /// Restaura um backup já validado, substituindo todos os dados atuais
  /// numa única transação. Antes, gera um backup de segurança do estado
  /// atual, para dar para voltar atrás.
  Future<void> restore(BackupData backup) async {
    await createBackup();
    final db = await LocalDb.instance.database;
    await db.transaction((txn) async {
      for (final table in BackupData.tables) {
        await txn.delete(table);
        for (final row in backup.data[table] ?? const []) {
          await txn.insert(table, row,
              conflictAlgorithm: ConflictAlgorithm.replace);
        }
      }
      // Cursores de download não valem para os dados restaurados.
      await txn.delete('sync_meta', where: "key LIKE 'pull_cursor%'");
    });
    Repo.instance.notify();
  }
}
