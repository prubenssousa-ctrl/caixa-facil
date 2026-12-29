import 'dart:io';
import 'dart:typed_data';

import 'package:image/image.dart' as img;
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'local_db.dart';
import 'repo.dart';

/// Notas de venda digitalizadas: imagem em arquivo na pasta do app
/// (documentos/notas) e metadados no SQLite ligados ao cliente/venda.
/// A imagem também vai no backup (base64); na sincronização vão os
/// metadados — a imagem fica no aparelho por enquanto.
class NoteScans {
  NoteScans._();
  static final NoteScans instance = NoteScans._();

  Future<Directory> notesDir() async {
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory(p.join(base.path, 'notas'));
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<File> fileFor(String fileName) async =>
      File(p.join((await notesDir()).path, fileName));

  /// Realce para leitura: tons de cinza + contraste. Devolve os bytes
  /// originais se não conseguir processar (nunca perde a nota).
  static Uint8List enhance(Uint8List bytes) {
    try {
      final decoded = img.decodeImage(bytes);
      if (decoded == null) return bytes;
      final gray = img.grayscale(decoded);
      final contrasted = img.adjustColor(gray, contrast: 1.25, brightness: 1.05);
      return Uint8List.fromList(img.encodeJpg(contrasted, quality: 88));
    } catch (_) {
      return bytes;
    }
  }

  /// Salva a imagem e registra a nota. Retorna o id criado.
  Future<String> add({
    required String contactId,
    String? saleId,
    required Uint8List imageBytes,
    String title = '',
  }) async {
    final id = newId();
    final fileName = '$id.jpg';
    final file = await fileFor(fileName);
    await file.writeAsBytes(imageBytes, flush: true);
    await LocalDb.instance.save(LocalDb.noteScans, {
      'client_id': id,
      'contact_id': contactId,
      'sale_id': saleId,
      'file_name': fileName,
      'title': title,
      'notes': '',
      'created_at': LocalDb.nowStamp(),
    });
    Repo.instance.notify();
    return id;
  }

  Future<List<DbRow>> ofContact(String contactId) async =>
      (await LocalDb.instance.database).query(
        LocalDb.noteScans,
        where: 'contact_id = ? AND deleted = 0',
        whereArgs: [contactId],
        orderBy: 'created_at DESC',
      );

  Future<List<DbRow>> ofSale(String saleId) async =>
      (await LocalDb.instance.database).query(
        LocalDb.noteScans,
        where: 'sale_id = ? AND deleted = 0',
        whereArgs: [saleId],
        orderBy: 'created_at DESC',
      );

  /// Exclusão lógica (sincroniza) + remoção do arquivo deste aparelho.
  Future<void> delete(DbRow scan) async {
    await LocalDb.instance.softDelete(
        LocalDb.noteScans, scan['client_id'] as String);
    try {
      final file = await fileFor(scan['file_name'] as String);
      if (await file.exists()) await file.delete();
    } catch (_) {
      // Arquivo órfão não pode travar a exclusão do registro.
    }
    Repo.instance.notify();
  }
}
