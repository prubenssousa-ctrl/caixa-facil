import 'dart:convert';

import 'package:caixa_facil/data/backup.dart';
import 'package:caixa_facil/data/note_parser.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('parser da nota digitalizada (OCR)', () {
    test('nota completa com rótulos', () {
      final p = parseNoteText('''
LOJA DE MÓVEIS EXEMPLO
Cliente: Maria José da Silva
Telefone: (89) 99999-0000
Endereço: Rua das Flores, 123, Centro
Produto: Sofá 3 lugares retrátil
Quantidade: 1
Data: 10/12/2026
Valor total: R\$ 2.400,00
Entrada: R\$ 400,00
12x de R\$ 166,67
Primeira parcela vence em 10/01/2027
''');
      expect(p.customerName, 'Maria José da Silva');
      expect(p.phone, contains('99999'));
      expect(p.address, contains('Rua das Flores'));
      expect(p.product, contains('Sofá'));
      expect(p.quantity, 1);
      expect(p.totalCents, 240000);
      expect(p.downPaymentCents, 40000);
      expect(p.installmentsCount, 12);
      expect(p.installmentCents, 16667);
      expect(p.soldOn, DateTime(2026, 12, 10));
      expect(p.firstDue, DateTime(2027, 1, 10));
      expect(p.missing, isEmpty);
    });

    test('nota simples sem rótulos: total pelo maior valor', () {
      final p = parseNoteText('''
Cliente João Pereira
1x Cama box casal
R\$ 1.800,00
6 parcelas de 300,00
''');
      expect(p.customerName, 'João Pereira');
      expect(p.product, 'Cama box casal');
      expect(p.totalCents, 180000);
      expect(p.installmentsCount, 6);
      expect(p.installmentCents, 30000);
    });

    test('total calculado das parcelas + entrada', () {
      final p = parseNoteText('''
Cliente: Ana Lima
Produto: Guarda-roupa 6 portas
Entrada de 500,00
10x de R\$ 200,00
''');
      expect(p.totalCents, 250000);
      expect(p.downPaymentCents, 50000);
    });

    test('texto ilegível não inventa nada', () {
      final p = parseNoteText('### borrado ###\n@@@');
      expect(p.customerName, isNull);
      expect(p.totalCents, isNull);
      expect(p.missing, containsAll(['cliente', 'produto', 'valor total']));
    });

    test('data impossível é rejeitada', () {
      final p = parseNoteText('Data: 31/02/2026\nCliente: Teste Um');
      expect(p.soldOn, isNull);
    });

    test('nomes parecidos para não duplicar cliente', () {
      expect(namesSimilar('Maria José da Silva', 'MARIA JOSE SILVA'), isTrue);
      expect(namesSimilar('Maria José', 'João Pereira'), isFalse);
    });

    test('dinheiro em formatos variados', () {
      expect(moneyToCents('1.234,56'), 123456);
      expect(moneyToCents('850'), 85000);
      expect(moneyToCents('1.800'), 180000);
      expect(moneyToCents('abc'), isNull);
    });
  });

  group('backup v5 com notas', () {
    test('imagens vão e voltam no backup; v4 continua restaurável', () {
      final img = base64Encode([1, 2, 3, 4]);
      final backup = BackupData(
        version: BackupData.currentVersion,
        createdAt: DateTime(2026, 12, 27),
        appVersion: '1.6.0',
        data: {
          for (final t in BackupData.tables) t: [],
          'note_scans_local': [
            {
              'client_id': 'nota-1',
              'contact_id': 'cli-1',
              'sale_id': null,
              'file_name': 'nota-1.jpg',
              'title': 'Sofá',
              'notes': '',
              'created_at': '2026-12-27T00:00:00Z',
              'deleted': 0,
              'updated_at': '2026-12-27T00:00:00Z',
              'sync_status': 'pending',
              'sync_error': null,
            }
          ],
        },
        files: {'nota-1.jpg': img},
      );
      final decoded = BackupData.decode(backup.encode());
      expect(decoded.version, 5);
      expect(decoded.files['nota-1.jpg'], img);
      expect(decoded.data['note_scans_local']!.length, 1);

      final old = BackupData.decode(jsonEncode({
        'format': 'caixa-facil-backup',
        'version': 4,
        'created_at': '2026-12-26T00:00:00Z',
        'app_version': '1.5.0',
        'tables': {'contacts_local': []},
      }));
      expect(old.files, isEmpty);
      expect(old.data['note_scans_local'], isEmpty);
    });

    test('imagem corrompida no backup é recusada', () {
      expect(
        () => BackupData.decode(jsonEncode({
          'format': 'caixa-facil-backup',
          'version': 5,
          'created_at': '2026-12-27T00:00:00Z',
          'tables': {},
          'files': {'x.jpg': '!!!nao-e-base64!!!'},
        })),
        throwsFormatException,
      );
    });
  });
}
