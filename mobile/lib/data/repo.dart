import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import 'local_db.dart';

const defaultAccount = 'Minha carteira';
final _ymd = DateFormat('yyyy-MM-dd');
String ymd(DateTime d) => _ymd.format(d);
String ym(DateTime d) => DateFormat('yyyy-MM').format(d);
DateTime dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

/// Espaço de nomes próprio para gerar IDs determinísticos (UUID v5): a mesma despesa fixa no
/// mesmo mês gera a MESMA conta em qualquer aparelho, então não há duplicidade ao sincronizar.
const _idNamespace = '6f1c2a52-0d3e-4f4b-9a8e-1b6c7e9d2f10';
const _uuid = Uuid();
String newId() => _uuid.v4();
String stableId(String name) => _uuid.v5(_idNamespace, name);

typedef DbRow = Map<String, Object?>;

class MonthTotals {
  final int income;
  final int expense;
  const MonthTotals(this.income, this.expense);
  int get net => income - expense;
}

class BillsOverview {
  final int overdueCount, overdueCents, dueSoonCount, dueSoonCents, receivableOpenCents, payableOpenCents;
  const BillsOverview(this.overdueCount, this.overdueCents, this.dueSoonCount, this.dueSoonCents,
      this.receivableOpenCents, this.payableOpenCents);
}

/// Regras de negócio sobre o banco local. As telas falam só com esta classe.
class Repo {
  Repo._();
  static final Repo instance = Repo._();
  final LocalDb _db = LocalDb.instance;

  /// Incrementa a cada gravação; as telas escutam para se atualizar.
  final ValueNotifier<int> changes = ValueNotifier(0);
  void notify() => changes.value++;

  Future<Database> get _database => _db.database;

  // ---------------- lançamentos ----------------

  Future<List<DbRow>> transactions({String? month, String? type, String? search, String? contactId}) async {
    final where = <String>['deleted = 0'];
    final args = <Object?>[];
    if (month != null) { where.add('substr(occurred_on, 1, 7) = ?'); args.add(month); }
    if (type != null) { where.add('transaction_type = ?'); args.add(type); }
    if (contactId != null) { where.add('contact_id = ?'); args.add(contactId); }
    if (search != null && search.trim().isNotEmpty) {
      where.add('(description LIKE ? OR category_name LIKE ?)');
      args..add('%${search.trim()}%')..add('%${search.trim()}%');
    }
    return (await _database).query(LocalDb.transactions,
        where: where.join(' AND '), whereArgs: args, orderBy: 'occurred_on DESC, created_at DESC');
  }

  Future<int> balance() async {
    final rows = await (await _database).rawQuery('''
      SELECT COALESCE(SUM(CASE WHEN transaction_type = 'income' THEN amount_cents ELSE -amount_cents END), 0) AS b
      FROM transactions_local WHERE deleted = 0''');
    return (rows.first['b'] as int?) ?? 0;
  }

  Future<void> saveTransaction(DbRow row) async {
    await _db.save(LocalDb.transactions, {
      'account_name': defaultAccount,
      'notes': '',
      'created_at': LocalDb.nowStamp(),
      ...row,
    });
    notify();
  }

  /// Excluir um lançamento que quitou uma conta reabre a conta.
  Future<void> deleteTransaction(String clientId) async {
    final db = await _database;
    await db.transaction((txn) async {
      await _db.softDelete(LocalDb.transactions, clientId, txn: txn);
      final linked = await txn.query(LocalDb.bills,
          where: 'transaction_id = ? AND deleted = 0', whereArgs: [clientId]);
      for (final bill in linked) {
        await _db.save(LocalDb.bills, {...bill, 'status': 'open', 'paid_on': null, 'transaction_id': null}, txn: txn);
      }
    });
    notify();
  }

  /// Categorias já usadas (para sugerir no formulário).
  Future<List<String>> categoryNames(String type) async {
    final rows = await (await _database).rawQuery('''
      SELECT category_name AS n FROM transactions_local WHERE transaction_type = ? AND deleted = 0
      UNION SELECT category_name FROM recurring_local WHERE transaction_type = ? AND deleted = 0
      UNION SELECT category_name FROM bills_local
        WHERE (CASE kind WHEN 'payable' THEN 'expense' ELSE 'income' END) = ? AND deleted = 0
      ORDER BY 1''', [type, type, type]);
    return rows.map((r) => r['n'] as String).toList();
  }

  // ---------------- clientes e fornecedores ----------------

  Future<List<DbRow>> contacts({String? kind, String? search}) async {
    final where = <String>['deleted = 0'];
    final args = <Object?>[];
    if (kind != null) { where.add("(kind = ? OR kind = 'both')"); args.add(kind); }
    if (search != null && search.trim().isNotEmpty) {
      where.add('(name LIKE ? OR document LIKE ?)');
      args..add('%${search.trim()}%')..add('%${search.trim()}%');
    }
    return (await _database).query(LocalDb.contacts,
        where: where.join(' AND '), whereArgs: args, orderBy: 'name COLLATE NOCASE');
  }

  Future<Map<String, String>> contactNames() async {
    final rows = await (await _database).query(LocalDb.contacts, columns: ['client_id', 'name']);
    return {for (final r in rows) r['client_id'] as String: r['name'] as String};
  }

  Future<void> saveContact(DbRow row) async {
    await _db.save(LocalDb.contacts, row);
    notify();
  }

  Future<void> deleteContact(String clientId) async {
    await _db.softDelete(LocalDb.contacts, clientId);
    notify();
  }

  /// Total movimentado com um contato (entradas e saídas).
  Future<MonthTotals> contactTotals(String contactId) async {
    final rows = await (await _database).rawQuery('''
      SELECT transaction_type t, SUM(amount_cents) s FROM transactions_local
      WHERE deleted = 0 AND contact_id = ? GROUP BY transaction_type''', [contactId]);
    return _totals(rows);
  }

  // ---------------- contas a pagar e a receber ----------------

  Future<List<DbRow>> bills({String? kind, String? status, String? contactId}) async {
    final where = <String>['deleted = 0'];
    final args = <Object?>[];
    if (kind != null) { where.add('kind = ?'); args.add(kind); }
    if (status != null) { where.add('status = ?'); args.add(status); }
    if (contactId != null) { where.add('contact_id = ?'); args.add(contactId); }
    final order = status == 'open' ? 'due_date ASC' : 'COALESCE(paid_on, due_date) DESC';
    return (await _database).query(LocalDb.bills,
        where: where.join(' AND '), whereArgs: args, orderBy: order);
  }

  Future<void> saveBill(DbRow row) async {
    await _db.save(LocalDb.bills, {'account_name': defaultAccount, 'notes': '', ...row});
    notify();
  }

  Future<void> deleteBill(DbRow bill) async {
    final db = await _database;
    await db.transaction((txn) async {
      await _db.softDelete(LocalDb.bills, bill['client_id'] as String, txn: txn);
      final txId = bill['transaction_id'] as String?;
      if (txId != null) await _db.softDelete(LocalDb.transactions, txId, txn: txn);
    });
    notify();
  }

  /// Quita a conta: cria o lançamento (entrada ou saída) e liga a conta a ele.
  Future<void> payBill(DbRow bill, {required DateTime paidOn, int? amountCents, String? txId, DatabaseExecutor? txn}) async {
    Future<void> run(DatabaseExecutor t) async {
      final id = txId ?? newId();
      final cents = amountCents ?? bill['amount_cents'] as int;
      await _db.save(LocalDb.transactions, {
        'client_id': id,
        'description': bill['description'],
        'amount_cents': cents,
        'transaction_type': bill['kind'] == 'payable' ? 'expense' : 'income',
        'occurred_on': ymd(paidOn),
        'category_name': bill['category_name'],
        'account_name': bill['account_name'] ?? defaultAccount,
        'contact_id': bill['contact_id'],
        'notes': bill['notes'] ?? '',
        'created_at': LocalDb.nowStamp(),
      }, txn: t);
      await _db.save(LocalDb.bills,
          {...bill, 'status': 'paid', 'paid_on': ymd(paidOn), 'transaction_id': id}, txn: t);
    }

    if (txn != null) return run(txn);
    final db = await _database;
    await db.transaction(run);
    notify();
  }

  /// Desfaz o pagamento: exclui o lançamento gerado e volta a conta para "em aberto".
  Future<void> reopenBill(DbRow bill) async {
    final db = await _database;
    await db.transaction((txn) async {
      final txId = bill['transaction_id'] as String?;
      if (txId != null) await _db.softDelete(LocalDb.transactions, txId, txn: txn);
      await _db.save(LocalDb.bills, {...bill, 'status': 'open', 'paid_on': null, 'transaction_id': null}, txn: txn);
    });
    notify();
  }

  Future<BillsOverview> billsOverview({DateTime? now}) async {
    final today = ymd(dateOnly(now ?? DateTime.now()));
    final soon = ymd(dateOnly(now ?? DateTime.now()).add(const Duration(days: 7)));
    final r = (await (await _database).rawQuery('''
      SELECT
        SUM(CASE WHEN kind = 'payable' AND due_date < ? THEN 1 ELSE 0 END) AS oc,
        SUM(CASE WHEN kind = 'payable' AND due_date < ? THEN amount_cents ELSE 0 END) AS ov,
        SUM(CASE WHEN kind = 'payable' AND due_date BETWEEN ? AND ? THEN 1 ELSE 0 END) AS sc,
        SUM(CASE WHEN kind = 'payable' AND due_date BETWEEN ? AND ? THEN amount_cents ELSE 0 END) AS sv,
        SUM(CASE WHEN kind = 'receivable' THEN amount_cents ELSE 0 END) AS rec,
        SUM(CASE WHEN kind = 'payable' THEN amount_cents ELSE 0 END) AS pay
      FROM bills_local WHERE deleted = 0 AND status = 'open' ''', [today, today, today, soon, today, soon])).first;
    int v(String k) => (r[k] as int?) ?? 0;
    return BillsOverview(v('oc'), v('ov'), v('sc'), v('sv'), v('rec'), v('pay'));
  }

  // ---------------- despesas fixas ----------------

  Future<List<DbRow>> recurringList() async => (await _database)
      .query(LocalDb.recurring, where: 'deleted = 0', orderBy: 'active DESC, day_of_month, description');

  /// Salva a despesa fixa e atualiza as contas futuras ainda em aberto geradas por ela.
  Future<void> saveRecurring(DbRow row) async {
    final db = await _database;
    final today = ymd(dateOnly(DateTime.now()));
    await db.transaction((txn) async {
      await _db.save(LocalDb.recurring, row, txn: txn);
      final future = await txn.query(LocalDb.bills,
          where: "recurring_id = ? AND status = 'open' AND deleted = 0 AND due_date >= ?",
          whereArgs: [row['client_id'], today]);
      for (final bill in future) {
        if (row['active'] == 0) {
          await _db.softDelete(LocalDb.bills, bill['client_id'] as String, txn: txn);
          continue;
        }
        await _db.save(LocalDb.bills, {
          ...bill,
          'description': row['description'],
          'amount_cents': row['amount_cents'],
          'category_name': row['category_name'],
          'contact_id': row['contact_id'],
          'kind': row['transaction_type'] == 'income' ? 'receivable' : 'payable',
        }, txn: txn);
      }
    });
    await generateRecurringBills();
  }

  /// Exclui a despesa fixa e as contas futuras em aberto dela (as vencidas continuam visíveis).
  Future<void> deleteRecurring(String clientId) async {
    final db = await _database;
    final today = ymd(dateOnly(DateTime.now()));
    await db.transaction((txn) async {
      await _db.softDelete(LocalDb.recurring, clientId, txn: txn);
      final future = await txn.query(LocalDb.bills,
          where: "recurring_id = ? AND status = 'open' AND deleted = 0 AND due_date >= ?",
          whereArgs: [clientId, today]);
      for (final bill in future) {
        await _db.softDelete(LocalDb.bills, bill['client_id'] as String, txn: txn);
      }
    });
    notify();
  }

  /// Gera as contas das despesas fixas até 31 dias à frente e quita automaticamente as que
  /// estão marcadas como "lançar automaticamente" e já venceram. Idempotente: pode rodar a
  /// qualquer momento (abertura do app, após sincronizar) sem duplicar nada.
  Future<int> generateRecurringBills({DateTime? now}) async {
    final today = dateOnly(now ?? DateTime.now());
    final horizon = today.add(const Duration(days: 31));
    final earliest = DateTime(today.year, today.month - 36); // limite de retroativo
    final db = await _database;
    var created = 0;
    await db.transaction((txn) async {
      final recs = await txn.query(LocalDb.recurring, where: 'deleted = 0 AND active = 1');
      for (final rec in recs) {
        final start = DateTime.parse(rec['start_date'] as String);
        final endRaw = rec['end_date'] as String?;
        final end = endRaw == null || endRaw.isEmpty ? null : DateTime.parse(endRaw);
        final day = rec['day_of_month'] as int;
        var month = DateTime(start.year, start.month);
        if (month.isBefore(earliest)) month = earliest;
        while (!month.isAfter(horizon)) {
          final lastDay = DateTime(month.year, month.month + 1, 0).day;
          final due = DateTime(month.year, month.month, min(day, lastDay));
          final inRange = !due.isBefore(start) && (end == null || !due.isAfter(end)) && !due.isAfter(horizon);
          if (inRange) {
            final billId = stableId('bill:${rec['client_id']}:${ym(month)}');
            // Uma conta excluída continua no banco (deleted = 1), então não é recriada.
            if (await _db.byId(LocalDb.bills, billId, txn: txn) == null) {
              await _db.save(LocalDb.bills, {
                'client_id': billId,
                'kind': rec['transaction_type'] == 'income' ? 'receivable' : 'payable',
                'description': rec['description'],
                'amount_cents': rec['amount_cents'],
                'due_date': ymd(due),
                'account_name': rec['account_name'],
                'category_name': rec['category_name'],
                'contact_id': rec['contact_id'],
                'recurring_id': rec['client_id'],
                'transaction_id': null,
                'status': 'open',
                'paid_on': null,
                'notes': '',
              }, txn: txn);
              created++;
            }
          }
          month = DateTime(month.year, month.month + 1);
        }
      }
      // Lançamento automático no vencimento.
      final autoIds = recs.where((r) => r['auto_post'] == 1).map((r) => r['client_id']).toList();
      if (autoIds.isNotEmpty) {
        final marks = List.filled(autoIds.length, '?').join(',');
        final due = await txn.query(LocalDb.bills,
            where: "deleted = 0 AND status = 'open' AND due_date <= ? AND recurring_id IN ($marks)",
            whereArgs: [ymd(today), ...autoIds]);
        for (final bill in due) {
          await payBill(bill,
              paidOn: DateTime.parse(bill['due_date'] as String),
              txId: stableId('tx:${bill['client_id']}'),
              txn: txn);
        }
      }
    });
    notify();
    return created;
  }

  // ---------------- relatórios ----------------

  MonthTotals _totals(List<DbRow> rows) {
    var income = 0, expense = 0;
    for (final r in rows) {
      final s = (r['s'] as int?) ?? 0;
      if (r['t'] == 'income') { income = s; } else { expense = s; }
    }
    return MonthTotals(income, expense);
  }

  Future<MonthTotals> monthTotals(String month) async {
    final rows = await (await _database).rawQuery('''
      SELECT transaction_type t, SUM(amount_cents) s FROM transactions_local
      WHERE deleted = 0 AND substr(occurred_on, 1, 7) = ? GROUP BY transaction_type''', [month]);
    return _totals(rows);
  }

  /// Totais por categoria no mês, do maior para o menor.
  Future<List<MapEntry<String, int>>> byCategory(String month, String type) async {
    final rows = await (await _database).rawQuery('''
      SELECT category_name n, SUM(amount_cents) s FROM transactions_local
      WHERE deleted = 0 AND transaction_type = ? AND substr(occurred_on, 1, 7) = ?
      GROUP BY category_name ORDER BY s DESC''', [type, month]);
    return rows.map((r) => MapEntry(r['n'] as String, (r['s'] as int?) ?? 0)).toList();
  }

  /// Entradas e saídas dos últimos [count] meses terminando em [lastMonth] (inclusive).
  Future<List<MapEntry<String, MonthTotals>>> monthlySeries(DateTime lastMonth, {int count = 6}) async {
    final months = [for (var i = count - 1; i >= 0; i--) ym(DateTime(lastMonth.year, lastMonth.month - i))];
    final rows = await (await _database).rawQuery('''
      SELECT substr(occurred_on, 1, 7) m, transaction_type t, SUM(amount_cents) s FROM transactions_local
      WHERE deleted = 0 AND substr(occurred_on, 1, 7) BETWEEN ? AND ?
      GROUP BY m, t''', [months.first, months.last]);
    return [
      for (final m in months) MapEntry(m, _totals(rows.where((r) => r['m'] == m).toList())),
    ];
  }

  /// Contas a pagar/receber com vencimento no mês (abertas e pagas).
  Future<Map<String, int>> billsInMonth(String month) async {
    final rows = await (await _database).rawQuery('''
      SELECT kind || ':' || status k, SUM(amount_cents) s FROM bills_local
      WHERE deleted = 0 AND status != 'canceled' AND substr(due_date, 1, 7) = ?
      GROUP BY kind, status''', [month]);
    return {for (final r in rows) r['k'] as String: (r['s'] as int?) ?? 0};
  }
}
