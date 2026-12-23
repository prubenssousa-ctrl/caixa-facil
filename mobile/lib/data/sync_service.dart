import 'dart:math';
import 'package:connectivity_plus/connectivity_plus.dart';
import '../money.dart';
import 'auth_service.dart';
import 'local_db.dart';

class _SessionExpired implements Exception {}

class _ServerError implements Exception {
  final int status;
  _ServerError(this.status);
}

/// Como uma tabela local vira o formato da API e vice-versa. Os nomes das colunas locais
/// são os mesmos da API, exceto dinheiro (amount_cents <-> "amount" decimal) e booleanos.
class _Entity {
  final String endpoint;
  final String table;
  final List<String> fields;
  final Set<String> bools;
  final bool hasCreatedAt;
  const _Entity(this.endpoint, this.table, this.fields, {this.bools = const {}, this.hasCreatedAt = false});

  Map<String, Object?> toPayload(Map<String, Object?> row) {
    final out = <String, Object?>{
      'client_id': row['client_id'],
      'client_updated_at': row['updated_at'],
      'deleted': row['deleted'] == 1,
    };
    for (final f in fields) {
      if (f == 'amount_cents') {
        out['amount'] = centsToDecimalString(row[f] as int);
      } else if (bools.contains(f)) {
        out[f] = row[f] == 1;
      } else {
        out[f] = row[f];
      }
    }
    return out;
  }

  Map<String, Object?> fromPayload(Map<String, dynamic> t) {
    final row = <String, Object?>{
      'client_id': t['client_id'],
      'updated_at': t['client_updated_at'],
      'deleted': t['deleted'] == true ? 1 : 0,
      'sync_status': 'synced',
      'sync_error': null,
    };
    for (final f in fields) {
      if (f == 'amount_cents') {
        final cents = decimalStringToCents(t['amount'].toString());
        if (cents == null) throw FormatException('Valor inválido do servidor: ${t['amount']}');
        row[f] = cents;
      } else if (bools.contains(f)) {
        row[f] = t[f] == true ? 1 : 0;
      } else {
        row[f] = t[f] ?? (f == 'notes' ? '' : null);
      }
    }
    if (hasCreatedAt) row['created_at'] = t['created_at'] ?? LocalDb.nowStamp();
    return row;
  }
}

/// Ordem importa: quem é referenciado vem antes (contato -> despesa fixa -> lançamento -> conta).
const _entities = [
  _Entity('contacts', LocalDb.contacts, ['name', 'kind', 'document', 'phone', 'email', 'notes']),
  _Entity('recurring-expenses', LocalDb.recurring, [
    'description', 'amount_cents', 'transaction_type', 'account_name', 'category_name', 'contact_id',
    'day_of_month', 'start_date', 'end_date', 'auto_post', 'active', 'notes',
  ], bools: {'auto_post', 'active'}),
  _Entity('transactions', LocalDb.transactions, [
    'description', 'amount_cents', 'transaction_type', 'occurred_on', 'account_name', 'category_name',
    'contact_id', 'notes',
  ], hasCreatedAt: true),
  _Entity('bills', LocalDb.bills, [
    'kind', 'description', 'amount_cents', 'due_date', 'account_name', 'category_name', 'contact_id',
    'recurring_id', 'transaction_id', 'status', 'paid_on', 'notes',
  ]),
];

/// Sincronização em duas etapas, para cada entidade:
/// 1. ENVIO da fila local (criações, edições e exclusões). O servidor resolve conta/categoria
///    pelo nome, ignora reenvios e, em conflito, fica com a edição mais recente.
/// 2. DOWNLOAD do que mudou no servidor desde o último cursor (num aparelho novo, tudo).
class SyncService {
  static const _batchSize = 200; // o servidor aceita até 500 por requisição

  Future<String> syncAll() async {
    final connectivity = await Connectivity().checkConnectivity();
    if (connectivity.contains(ConnectivityResult.none)) {
      return 'Sem conexão: dados continuam salvos no aparelho.';
    }
    if (!await AuthService.instance.isLoggedIn()) return 'Entre na sua conta para sincronizar.';

    var sent = 0;
    var failed = 0;
    var received = 0;
    try {
      for (final e in _entities) {
        final pending = await LocalDb.instance.pending(e.table);
        for (var i = 0; i < pending.length; i += _batchSize) {
          final chunk = pending.sublist(i, min(i + _batchSize, pending.length));
          final r = await AuthService.instance.authorizedPost(
              '/api/sync/${e.endpoint}/', {'items': chunk.map(e.toPayload).toList()});
          if (r.statusCode == 401) throw _SessionExpired();
          if (r.statusCode != 200 && r.statusCode != 207) throw _ServerError(r.statusCode);
          final body = AuthService.decodeBody(r) as Map<String, dynamic>;
          final synced = (body['synced'] as List).map((x) => x.toString()).toList();
          await LocalDb.instance.markSynced(e.table, synced);
          sent += synced.length;
          for (final err in body['errors'] as List) {
            failed++;
            final id = err is Map ? err['client_id'] : null;
            if (id is String) await LocalDb.instance.markError(e.table, id, err['errors'].toString());
          }
          // Conflitos que o servidor venceu: aplica a versão dele aqui.
          final serverVersions = (body['server_versions'] as List? ?? const [])
              .map((t) => e.fromPayload(t as Map<String, dynamic>))
              .toList();
          if (serverVersions.isNotEmpty) {
            await LocalDb.instance.applyFromServer(e.table, serverVersions, force: true);
          }
        }
      }
      for (final e in _entities) {
        received += await _pull(e);
      }
    } on _SessionExpired {
      return 'Sessão expirada. Entre novamente para sincronizar.';
    } on _ServerError catch (err) {
      return _summary(sent, failed, received, extra: 'Servidor respondeu ${err.status}. Tente mais tarde.');
    } catch (_) {
      return _summary(sent, failed, received,
          extra: 'Não foi possível falar com o servidor. Tente mais tarde.');
    }
    return _summary(sent, failed, received);
  }

  /// Baixa páginas até o servidor dizer que não há mais. Cada página é gravada junto
  /// com seu cursor, então uma interrupção retoma de onde parou.
  Future<int> _pull(_Entity e) async {
    var received = 0;
    var cursor = await LocalDb.instance.pullCursor(e.endpoint);
    while (true) {
      final r = await AuthService.instance
          .authorizedGet('/api/sync/${e.endpoint}/', cursor == null ? null : {'cursor': cursor});
      if (r.statusCode == 401) throw _SessionExpired();
      if (r.statusCode != 200) throw _ServerError(r.statusCode);
      final body = AuthService.decodeBody(r) as Map<String, dynamic>;
      final rows = (body['items'] as List).map((t) => e.fromPayload(t as Map<String, dynamic>)).toList();
      cursor = body['cursor'] as String?;
      received += await LocalDb.instance.applyFromServer(e.table, rows, entity: e.endpoint, cursor: cursor);
      if (body['has_more'] != true) return received;
    }
  }

  String _summary(int sent, int failed, int received, {String? extra}) {
    final parts = <String>[
      if (sent > 0) '$sent enviado(s).',
      if (received > 0) '$received baixado(s) do servidor.',
      if (failed > 0) '$failed recusado(s) pelo servidor.',
      if (extra != null) extra,
    ];
    return parts.isEmpty ? 'Tudo sincronizado.' : parts.join(' ');
  }
}
