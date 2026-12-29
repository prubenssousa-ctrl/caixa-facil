import 'package:caixa_facil/data/backup.dart';
import 'package:caixa_facil/data/update_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('backup JSON', () {
    BackupData sample() => BackupData(
          version: BackupData.currentVersion,
          createdAt: DateTime.utc(2026, 12, 23, 12),
          appVersion: '1.3.0',
          data: {
            'contacts_local': [
              {'client_id': 'c1', 'name': 'Rafael Pintor', 'deleted': 0},
            ],
            'sales_local': [
              {
                'client_id': 's1',
                'contact_id': 'c1',
                'description': 'Tv 43',
                'total_cents': 240000,
              },
            ],
            'installments_local': [
              {'client_id': 'i1', 'sale_id': 's1', 'number': 1, 'amount_cents': 20000},
              {'client_id': 'i2', 'sale_id': 's1', 'number': 2, 'amount_cents': 20000},
            ],
          },
        );

    test('ida e volta preserva tabelas e registros', () {
      final restored = BackupData.decode(sample().encode());
      expect(restored.version, BackupData.currentVersion);
      expect(restored.appVersion, '1.3.0');
      expect(restored.totalRecords, 4);
      expect(restored.data['contacts_local']!.single['name'], 'Rafael Pintor');
      expect(restored.data['sales_local']!.single['total_cents'], 240000);
      expect(restored.data['installments_local']!.length, 2);
      // Tabelas ausentes viram listas vazias, sem quebrar a restauração.
      expect(restored.data['bills_local'], isEmpty);
      expect(restored.data['transactions_local'], isEmpty);
      expect(restored.data['recurring_local'], isEmpty);
    });

    test('arquivo que não é JSON é recusado', () {
      expect(() => BackupData.decode('não é json'),
          throwsA(isA<FormatException>()));
    });

    test('JSON de outro formato é recusado', () {
      expect(() => BackupData.decode('{"format":"outro","version":1}'),
          throwsA(isA<FormatException>()));
    });

    test('backup de versão mais nova é recusado', () {
      final text = sample().encode().replaceFirst('"version": ${BackupData.currentVersion}', '"version": 99');
      expect(() => BackupData.decode(text), throwsA(isA<FormatException>()));
    });

    test('registro sem client_id é recusado', () {
      const text = '{"format":"caixa-facil-backup","version":1,'
          '"created_at":"2026-12-23T12:00:00Z","app_version":"1.3.0",'
          '"tables":{"contacts_local":[{"name":"Sem id"}]}}';
      expect(() => BackupData.decode(text), throwsA(isA<FormatException>()));
    });
  });

  group('comparação de versão', () {
    test('detecta versão mais nova, igual e mais antiga', () {
      expect(compareVersions('1.3.1', '1.3.0'), greaterThan(0));
      expect(compareVersions('v1.4.0', '1.3.9'), greaterThan(0));
      expect(compareVersions('2.0.0', '1.9.9'), greaterThan(0));
      expect(compareVersions('1.3.0', '1.3.0'), 0);
      expect(compareVersions('v1.3.0', '1.3.0'), 0);
      expect(compareVersions('1.2.0', '1.3.0'), lessThan(0));
      expect(compareVersions('1.3', '1.3.0'), 0);
    });
  });

  group('release do GitHub', () {
    test('versão mais nova com APK gera aviso de atualização', () {
      final update = UpdateService.parseRelease({
        'tag_name': 'v9.9.9',
        'html_url': 'https://github.com/prubenssousa-ctrl/caixa-facil/releases/tag/v9.9.9',
        'body': 'Novidades',
        'assets': [
          {
            'name': 'CaixaFacil.apk',
            'browser_download_url': 'https://example.com/CaixaFacil.apk',
          },
        ],
      });
      expect(update, isNotNull);
      expect(update!.version, '9.9.9');
      expect(update.downloadUrl, 'https://example.com/CaixaFacil.apk');
    });

    test('mesma versão ou mais antiga não avisa', () {
      expect(
          UpdateService.parseRelease({
            'tag_name': 'v${UpdateService.currentVersion}',
            'html_url': 'https://example.com',
            'assets': [],
          }),
          isNull);
      expect(
          UpdateService.parseRelease({
            'tag_name': 'v1.0.0',
            'html_url': 'https://example.com',
            'assets': [],
          }),
          isNull);
    });

    test('resposta malformada não avisa nem quebra', () {
      expect(UpdateService.parseRelease(null), isNull);
      expect(UpdateService.parseRelease({'sem': 'tag'}), isNull);
      expect(UpdateService.parseRelease('texto'), isNull);
    });
  });
}
