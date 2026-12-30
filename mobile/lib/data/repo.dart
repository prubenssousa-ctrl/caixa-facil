import 'dart:math';
import 'package:flutter/foundation.dart';
import 'package:intl/intl.dart';
import 'package:sqflite/sqflite.dart';
import 'package:uuid/uuid.dart';
import 'dashboard.dart';
import 'installments.dart';
import 'local_db.dart';
import 'payment_method.dart';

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
  final int overdueCount,
      overdueCents,
      dueSoonCount,
      dueSoonCents,
      receivableOpenCents,
      payableOpenCents;
  const BillsOverview(
    this.overdueCount,
    this.overdueCents,
    this.dueSoonCount,
    this.dueSoonCents,
    this.receivableOpenCents,
    this.payableOpenCents,
  );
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

  Future<List<DbRow>> transactions({
    String? month,
    String? type,
    String? search,
    String? contactId,
  }) async {
    final where = <String>['deleted = 0'];
    final args = <Object?>[];
    if (month != null) {
      where.add('substr(occurred_on, 1, 7) = ?');
      args.add(month);
    }
    if (type != null) {
      where.add('transaction_type = ?');
      args.add(type);
    }
    if (contactId != null) {
      where.add('contact_id = ?');
      args.add(contactId);
    }
    if (search != null && search.trim().isNotEmpty) {
      where.add('(description LIKE ? OR category_name LIKE ?)');
      args
        ..add('%${search.trim()}%')
        ..add('%${search.trim()}%');
    }
    return (await _database).query(
      LocalDb.transactions,
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'occurred_on DESC, created_at DESC',
    );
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

  /// Excluir um lançamento que quitou uma conta reabre a conta
  /// (e a parcela da venda, se a conta era uma parcela).
  Future<void> deleteTransaction(String clientId) async {
    final db = await _database;
    await db.transaction((txn) async {
      await _db.softDelete(LocalDb.transactions, clientId, txn: txn);
      final linked = await txn.query(
        LocalDb.bills,
        where: 'transaction_id = ? AND deleted = 0',
        whereArgs: [clientId],
      );
      for (final bill in linked) {
        await _db.save(LocalDb.bills, {
          ...bill,
          'status': 'open',
          'paid_on': null,
          'transaction_id': null,
          'payment_method': '',
        }, txn: txn);
        await _syncInstallmentForBill(
          txn,
          bill['client_id'] as String,
          status: 'open',
          paidOn: null,
          paidCents: null,
          transactionId: null,
          paymentMethod: '',
        );
      }
    });
    notify();
  }

  /// Mantém a parcela ligada a uma conta coerente com ela (pagar/desfazer/
  /// excluir pela ficha do cliente ou pela aba Contas dá no mesmo).
  Future<void> _syncInstallmentForBill(
    DatabaseExecutor txn,
    String billId, {
    required String status,
    required String? paidOn,
    required int? paidCents,
    required String? transactionId,
    String paymentMethod = '',
  }) async {
    final rows = await txn.query(
      LocalDb.installments,
      where: 'bill_id = ? AND deleted = 0',
      whereArgs: [billId],
    );
    for (final p in rows) {
      await _db.save(LocalDb.installments, {
        ...p,
        'status': status,
        'paid_on': paidOn,
        'paid_cents': paidCents,
        'transaction_id': transactionId,
        'payment_method': paymentMethod,
      }, txn: txn);
    }
  }

  /// Categorias já usadas (para sugerir no formulário).
  Future<List<String>> categoryNames(String type) async {
    final rows = await (await _database).rawQuery(
      '''
      SELECT category_name AS n FROM transactions_local WHERE transaction_type = ? AND deleted = 0
      UNION SELECT category_name FROM recurring_local WHERE transaction_type = ? AND deleted = 0
      UNION SELECT category_name FROM bills_local
        WHERE (CASE kind WHEN 'payable' THEN 'expense' ELSE 'income' END) = ? AND deleted = 0
      ORDER BY 1''',
      [type, type, type],
    );
    return rows.map((r) => r['n'] as String).toList();
  }

  // ---------------- clientes e fornecedores ----------------

  Future<List<DbRow>> contacts({String? kind, String? search}) async {
    final where = <String>['deleted = 0'];
    final args = <Object?>[];
    if (kind != null) {
      where.add("(kind = ? OR kind = 'both')");
      args.add(kind);
    }
    if (search != null && search.trim().isNotEmpty) {
      where.add(
        '(name LIKE ? OR document LIKE ? OR phone LIKE ? OR address LIKE ?)',
      );
      final q = '%${search.trim()}%';
      args
        ..add(q)
        ..add(q)
        ..add(q)
        ..add(q);
    }
    return (await _database).query(
      LocalDb.contacts,
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'name COLLATE NOCASE',
    );
  }

  Future<Map<String, String>> contactNames() async {
    final rows = await (await _database).query(
      LocalDb.contacts,
      columns: ['client_id', 'name'],
    );
    return {
      for (final r in rows) r['client_id'] as String: r['name'] as String,
    };
  }

  Future<void> saveContact(DbRow row) async {
    // Lista branca: a ficha do cliente passa a linha com colunas de resumo
    // (vendas/totais) que não existem na tabela de contatos.
    await _db.save(LocalDb.contacts, {
      for (final f in [
        'client_id',
        'name',
        'kind',
        'document',
        'phone',
        'address',
        'email',
        'notes',
      ])
        // Endereço é novo: linha antiga (sem a chave) salva como vazio.
        f: row[f] ?? (f == 'address' ? '' : null),
    });
    notify();
  }

  Future<void> deleteContact(String clientId) async {
    await _db.softDelete(LocalDb.contacts, clientId);
    notify();
  }

  /// Total movimentado com um contato (entradas e saídas).
  Future<MonthTotals> contactTotals(String contactId) async {
    final rows = await (await _database).rawQuery(
      '''
      SELECT transaction_type t, SUM(amount_cents) s FROM transactions_local
      WHERE deleted = 0 AND contact_id = ? GROUP BY transaction_type''',
      [contactId],
    );
    return _totals(rows);
  }

  // ---------------- contas a pagar e a receber ----------------

  Future<List<DbRow>> bills({
    String? kind,
    String? status,
    String? contactId,
  }) async {
    final where = <String>['deleted = 0'];
    final args = <Object?>[];
    if (kind != null) {
      where.add('kind = ?');
      args.add(kind);
    }
    if (status != null) {
      where.add('status = ?');
      args.add(status);
    }
    if (contactId != null) {
      where.add('contact_id = ?');
      args.add(contactId);
    }
    final order = status == 'open'
        ? 'due_date ASC'
        : 'COALESCE(paid_on, due_date) DESC';
    return (await _database).query(
      LocalDb.bills,
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: order,
    );
  }

  Future<void> saveBill(DbRow row) async {
    final db = await _database;
    await db.transaction((txn) async {
      await _db.save(LocalDb.bills, {
        'account_name': defaultAccount,
        'notes': '',
        ...row,
      }, txn: txn);
      // Conta que é parcela de venda: valor/vencimento editados aqui
      // refletem na parcela da ficha do cliente.
      final linked = await txn.query(
        LocalDb.installments,
        where: 'bill_id = ? AND deleted = 0',
        whereArgs: [row['client_id']],
      );
      for (final p in linked) {
        await _db.save(LocalDb.installments, {
          ...p,
          'amount_cents': row['amount_cents'],
          'due_date': row['due_date'],
        }, txn: txn);
      }
    });
    notify();
  }

  Future<void> deleteBill(DbRow bill) async {
    final db = await _database;
    await db.transaction((txn) async {
      await _db.softDelete(
        LocalDb.bills,
        bill['client_id'] as String,
        txn: txn,
      );
      final txId = bill['transaction_id'] as String?;
      if (txId != null)
        await _db.softDelete(LocalDb.transactions, txId, txn: txn);
      // Se era parcela de venda, a parcela some da ficha junto.
      final linked = await txn.query(
        LocalDb.installments,
        where: 'bill_id = ? AND deleted = 0',
        whereArgs: [bill['client_id']],
      );
      for (final p in linked) {
        await _db.softDelete(
          LocalDb.installments,
          p['client_id'] as String,
          txn: txn,
        );
      }
    });
    notify();
  }

  /// Quita a conta: cria o lançamento (entrada ou saída) e liga a conta a ele.
  /// Se a conta é parcela de uma venda, marca a parcela como paga também.
  /// Retorna o id do lançamento criado.
  Future<String> payBill(
    DbRow bill, {
    required DateTime paidOn,
    int? amountCents,
    String? txId,
    DatabaseExecutor? txn,

    /// Forma do recebimento/pagamento (Pix/cartão/dinheiro); '' = não informada.
    String paymentMethod = '',
  }) async {
    Future<String> run(DatabaseExecutor t) async {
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
      await _db.save(LocalDb.bills, {
        ...bill,
        'status': 'paid',
        'paid_on': ymd(paidOn),
        'transaction_id': id,
        'payment_method': paymentMethod,
      }, txn: t);
      await _syncInstallmentForBill(
        t,
        bill['client_id'] as String,
        status: 'paid',
        paidOn: ymd(paidOn),
        paidCents: cents,
        transactionId: id,
        paymentMethod: paymentMethod,
      );
      return id;
    }

    if (txn != null) return run(txn);
    final db = await _database;
    final id = await db.transaction(run);
    notify();
    return id;
  }

  /// Desfaz o pagamento: exclui o lançamento gerado e volta a conta para "em aberto"
  /// (e a parcela da venda, se houver).
  Future<void> reopenBill(DbRow bill, {DatabaseExecutor? txn}) async {
    Future<void> run(DatabaseExecutor t) async {
      final txId = bill['transaction_id'] as String?;
      if (txId != null)
        await _db.softDelete(LocalDb.transactions, txId, txn: t);
      await _db.save(LocalDb.bills, {
        ...bill,
        'status': 'open',
        'paid_on': null,
        'transaction_id': null,
        'payment_method': '',
      }, txn: t);
      await _syncInstallmentForBill(
        t,
        bill['client_id'] as String,
        status: 'open',
        paidOn: null,
        paidCents: null,
        transactionId: null,
        paymentMethod: '',
      );
    }

    if (txn != null) return run(txn);
    final db = await _database;
    await db.transaction(run);
    notify();
  }

  Future<BillsOverview> billsOverview({DateTime? now}) async {
    final today = ymd(dateOnly(now ?? DateTime.now()));
    final soon = ymd(
      dateOnly(now ?? DateTime.now()).add(const Duration(days: 7)),
    );
    final r = (await (await _database).rawQuery(
      '''
      SELECT
        SUM(CASE WHEN kind = 'payable' AND due_date < ? THEN 1 ELSE 0 END) AS oc,
        SUM(CASE WHEN kind = 'payable' AND due_date < ? THEN amount_cents ELSE 0 END) AS ov,
        SUM(CASE WHEN kind = 'payable' AND due_date BETWEEN ? AND ? THEN 1 ELSE 0 END) AS sc,
        SUM(CASE WHEN kind = 'payable' AND due_date BETWEEN ? AND ? THEN amount_cents ELSE 0 END) AS sv,
        SUM(CASE WHEN kind = 'receivable' THEN amount_cents ELSE 0 END) AS rec,
        SUM(CASE WHEN kind = 'payable' THEN amount_cents ELSE 0 END) AS pay
      FROM bills_local WHERE deleted = 0 AND status = 'open' ''',
      [today, today, today, soon, today, soon],
    )).first;
    int v(String k) => (r[k] as int?) ?? 0;
    return BillsOverview(
      v('oc'),
      v('ov'),
      v('sc'),
      v('sv'),
      v('rec'),
      v('pay'),
    );
  }

  // ---------------- despesas fixas ----------------

  Future<List<DbRow>> recurringList() async => (await _database).query(
    LocalDb.recurring,
    where: 'deleted = 0',
    orderBy: 'active DESC, day_of_month, description',
  );

  /// Salva a despesa fixa e atualiza as contas futuras ainda em aberto geradas por ela.
  Future<void> saveRecurring(DbRow row) async {
    final db = await _database;
    final today = ymd(dateOnly(DateTime.now()));
    await db.transaction((txn) async {
      await _db.save(LocalDb.recurring, row, txn: txn);
      final future = await txn.query(
        LocalDb.bills,
        where:
            "recurring_id = ? AND status = 'open' AND deleted = 0 AND due_date >= ?",
        whereArgs: [row['client_id'], today],
      );
      for (final bill in future) {
        if (row['active'] == 0) {
          await _db.softDelete(
            LocalDb.bills,
            bill['client_id'] as String,
            txn: txn,
          );
          continue;
        }
        await _db.save(LocalDb.bills, {
          ...bill,
          'description': row['description'],
          'amount_cents': row['amount_cents'],
          'category_name': row['category_name'],
          'contact_id': row['contact_id'],
          'kind': row['transaction_type'] == 'income'
              ? 'receivable'
              : 'payable',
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
      final future = await txn.query(
        LocalDb.bills,
        where:
            "recurring_id = ? AND status = 'open' AND deleted = 0 AND due_date >= ?",
        whereArgs: [clientId, today],
      );
      for (final bill in future) {
        await _db.softDelete(
          LocalDb.bills,
          bill['client_id'] as String,
          txn: txn,
        );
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
    final earliest = DateTime(
      today.year,
      today.month - 36,
    ); // limite de retroativo
    final db = await _database;
    var created = 0;
    await db.transaction((txn) async {
      final recs = await txn.query(
        LocalDb.recurring,
        where: 'deleted = 0 AND active = 1',
      );
      for (final rec in recs) {
        final start = DateTime.parse(rec['start_date'] as String);
        final endRaw = rec['end_date'] as String?;
        final end = endRaw == null || endRaw.isEmpty
            ? null
            : DateTime.parse(endRaw);
        final day = rec['day_of_month'] as int;
        var month = DateTime(start.year, start.month);
        if (month.isBefore(earliest)) month = earliest;
        while (!month.isAfter(horizon)) {
          final lastDay = DateTime(month.year, month.month + 1, 0).day;
          final due = DateTime(month.year, month.month, min(day, lastDay));
          final inRange =
              !due.isBefore(start) &&
              (end == null || !due.isAfter(end)) &&
              !due.isAfter(horizon);
          if (inRange) {
            final billId = stableId('bill:${rec['client_id']}:${ym(month)}');
            // Uma conta excluída continua no banco (deleted = 1), então não é recriada.
            if (await _db.byId(LocalDb.bills, billId, txn: txn) == null) {
              await _db.save(LocalDb.bills, {
                'client_id': billId,
                'kind': rec['transaction_type'] == 'income'
                    ? 'receivable'
                    : 'payable',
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
      final autoIds = recs
          .where((r) => r['auto_post'] == 1)
          .map((r) => r['client_id'])
          .toList();
      if (autoIds.isNotEmpty) {
        final marks = List.filled(autoIds.length, '?').join(',');
        final due = await txn.query(
          LocalDb.bills,
          where:
              "deleted = 0 AND status = 'open' AND due_date <= ? AND recurring_id IN ($marks)",
          whereArgs: [ymd(today), ...autoIds],
        );
        for (final bill in due) {
          await payBill(
            bill,
            paidOn: DateTime.parse(bill['due_date'] as String),
            txId: stableId('tx:${bill['client_id']}'),
            txn: txn,
          );
        }
      }
    });
    notify();
    return created;
  }

  // ---------------- vendas parceladas por cliente ----------------

  /// Clientes com resumo das vendas: quantas vendas, total vendido, total
  /// pago, total em aberto nas parcelas e quantas parcelas estão vencidas.
  Future<List<DbRow>> customersWithSales({String? search}) async {
    final where = <String>[
      "c.deleted = 0",
      "(c.kind = 'customer' OR c.kind = 'both')",
    ];
    final args = <Object?>[];
    if (search != null && search.trim().isNotEmpty) {
      where.add(
        '(c.name LIKE ? OR c.document LIKE ? OR c.phone LIKE ? OR c.address LIKE ?)',
      );
      final q = '%${search.trim()}%';
      args
        ..add(q)
        ..add(q)
        ..add(q)
        ..add(q);
    }
    return (await _database).rawQuery(
      """
      SELECT c.*,
        (SELECT COUNT(*) FROM sales_local s
          WHERE s.contact_id = c.client_id AND s.deleted = 0) AS sales_count,
        (SELECT COALESCE(SUM(s.total_cents), 0) FROM sales_local s
          WHERE s.contact_id = c.client_id AND s.deleted = 0) AS sold_cents,
        (SELECT COALESCE(SUM(COALESCE(p.paid_cents, p.amount_cents)), 0)
          FROM installments_local p
          WHERE p.contact_id = c.client_id AND p.deleted = 0 AND p.status = 'paid')
        + (SELECT COALESCE(SUM(s.down_payment_cents), 0) FROM sales_local s
          WHERE s.contact_id = c.client_id AND s.deleted = 0) AS paid_cents,
        (SELECT COALESCE(SUM(p.amount_cents), 0) FROM installments_local p
          WHERE p.contact_id = c.client_id AND p.deleted = 0 AND p.status = 'open') AS open_cents,
        (SELECT COUNT(*) FROM installments_local p
          WHERE p.contact_id = c.client_id AND p.deleted = 0 AND p.status = 'open'
            AND p.due_date < ?) AS overdue_count,
        (SELECT MIN(p.due_date) FROM installments_local p
          WHERE p.contact_id = c.client_id AND p.deleted = 0 AND p.status = 'open') AS next_due
      FROM contacts_local c
      WHERE ${where.join(' AND ')}
      ORDER BY c.name COLLATE NOCASE
    """,
      [ymd(dateOnly(DateTime.now())), ...args],
    );
  }

  /// Vendas de um cliente (cada compra separada), com total pago/em aberto.
  Future<List<DbRow>> salesOf(String contactId) async {
    return (await _database).rawQuery(
      """
      SELECT s.*,
        s.down_payment_cents + (SELECT COALESCE(SUM(COALESCE(p.paid_cents, p.amount_cents)), 0)
          FROM installments_local p
          WHERE p.sale_id = s.client_id AND p.deleted = 0 AND p.status = 'paid') AS paid_cents,
        (SELECT COALESCE(SUM(p.amount_cents), 0) FROM installments_local p
          WHERE p.sale_id = s.client_id AND p.deleted = 0 AND p.status = 'open') AS open_cents,
        (SELECT COUNT(*) FROM installments_local p
          WHERE p.sale_id = s.client_id AND p.deleted = 0 AND p.status = 'paid') AS paid_count,
        (SELECT MIN(p.due_date) FROM installments_local p
          WHERE p.sale_id = s.client_id AND p.deleted = 0 AND p.status = 'open') AS next_due
      FROM sales_local s
      WHERE s.contact_id = ? AND s.deleted = 0
      ORDER BY s.sold_on DESC, s.updated_at DESC
    """,
      [contactId],
    );
  }

  Future<DbRow?> saleById(String saleId) async {
    final rows = await (await _database).rawQuery(
      """
      SELECT s.*, c.name AS contact_name,
        s.down_payment_cents + (SELECT COALESCE(SUM(COALESCE(p.paid_cents, p.amount_cents)), 0)
          FROM installments_local p
          WHERE p.sale_id = s.client_id AND p.deleted = 0 AND p.status = 'paid') AS paid_cents,
        (SELECT COALESCE(SUM(p.amount_cents), 0) FROM installments_local p
          WHERE p.sale_id = s.client_id AND p.deleted = 0 AND p.status = 'open') AS open_cents
      FROM sales_local s
      LEFT JOIN contacts_local c ON c.client_id = s.contact_id
      WHERE s.client_id = ? AND s.deleted = 0
    """,
      [saleId],
    );
    return rows.isEmpty ? null : rows.first;
  }

  /// Parcelas de uma venda, na ordem.
  Future<List<DbRow>> installmentsOf(String saleId) async =>
      (await _database).query(
        LocalDb.installments,
        where: 'sale_id = ? AND deleted = 0',
        whereArgs: [saleId],
        orderBy: 'number ASC',
      );

  /// Cria a venda e gera as parcelas mensais. Cada parcela também vira uma
  /// conta a receber: é ela que aparece na aba Contas, entra nos lembretes
  /// de vencimento e, ao ser quitada, gera o lançamento de entrada no caixa.
  /// Retorna o id da venda criada.
  Future<String> createSale({
    required String contactId,
    required String contactName,
    required String description,
    required int quantity,
    required int totalCents,
    required int installmentsCount,
    required DateTime soldOn,
    required DateTime firstDue,
    String categoryName = 'Vendas',
    String notes = '',
    String? productId,
    int? costCents,
    int downPaymentCents = 0,

    /// Forma da venda: 'a_prazo', 'pix', 'cartao', 'dinheiro' ('' = antiga).
    String paymentMethod = '',

    /// Forma da entrada; vazia com entrada > 0 herda da venda (ou Pix).
    String downPaymentMethod = '',
  }) async {
    // Entrada paga na hora: só o restante vira parcela. Entrada igual ao
    // total é venda à vista (nenhuma parcela, já nasce quitada).
    final plan = planSaleInstallments(
      totalCents: totalCents,
      downPaymentCents: downPaymentCents,
      count: installmentsCount,
      firstDue: firstDue,
    );
    final effectiveCount = plan.length;
    final downTxId = downPaymentCents > 0 ? newId() : null;
    final effectiveDownMethod = downPaymentCents <= 0
        ? ''
        : (isReceiptMethod(downPaymentMethod)
              ? downPaymentMethod
              : defaultReceiptMethod(paymentMethod));
    final saleId = newId();
    final db = await _database;
    await db.transaction((txn) async {
      await _db.save(LocalDb.sales, {
        'client_id': saleId,
        'contact_id': contactId,
        'description': description,
        'quantity': quantity,
        'total_cents': totalCents,
        'sold_on': ymd(soldOn),
        'installments_count': effectiveCount,
        'first_due_date': ymd(firstDue),
        'due_day': firstDue.day,
        'account_name': defaultAccount,
        'category_name': categoryName,
        'notes': notes,
        'product_id': productId,
        'cost_cents': costCents,
        'down_payment_cents': downPaymentCents,
        'down_payment_transaction_id': downTxId,
        'payment_method': paymentMethod,
        'down_payment_method': effectiveDownMethod,
      }, txn: txn);
      if (downTxId != null) {
        // Entrada entra no caixa na data da venda. Não vira conta a
        // receber, então não entra em lembrete nem na fila de cobrança.
        await _db.save(LocalDb.transactions, {
          'client_id': downTxId,
          'description': 'Entrada — $contactName — $description',
          'amount_cents': downPaymentCents,
          'transaction_type': 'income',
          'occurred_on': ymd(soldOn),
          'category_name': categoryName,
          'account_name': defaultAccount,
          'contact_id': contactId,
          'notes': notes,
          'created_at': LocalDb.nowStamp(),
        }, txn: txn);
      }
      if (productId != null) {
        // Baixa do estoque na mesma transação (nunca abaixo de zero).
        final prod = await _db.byId(LocalDb.products, productId, txn: txn);
        if (prod != null && prod['deleted'] == 0) {
          final stock = (prod['stock'] as int? ?? 0) - quantity;
          await _db.save(LocalDb.products, {
            ...prod,
            'stock': stock < 0 ? 0 : stock,
          }, txn: txn);
        }
      }
      for (final p in plan) {
        final billId = newId();
        await _db.save(LocalDb.bills, {
          'client_id': billId,
          'kind': 'receivable',
          'description':
              'Parcela ${p.number}/$effectiveCount · $description ($contactName)',
          'amount_cents': p.amountCents,
          'due_date': ymd(p.dueDate),
          'account_name': defaultAccount,
          'category_name': categoryName,
          'contact_id': contactId,
          'recurring_id': null,
          'transaction_id': null,
          'status': 'open',
          'paid_on': null,
          'notes': notes,
          'payment_method': '',
        }, txn: txn);
        await _db.save(LocalDb.installments, {
          'client_id': newId(),
          'sale_id': saleId,
          'contact_id': contactId,
          'number': p.number,
          'amount_cents': p.amountCents,
          'due_date': ymd(p.dueDate),
          'status': 'open',
          'paid_on': null,
          'paid_cents': null,
          'bill_id': billId,
          'transaction_id': null,
          'payment_method': '',
        }, txn: txn);
      }
    });
    notify();
    return saleId;
  }

  /// Marca a parcela como paga: quita a conta a receber ligada a ela, o que
  /// gera o lançamento de entrada no caixa (igual à quitação de conta).
  Future<void> payInstallment(
    DbRow installment, {
    required DateTime paidOn,
    int? amountCents,

    /// Forma do recebimento (Pix/cartão/dinheiro); '' = não informada.
    String paymentMethod = '',
  }) async {
    final billId = installment['bill_id'] as String?;
    final db = await _database;
    if (billId != null) {
      final bill = await _db.byId(LocalDb.bills, billId);
      if (bill != null && bill['deleted'] == 0) {
        await payBill(
          bill,
          paidOn: paidOn,
          amountCents: amountCents,
          paymentMethod: paymentMethod,
        );
        return;
      }
    }
    // Sem conta ligada (não deveria acontecer): marca só a parcela e lança.
    await db.transaction((txn) async {
      final txId = newId();
      final cents = amountCents ?? installment['amount_cents'] as int;
      await _db.save(LocalDb.transactions, {
        'client_id': txId,
        'description': 'Parcela ${installment['number']} de venda',
        'amount_cents': cents,
        'transaction_type': 'income',
        'occurred_on': ymd(paidOn),
        'category_name': 'Vendas',
        'account_name': defaultAccount,
        'contact_id': installment['contact_id'],
        'notes': '',
        'created_at': LocalDb.nowStamp(),
      }, txn: txn);
      await _db.save(LocalDb.installments, {
        ...installment,
        'status': 'paid',
        'paid_on': ymd(paidOn),
        'paid_cents': cents,
        'transaction_id': txId,
        'payment_method': paymentMethod,
      }, txn: txn);
    });
    notify();
  }

  /// Desfaz o pagamento da parcela (exclui o lançamento e reabre a conta).
  Future<void> reopenInstallment(DbRow installment) async {
    final billId = installment['bill_id'] as String?;
    if (billId != null) {
      final bill = await _db.byId(LocalDb.bills, billId);
      if (bill != null && bill['deleted'] == 0) {
        await reopenBill(bill);
        return;
      }
    }
    final db = await _database;
    await db.transaction((txn) async {
      final txId = installment['transaction_id'] as String?;
      if (txId != null)
        await _db.softDelete(LocalDb.transactions, txId, txn: txn);
      await _db.save(LocalDb.installments, {
        ...installment,
        'status': 'open',
        'paid_on': null,
        'paid_cents': null,
        'transaction_id': null,
        'payment_method': '',
      }, txn: txn);
    });
    notify();
  }

  /// Exclui a venda inteira: parcelas, contas a receber ligadas e os
  /// lançamentos das parcelas já pagas.
  Future<void> deleteSale(String saleId) async {
    final db = await _database;
    await db.transaction((txn) async {
      // Devolve ao estoque o que a venda baixou (uma única vez).
      final sale = await _db.byId(LocalDb.sales, saleId, txn: txn);
      final productId = sale?['product_id'] as String?;
      if (sale != null && sale['deleted'] == 0 && productId != null) {
        final prod = await _db.byId(LocalDb.products, productId, txn: txn);
        if (prod != null && prod['deleted'] == 0) {
          await _db.save(LocalDb.products, {
            ...prod,
            'stock':
                (prod['stock'] as int? ?? 0) + (sale['quantity'] as int? ?? 0),
          }, txn: txn);
        }
      }
      // Estorna a entrada do caixa (uma única vez, só se a venda existia).
      final downTxId = sale?['down_payment_transaction_id'] as String?;
      if (sale != null && sale['deleted'] == 0 && downTxId != null) {
        await _db.softDelete(LocalDb.transactions, downTxId, txn: txn);
      }
      final parts = await txn.query(
        LocalDb.installments,
        where: 'sale_id = ? AND deleted = 0',
        whereArgs: [saleId],
      );
      for (final p in parts) {
        final billId = p['bill_id'] as String?;
        if (billId != null)
          await _db.softDelete(LocalDb.bills, billId, txn: txn);
        final txId = p['transaction_id'] as String?;
        if (txId != null)
          await _db.softDelete(LocalDb.transactions, txId, txn: txn);
        await _db.softDelete(
          LocalDb.installments,
          p['client_id'] as String,
          txn: txn,
        );
      }
      await _db.softDelete(LocalDb.sales, saleId, txn: txn);
    });
    notify();
  }

  // ---------------- produtos e estoque ----------------

  Future<List<DbRow>> products({String? search}) async {
    final where = <String>['deleted = 0'];
    final args = <Object?>[];
    if (search != null && search.trim().isNotEmpty) {
      where.add('name LIKE ?');
      args.add('%${search.trim()}%');
    }
    return (await _database).query(
      LocalDb.products,
      where: where.join(' AND '),
      whereArgs: args,
      orderBy: 'name COLLATE NOCASE',
    );
  }

  Future<void> saveProduct(DbRow row) async {
    await _db.save(LocalDb.products, {
      'cost_cents': 0,
      'price_cents': 0,
      'stock': 0,
      'min_stock': 5,
      'notes': '',
      ...row,
    });
    notify();
  }

  Future<void> deleteProduct(String clientId) async {
    await _db.softDelete(LocalDb.products, clientId);
    notify();
  }

  // ---------------- painel da loja (dashboard/fila/vendas/caixa) ----------------

  Future<List<DbRow>> _all(String table) async =>
      (await _database).query(table, where: 'deleted = 0');

  /// Cartões do Início (faturamento, recebido, a receber, atraso, despesas,
  /// saldo em caixa, lucro estimado e tamanho da fila de cobrança).
  Future<DashboardTotals> dashboard({DateTime? now}) async {
    final today = ymd(dateOnly(now ?? DateTime.now()));
    return computeDashboard(
      sales: await _all(LocalDb.sales),
      installments: await _all(LocalDb.installments),
      transactions: await _all(LocalDb.transactions),
      today: today,
    );
  }

  /// Fechamento mensal (recebido, despesas, saldo e vendas do mês).
  Future<MonthlyClosing> monthlyClosing(String month) async =>
      computeMonthlyClosing(
        month: month,
        sales: await _all(LocalDb.sales),
        installments: await _all(LocalDb.installments),
        transactions: await _all(LocalDb.transactions),
      );

  /// Clientes em atraso: total vencido por cliente, do maior para o menor.
  Future<List<DbRow>> overdueCustomers({DateTime? now}) async {
    final today = ymd(dateOnly(now ?? DateTime.now()));
    return (await _database).rawQuery(
      '''
      SELECT c.client_id, c.name, c.phone,
        COALESCE(SUM(p.amount_cents), 0) AS overdue_cents,
        COUNT(*) AS overdue_count,
        (SELECT s.description FROM installments_local p2
           JOIN sales_local s ON s.client_id = p2.sale_id AND s.deleted = 0
          WHERE p2.contact_id = c.client_id AND p2.deleted = 0
            AND p2.status = 'open' AND p2.due_date < ?
          ORDER BY p2.due_date ASC LIMIT 1) AS product
      FROM installments_local p
      JOIN contacts_local c ON c.client_id = p.contact_id AND c.deleted = 0
      WHERE p.deleted = 0 AND p.status = 'open' AND p.due_date < ?
      GROUP BY c.client_id
      ORDER BY overdue_cents DESC
    ''',
      [today, today],
    );
  }

  /// Fila de cobrança do dia: parcelas vencidas + vencendo hoje, com
  /// cliente, telefone e produto, da mais atrasada para a mais recente.
  Future<List<DbRow>> collectionQueueRows({DateTime? now}) async {
    final today = dateOnly(now ?? DateTime.now());
    final rows = await (await _database).rawQuery(
      '''
      SELECT p.*, c.name AS contact_name, c.phone AS contact_phone,
        s.description AS product, s.quantity AS quantity,
        s.payment_method AS sale_payment_method
      FROM installments_local p
      JOIN contacts_local c ON c.client_id = p.contact_id AND c.deleted = 0
      LEFT JOIN sales_local s ON s.client_id = p.sale_id AND s.deleted = 0
      WHERE p.deleted = 0 AND p.status = 'open' AND p.due_date <= ?
    ''',
      [ymd(today)],
    );
    return collectionQueue(rows, today);
  }

  /// Todas as vendas (lista geral), com cliente e totais pago/aberto/vencido.
  Future<List<DbRow>> allSales({String filter = 'todas'}) async {
    final rows = await (await _database).rawQuery(
      '''
      SELECT s.*, c.name AS contact_name, c.phone AS contact_phone,
        s.down_payment_cents + (SELECT COALESCE(SUM(COALESCE(p.paid_cents, p.amount_cents)), 0)
          FROM installments_local p
          WHERE p.sale_id = s.client_id AND p.deleted = 0 AND p.status = 'paid') AS paid_cents,
        (SELECT COALESCE(SUM(p.amount_cents), 0) FROM installments_local p
          WHERE p.sale_id = s.client_id AND p.deleted = 0 AND p.status = 'open') AS open_cents,
        (SELECT COUNT(*) FROM installments_local p
          WHERE p.sale_id = s.client_id AND p.deleted = 0 AND p.status = 'open'
            AND p.due_date < ?) AS overdue_count
      FROM sales_local s
      LEFT JOIN contacts_local c ON c.client_id = s.contact_id
      WHERE s.deleted = 0
      ORDER BY s.sold_on DESC, s.updated_at DESC
    ''',
      [ymd(dateOnly(DateTime.now()))],
    );
    return filterSales(rows, filter);
  }

  /// Totais do Caixa (todas as movimentações): entradas e saídas.
  Future<MonthTotals> cashTotals() async {
    final rows = await (await _database).rawQuery('''
      SELECT transaction_type t, SUM(amount_cents) s FROM transactions_local
      WHERE deleted = 0 GROUP BY transaction_type''');
    return _totals(rows);
  }

  // ---------------- relatórios ----------------

  MonthTotals _totals(List<DbRow> rows) {
    var income = 0, expense = 0;
    for (final r in rows) {
      final s = (r['s'] as int?) ?? 0;
      if (r['t'] == 'income') {
        income = s;
      } else {
        expense = s;
      }
    }
    return MonthTotals(income, expense);
  }

  Future<MonthTotals> monthTotals(String month) async {
    final rows = await (await _database).rawQuery(
      '''
      SELECT transaction_type t, SUM(amount_cents) s FROM transactions_local
      WHERE deleted = 0 AND substr(occurred_on, 1, 7) = ? GROUP BY transaction_type''',
      [month],
    );
    return _totals(rows);
  }

  /// Totais por categoria no mês, do maior para o menor.
  Future<List<MapEntry<String, int>>> byCategory(
    String month,
    String type,
  ) async {
    final rows = await (await _database).rawQuery(
      '''
      SELECT category_name n, SUM(amount_cents) s FROM transactions_local
      WHERE deleted = 0 AND transaction_type = ? AND substr(occurred_on, 1, 7) = ?
      GROUP BY category_name ORDER BY s DESC''',
      [type, month],
    );
    return rows
        .map((r) => MapEntry(r['n'] as String, (r['s'] as int?) ?? 0))
        .toList();
  }

  /// Entradas e saídas dos últimos [count] meses terminando em [lastMonth] (inclusive).
  Future<List<MapEntry<String, MonthTotals>>> monthlySeries(
    DateTime lastMonth, {
    int count = 6,
  }) async {
    final months = [
      for (var i = count - 1; i >= 0; i--)
        ym(DateTime(lastMonth.year, lastMonth.month - i)),
    ];
    final rows = await (await _database).rawQuery(
      '''
      SELECT substr(occurred_on, 1, 7) m, transaction_type t, SUM(amount_cents) s FROM transactions_local
      WHERE deleted = 0 AND substr(occurred_on, 1, 7) BETWEEN ? AND ?
      GROUP BY m, t''',
      [months.first, months.last],
    );
    return [
      for (final m in months)
        MapEntry(m, _totals(rows.where((r) => r['m'] == m).toList())),
    ];
  }

  /// Contas a pagar/receber com vencimento no mês (abertas e pagas).
  Future<Map<String, int>> billsInMonth(String month) async {
    final rows = await (await _database).rawQuery(
      '''
      SELECT kind || ':' || status k, SUM(amount_cents) s FROM bills_local
      WHERE deleted = 0 AND status != 'canceled' AND substr(due_date, 1, 7) = ?
      GROUP BY kind, status''',
      [month],
    );
    return {for (final r in rows) r['k'] as String: (r['s'] as int?) ?? 0};
  }
}
