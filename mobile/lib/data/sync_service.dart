import 'package:flutter/foundation.dart';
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

  /// Colunas de dinheiro: nome local (centavos) -> nome na API (decimal).
  /// Valores nulos (ex.: custo desconhecido) viajam como null.
  final Map<String, String> money;
  const _Entity(
    this.endpoint,
    this.table,
    this.fields, {
    this.bools = const {},
    this.hasCreatedAt = false,
    this.money = const {'amount_cents': 'amount'},
  });

  Map<String, Object?> toPayload(Map<String, Object?> row) {
    final out = <String, Object?>{
      'client_id': row['client_id'],
      'client_updated_at': row['updated_at'],
      'deleted': row['deleted'] == 1,
    };
    for (final f in fields) {
      final apiName = money[f];
      if (apiName != null) {
        final cents = row[f] as int?;
        out[apiName] = cents == null ? null : centsToDecimalString(cents);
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
      final apiName = money[f];
      if (apiName != null) {
        final value = t[apiName];
        if (value == null) {
          row[f] = null;
        } else {
          final cents = decimalStringToCents(value.toString());
          if (cents == null)
            throw FormatException('Valor inválido do servidor: $value');
          row[f] = cents;
        }
      } else if (bools.contains(f)) {
        row[f] = t[f] == true ? 1 : 0;
      } else {
        row[f] =
            t[f] ??
            (f == 'notes' ||
                    f == 'address' ||
                    f == 'payment_method' ||
                    f == 'down_payment_method'
                ? ''
                : null);
      }
    }
    if (hasCreatedAt) row['created_at'] = t['created_at'] ?? LocalDb.nowStamp();
    return row;
  }
}

/// Ordem importa: quem é referenciado vem antes
/// (contato/produto -> fixa -> lançamento -> conta -> venda -> parcela).
const _entities = [
  _Entity('contacts', LocalDb.contacts, [
    'name',
    'kind',
    'document',
    'phone',
    'address',
    'email',
    'notes',
  ]),
  _Entity(
    'products',
    LocalDb.products,
    ['name', 'cost_cents', 'price_cents', 'stock', 'min_stock', 'notes'],
    money: {'cost_cents': 'cost', 'price_cents': 'price'},
  ),
  _Entity(
    'recurring-expenses',
    LocalDb.recurring,
    [
      'description',
      'amount_cents',
      'transaction_type',
      'account_name',
      'category_name',
      'contact_id',
      'day_of_month',
      'start_date',
      'end_date',
      'auto_post',
      'active',
      'notes',
    ],
    bools: {'auto_post', 'active'},
  ),
  _Entity('transactions', LocalDb.transactions, [
    'description',
    'amount_cents',
    'transaction_type',
    'occurred_on',
    'account_name',
    'category_name',
    'contact_id',
    'notes',
  ], hasCreatedAt: true),
  _Entity('bills', LocalDb.bills, [
    'kind',
    'description',
    'amount_cents',
    'due_date',
    'account_name',
    'category_name',
    'contact_id',
    'recurring_id',
    'transaction_id',
    'status',
    'paid_on',
    'notes',
    'payment_method',
  ]),
  _Entity(
    'sales',
    LocalDb.sales,
    [
      'contact_id',
      'description',
      'quantity',
      'total_cents',
      'sold_on',
      'installments_count',
      'first_due_date',
      'due_day',
      'account_name',
      'category_name',
      'notes',
      'product_id',
      'cost_cents',
      'down_payment_cents',
      'down_payment_transaction_id',
      'payment_method',
      'down_payment_method',
    ],
    money: {
      'total_cents': 'total',
      'cost_cents': 'cost',
      'down_payment_cents': 'down_payment',
    },
  ),
  _Entity(
    'note-scans',
    LocalDb.noteScans,
    ['contact_id', 'sale_id', 'file_name', 'title', 'notes'],
    money: {},
    hasCreatedAt: true,
  ),
  _Entity(
    'installments',
    LocalDb.installments,
    [
      'sale_id',
      'contact_id',
      'number',
      'amount_cents',
      'due_date',
      'status',
      'paid_on',
      'paid_cents',
      'bill_id',
      'transaction_id',
      'payment_method',
    ],
    money: {'amount_cents': 'amount', 'paid_cents': 'paid'},
  ),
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
    if (!await AuthService.instance.isLoggedIn())
      return 'Entre na sua conta para sincronizar.';

    var sent = 0;
    var failed = 0;
    var received = 0;
    try {
      for (final e in _entities) {
        final pending = await LocalDb.instance.pending(e.table);
        for (var i = 0; i < pending.length; i += _batchSize) {
          final chunk = pending.sublist(i, min(i + _batchSize, pending.length));
          final r = await AuthService.instance.authorizedPost(
            '/api/sync/${e.endpoint}/',
            {'items': chunk.map(e.toPayload).toList()},
          );
          if (r.statusCode == 401) throw _SessionExpired();
          if (r.statusCode != 200 && r.statusCode != 207)
            throw _ServerError(r.statusCode);
          final body = AuthService.decodeBody(r) as Map<String, dynamic>;
          final synced = (body['synced'] as List)
              .map((x) => x.toString())
              .toList();
          await LocalDb.instance.markSynced(e.table, synced);
          sent += synced.length;
          for (final err in body['errors'] as List) {
            failed++;
            final id = err is Map ? err['client_id'] : null;
            if (id is String)
              await LocalDb.instance.markError(
                e.table,
                id,
                err['errors'].toString(),
              );
          }
          // Conflitos que o servidor venceu: aplica a versão dele aqui.
          final serverVersions = (body['server_versions'] as List? ?? const [])
              .map((t) => e.fromPayload(t as Map<String, dynamic>))
              .toList();
          if (serverVersions.isNotEmpty) {
            await LocalDb.instance.applyFromServer(
              e.table,
              serverVersions,
              force: true,
            );
          }
        }
      }
      for (final e in _entities) {
        received += await _pull(e);
      }
    } on _SessionExpired {
      return 'Sessão expirada. Entre novamente para sincronizar.';
    } on _ServerError catch (err) {
      return _summary(
        sent,
        failed,
        received,
        extra: 'Servidor respondeu ${err.status}. Tente mais tarde.',
      );
    } catch (_) {
      return _summary(
        sent,
        failed,
        received,
        extra: 'Não foi possível falar com o servidor. Tente mais tarde.',
      );
    }
    return _summary(sent, failed, received);
  }

  /// Baixa páginas até o servidor dizer que não há mais. Cada página é gravada junto
  /// com seu cursor, então uma interrupção retoma de onde parou.
  Future<int> _pull(_Entity e) async {
    var received = 0;
    var cursor = await LocalDb.instance.pullCursor(e.endpoint);
    while (true) {
      final r = await AuthService.instance.authorizedGet(
        '/api/sync/${e.endpoint}/',
        cursor == null ? null : {'cursor': cursor},
      );
      if (r.statusCode == 401) throw _SessionExpired();
      if (r.statusCode != 200) throw _ServerError(r.statusCode);
      final body = AuthService.decodeBody(r) as Map<String, dynamic>;
      final rows = (body['items'] as List)
          .map((t) => e.fromPayload(t as Map<String, dynamic>))
          .toList();
      cursor = body['cursor'] as String?;
      received += await LocalDb.instance.applyFromServer(
        e.table,
        rows,
        entity: e.endpoint,
        cursor: cursor,
      );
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

/// Só para testes: conversão local <-> API de uma entidade pelo nome do endpoint.
@visibleForTesting
({
  Map<String, Object?> Function(Map<String, Object?>) toPayload,
  Map<String, Object?> Function(Map<String, dynamic>) fromPayload,
})
syncEntityForTest(String endpoint) {
  final e = _entities.firstWhere((x) => x.endpoint == endpoint);
  return (toPayload: e.toPayload, fromPayload: e.fromPayload);
}

/// Só para testes: endpoints sincronizados, na ordem de envio.
@visibleForTesting
List<String> get syncEndpointsForTest => [
  for (final e in _entities) e.endpoint,
];
