import 'dart:math' show max;

import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:decimal/decimal.dart';
import 'package:sqflite/sqflite.dart';

import '../models/finance/bank.dart';
import '../models/finance/bill.dart';
import '../models/finance/bills_page.dart';
import '../models/finance/category_spend.dart';
import '../models/finance/sms_text.dart';
import '../models/finance/summary.dart';
import '../models/finance/transaction.dart';
import '../models/finance/transactions_page.dart';
import '../models/finance/trends.dart';
import '../models/finance/tx_query.dart';
import '../utils/currency_format.dart';
import '../utils/date_range.dart';
import '../services/categorization/category_key.dart';
import 'banks_repository.dart';
import 'category_blocks.dart';
import 'category_rules.dart';
import 'database.dart';
import 'day_pages.dart';

/// How far back (relative to the last-seen time) a transaction's own date may
/// be for it to count as "new" in the categorize reminder. Excludes bulk
/// imports of old history.
const Duration kNewTxDateWindow = Duration(days: 3);

/// Wraps a finance read.
class CachedResult<T> {
  const CachedResult({required this.data});

  final T data;
}

/// A note longer than [kNoteMaxLength] characters. An [ArgumentError], so
/// callers that only care about bad input can still catch that.
class NoteTooLongException extends ArgumentError {
  NoteTooLongException(Object? note)
    : super.value(note, 'note', 'must be at most $kNoteMaxLength characters');
}

/// Reads finance data from the local sqflite database (trends, summary,
/// paginated transactions with totals, bills). Transfers are excluded from
/// income/expense aggregates everywhere.
class FinanceRepository {
  FinanceRepository(this._db);

  final Database _db;

  // Trend window sizing and "flat" thresholds — mirror backend transactions.py.
  static const int _windowMonths = 3;
  static const int _sparkMonths = 6;
  static final Decimal _flatPct = Decimal.parse('2.0');
  static final Decimal _flatPp = Decimal.parse('1.0');
  static final Decimal _hundred = Decimal.fromInt(100);

  // Shared by [transactions] and [billTransactions]; callers append WHERE,
  // ORDER BY and LIMIT.
  static const String _txSelect =
      '''
      SELECT t.id, t.message_id, t.bank_id,
             b.name AS bank_name, b.account_type AS bank_account_type,
             COALESCE(s.sender, b.name, '') AS sender,
             s.sender AS message_sender, s.content AS message_content,
             t.normalized_amount, t.normalized_currency,
             t.original_amount, t.original_currency,
             t.type, t.date, t.paired_with_id,
             p.message_id AS paired_with_message_id,
             ps.sender AS paired_message_sender,
             ps.content AS paired_message_content,
             t.bill_id,
             t.category_id, c.name AS category_name,
             c.color AS category_color, c.icon AS category_icon, t.note,
             t.category_auto
      FROM ${AppDatabase.transactionsTable} t
      LEFT JOIN ${AppDatabase.smsTable} s ON s.id = t.message_id
      LEFT JOIN ${AppDatabase.banksTable} b ON b.id = t.bank_id
      LEFT JOIN ${AppDatabase.transactionsTable} p ON p.id = t.paired_with_id
      LEFT JOIN ${AppDatabase.smsTable} ps ON ps.id = p.message_id
      LEFT JOIN ${AppDatabase.categoriesTable} c ON c.id = t.category_id
  ''';

  // A bill's place in time: its statement period, else when it arrived. Drives
  // the bills ordering.
  static const String _billTimeKey =
      'COALESCE(bl.statement_period, s.timestamp)';

  CachedResult<T> _ok<T>(T data) => CachedResult(data: data);

  // ---- simple reads -------------------------------------------------------

  Future<CachedResult<String>> currency() async => _ok(kBaseCurrency);

  Future<CachedResult<List<Bank>>> banks() async =>
      _ok(await BanksRepository(_db).list());

  // ---- category stats -----------------------------------------------------

  Future<CachedResult<List<CategorySpend>>> categorySpending(
    DateRange range,
  ) async {
    final where = <String>['t.category_id IS NOT NULL'];
    final args = <Object?>[];
    if (range.from != null) {
      where.add('t.date >= ?');
      args.add(range.from!.millisecondsSinceEpoch);
    }
    if (range.to != null) {
      where.add('t.date <= ?');
      args.add(range.to!.millisecondsSinceEpoch);
    }
    final rows = await _db.rawQuery('''
      SELECT t.category_id, c.name, c.color, c.icon, t.normalized_amount
      FROM ${AppDatabase.transactionsTable} t
      JOIN ${AppDatabase.categoriesTable} c ON c.id = t.category_id
      WHERE ${where.join(' AND ')}
    ''', args);
    final sums = <int, Decimal>{};
    final meta = <int, ({String name, int argb, String icon})>{};
    for (final row in rows) {
      final id = row['category_id'] as int;
      meta[id] = (
        name: row['name'] as String,
        argb: row['color'] as int,
        icon: row['icon'] as String,
      );
      sums[id] =
          (sums[id] ?? Decimal.zero) +
          Decimal.parse(row['normalized_amount'] as String);
    }
    final out =
        [
          for (final e in sums.entries)
            CategorySpend(
              categoryId: e.key,
              name: meta[e.key]!.name,
              argb: meta[e.key]!.argb,
              iconKey: meta[e.key]!.icon,
              amount: e.value,
            ),
        ]..sort((a, b) {
          final byAmount = b.amount.compareTo(a.amount);
          return byAmount != 0 ? byAmount : a.name.compareTo(b.name);
        });
    return _ok(out);
  }

  /// SMS-derived expenses still without a category that were created after
  /// [since] and are themselves recent (see [kNewTxDateWindow]). [oldest] is
  /// the earliest transaction date among them.
  Future<({int count, DateTime? oldest})> countNewUncategorized({
    required DateTime since,
  }) async {
    final rows = await _db.rawQuery(
      '''
      SELECT COUNT(*) c, MIN(date) oldest
      FROM ${AppDatabase.transactionsTable}
      WHERE type = 'expense' AND message_id IS NOT NULL
        AND category_id IS NULL AND created_at > ? AND date > ?
    ''',
      [
        since.millisecondsSinceEpoch,
        since.subtract(kNewTxDateWindow).millisecondsSinceEpoch,
      ],
    );
    final count = (rows.first['c'] as int?) ?? 0;
    final oldest = rows.first['oldest'] as int?;
    return (
      count: count,
      oldest: oldest == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(oldest),
    );
  }

  // ---- transactions -------------------------------------------------------

  /// One page of transactions. Date sorts cut pages at day boundaries (see
  /// [packDayPages]) so a day's rows, and its net, are never split across
  /// pages; the requested page is clamped to the last one and the clamped
  /// number is returned. Amount sorts use fixed-size row pages.
  Future<CachedResult<TransactionsPage>> transactions(TxQuery query) async {
    final where = <String>[];
    final args = <Object?>[];
    if (query.from != null) {
      where.add('t.date >= ?');
      args.add(query.from!.millisecondsSinceEpoch);
    }
    if (query.to != null) {
      where.add('t.date <= ?');
      args.add(query.to!.millisecondsSinceEpoch);
    }
    final rangeClause = where.isEmpty ? '' : 'WHERE ${where.join(' AND ')}';

    // Totals: date range only, type filter ignored, transfers excluded.
    final totalsRows = await _db.rawQuery(
      'SELECT type, normalized_amount, date FROM ${AppDatabase.transactionsTable} t '
      '$rangeClause ORDER BY t.date',
      args,
    );
    // Type filter applies to the listing + count only.
    final filterWhere = [...where];
    final filterArgs = [...args];
    if (query.types.isNotEmpty) {
      final placeholders = List.filled(query.types.length, '?').join(', ');
      filterWhere.add('t.type IN ($placeholders)');
      filterArgs.addAll(query.types.map((t) => t.value));
    }
    final filterClause = filterWhere.isEmpty
        ? ''
        : 'WHERE ${filterWhere.join(' AND ')}';

    final countRows = await _db.rawQuery(
      'SELECT COUNT(*) c FROM ${AppDatabase.transactionsTable} t $filterClause',
      filterArgs,
    );
    final total = (countRows.first['c'] as int?) ?? 0;

    final orderCol = query.sortBy == 'amount'
        ? 'CAST(t.normalized_amount AS REAL)'
        : 't.date';
    final dir = query.sortDir == 'asc' ? 'ASC' : 'DESC';
    final byDate = query.sortBy == 'date';
    var page = query.page;
    int? pageCount;
    // Null when a date sort has no pages (no rows): nothing to fetch.
    final String? pageClause;
    final List<Object?> pageArgs;
    if (byDate) {
      // Cut pages at day boundaries so a day's rows are never split.
      final typeValues = {for (final t in query.types) t.value};
      // Rows arrive date-ascending, so a DateTime is built once per day (when
      // a row crosses into the next day), not once per row.
      final perDay = <(DateTime, int)>[];
      var dayStart = DateTime(0);
      var windowFrom = 0;
      var windowTo = 0;
      for (final row in totalsRows) {
        if (typeValues.isNotEmpty && !typeValues.contains(row['type'])) {
          continue;
        }
        final ms = row['date'] as int;
        if (ms < windowFrom || ms >= windowTo) {
          dayStart = startOfDay(DateTime.fromMillisecondsSinceEpoch(ms));
          windowFrom = dayStart.millisecondsSinceEpoch;
          windowTo = DateTime(
            dayStart.year,
            dayStart.month,
            dayStart.day + 1,
          ).millisecondsSinceEpoch;
          perDay.add((dayStart, 0));
        }
        final last = perDay.length - 1;
        perDay[last] = (perDay[last].$1, perDay[last].$2 + 1);
      }
      if (query.sortDir != 'asc') {
        perDay.setAll(0, perDay.reversed.toList());
      }
      final pages = packDayPages(perDay, query.pageSize);
      pageCount = max(1, pages.length);
      page = query.page.clamp(1, pageCount);
      if (pages.isEmpty) {
        pageClause = null;
        pageArgs = const [];
      } else {
        final pageDays = pages[page - 1];
        // Days are in display order: oldest-first when ascending.
        final asc = query.sortDir == 'asc';
        final first = asc ? pageDays.first : pageDays.last;
        final last = asc ? pageDays.last : pageDays.first;
        pageClause =
            '${filterClause.isEmpty ? 'WHERE' : '$filterClause AND'} '
            't.date >= ? AND t.date < ?';
        pageArgs = [
          ...filterArgs,
          first.millisecondsSinceEpoch,
          DateTime(last.year, last.month, last.day + 1).millisecondsSinceEpoch,
        ];
      }
    } else {
      pageClause = filterClause;
      pageArgs = filterArgs;
    }
    final offset = byDate ? 0 : (page - 1) * query.pageSize;
    final limit = byDate ? -1 : query.pageSize;

    final rows = pageClause == null
        ? const <Map<String, Object?>>[]
        : await _db.rawQuery(
            '''
      $_txSelect
      $pageClause
      ORDER BY $orderCol $dir, t.id DESC
      LIMIT ? OFFSET ?
    ''',
            [...pageArgs, limit, offset],
          );

    final items = rows.map(_txFromRow).toList();

    // Day nets are only shown when the list is grouped by date, and only for
    // the days on this page; an int range check skips every other row cheaply.
    final pageDays = query.sortBy == 'date'
        ? {for (final item in items) startOfDay(item.date)}
        : <DateTime>{};
    final days = pageDays.toList()..sort();
    final netsFrom = days.isEmpty ? 0 : days.first.millisecondsSinceEpoch;
    final netsUntil = days.isEmpty
        ? 0
        : DateTime(
            days.last.year,
            days.last.month,
            days.last.day + 1,
          ).millisecondsSinceEpoch;

    var income = Decimal.zero;
    var expense = Decimal.zero;
    final nets = <DateTime, Decimal>{};
    for (final row in totalsRows) {
      final isIncome = switch (row['type'] as String) {
        'income' => true,
        'expense' => false,
        _ => null,
      };
      if (isIncome == null) continue;
      final amount = Decimal.parse(row['normalized_amount'] as String);
      if (isIncome) {
        income += amount;
      } else {
        expense += amount;
      }
      final ms = row['date'] as int;
      if (ms < netsFrom || ms >= netsUntil) continue;
      final day = startOfDay(DateTime.fromMillisecondsSinceEpoch(ms));
      if (!pageDays.contains(day)) continue;
      nets[day] = (nets[day] ?? Decimal.zero) + (isIncome ? amount : -amount);
    }
    final dayNets = {
      for (final MapEntry(:key, :value) in nets.entries)
        if (value != Decimal.zero) key: value.toString(),
    };

    return _ok(
      TransactionsPage(
        transactions: items,
        total: total,
        page: page,
        pageSize: query.pageSize,
        totals: Totals(income: income.toString(), expense: expense.toString()),
        dayNets: dayNets,
        pageCount: pageCount,
      ),
    );
  }

  /// Inserts a user-entered, bank-less transaction (`message_id` and
  /// `bank_id` NULL). The note is trimmed (blank becomes null). Throws
  /// [ArgumentError] for a note over [kNoteMaxLength] or a category on a row
  /// that can't carry one. Aggregates recompute from stored rows, so callers
  /// should refresh the finance providers afterwards. Returns the new row id.
  Future<int> insertManualTransaction({
    required String amount,
    required TxType type,
    required DateTime date,
    int? categoryId,
    String? note,
    String? currency,
  }) async {
    final cleanNote = _cleanNote(note);
    if (categoryId != null &&
        !isCategorizable(type: type, messageId: null, bankId: null)) {
      throw ArgumentError.value(
        categoryId,
        'categoryId',
        'a ${type.value} cannot have a category',
      );
    }
    return _db.insert(AppDatabase.transactionsTable, {
      'message_id': null,
      'bank_id': null,
      'normalized_amount': amount,
      'normalized_currency': currency ?? kBaseCurrency,
      'type': type.value,
      'date': date.millisecondsSinceEpoch,
      // When the row was written, unlike [date] which the user picks.
      'created_at': DateTime.now().millisecondsSinceEpoch,
      'category_id': categoryId,
      'note': cleanNote,
    });
  }

  /// Trims [note] (blank becomes null); throws [ArgumentError] when it is over
  /// [kNoteMaxLength] characters.
  String? _cleanNote(String? note) {
    final trimmed = note?.trim();
    if (trimmed == null || trimmed.isEmpty) return null;
    if (trimmed.characters.length > kNoteMaxLength) {
      throw NoteTooLongException(note);
    }
    return trimmed;
  }

  /// Updates a transaction's amount, type, category, note and (manual rows
  /// only) date. The category is dropped when the (new type, row origin)
  /// can't carry one. [note] is required so no caller wipes it by omission:
  /// it is trimmed, blank or null clears it, and one over [kNoteMaxLength]
  /// throws [ArgumentError] before any write. A non-null [date] moves a manual
  /// row (no backing SMS) to that date and is ignored for SMS rows.
  /// [blockTemplate] blocks the SMS expense's message template from
  /// auto-categorising (ignored for other rows) and the save then teaches
  /// nothing. Aggregates recompute from stored rows, so callers should
  /// refresh the finance providers afterwards.
  Future<void> updateTransaction(
    int id, {
    required String amount,
    required TxType type,
    int? categoryId,
    required String? note,
    DateTime? date,
    bool blockTemplate = false,
  }) async {
    final cleanNote = _cleanNote(note);
    await _db.transaction((txn) async {
      final rows = await txn.rawQuery(
        '''
        SELECT t.message_id, t.bank_id, t.category_id, t.category_auto,
               s.content AS message_content, s.sender AS message_sender,
               s.timestamp AS message_timestamp
        FROM ${AppDatabase.transactionsTable} t
        LEFT JOIN ${AppDatabase.smsTable} s ON s.id = t.message_id
        WHERE t.id = ?
        ''',
        [id],
      );
      if (rows.isEmpty) return;
      final row = rows.first;
      final messageId = row['message_id'] as int?;
      final oldCategory = row['category_id'] as int?;
      final wasAuto = (row['category_auto'] as int?) == 1;
      final content = row['message_content'] as String?;
      final ok = isCategorizable(
        type: type,
        messageId: messageId,
        bankId: row['bank_id'] as int?,
      );
      final newCategory = ok ? categoryId : null;
      await txn.update(
        AppDatabase.transactionsTable,
        {
          'normalized_amount': amount,
          'type': type.value,
          'category_id': newCategory,
          // Any user save makes the row user-owned.
          'category_auto': 0,
          'note': cleanNote,
          // An SMS row's date comes from its message and never changes.
          if (date != null && messageId == null)
            'date': date.millisecondsSinceEpoch,
        },
        where: 'id = ?',
        whereArgs: [id],
      );
      // Only SMS expenses teach (see the category learning spec). A message
      // row implies content, as the join is on its message.
      if (type != TxType.expense || content == null) return;
      final key = categoryKey(content);
      if (key == null) return;
      final blocks = CategoryBlocks(txn);
      if (blockTemplate) {
        await blocks.add(
          BlockedTemplate(
            key: key,
            sender: row['message_sender'] as String,
            content: content,
            messageDate: DateTime.fromMillisecondsSinceEpoch(
              row['message_timestamp'] as int,
            ),
            createdAt: DateTime.now(),
          ),
        );
        return;
      }
      if (newCategory == oldCategory && !wasAuto) return;
      if (await blocks.isBlocked(key)) return;
      await CategoryRules(txn).applyUserPick(
        key: key,
        oldCategory: oldCategory,
        newCategory: newCategory,
        wasAuto: wasAuto,
        nowMs: DateTime.now().millisecondsSinceEpoch,
      );
    });
  }

  /// The payment legs linked to bill [billId] (the card payment and its paired
  /// bank debit), oldest first.
  Future<List<TransactionItem>> billTransactions(int billId) async {
    final rows = await _db.rawQuery(
      '$_txSelect WHERE t.bill_id = ? ORDER BY t.date ASC, t.id ASC',
      [billId],
    );
    return rows.map(_txFromRow).toList();
  }

  // ---- bills --------------------------------------------------------------

  /// A page of [bankId]'s bills, newest first by statement period (received
  /// time when the period is unknown).
  Future<CachedResult<BillsPage>> bills(
    int bankId, {
    int page = 1,
    int pageSize = 20,
  }) async {
    final countRows = await _db.rawQuery(
      'SELECT COUNT(*) c FROM ${AppDatabase.billsTable} bl '
      'JOIN ${AppDatabase.smsTable} s ON s.id = bl.message_id '
      'WHERE bl.bank_id = ?',
      [bankId],
    );
    final total = (countRows.first['c'] as int?) ?? 0;

    final offset = (page - 1) * pageSize;
    final rows = await _db.rawQuery(
      '''
      SELECT bl.id, bl.message_id, s.sender AS sender, s.timestamp AS received_at,
             s.content AS message_content,
             bl.bank_id, b.name AS bank_name,
             bl.normalized_total_due, bl.normalized_currency,
             bl.original_amount, bl.original_currency,
             bl.statement_period, bl.paid_at, bl.created_at
      FROM ${AppDatabase.billsTable} bl
      JOIN ${AppDatabase.smsTable} s ON s.id = bl.message_id
      LEFT JOIN ${AppDatabase.banksTable} b ON b.id = bl.bank_id
      WHERE bl.bank_id = ?
      ORDER BY $_billTimeKey DESC, s.timestamp DESC, bl.id DESC
      LIMIT ? OFFSET ?
    ''',
      [bankId, pageSize, offset],
    );

    final billIds = rows.map((r) => r['id'] as int).toList();
    final links = <int, List<int>>{for (final id in billIds) id: []};
    if (billIds.isNotEmpty) {
      final placeholders = List.filled(billIds.length, '?').join(', ');
      final linkRows = await _db.rawQuery(
        'SELECT bill_id, id FROM ${AppDatabase.transactionsTable} '
        'WHERE bill_id IN ($placeholders)',
        billIds,
      );
      for (final row in linkRows) {
        (links[row['bill_id'] as int] ??= []).add(row['id'] as int);
      }
    }

    final bills = rows
        .map((r) => _billFromRow(r, links[r['id'] as int] ?? const []))
        .toList();
    return _ok(
      BillsPage(bills: bills, total: total, page: page, pageSize: pageSize),
    );
  }

  // ---- summary ------------------------------------------------------------

  Future<CachedResult<Summary>> summary(DateRange range) async {
    final totals = await _monthlyIncomeExpense(from: range.from, to: range.to);
    if (totals.isEmpty) return _ok(const Summary(series: []));

    final lower = range.from != null
        ? _monthIndex(range.from!)
        : totals.keys.reduce((a, b) => a < b ? a : b);
    final upper = range.to != null
        ? _monthIndex(range.to!)
        : totals.keys.reduce((a, b) => a > b ? a : b);

    final series = <SummaryBucket>[];
    for (var m = lower; m <= upper; m++) {
      final pair = totals[m];
      series.add(
        SummaryBucket(
          monthStart: _monthIndexToDate(m),
          income: (pair?.income ?? Decimal.zero).toString(),
          expense: (pair?.expense ?? Decimal.zero).toString(),
        ),
      );
    }
    return _ok(Summary(series: series));
  }

  // ---- trends -------------------------------------------------------------

  Future<CachedResult<Trends>> trends() async {
    // Only the first month with activity needs data older than the windows.
    final firstRows = await _db.rawQuery(
      'SELECT MIN(date) AS d FROM ${AppDatabase.transactionsTable} '
      "WHERE type IN ('income', 'expense')",
    );
    final firstDate = firstRows.first['d'] as int?;
    final firstMonth = firstDate == null
        ? null
        : _monthIndex(DateTime.fromMillisecondsSinceEpoch(firstDate));

    final now = DateTime.now();
    final currentMonth = _monthIndex(DateTime(now.year, now.month, 1));
    // Oldest -> newest, excluding the current partial month.
    final sparkWindow = [
      for (var o = -_sparkMonths; o < 0; o++) currentMonth + o,
    ];
    final totals = await _monthlyIncomeExpense(
      from: _monthIndexToDate(sparkWindow.first),
    );
    final priorWindow = sparkWindow.sublist(0, _windowMonths);
    final recentWindow = sparkWindow.sublist(_windowMonths);

    return _ok(
      Trends(
        windowMonths: _windowMonths,
        sparkMonths: sparkWindow.map(_monthIndexToDate).toList(),
        income: _amountMetric(
          true,
          recentWindow,
          priorWindow,
          sparkWindow,
          totals,
          firstMonth,
        ),
        spend: _amountMetric(
          false,
          recentWindow,
          priorWindow,
          sparkWindow,
          totals,
          firstMonth,
        ),
        savingsRate: _savingsRateTrend(
          recentWindow,
          priorWindow,
          sparkWindow,
          totals,
          firstMonth,
        ),
      ),
    );
  }

  TrendMetric _amountMetric(
    bool income,
    List<int> recentWindow,
    List<int> priorWindow,
    List<int> sparkWindow,
    Map<int, ({Decimal income, Decimal expense})> totals,
    int? firstMonth,
  ) {
    final recent = _windowAverage(income, recentWindow, totals, firstMonth);
    final prior = _windowAverage(income, priorWindow, totals, firstMonth);
    String? changePct;
    if (prior.n >= 2 && prior.value != Decimal.zero) {
      changePct = _divide(
        (recent.value - prior.value) * _hundred,
        prior.value,
        1,
      ).toString();
    }
    return TrendMetric(
      recentAvg: recent.value.toString(),
      priorAvg: prior.value.toString(),
      changePct: changePct,
      direction: _direction(changePct, _flatPct),
      spark: [
        for (final m in sparkWindow) _amountFor(income, m, totals).toString(),
      ],
    );
  }

  SavingsRateTrend _savingsRateTrend(
    List<int> recentWindow,
    List<int> priorWindow,
    List<int> sparkWindow,
    Map<int, ({Decimal income, Decimal expense})> totals,
    int? firstMonth,
  ) {
    final recent = _windowRate(recentWindow, totals, firstMonth);
    final prior = _windowRate(priorWindow, totals, firstMonth);
    String? changePp;
    if (prior.value != null && recent.value != null && prior.n >= 2) {
      changePp = _quantize(
        (recent.value! - prior.value!) * _hundred,
        1,
      ).toString();
    }
    final spark = <String?>[];
    for (final m in sparkWindow) {
      final inc = _amountFor(true, m, totals);
      final exp = _amountFor(false, m, totals);
      spark.add(inc > Decimal.zero ? _rate(inc, exp).toString() : null);
    }
    return SavingsRateTrend(
      recent: recent.value?.toString(),
      prior: prior.value?.toString(),
      changePp: changePp,
      direction: _direction(changePp, _flatPp),
      spark: spark,
    );
  }

  ({Decimal value, int n}) _windowAverage(
    bool income,
    List<int> window,
    Map<int, ({Decimal income, Decimal expense})> totals,
    int? firstMonth,
  ) {
    var sum = Decimal.zero;
    var n = 0;
    for (final m in window) {
      if (firstMonth == null || m < firstMonth) continue;
      n++;
      sum += _amountFor(income, m, totals);
    }
    final avg = n == 0 ? Decimal.zero : _divide(sum, Decimal.fromInt(n), 2);
    return (value: avg, n: n);
  }

  ({Decimal? value, int n}) _windowRate(
    List<int> window,
    Map<int, ({Decimal income, Decimal expense})> totals,
    int? firstMonth,
  ) {
    var sumIncome = Decimal.zero;
    var sumExpense = Decimal.zero;
    var n = 0;
    for (final m in window) {
      if (firstMonth == null || m < firstMonth) continue;
      n++;
      sumIncome += _amountFor(true, m, totals);
      sumExpense += _amountFor(false, m, totals);
    }
    if (sumIncome == Decimal.zero) return (value: null, n: n);
    return (value: _rate(sumIncome, sumExpense), n: n);
  }

  Decimal _rate(Decimal income, Decimal expense) =>
      _divide(income - expense, income, 4);

  TrendDirection _direction(String? change, Decimal flat) {
    if (change == null) return TrendDirection.isNew;
    final value = Decimal.parse(change).abs();
    if (value < flat) return TrendDirection.flat;
    return Decimal.parse(change) > Decimal.zero
        ? TrendDirection.up
        : TrendDirection.down;
  }

  // ---- monthly aggregation ------------------------------------------------

  /// Sum income and expense per calendar month keyed by month-index
  /// (`year*12 + month-1`). Transfers excluded. Only months with activity.
  Future<Map<int, ({Decimal income, Decimal expense})>> _monthlyIncomeExpense({
    DateTime? from,
    DateTime? to,
  }) async {
    final where = <String>["type IN ('income', 'expense')"];
    final args = <Object?>[];
    if (from != null) {
      where.add('date >= ?');
      args.add(from.millisecondsSinceEpoch);
    }
    if (to != null) {
      where.add('date <= ?');
      args.add(to.millisecondsSinceEpoch);
    }
    final rows = await _db.rawQuery(
      'SELECT date, type, normalized_amount FROM '
      '${AppDatabase.transactionsTable} WHERE ${where.join(' AND ')}',
      args,
    );

    final buckets = <int, ({Decimal income, Decimal expense})>{};
    for (final row in rows) {
      final ms = row['date'] as int;
      final key = _monthIndex(DateTime.fromMillisecondsSinceEpoch(ms));
      final amount = Decimal.parse(row['normalized_amount'] as String);
      final current =
          buckets[key] ?? (income: Decimal.zero, expense: Decimal.zero);
      if (row['type'] == 'income') {
        buckets[key] = (
          income: current.income + amount,
          expense: current.expense,
        );
      } else {
        buckets[key] = (
          income: current.income,
          expense: current.expense + amount,
        );
      }
    }
    return buckets;
  }

  Decimal _amountFor(
    bool income,
    int month,
    Map<int, ({Decimal income, Decimal expense})> totals,
  ) {
    final pair = totals[month];
    if (pair == null) return Decimal.zero;
    return income ? pair.income : pair.expense;
  }

  // ---- helpers ------------------------------------------------------------

  int _monthIndex(DateTime d) => d.year * 12 + (d.month - 1);

  DateTime _monthIndexToDate(int index) =>
      DateTime(index ~/ 12, (index % 12) + 1, 1);

  Decimal _divide(Decimal a, Decimal b, int scale) =>
      _quantize((a / b).toDecimal(scaleOnInfinitePrecision: scale + 8), scale);

  Decimal _quantize(Decimal d, int scale) => d.round(scale: scale);

  TransactionItem _txFromRow(Map<String, Object?> row) => TransactionItem(
    id: row['id'] as int,
    messageId: row['message_id'] as int?,
    bankId: row['bank_id'] as int?,
    bankName: row['bank_name'] as String?,
    bankAccountType: row['bank_account_type'] as String?,
    sender: row['sender'] as String,
    normalizedAmount: row['normalized_amount'] as String,
    normalizedCurrency: row['normalized_currency'] as String,
    originalAmount: row['original_amount'] as String?,
    originalCurrency: row['original_currency'] as String?,
    type: TxType.fromValue(row['type'] as String),
    date: DateTime.fromMillisecondsSinceEpoch(row['date'] as int),
    pairedWithId: row['paired_with_id'] as int?,
    pairedWithMessageId: row['paired_with_message_id'] as int?,
    billId: row['bill_id'] as int?,
    categoryId: row['category_id'] as int?,
    categoryName: row['category_name'] as String?,
    categoryArgb: row['category_color'] as int?,
    categoryIcon: row['category_icon'] as String?,
    note: row['note'] as String?,
    categoryAuto: (row['category_auto'] as int?) == 1,
    message: _smsText(row['message_sender'], row['message_content']),
    pairedMessage: _smsText(
      row['paired_message_sender'],
      row['paired_message_content'],
    ),
  );

  /// The SMS text from a joined row, or null when the join found no SMS.
  static SmsText? _smsText(Object? sender, Object? content) => content == null
      ? null
      : SmsText(sender: sender as String, content: content as String);

  Bill _billFromRow(
    Map<String, Object?> row,
    List<int> linkedTransactionIds,
  ) => Bill(
    id: row['id'] as int,
    messageId: row['message_id'] as int,
    sender: row['sender'] as String,
    receivedAt: DateTime.fromMillisecondsSinceEpoch(row['received_at'] as int),
    bankId: row['bank_id'] as int?,
    bankName: row['bank_name'] as String?,
    normalizedTotalDue: row['normalized_total_due'] as String,
    normalizedCurrency: row['normalized_currency'] as String,
    originalAmount: row['original_amount'] as String?,
    originalCurrency: row['original_currency'] as String?,
    statementPeriod: row['statement_period'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(row['statement_period'] as int),
    paidAt: row['paid_at'] == null
        ? null
        : DateTime.fromMillisecondsSinceEpoch(row['paid_at'] as int),
    linkedTransactionIds: linkedTransactionIds,
    createdAt: DateTime.fromMillisecondsSinceEpoch(row['created_at'] as int),
    message: _smsText(row['sender'], row['message_content']),
  );
}
