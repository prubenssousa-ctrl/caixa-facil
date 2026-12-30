import 'dart:io';

import 'package:caixa_facil/data/backup.dart';
import 'package:caixa_facil/data/local_db.dart';
import 'package:caixa_facil/data/repo.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Endereço do cliente (pedido do Pedro em 26/12/2026), com banco real.
/// Só dados fictícios.
void main() {
  late Directory tmp;

  setUpAll(() async {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    tmp = await Directory.systemTemp.createTemp('caixa_facil_address_test');
    LocalDb.instance.useTestDatabase(p.join(tmp.path, 'fresh.db'));
  });

  tearDownAll(() async {
    try {
      await tmp.delete(recursive: true);
    } catch (_) {}
  });

  Map<String, Object?> customer(String id, String name, {String? address}) => {
        'client_id': id,
        'name': name,
        'kind': 'customer',
        'document': '',
        'phone': '89999990000',
        'address': ?address,
        'email': '',
        'notes': '',
      };

  test('salva e lê o endereço do cliente', () async {
    await Repo.instance.saveContact(
      customer('c1', 'Maria Exemplo',
          address: 'Rua das Flores, 123, Centro, Floriano'),
    );
    final rows = await Repo.instance.contacts(search: 'Maria Exemplo');
    expect(rows.single['address'], 'Rua das Flores, 123, Centro, Floriano');
  });

  test('busca de clientes encontra pelo endereço', () async {
    await Repo.instance.saveContact(
      customer('c2', 'João Exemplo', address: 'Av. Beira Rio, 45, Catumbi'),
    );
    final byStreet = await Repo.instance.contacts(search: 'Beira Rio');
    expect(byStreet.map((r) => r['client_id']), contains('c2'));

    // A aba Clientes (customersWithSales) também busca pelo endereço.
    final tab = await Repo.instance.customersWithSales(search: 'Catumbi');
    expect(tab.map((r) => r['client_id']), contains('c2'));
    expect(tab.firstWhere((r) => r['client_id'] == 'c2')['address'],
        'Av. Beira Rio, 45, Catumbi');
  });

  test('cliente salvo sem endereço (linha antiga) fica com endereço vazio',
      () async {
    await Repo.instance.saveContact(customer('c3', 'Sem Endereço Exemplo'));
    final rows = await Repo.instance.contacts(search: 'Sem Endereço');
    expect(rows.single['address'], '');
  });

  test('backup guarda o endereço e backup antigo restaura sem ele', () async {
    final backup = BackupData(
      version: BackupData.currentVersion,
      createdAt: DateTime.utc(2026, 12, 26),
      appVersion: '1.4.0',
      data: {
        'contacts_local': [
          {
            'client_id': 'c9',
            'name': 'Backup Exemplo',
            'address': 'Rua do Backup, 9, Centro',
          },
        ],
      },
    );
    final restored = BackupData.decode(backup.encode());
    expect(restored.data['contacts_local']!.single['address'],
        'Rua do Backup, 9, Centro');

    // Backup v2, de antes do endereço: decodifica e completa vazio,
    // e a linha entra no banco atual sem erro.
    const old = '{"format":"caixa-facil-backup","version":2,'
        '"created_at":"2026-12-26T12:00:00Z","app_version":"1.4.0",'
        '"tables":{"contacts_local":[{"client_id":"c8","name":"Antigo Exemplo",'
        '"kind":"customer","document":"","phone":"","email":"","notes":"",'
        '"deleted":0,"sync_status":"pending"}]}}';
    final oldRestored = BackupData.decode(old);
    expect(oldRestored.data['contacts_local']!.single['address'], '');

    final db = await LocalDb.instance.database;
    await db.insert(
      LocalDb.contacts,
      oldRestored.data['contacts_local']!.single,
      conflictAlgorithm: ConflictAlgorithm.replace,
    );
    final rows = await Repo.instance.contacts(search: 'Antigo Exemplo');
    expect(rows.single['address'], '');
  });

  test('migração v6 -> v7 preserva clientes e cria endereço vazio', () async {
    final path = p.join(tmp.path, 'v6.db');
    final old = await openDatabase(path, version: 6,
        onCreate: (db, version) async {
      await db.execute('''
        CREATE TABLE contacts_local(
          client_id TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          kind TEXT NOT NULL DEFAULT 'customer',
          document TEXT NOT NULL DEFAULT '',
          phone TEXT NOT NULL DEFAULT '',
          email TEXT NOT NULL DEFAULT '',
          notes TEXT NOT NULL DEFAULT '',
          deleted INTEGER NOT NULL DEFAULT 0,
          updated_at TEXT,
          sync_status TEXT NOT NULL DEFAULT 'pending',
          sync_error TEXT
        )''');
      await db.execute(
          'CREATE TABLE sales_local(client_id TEXT PRIMARY KEY)');
      await db.execute(
          'CREATE TABLE installments_local(client_id TEXT PRIMARY KEY)');
      await db.execute(
          'CREATE TABLE bills_local(client_id TEXT PRIMARY KEY)');
      await db.insert('contacts_local', {
        'client_id': 'old1',
        'name': 'Cliente Antigo Exemplo',
        'phone': '89988887777',
      });
    });
    await old.close();

    LocalDb.instance.useTestDatabase(path);
    final db = await LocalDb.instance.database;
    final version =
        (await db.rawQuery('PRAGMA user_version')).single.values.single;
    expect(version, 10);
    final rows = await db.query(LocalDb.contacts);
    expect(rows.single['name'], 'Cliente Antigo Exemplo');
    expect(rows.single['phone'], '89988887777');
    expect(rows.single['address'], '');
  });
}
