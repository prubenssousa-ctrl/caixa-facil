import 'package:flutter/foundation.dart';
import 'package:path/path.dart';
import 'package:sqflite/sqflite.dart';

/// Banco local (SQLite). Tudo é gravado aqui primeiro e sincronizado depois.
///
/// Colunas comuns às tabelas sincronizadas:
/// - client_id: UUID gerado no aparelho;
/// - updated_at: momento da última edição local (UTC, ISO 8601) — decide conflitos;
/// - deleted: exclusão lógica (1), para a exclusão chegar ao servidor e aos outros aparelhos;
/// - sync_status: 'pending' (falta enviar) ou 'synced'; sync_error: motivo de recusa.
class LocalDb {
  LocalDb._();
  static final LocalDb instance = LocalDb._();
  Future<Database>? _opening;

  static const transactions = 'transactions_local';
  static const contacts = 'contacts_local';
  static const recurring = 'recurring_local';
  static const bills = 'bills_local';
  static const sales = 'sales_local';
  static const installments = 'installments_local';
  static const products = 'products_local';
  static const noteScans = 'note_scans_local';

  static const _txV2 = '''
    CREATE TABLE transactions_local(
      client_id TEXT PRIMARY KEY,
      description TEXT NOT NULL,
      amount_cents INTEGER NOT NULL,
      transaction_type TEXT NOT NULL,
      occurred_on TEXT NOT NULL,
      category_name TEXT NOT NULL,
      account_name TEXT NOT NULL,
      notes TEXT NOT NULL DEFAULT '',
      sync_status TEXT NOT NULL DEFAULT 'pending',
      sync_error TEXT,
      created_at TEXT NOT NULL
    )
  ''';
  static const _syncCols = '''
      deleted INTEGER NOT NULL DEFAULT 0,
      updated_at TEXT,
      sync_status TEXT NOT NULL DEFAULT 'pending',
      sync_error TEXT
  ''';

  Future<Database> get database => _opening ??= _open();

  String? _testPath;

  /// Só para testes: passa a usar outro arquivo de banco.
  @visibleForTesting
  void useTestDatabase(String path) {
    _testPath = path;
    _opening = null;
  }

  Future<Database> _open() async {
    final pathDb =
        _testPath ?? join(await getDatabasesPath(), 'caixa_facil.db');
    return openDatabase(
      pathDb,
      version: 10,
      onCreate: (db, version) async {
        await db.execute(_txV2);
        await _migrate(db, 2);
      },
      onUpgrade: (db, oldVersion, newVersion) => _migrate(db, oldVersion),
    );
  }

  /// Aplica as migrações a partir de [from] até a versão atual.
  Future<void> _migrate(Database db, int from) async {
    if (from < 2) {
      // v1 guardava "amount REAL" (double). Migra para centavos inteiros.
      await db.execute(
        'ALTER TABLE transactions_local RENAME TO transactions_local_v1',
      );
      await db.execute(_txV2);
      await db.execute('''
        INSERT INTO transactions_local(client_id, description, amount_cents, transaction_type,
          occurred_on, category_name, account_name, notes, sync_status, created_at)
        SELECT client_id, description, CAST(ROUND(amount * 100) AS INTEGER), transaction_type,
          occurred_on, category_name, account_name, notes, sync_status, created_at
        FROM transactions_local_v1
      ''');
      await db.execute('DROP TABLE transactions_local_v1');
    }
    if (from < 3) {
      await db.execute(
        'CREATE TABLE sync_meta(key TEXT PRIMARY KEY, value TEXT NOT NULL)',
      );
    }
    if (from < 4) {
      // Edição/exclusão sincronizadas, contatos, despesas fixas e contas a pagar/receber.
      await db.execute(
        'ALTER TABLE transactions_local ADD COLUMN contact_id TEXT',
      );
      await db.execute(
        'ALTER TABLE transactions_local ADD COLUMN deleted INTEGER NOT NULL DEFAULT 0',
      );
      // Sem carimbo nos registros antigos: o servidor mantém a versão dele em caso de dúvida.
      await db.execute(
        'ALTER TABLE transactions_local ADD COLUMN updated_at TEXT',
      );
      await db.execute('''
        CREATE TABLE contacts_local(
          client_id TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          kind TEXT NOT NULL DEFAULT 'customer',
          document TEXT NOT NULL DEFAULT '',
          phone TEXT NOT NULL DEFAULT '',
          email TEXT NOT NULL DEFAULT '',
          notes TEXT NOT NULL DEFAULT '',
          $_syncCols
        )''');
      await db.execute('''
        CREATE TABLE recurring_local(
          client_id TEXT PRIMARY KEY,
          description TEXT NOT NULL,
          amount_cents INTEGER NOT NULL,
          transaction_type TEXT NOT NULL DEFAULT 'expense',
          account_name TEXT NOT NULL,
          category_name TEXT NOT NULL,
          contact_id TEXT,
          day_of_month INTEGER NOT NULL,
          start_date TEXT NOT NULL,
          end_date TEXT,
          auto_post INTEGER NOT NULL DEFAULT 0,
          active INTEGER NOT NULL DEFAULT 1,
          notes TEXT NOT NULL DEFAULT '',
          $_syncCols
        )''');
      await db.execute('''
        CREATE TABLE bills_local(
          client_id TEXT PRIMARY KEY,
          kind TEXT NOT NULL,
          description TEXT NOT NULL,
          amount_cents INTEGER NOT NULL,
          due_date TEXT NOT NULL,
          account_name TEXT NOT NULL,
          category_name TEXT NOT NULL,
          contact_id TEXT,
          recurring_id TEXT,
          transaction_id TEXT,
          status TEXT NOT NULL DEFAULT 'open',
          paid_on TEXT,
          notes TEXT NOT NULL DEFAULT '',
          $_syncCols
        )''');
      await db.execute('CREATE INDEX bills_due_idx ON bills_local(due_date)');
      await db.execute(
        'CREATE INDEX tx_occurred_idx ON transactions_local(occurred_on)',
      );
      // O cursor de download passa a ser um por entidade.
      await db.execute(
        "UPDATE sync_meta SET key = 'pull_cursor:transactions' WHERE key = 'pull_cursor'",
      );
    }
    if (from < 5) {
      // Vendas parceladas por cliente: a venda guarda produto/total/parcelas e
      // cada parcela aponta para a conta a receber correspondente (bill_id),
      // que é quem gera lembrete de vencimento e, ao quitar, o lançamento.
      // Vendas/parcelas ainda não sincronizam (backend sem essas entidades);
      // as contas e lançamentos gerados sincronizam como antes.
      await db.execute('''
        CREATE TABLE sales_local(
          client_id TEXT PRIMARY KEY,
          contact_id TEXT NOT NULL,
          description TEXT NOT NULL,
          quantity INTEGER NOT NULL DEFAULT 1,
          total_cents INTEGER NOT NULL,
          sold_on TEXT NOT NULL,
          installments_count INTEGER NOT NULL,
          first_due_date TEXT NOT NULL,
          due_day INTEGER NOT NULL,
          account_name TEXT NOT NULL,
          category_name TEXT NOT NULL DEFAULT 'Vendas',
          notes TEXT NOT NULL DEFAULT '',
          $_syncCols
        )''');
      await db.execute('''
        CREATE TABLE installments_local(
          client_id TEXT PRIMARY KEY,
          sale_id TEXT NOT NULL,
          contact_id TEXT NOT NULL,
          number INTEGER NOT NULL,
          amount_cents INTEGER NOT NULL,
          due_date TEXT NOT NULL,
          status TEXT NOT NULL DEFAULT 'open',
          paid_on TEXT,
          paid_cents INTEGER,
          bill_id TEXT,
          transaction_id TEXT,
          $_syncCols
        )''');
      await db.execute(
        'CREATE INDEX sales_contact_idx ON sales_local(contact_id)',
      );
      await db.execute(
        'CREATE INDEX installments_sale_idx ON installments_local(sale_id)',
      );
      await db.execute(
        'CREATE INDEX installments_due_idx ON installments_local(due_date)',
      );
      await db.execute(
        'CREATE INDEX installments_bill_idx ON installments_local(bill_id)',
      );
    }
    if (from < 6) {
      // Produtos com custo/preço/estoque (v1.4.0, modelo das fotos da loja).
      // A venda passa a guardar o produto escolhido e o custo total, para o
      // lucro estimado; vendas antigas ficam com custo nulo (sem inventar).
      await db.execute('''
        CREATE TABLE products_local(
          client_id TEXT PRIMARY KEY,
          name TEXT NOT NULL,
          cost_cents INTEGER NOT NULL DEFAULT 0,
          price_cents INTEGER NOT NULL DEFAULT 0,
          stock INTEGER NOT NULL DEFAULT 0,
          min_stock INTEGER NOT NULL DEFAULT 5,
          notes TEXT NOT NULL DEFAULT '',
          $_syncCols
        )''');
      await db.execute(
        'CREATE INDEX products_name_idx ON products_local(name)',
      );
      await db.execute('ALTER TABLE sales_local ADD COLUMN product_id TEXT');
      await db.execute('ALTER TABLE sales_local ADD COLUMN cost_cents INTEGER');
    }
    if (from < 7) {
      // Endereço do cliente (pedido do Pedro em 26/12/2026). Clientes que já
      // existem ficam com endereço vazio; nada é perdido na migração.
      await db.execute(
        "ALTER TABLE contacts_local ADD COLUMN address TEXT NOT NULL DEFAULT ''",
      );
    }
    if (from < 8) {
      // Entrada paga na hora da compra (pedido do Pedro em 26/12/2026):
      // o restante é parcelado. Vendas antigas ficam com entrada 0 e sem
      // lançamento ligado; nada é perdido na migração.
      await db.execute(
        'ALTER TABLE sales_local ADD COLUMN down_payment_cents INTEGER NOT NULL DEFAULT 0',
      );
      await db.execute(
        'ALTER TABLE sales_local ADD COLUMN down_payment_transaction_id TEXT',
      );
    }
    if (from < 9) {
      // Notas de venda digitalizadas (pedido do Pedro em 27/12/2026): a
      // imagem fica em arquivo na pasta do app (file_name); aqui vão os
      // metadados ligados ao cliente e, quando houver, à venda.
      await db.execute('''
        CREATE TABLE note_scans_local(
          client_id TEXT PRIMARY KEY,
          contact_id TEXT NOT NULL,
          sale_id TEXT,
          file_name TEXT NOT NULL,
          title TEXT NOT NULL DEFAULT '',
          notes TEXT NOT NULL DEFAULT '',
          created_at TEXT NOT NULL,
          $_syncCols
        )''');
      await db.execute(
        'CREATE INDEX note_scans_contact_idx ON note_scans_local(contact_id)',
      );
      await db.execute(
        'CREATE INDEX note_scans_sale_idx ON note_scans_local(sale_id)',
      );
    }
    if (from < 10) {
      // Forma de pagamento (pedido do Pedro em 30/12/2026): cartão, Pix,
      // a prazo ou dinheiro. Fica na venda, na entrada e em cada parcela
      // recebida (e na conta a receber ligada). Registros antigos ficam
      // com forma vazia (não informada); nada é perdido na migração.
      await db.execute(
        "ALTER TABLE sales_local ADD COLUMN payment_method TEXT NOT NULL DEFAULT ''",
      );
      await db.execute(
        "ALTER TABLE sales_local ADD COLUMN down_payment_method TEXT NOT NULL DEFAULT ''",
      );
      await db.execute(
        "ALTER TABLE installments_local ADD COLUMN payment_method TEXT NOT NULL DEFAULT ''",
      );
      await db.execute(
        "ALTER TABLE bills_local ADD COLUMN payment_method TEXT NOT NULL DEFAULT ''",
      );
    }
  }

  static String nowStamp() => DateTime.now().toUtc().toIso8601String();

  // ---------- operações genéricas ----------

  /// Cria ou substitui um registro completo, marcando-o como pendente de envio.
  Future<void> save(
    String table,
    Map<String, Object?> row, {
    DatabaseExecutor? txn,
  }) async {
    final exec = txn ?? await database;
    await exec.insert(table, {
      ...row,
      'deleted': row['deleted'] ?? 0,
      'updated_at': nowStamp(),
      'sync_status': 'pending',
      'sync_error': null,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Exclusão lógica: some das telas e é enviada ao servidor na próxima sincronização.
  Future<void> softDelete(
    String table,
    String clientId, {
    DatabaseExecutor? txn,
  }) async {
    final exec = txn ?? await database;
    await exec.update(
      table,
      {
        'deleted': 1,
        'updated_at': nowStamp(),
        'sync_status': 'pending',
        'sync_error': null,
      },
      where: 'client_id = ?',
      whereArgs: [clientId],
    );
  }

  Future<Map<String, Object?>?> byId(
    String table,
    String clientId, {
    DatabaseExecutor? txn,
  }) async {
    final exec = txn ?? await database;
    final rows = await exec.query(
      table,
      where: 'client_id = ?',
      whereArgs: [clientId],
    );
    return rows.isEmpty ? null : rows.first;
  }

  Future<List<Map<String, Object?>>> pending(String table) async {
    final db = await database;
    return db.query(table, where: "sync_status = 'pending'");
  }

  Future<void> markSynced(String table, List<String> clientIds) async {
    if (clientIds.isEmpty) return;
    final db = await database;
    final batch = db.batch();
    for (final id in clientIds) {
      batch.update(
        table,
        {'sync_status': 'synced', 'sync_error': null},
        where: 'client_id = ?',
        whereArgs: [id],
      );
    }
    await batch.commit(noResult: true);
  }

  /// Registra o motivo da recusa; o item continua pendente para nova tentativa.
  Future<void> markError(String table, String clientId, String message) async {
    final db = await database;
    await db.update(
      table,
      {'sync_error': message},
      where: 'client_id = ?',
      whereArgs: [clientId],
    );
  }

  Future<String?> pullCursor(String entity) async {
    final db = await database;
    final rows = await db.query(
      'sync_meta',
      where: 'key = ?',
      whereArgs: ['pull_cursor:$entity'],
    );
    return rows.isEmpty ? null : rows.first['value'] as String;
  }

  /// Ao sair da conta, o próximo login baixa tudo de novo.
  Future<void> resetPullCursors() async {
    final db = await database;
    await db.delete('sync_meta', where: "key LIKE 'pull_cursor%'");
  }

  /// Grava registros vindos do servidor e o novo cursor na MESMA transação.
  /// Registros com edição local ainda não enviada são preservados (a edição local vai ao
  /// servidor no próximo envio, e lá vence a mais recente). Com [force], sobrescreve sempre
  /// (usado quando o servidor já decidiu o conflito). Retorna quantos eram novos aqui.
  Future<int> applyFromServer(
    String table,
    List<Map<String, Object?>> rows, {
    String? entity,
    String? cursor,
    bool force = false,
  }) async {
    final db = await database;
    return db.transaction((txn) async {
      var created = 0;
      for (final row in rows) {
        final current = await byId(table, row['client_id'] as String, txn: txn);
        if (current == null) {
          // Exclusões de algo que nunca esteve aqui também são guardadas (não contam como novas),
          // para o gerador de despesas fixas não recriar uma conta excluída.
          if (row['deleted'] != 1) created++;
        } else if (!force && current['sync_status'] == 'pending') {
          continue;
        }
        await txn.insert(
          table,
          row,
          conflictAlgorithm: ConflictAlgorithm.replace,
        );
      }
      if (entity != null && cursor != null) {
        await txn.insert('sync_meta', {
          'key': 'pull_cursor:$entity',
          'value': cursor,
        }, conflictAlgorithm: ConflictAlgorithm.replace);
      }
      return created;
    });
  }
}
