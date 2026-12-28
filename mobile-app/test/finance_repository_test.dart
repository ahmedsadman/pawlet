import 'package:decimal/decimal.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/data/category_blocks.dart';
import 'package:pawlet/data/category_rules.dart';
import 'package:pawlet/data/finance_repository.dart';
import 'package:pawlet/services/categorization/category_key.dart';
import 'package:pawlet/models/finance/transaction.dart';
import 'package:pawlet/models/finance/transactions_page.dart';
import 'package:pawlet/models/finance/trends.dart';
import 'package:pawlet/models/finance/tx_query.dart';
import 'package:pawlet/theme/category_palette.dart';
import 'package:pawlet/utils/date_range.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/db_test_helpers.dart';

double _n(String s) => double.parse(s);

/// Which of the two seeded categories a rule points at.
enum _Pick { a, b }

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('transactions', () {
    test(
      'totals cover the range (type filter ignored, transfers excluded)',
      () async {
        final db = await openTestDb();
        final m1 = await insertSms(db, sender: 'BankA', ts: 1);
        final m2 = await insertSms(db, sender: 'BankB', ts: 2);
        final m3 = await insertSms(db, sender: 'BankC', ts: 3);
        await insertTx(
          db,
          messageId: m1,
          amount: '100',
          type: 'income',
          date: DateTime(2026, 3, 1),
        );
        await insertTx(
          db,
          messageId: m2,
          amount: '40',
          type: 'expense',
          date: DateTime(2026, 3, 2),
        );
        await insertTx(
          db,
          messageId: m3,
          amount: '25',
          type: 'transfer',
          date: DateTime(2026, 3, 3),
        );

        final repo = FinanceRepository(db);
        final page = (await repo.transactions(
          const TxQuery(types: [TxType.expense]),
        )).data;

        // Totals span the whole range regardless of the expense-only filter.
        expect(_n(page.totals.income), 100);
        expect(_n(page.totals.expense), 40);
        // But the listing + count honor the filter.
        expect(page.total, 1);
        expect(page.transactions.single.type, TxType.expense);
        await db.close();
      },
    );

    test('sorts by date desc by default and amount asc on request', () async {
      final db = await openTestDb();
      final m1 = await insertSms(db, sender: 'A', ts: 1);
      final m2 = await insertSms(db, sender: 'B', ts: 2);
      final m3 = await insertSms(db, sender: 'C', ts: 3);
      await insertTx(
        db,
        messageId: m1,
        amount: '100',
        type: 'income',
        date: DateTime(2026, 1, 1),
      );
      await insertTx(
        db,
        messageId: m2,
        amount: '40',
        type: 'expense',
        date: DateTime(2026, 1, 2),
      );
      await insertTx(
        db,
        messageId: m3,
        amount: '25',
        type: 'expense',
        date: DateTime(2026, 1, 3),
      );

      final repo = FinanceRepository(db);
      final byDate = (await repo.transactions(const TxQuery())).data;
      expect(byDate.transactions.map((t) => _n(t.normalizedAmount)), [
        25,
        40,
        100,
      ]);

      final byAmount = (await repo.transactions(
        const TxQuery(sortBy: 'amount', sortDir: 'asc'),
      )).data;
      expect(byAmount.transactions.map((t) => _n(t.normalizedAmount)), [
        25,
        40,
        100,
      ]);
      await db.close();
    });

    test('paginates and reports total pages', () async {
      final db = await openTestDb();
      for (var i = 0; i < 5; i++) {
        final m = await insertSms(db, sender: 'S$i', ts: i);
        await insertTx(
          db,
          messageId: m,
          amount: '$i',
          type: 'expense',
          date: DateTime(2026, 1, i + 1),
        );
      }
      final repo = FinanceRepository(db);
      final page = (await repo.transactions(
        const TxQuery(pageSize: 2, page: 1),
      )).data;
      expect(page.transactions.length, 2);
      expect(page.total, 5);
      expect(page.totalPages, 3);
      await db.close();
    });

    test('resolves bank join, paired-with message id and SMS text', () async {
      final db = await openTestDb();
      final bank = await insertBank(db, name: 'City', accountType: 'deposit');
      final m4 = await insertSms(db, sender: 'D', content: 'sent 50', ts: 4);
      final m5 = await insertSms(db, sender: 'E', content: 'got 50', ts: 5);
      final txD = await insertTx(
        db,
        messageId: m4,
        bankId: bank,
        amount: '50',
        type: 'transfer',
        date: DateTime(2026, 2, 1),
      );
      final txE = await insertTx(
        db,
        messageId: m5,
        amount: '50',
        type: 'transfer',
        date: DateTime(2026, 2, 1),
        pairedWithId: txD,
      );
      // Link the first side to the second.
      await db.update(
        'transactions',
        {'paired_with_id': txE},
        where: 'id = ?',
        whereArgs: [txD],
      );

      final repo = FinanceRepository(db);
      final page = (await repo.transactions(const TxQuery())).data;
      final d = page.transactions.firstWhere((t) => t.messageId == m4);
      expect(d.bankName, 'City');
      expect(d.bankAccountType, 'deposit');
      expect(d.pairedWithMessageId, m5);
      expect(d.message?.sender, 'D');
      expect(d.message?.content, 'sent 50');
      expect(d.pairedMessage?.sender, 'E');
      expect(d.pairedMessage?.content, 'got 50');
      await db.close();
    });
  });

  group('day-aligned pages', () {
    Future<dynamic> seeded() async {
      final db = await openTestDb();
      var ts = 1;
      Future<void> add(String amount, String type, DateTime date) async {
        final m = await insertSms(db, sender: 'S$ts', ts: ts++);
        await insertTx(
          db,
          messageId: m,
          amount: amount,
          type: type,
          date: date,
        );
      }

      for (var i = 0; i < 6; i++) {
        await add('10', 'expense', DateTime(2026, 12, 20, 8 + i));
      }
      for (var i = 0; i < 6; i++) {
        await add('10', 'income', DateTime(2026, 12, 19, 8 + i));
      }
      await add('1000', 'expense', DateTime(2026, 12, 18, 9));
      await add('625', 'income', DateTime(2026, 12, 18, 10));
      for (var i = 0; i < 3; i++) {
        await add('10', 'expense', DateTime(2026, 12, 17, 8 + i));
      }
      return db;
    }

    Future<TransactionsPage> load(dynamic db, TxQuery q) async =>
        (await FinanceRepository(db).transactions(q)).data;

    Set<int> days(TransactionsPage p) => {
      for (final t in p.transactions) t.date.day,
    };

    test('newest first never splits a day', () async {
      final db = await seeded();
      final p1 = await load(db, const TxQuery(pageSize: 10));
      final p2 = await load(db, const TxQuery(pageSize: 10, page: 2));
      expect(p1.transactions, hasLength(12));
      expect(days(p1), {20, 19});
      expect(p2.transactions, hasLength(5));
      expect(days(p2), {18, 17});
      expect(p1.totalPages, 2);
      expect(p2.transactions.where((t) => t.date.day == 18), hasLength(2));
      expect(
        Decimal.parse(p2.dayNets[DateTime(2026, 12, 18)]!),
        Decimal.parse('-375'),
      );
      await db.close();
    });

    test('oldest first packs from the earliest day', () async {
      final db = await seeded();
      final p1 = await load(db, const TxQuery(pageSize: 10, sortDir: 'asc'));
      final p2 = await load(
        db,
        const TxQuery(pageSize: 10, sortDir: 'asc', page: 2),
      );
      expect(p1.transactions, hasLength(11));
      expect(days(p1), {17, 18, 19});
      expect(days(p2), {20});
      expect(p2.transactions, hasLength(6));
      await db.close();
    });

    test('type filter decides what is counted and shown', () async {
      final db = await seeded();
      const q = TxQuery(pageSize: 10, types: [TxType.expense]);
      final p1 = await load(db, q);
      final p2 = await load(
        db,
        const TxQuery(pageSize: 10, types: [TxType.expense], page: 2),
      );
      // Expense rows: Dec 20 x6, Dec 18 x1, Dec 17 x3 = 10 rows, Dec 19 none.
      expect(p1.transactions, hasLength(10));
      expect(days(p1), {20, 18, 17});
      expect(p1.totalPages, 1);
      expect(p2.page, 1);
      expect(p1.transactions.every((t) => t.type == TxType.expense), isTrue);
      await db.close();
    });

    test('a page past the end returns the last page', () async {
      final db = await seeded();
      final p = await load(db, const TxQuery(pageSize: 10, page: 9));
      expect(p.page, 2);
      expect(p.transactions, hasLength(5));
      expect(days(p), {18, 17});
      await db.close();
    });

    test('no rows gives one empty page', () async {
      final db = await openTestDb();
      final p = await load(db, const TxQuery(pageSize: 10, page: 3));
      expect(p.transactions, isEmpty);
      expect(p.page, 1);
      expect(p.totalPages, 1);
      await db.close();
    });

    test("a row at local midnight stays in its own day's page", () async {
      final db = await seeded();
      final m = await insertSms(db, sender: 'Mid', ts: 999);
      await insertTx(
        db,
        messageId: m,
        amount: '5',
        type: 'expense',
        date: DateTime(2026, 12, 19),
      );
      final p1 = await load(db, const TxQuery(pageSize: 10));
      expect(p1.transactions, hasLength(13));
      expect(p1.transactions.where((t) => t.date.day == 19), hasLength(7));
      await db.close();
    });

    test('amount sorts keep fixed-size pages', () async {
      final db = await seeded();
      final p = await load(db, const TxQuery(pageSize: 10, sortBy: 'amount'));
      expect(p.transactions, hasLength(10));
      expect(p.totalPages, 2);
      await db.close();
    });
  });

  group('transactions dayNets', () {
    Decimal d(String s) => Decimal.parse(s);

    Future<void> seed(dynamic db) async {
      var ts = 1;
      Future<void> add(String amount, String type, DateTime date) async {
        final m = await insertSms(db, sender: 'S$ts', ts: ts++);
        await insertTx(
          db,
          messageId: m,
          amount: amount,
          type: type,
          date: date,
        );
      }

      await add('186567', 'income', DateTime(2026, 12, 24, 9));
      await add('2340', 'expense', DateTime(2026, 12, 24, 15));
      await add('10000', 'transfer', DateTime(2026, 12, 24, 18));
      await add('500', 'transfer', DateTime(2026, 12, 23, 12));
    }

    test('sums income minus expense per local day', () async {
      final db = await openTestDb();
      await seed(db);
      final page = (await FinanceRepository(
        db,
      ).transactions(const TxQuery())).data;
      expect(d(page.dayNets[DateTime(2026, 12, 24)]!), d('184227'));
      await db.close();
    });

    test('amount sorts carry no day nets (the list is not grouped)', () async {
      final db = await openTestDb();
      await seed(db);
      final page = (await FinanceRepository(
        db,
      ).transactions(const TxQuery(sortBy: 'amount'))).data;
      expect(page.dayNets, isEmpty);
      expect(page.totals.income, isNot('0'));
      await db.close();
    });

    test('leaves out days with a zero net', () async {
      final db = await openTestDb();
      await seed(db);
      final page = (await FinanceRepository(
        db,
      ).transactions(const TxQuery())).data;
      expect(page.dayNets.containsKey(DateTime(2026, 12, 23)), isFalse);
      await db.close();
    });

    test('ignores the type filter', () async {
      final db = await openTestDb();
      await seed(db);
      final page = (await FinanceRepository(
        db,
      ).transactions(const TxQuery(types: [TxType.expense]))).data;
      expect(d(page.dayNets[DateTime(2026, 12, 24)]!), d('184227'));
      await db.close();
    });

    test('covers the whole day across pages', () async {
      final db = await openTestDb();
      await seed(db);
      final repo = FinanceRepository(db);
      for (final p in [1, 2]) {
        final page = (await repo.transactions(
          TxQuery(
            types: const [TxType.income, TxType.expense],
            page: p,
            pageSize: 1,
          ),
        )).data;
        expect(d(page.dayNets[DateTime(2026, 12, 24)]!), d('184227'));
      }
      await db.close();
    });

    test('a 00:30 local transaction counts for its local day', () async {
      final db = await openTestDb();
      final m = await insertSms(db, sender: 'N', ts: 1);
      await insertTx(
        db,
        messageId: m,
        amount: '75',
        type: 'expense',
        date: DateTime(2026, 12, 24, 0, 30),
      );
      final page = (await FinanceRepository(
        db,
      ).transactions(const TxQuery())).data;
      expect(d(page.dayNets[DateTime(2026, 12, 24)]!), d('-75'));
      expect(page.dayNets.length, 1);
      await db.close();
    });
  });

  group('summary', () {
    test('gap-fills months between range endpoints with zeros', () async {
      final db = await openTestDb();
      final jan = await insertSms(db, sender: 'A', ts: 1);
      final mar = await insertSms(db, sender: 'B', ts: 2);
      await insertTx(
        db,
        messageId: jan,
        amount: '100',
        type: 'income',
        date: DateTime(2026, 1, 10),
      );
      await insertTx(
        db,
        messageId: mar,
        amount: '60',
        type: 'expense',
        date: DateTime(2026, 3, 10),
      );

      final repo = FinanceRepository(db);
      final summary = (await repo.summary(
        DateRange(from: DateTime(2026, 1, 1), to: DateTime(2026, 3, 31)),
      )).data;

      expect(summary.series.length, 3);
      expect(summary.series[0].monthStart.month, 1);
      expect(_n(summary.series[0].income), 100);
      expect(_n(summary.series[1].income), 0); // Feb gap-filled
      expect(_n(summary.series[1].expense), 0);
      expect(_n(summary.series[2].expense), 60);
      await db.close();
    });

    test('returns an empty series when there is no activity', () async {
      final db = await openTestDb();
      final repo = FinanceRepository(db);
      final summary = (await repo.summary(const DateRange())).data;
      expect(summary.isEmpty, isTrue);
      await db.close();
    });
  });

  group('trends', () {
    test('computes recent-vs-prior averages, change and sparklines', () async {
      final db = await openTestDb();
      final now = DateTime.now();
      // Seed 6 whole months before the current partial month.
      Future<void> seed(int monthsAgo, num income, num expense) async {
        final date = DateTime(now.year, now.month - monthsAgo, 15);
        final mi = await insertSms(
          db,
          sender: 'I',
          ts: date.millisecondsSinceEpoch,
        );
        final me = await insertSms(
          db,
          sender: 'E',
          ts: date.millisecondsSinceEpoch + 1,
        );
        await insertTx(
          db,
          messageId: mi,
          amount: '$income',
          type: 'income',
          date: date,
        );
        await insertTx(
          db,
          messageId: me,
          amount: '$expense',
          type: 'expense',
          date: date,
        );
      }

      // prior window (m-6..m-4): income 100 / expense 50
      for (final k in [6, 5, 4]) {
        await seed(k, 100, 50);
      }
      // recent window (m-3..m-1): income 300 / expense 100
      for (final k in [3, 2, 1]) {
        await seed(k, 300, 100);
      }

      final repo = FinanceRepository(db);
      final trends = (await repo.trends()).data;

      expect(trends.windowMonths, 3);
      expect(trends.sparkMonths.length, 6);

      expect(_n(trends.income.recentAvg), 300);
      expect(_n(trends.income.priorAvg), 100);
      expect(_n(trends.income.changePct!), 200); // (300-100)/100*100
      expect(trends.income.direction, TrendDirection.up);
      expect(trends.income.spark.length, 6);
      expect(_n(trends.income.spark.first), 100);
      expect(_n(trends.income.spark.last), 300);

      expect(_n(trends.spend.changePct!), 100); // (100-50)/50*100

      // savings: recent (900-300)/900=0.6667, prior (300-150)/300=0.5
      expect(_n(trends.savingsRate.recent!), closeTo(0.6667, 0.0001));
      expect(_n(trends.savingsRate.prior!), 0.5);
      expect(_n(trends.savingsRate.changePp!), closeTo(16.7, 0.001));
      expect(trends.savingsRate.direction, TrendDirection.up);
      await db.close();
    });

    test(
      'activity older than the spark window still counts window months',
      () async {
        final db = await openTestDb();
        final now = DateTime.now();
        Future<void> seedExpense(int monthsAgo, num amount) async {
          final date = DateTime(now.year, now.month - monthsAgo, 15);
          final m = await insertSms(
            db,
            sender: 'E',
            ts: date.millisecondsSinceEpoch,
          );
          await insertTx(
            db,
            messageId: m,
            amount: '$amount',
            type: 'expense',
            date: date,
          );
        }

        // Outside the 6-month spark window: only sets the first active month.
        await seedExpense(12, 999);
        await seedExpense(5, 60); // prior window (m-6..m-4)
        await seedExpense(2, 120); // recent window (m-3..m-1)

        final repo = FinanceRepository(db);
        final trends = (await repo.trends()).data;

        // All three prior months count (n = 3), not just those from m-5 on.
        expect(_n(trends.spend.priorAvg), 20); // 60 / 3
        expect(_n(trends.spend.recentAvg), 40); // 120 / 3
        expect(_n(trends.spend.changePct!), 100); // (40-20)/20*100
        expect(trends.spend.direction, TrendDirection.up);
        expect(trends.spend.spark.map(_n), [0, 60, 0, 0, 120, 0]);
        await db.close();
      },
    );

    test('flat baseline yields a "new" direction', () async {
      final db = await openTestDb();
      final repo = FinanceRepository(db);
      final trends = (await repo.trends()).data;
      expect(trends.income.changePct, isNull);
      expect(trends.income.direction, TrendDirection.isNew);
      await db.close();
    });
  });

  group('bills', () {
    test(
      'orders newest first with linked transaction ids and paid state',
      () async {
        final db = await openTestDb();
        final bank = await insertBank(
          db,
          name: 'EBL Card',
          accountType: 'credit',
          cardDigits: '4238|3241',
        );
        final bm1 = await insertSms(db, sender: 'EBL', ts: 100);
        final bm2 = await insertSms(
          db,
          sender: 'EBL',
          content: 'bill 5000',
          ts: 200,
        );
        final b1 = await insertBill(
          db,
          messageId: bm1,
          bankId: bank,
          totalDue: '8020.00',
          statementPeriod: DateTime(2026, 6, 1),
        );
        final b2 = await insertBill(
          db,
          messageId: bm2,
          bankId: bank,
          totalDue: '5000.00',
          statementPeriod: DateTime(2026, 7, 1),
          paidAt: DateTime(2026, 7, 20),
        );

        // A transaction paying bill b2.
        final pm = await insertSms(db, sender: 'City', ts: 210);
        final tx = await insertTx(
          db,
          messageId: pm,
          bankId: bank,
          billId: b2,
          amount: '5000.00',
          type: 'transfer',
          date: DateTime(2026, 7, 20),
        );

        final repo = FinanceRepository(db);
        final page = (await repo.bills(bank)).data;

        expect(page.total, 2);
        // Newest statement period first (b2 July before b1 June).
        expect(page.bills.first.id, b2);
        expect(page.bills.first.isPaid, isTrue);
        expect(page.bills.first.linkedTransactionIds, [tx]);
        expect(page.bills.first.message?.sender, 'EBL');
        expect(page.bills.first.message?.content, 'bill 5000');
        expect(page.bills.last.id, b1);
        expect(page.bills.last.isPaid, isFalse);
        await db.close();
      },
    );

    test('orders on statement period, else received', () async {
      final db = await openTestDb();
      final bank = await insertBank(
        db,
        name: 'EBL Card',
        accountType: 'credit',
        cardDigits: '4238|3241',
      );
      // Received late but for an old period: must sort by period.
      final lateMsg = await insertSms(
        db,
        sender: 'EBL',
        ts: DateTime(2026, 9, 3).millisecondsSinceEpoch,
      );
      final mid = await insertSms(
        db,
        sender: 'EBL',
        ts: DateTime(2026, 8, 3).millisecondsSinceEpoch,
      );
      final noPeriod = await insertSms(
        db,
        sender: 'EBL',
        ts: DateTime(2026, 7, 20).millisecondsSinceEpoch,
      );
      final novMsg = await insertSms(
        db,
        sender: 'EBL',
        ts: DateTime(2025, 11, 10).millisecondsSinceEpoch,
      );
      final old = await insertBill(
        db,
        messageId: lateMsg,
        bankId: bank,
        totalDue: '1',
        statementPeriod: DateTime(2025, 1, 1),
      );
      final aug = await insertBill(
        db,
        messageId: mid,
        bankId: bank,
        totalDue: '2',
        statementPeriod: DateTime(2026, 8, 1),
      );
      final july = await insertBill(
        db,
        messageId: noPeriod,
        bankId: bank,
        totalDue: '3',
      );
      final nov = await insertBill(
        db,
        messageId: novMsg,
        bankId: bank,
        totalDue: '4',
        statementPeriod: DateTime(2025, 11, 1),
      );
      final repo = FinanceRepository(db);

      final all = (await repo.bills(bank)).data;
      expect(all.bills.map((b) => b.id), [aug, july, nov, old]);
      expect(all.total, 4);

      // A short page keeps the newest and still counts every bill.
      final latest = (await repo.bills(bank, pageSize: 2)).data;
      expect(latest.bills.map((b) => b.id), [aug, july]);
      expect(latest.total, 4);
      await db.close();
    });

    test('billTransactions returns the linked legs, oldest first', () async {
      final db = await openTestDb();
      final card = await insertBank(
        db,
        name: 'EBL Card',
        accountType: 'credit',
        cardDigits: '4238|3241',
      );
      final mtb = await insertBank(db, name: 'MTB');
      final bm = await insertSms(db, sender: 'EBL', ts: 1);
      final bill = await insertBill(
        db,
        messageId: bm,
        bankId: card,
        totalDue: '50',
      );
      final m1 = await insertSms(db, sender: 'MTB', content: 'paid 50', ts: 2);
      final m2 = await insertSms(db, sender: 'EBL', content: 'recv 50', ts: 3);
      final m3 = await insertSms(db, sender: 'EBL', ts: 4);
      final cardLeg = await insertTx(
        db,
        messageId: m2,
        bankId: card,
        billId: bill,
        amount: '50',
        type: 'transfer',
        date: DateTime(2026, 7, 8, 10, 5),
      );
      final bankLeg = await insertTx(
        db,
        messageId: m1,
        bankId: mtb,
        billId: bill,
        amount: '50',
        type: 'transfer',
        date: DateTime(2026, 7, 8, 10, 0),
      );
      await insertTx(
        db,
        messageId: m3,
        bankId: card,
        amount: '9',
        type: 'expense',
        date: DateTime(2026, 7, 9),
      );

      final legs = await FinanceRepository(db).billTransactions(bill);

      expect(legs.map((t) => t.id), [bankLeg, cardLeg]);
      expect(legs.first.bankName, 'MTB');
      expect(legs.first.message?.sender, 'MTB');
      expect(legs.first.message?.content, 'paid 50');
      expect(legs.last.message?.content, 'recv 50');
      await db.close();
    });
  });

  group('manual transactions', () {
    Future<int> grocery(dynamic db) async {
      final rows = await db.query('categories', where: "name = 'Grocery'");
      return rows.single['id'] as int;
    }

    test('lists a bank-less manual row with an empty sender', () async {
      final db = await openTestDb();
      final repo = FinanceRepository(db);

      final id = await repo.insertManualTransaction(
        amount: '250.00',
        type: TxType.expense,
        date: DateTime(2026, 5, 1),
        currency: 'BDT',
      );
      expect(id, greaterThan(0));

      final page = (await repo.transactions(const TxQuery())).data;
      final tx = page.transactions.single;
      expect(tx.messageId, isNull);
      expect(tx.bankId, isNull);
      expect(tx.isManual, isTrue);
      expect(tx.isBankless, isTrue);
      expect(tx.sender, '');
      expect(tx.title, 'Manual entry');
      expect(tx.message, isNull);
      expect(tx.pairedMessage, isNull);
      expect(_n(tx.normalizedAmount), 250);
      expect(tx.type, TxType.expense);
      expect(_n(page.totals.expense), 250);
      await db.close();
    });

    test(
      'insertManualTransaction falls back to repo currency when omitted',
      () async {
        final db = await openTestDb();
        final repo = FinanceRepository(db);
        await repo.insertManualTransaction(
          amount: '5.00',
          type: TxType.income,
          date: DateTime(2026, 5, 1),
        );
        final tx = (await repo.transactions(
          const TxQuery(),
        )).data.transactions.single;
        expect(tx.normalizedCurrency, 'BDT');
        await db.close();
      },
    );

    test('insertManualTransaction stamps created_at with now, not the picked '
        'date', () async {
      final db = await openTestDb();
      final repo = FinanceRepository(db);
      final picked = DateTime(2026, 5, 1);
      final before = DateTime.now().millisecondsSinceEpoch;
      final id = await repo.insertManualTransaction(
        amount: '5.00',
        type: TxType.expense,
        date: picked,
      );
      final after = DateTime.now().millisecondsSinceEpoch;
      final row = (await db.query(
        'transactions',
        columns: ['date', 'created_at'],
        where: 'id = ?',
        whereArgs: [id],
      )).single;
      expect(row['date'], picked.millisecondsSinceEpoch);
      expect(row['created_at'] as int, inInclusiveRange(before, after));
      await db.close();
    });

    test('transactions() returns category name, color and note', () async {
      final db = await openTestDb();
      final repo = FinanceRepository(db);
      await repo.insertManualTransaction(
        amount: '40',
        type: TxType.expense,
        date: DateTime(2026, 5, 1),
        categoryId: await grocery(db),
        note: 'Agora',
      );
      final tx = (await repo.transactions(
        const TxQuery(),
      )).data.transactions.single;
      expect(tx.categoryName, 'Grocery');
      expect(tx.categoryArgb, 0xFFA6DA95);
      expect(tx.note, 'Agora');
      expect(tx.title, 'Agora');
      await db.close();
    });

    test('transactions() returns the category icon', () async {
      final db = await openTestDb();
      final repo = FinanceRepository(db);
      await db.update('categories', {
        'icon': 'restaurant',
      }, where: "name = 'Grocery'");
      await repo.insertManualTransaction(
        amount: '40',
        type: TxType.expense,
        date: DateTime(2026, 5, 1),
        categoryId: await grocery(db),
      );
      final tx = (await repo.transactions(
        const TxQuery(),
      )).data.transactions.single;
      expect(tx.categoryIcon, 'restaurant');
      await db.close();
    });

    test('title falls back to category name, then Manual entry', () async {
      final db = await openTestDb();
      final repo = FinanceRepository(db);
      await repo.insertManualTransaction(
        amount: '1',
        type: TxType.expense,
        date: DateTime(2026, 5, 2),
        categoryId: await grocery(db),
      );
      await repo.insertManualTransaction(
        amount: '2',
        type: TxType.expense,
        date: DateTime(2026, 5, 1),
      );
      final txs = (await repo.transactions(const TxQuery())).data.transactions;
      expect(txs[0].title, 'Grocery');
      expect(txs[1].title, 'Manual entry');
      await db.close();
    });

    test(
      'title of an SMS row is its note, else sender; old bank-attached manual rows use the bank name',
      () async {
        final db = await openTestDb();
        final bank = await insertBank(db, name: 'City');
        final m = await insertSms(db, sender: 'BKASH', ts: 1);
        await insertTx(
          db,
          messageId: m,
          amount: '1',
          type: 'expense',
          date: DateTime(2026, 5, 2),
          note: 'Rent',
        );
        await insertTx(
          db,
          messageId: null,
          bankId: bank,
          amount: '2',
          type: 'expense',
          date: DateTime(2026, 5, 1),
        );
        final txs = (await FinanceRepository(
          db,
        ).transactions(const TxQuery())).data.transactions;
        expect(txs[0].title, 'Rent');
        expect(txs[0].sender, 'BKASH');
        expect(txs[1].title, 'City');
        expect(txs[1].sender, 'City');
        expect(txs[1].isManual, isTrue);
        expect(txs[1].isBankless, isFalse);
        await db.close();
      },
    );

    test('insertManualTransaction stores a blank note as null', () async {
      final db = await openTestDb();
      final repo = FinanceRepository(db);
      await repo.insertManualTransaction(
        amount: '1',
        type: TxType.expense,
        date: DateTime(2026, 5, 1),
        note: '   ',
      );
      final tx = (await repo.transactions(
        const TxQuery(),
      )).data.transactions.single;
      expect(tx.note, isNull);
      await db.close();
    });

    Future<int> txCount(dynamic db) async =>
        (await db.query('transactions')).length as int;

    test('insertManualTransaction counts note length in characters', () async {
      final db = await openTestDb();
      final repo = FinanceRepository(db);
      // 99 ASCII + one emoji: 100 graphemes but 101 UTF-16 code units.
      final note = '${'a' * 99}\u{1F600}';
      await repo.insertManualTransaction(
        amount: '1',
        type: TxType.expense,
        date: DateTime(2026, 5, 1),
        note: note,
      );
      final tx = (await repo.transactions(
        const TxQuery(),
      )).data.transactions.single;
      expect(tx.note, note);
      await db.close();
    });

    test('insertManualTransaction rejects a 101-char note', () async {
      final db = await openTestDb();
      final repo = FinanceRepository(db);
      await expectLater(
        repo.insertManualTransaction(
          amount: '1',
          type: TxType.expense,
          date: DateTime(2026, 5, 1),
          note: 'x' * 101,
        ),
        throwsArgumentError,
      );
      expect(await txCount(db), 0);
      await db.close();
    });

    test('insertManualTransaction rejects a category on income', () async {
      final db = await openTestDb();
      final repo = FinanceRepository(db);
      final cat = await grocery(db);
      await expectLater(
        repo.insertManualTransaction(
          amount: '1',
          type: TxType.income,
          date: DateTime(2026, 5, 1),
          categoryId: cat,
        ),
        throwsArgumentError,
      );
      expect(await txCount(db), 0);
      await db.close();
    });

    test(
      'insertManualTransaction stores transfer with category and null bank',
      () async {
        final db = await openTestDb();
        final repo = FinanceRepository(db);
        final cat = await grocery(db);
        final id = await repo.insertManualTransaction(
          amount: '9',
          type: TxType.transfer,
          date: DateTime(2026, 5, 1),
          categoryId: cat,
        );
        final row = (await db.query(
          'transactions',
          where: 'id = ?',
          whereArgs: [id],
        )).single;
        expect(row['category_id'], cat);
        expect(row['bank_id'], isNull);
        expect(row['type'], 'transfer');
        await db.close();
      },
    );

    test('transfers are still excluded from totals', () async {
      final db = await openTestDb();
      final repo = FinanceRepository(db);
      await repo.insertManualTransaction(
        amount: '10',
        type: TxType.expense,
        date: DateTime(2026, 5, 1),
      );
      await repo.insertManualTransaction(
        amount: '500',
        type: TxType.transfer,
        date: DateTime(2026, 5, 1),
      );
      final page = (await repo.transactions(const TxQuery())).data;
      expect(_n(page.totals.expense), 10);
      await db.close();
    });
  });

  group('updateTransaction learning', () {
    const content = 'Purchase BDT 100 at SHOP on 29-Aug-26';
    final key = categoryKey(content)!;

    Future<int> catId(Database db, String name) async =>
        (await db.query(
              'categories',
              where: 'name = ?',
              whereArgs: [name],
            )).single['id']
            as int;

    // Seeds an SMS expense row and, when [rule] is given, a rule for its key
    // pointing at that category; returns (txId, a, b).
    Future<(int, int, int)> seed(
      Database db, {
      String smsContent = content,
      bool auto = false,
      bool withCat = true,
      bool manual = false,
      _Pick? rule,
    }) async {
      final a = await catId(db, 'Grocery');
      final b = await catId(db, 'Transportation');
      final m = manual
          ? null
          : await insertSms(db, sender: 'A', ts: 1, content: smsContent);
      final id = await insertTx(
        db,
        messageId: m,
        amount: '50',
        type: 'expense',
        date: DateTime(2026, 1, 1),
        categoryId: withCat ? a : null,
        categoryAuto: auto,
      );
      if (rule != null) {
        await CategoryRules(db).upsert(key, rule == _Pick.a ? a : b, nowMs: 0);
      }
      return (id, a, b);
    }

    Future<void> save(
      FinanceRepository repo,
      int id, {
      int? cat,
      TxType type = TxType.expense,
      String amount = '50',
      bool block = false,
    }) => repo.updateTransaction(
      id,
      amount: amount,
      type: type,
      categoryId: cat,
      note: null,
      blockTemplate: block,
    );

    Future<int?> flag(Database db, int id) async =>
        (await txRow(db, id))['category_auto'] as int?;

    test('the list query reads category_auto', () async {
      final db = await openTestDb();
      await seed(db, auto: true);
      final tx = (await FinanceRepository(
        db,
      ).transactions(const TxQuery())).data.transactions.single;
      expect(tx.isAutoCategorized, isTrue);
      await db.close();
    });

    test('saving an auto row with the same category clears the flag and '
        'keeps the rule at that category', () async {
      final db = await openTestDb();
      final (id, a, _) = await seed(db, auto: true, rule: _Pick.a);
      await save(FinanceRepository(db), id, cat: a);
      expect(await flag(db, id), 0);
      expect(await CategoryRules(db).lookup(key), a);
      await db.close();
    });

    test('clearing the category on an auto row removes its rule', () async {
      final db = await openTestDb();
      final (id, a, _) = await seed(db, auto: true, rule: _Pick.a);
      await save(FinanceRepository(db), id);
      final row = await txRow(db, id);
      expect(row['category_id'], isNull);
      expect(row['category_auto'], 0);
      expect(await CategoryRules(db).lookup(key), isNull);
      await db.close();
    });

    test(
      'saving an auto row with another category re-points the rule',
      () async {
        final db = await openTestDb();
        final (id, a, b) = await seed(db, auto: true, rule: _Pick.a);
        await save(FinanceRepository(db), id, cat: b);
        expect(await flag(db, id), 0);
        expect(await CategoryRules(db).lookup(key), b);
        await db.close();
      },
    );

    test('changing the category on a user row re-points the rule', () async {
      final db = await openTestDb();
      final (id, a, b) = await seed(db, rule: _Pick.a);
      await save(FinanceRepository(db), id, cat: b);
      expect(await CategoryRules(db).lookup(key), b);
      await db.close();
    });

    test(
      'an unchanged category on a user row does not touch the rule',
      () async {
        final db = await openTestDb();
        final (id, a, b) = await seed(db, rule: _Pick.b);
        await save(FinanceRepository(db), id, cat: a, amount: '60');
        expect(await CategoryRules(db).lookup(key), b);
        await db.close();
      },
    );

    test('clearing the category deletes a rule that points at it', () async {
      final db = await openTestDb();
      final (id, a, _) = await seed(db, rule: _Pick.a);
      await save(FinanceRepository(db), id);
      expect(await CategoryRules(db).lookup(key), isNull);
      await db.close();
    });

    test('clearing the category leaves a rule that moved on', () async {
      final db = await openTestDb();
      final (id, _, b) = await seed(db, rule: _Pick.b);
      await save(FinanceRepository(db), id);
      expect(await CategoryRules(db).lookup(key), b);
      await db.close();
    });

    test('switching an auto row to income drops the category and leaves the '
        'rule', () async {
      final db = await openTestDb();
      final (id, a, _) = await seed(db, auto: true, rule: _Pick.a);
      await save(FinanceRepository(db), id, type: TxType.income, cat: a);
      final row = await txRow(db, id);
      expect(row['category_id'], isNull);
      expect(row['category_auto'], 0);
      expect(await CategoryRules(db).lookup(key), a);
      await db.close();
    });

    test('manual rows never teach', () async {
      final db = await openTestDb();
      final (id, a, _) = await seed(db, manual: true, withCat: false);
      await save(FinanceRepository(db), id, cat: a);
      expect(await db.query('category_rules'), isEmpty);
      await db.close();
    });

    test(
      'an SMS row whose content has no key saves without teaching',
      () async {
        final db = await openTestDb();
        final (id, a, _) = await seed(
          db,
          smsContent: '123 456',
          withCat: false,
        );
        await save(FinanceRepository(db), id, cat: a);
        expect(await db.query('category_rules'), isEmpty);
        await db.close();
      },
    );

    test('blocking from an auto row stores the block, deletes the rule and '
        'clears the category', () async {
      final db = await openTestDb();
      final (id, _, _) = await seed(db, auto: true, rule: _Pick.a);
      await save(FinanceRepository(db), id, block: true);
      final blocks = await CategoryBlocks(db).list();
      expect(blocks.single.key, key);
      expect(blocks.single.sender, 'A');
      expect(blocks.single.content, content);
      expect(blocks.single.messageDate.millisecondsSinceEpoch, 1);
      expect(await CategoryRules(db).lookup(key), isNull);
      final row = await txRow(db, id);
      expect(row['category_id'], isNull);
      expect(row['category_auto'], 0);
      await db.close();
    });

    test('block and pick in the same save is a manual pick that teaches '
        'nothing', () async {
      final db = await openTestDb();
      final (id, _, b) = await seed(db, auto: true, rule: _Pick.a);
      await save(FinanceRepository(db), id, cat: b, block: true);
      final row = await txRow(db, id);
      expect(row['category_id'], b);
      expect(row['category_auto'], 0);
      expect(await db.query('category_rules'), isEmpty);
      expect(await CategoryBlocks(db).isBlocked(key), isTrue);
      await db.close();
    });

    test('a blocked key is never taught', () async {
      final db = await openTestDb();
      final (id, a, _) = await seed(db, withCat: false);
      await CategoryBlocks(db).add(
        BlockedTemplate(
          key: key,
          sender: 'A',
          content: content,
          messageDate: DateTime(2026, 1, 1),
          createdAt: DateTime(2026, 1, 2),
        ),
      );
      await save(FinanceRepository(db), id, cat: a);
      expect(await db.query('category_rules'), isEmpty);
      await db.close();
    });

    test('blockTemplate on a manual row does nothing', () async {
      final db = await openTestDb();
      final (id, a, _) = await seed(db, manual: true, withCat: false);
      await save(FinanceRepository(db), id, cat: a, block: true);
      expect(await db.query('category_blocks'), isEmpty);
      expect((await txRow(db, id))['category_id'], a);
      await db.close();
    });
  });

  group('updateTransaction', () {
    test('updates both amount and type', () async {
      final db = await openTestDb();
      final m = await insertSms(db, sender: 'A', ts: 1);
      final id = await insertTx(
        db,
        messageId: m,
        amount: '50',
        type: 'expense',
        date: DateTime(2026, 1, 1),
      );
      final repo = FinanceRepository(db);

      await repo.updateTransaction(
        id,
        amount: '75.50',
        type: TxType.income,
        note: null,
      );

      final tx = (await repo.transactions(
        const TxQuery(),
      )).data.transactions.single;
      expect(_n(tx.normalizedAmount), 75.5);
      expect(tx.type, TxType.income);
      await db.close();
    });

    test(
      'updateTransaction clears category when row stops being categorizable',
      () async {
        final db = await openTestDb();
        final cat =
            (await db.query(
                  'categories',
                  where: "name = 'Grocery'",
                )).single['id']
                as int;
        final m = await insertSms(db, sender: 'A', ts: 1);
        final id = await insertTx(
          db,
          messageId: m,
          amount: '50',
          type: 'expense',
          date: DateTime(2026, 1, 1),
          categoryId: cat,
        );
        final repo = FinanceRepository(db);
        Future<Object?> categoryOf() async => (await db.query(
          'transactions',
          where: 'id = ?',
          whereArgs: [id],
        )).single['category_id'];

        await repo.updateTransaction(
          id,
          amount: '50',
          type: TxType.expense,
          categoryId: cat,
          note: null,
        );
        expect(await categoryOf(), cat);
        await repo.updateTransaction(
          id,
          amount: '50',
          type: TxType.transfer,
          categoryId: cat,
          note: null,
        );
        expect(await categoryOf(), isNull);
        await repo.updateTransaction(
          id,
          amount: '50',
          type: TxType.income,
          categoryId: cat,
          note: null,
        );
        expect(await categoryOf(), isNull);
        await db.close();
      },
    );

    test(
      'updateTransaction keeps category for a bank-less manual row switched to transfer',
      () async {
        final db = await openTestDb();
        final cat =
            (await db.query(
                  'categories',
                  where: "name = 'Grocery'",
                )).single['id']
                as int;
        final repo = FinanceRepository(db);
        final id = await repo.insertManualTransaction(
          amount: '5',
          type: TxType.expense,
          date: DateTime(2026, 5, 1),
          categoryId: cat,
        );
        await repo.updateTransaction(
          id,
          amount: '5',
          type: TxType.transfer,
          categoryId: cat,
          note: null,
        );
        final row = (await db.query(
          'transactions',
          where: 'id = ?',
          whereArgs: [id],
        )).single;
        expect(row['category_id'], cat);
        expect(row['type'], 'transfer');
        await db.close();
      },
    );

    Future<Object?> storedDate(Database db, int id) async => (await db.query(
      'transactions',
      where: 'id = ?',
      whereArgs: [id],
    )).single['date'];

    test('updateTransaction moves a manual row to a new date', () async {
      final db = await openTestDb();
      final repo = FinanceRepository(db);
      final id = await repo.insertManualTransaction(
        amount: '5',
        type: TxType.expense,
        date: DateTime(2026, 5, 1, 9, 30),
      );
      await repo.updateTransaction(
        id,
        amount: '5',
        type: TxType.expense,
        note: null,
        date: DateTime(2026, 4, 20, 9, 30),
      );
      expect(
        await storedDate(db, id),
        DateTime(2026, 4, 20, 9, 30).millisecondsSinceEpoch,
      );
      await db.close();
    });

    test('updateTransaction never changes an SMS row\'s date', () async {
      final db = await openTestDb();
      final m = await insertSms(db, sender: 'A', ts: 1);
      final id = await insertTx(
        db,
        messageId: m,
        amount: '50',
        type: 'expense',
        date: DateTime(2026, 1, 1),
      );
      final repo = FinanceRepository(db);
      await repo.updateTransaction(
        id,
        amount: '60',
        type: TxType.expense,
        note: null,
        date: DateTime(2025, 6, 1),
      );
      final row = (await db.query(
        'transactions',
        where: 'id = ?',
        whereArgs: [id],
      )).single;
      expect(row['date'], DateTime(2026, 1, 1).millisecondsSinceEpoch);
      expect(_n(row['normalized_amount'] as String), 60);
      await db.close();
    });

    test('updateTransaction without a date keeps the stored date', () async {
      final db = await openTestDb();
      final repo = FinanceRepository(db);
      final id = await repo.insertManualTransaction(
        amount: '5',
        type: TxType.expense,
        date: DateTime(2026, 5, 1),
      );
      await repo.updateTransaction(
        id,
        amount: '7',
        type: TxType.expense,
        note: null,
      );
      expect(
        await storedDate(db, id),
        DateTime(2026, 5, 1).millisecondsSinceEpoch,
      );
      await db.close();
    });

    test(
      'updateTransaction clears category when a bank-less row becomes income',
      () async {
        final db = await openTestDb();
        final cat =
            (await db.query(
                  'categories',
                  where: "name = 'Grocery'",
                )).single['id']
                as int;
        final repo = FinanceRepository(db);
        final id = await repo.insertManualTransaction(
          amount: '5',
          type: TxType.expense,
          date: DateTime(2026, 5, 1),
          categoryId: cat,
        );
        await repo.updateTransaction(
          id,
          amount: '5',
          type: TxType.income,
          categoryId: cat,
          note: null,
        );
        final row = (await db.query(
          'transactions',
          where: 'id = ?',
          whereArgs: [id],
        )).single;
        expect(row['category_id'], isNull);
        await db.close();
      },
    );

    Future<(dynamic, int, FinanceRepository)> seed({String? note}) async {
      final db = await openTestDb();
      final repo = FinanceRepository(db);
      final id = await repo.insertManualTransaction(
        amount: '5',
        type: TxType.expense,
        date: DateTime(2026, 5, 1),
        note: note,
      );
      return (db, id, repo);
    }

    Future<Object?> noteOf(dynamic db, int id) async => (await db.query(
      'transactions',
      where: 'id = ?',
      whereArgs: [id],
    )).single['note'];

    test('updateTransaction saves a trimmed note', () async {
      final (db, id, repo) = await seed();
      await repo.updateTransaction(
        id,
        amount: '5',
        type: TxType.expense,
        note: '  lunch  ',
      );
      expect(await noteOf(db, id), 'lunch');
      await db.close();
    });

    test('updateTransaction clears a blank note', () async {
      final (db, id, repo) = await seed(note: 'old');
      await repo.updateTransaction(
        id,
        amount: '5',
        type: TxType.expense,
        note: '   ',
      );
      expect(await noteOf(db, id), isNull);
      await db.close();
    });

    test('updateTransaction with note: null clears it', () async {
      final (db, id, repo) = await seed(note: 'old');
      await repo.updateTransaction(
        id,
        amount: '5',
        type: TxType.expense,
        note: null,
      );
      expect(await noteOf(db, id), isNull);
      await db.close();
    });

    test('updateTransaction rejects a note over 100 characters', () async {
      final (db, id, repo) = await seed(note: 'old');
      await expectLater(
        repo.updateTransaction(
          id,
          amount: '9',
          type: TxType.expense,
          note: 'x' * 101,
        ),
        throwsArgumentError,
      );
      expect(await noteOf(db, id), 'old');
      final row = (await db.query('transactions')).single;
      expect(row['normalized_amount'], '5');
      await db.close();
    });
  });

  group('category spending and new-uncategorized', () {
    Future<int> catId(dynamic db, String name) async {
      final rows = await db.query(
        'categories',
        where: 'name = ?',
        whereArgs: [name],
      );
      return rows.single['id'] as int;
    }

    final all = const DateRange();

    test(
      'categorySpending sums categorized rows in range, sorted desc',
      () async {
        final db = await openTestDb();
        final g = await catId(db, 'Grocery');
        final h = await catId(db, 'Health');
        await insertTx(
          db,
          messageId: null,
          amount: '100',
          type: 'expense',
          date: DateTime(2026, 5, 1),
          categoryId: g,
        );
        await insertTx(
          db,
          messageId: null,
          amount: '50',
          type: 'transfer',
          date: DateTime(2026, 5, 2),
          categoryId: g,
        );
        await insertTx(
          db,
          messageId: null,
          amount: '120',
          type: 'expense',
          date: DateTime(2026, 5, 3),
          categoryId: h,
        );
        final out = (await FinanceRepository(db).categorySpending(all)).data;
        expect(out.map((e) => e.name), ['Grocery', 'Health']);
        expect(out.map((e) => e.amount), [
          Decimal.fromInt(150),
          Decimal.fromInt(120),
        ]);
        expect(out.first.categoryId, g);
        expect(out.first.argb, 0xFFA6DA95);
        expect(out.first.iconKey, kDefaultCategories.first.$3);
        await db.close();
      },
    );

    test(
      'categorySpending ignores uncategorized rows and rows outside range',
      () async {
        final db = await openTestDb();
        final g = await catId(db, 'Grocery');
        await insertTx(
          db,
          messageId: null,
          amount: '10',
          type: 'expense',
          date: DateTime(2026, 5, 1),
        );
        await insertTx(
          db,
          messageId: null,
          amount: '20',
          type: 'expense',
          date: DateTime(2026, 4, 1),
          categoryId: g,
        );
        await insertTx(
          db,
          messageId: null,
          amount: '30',
          type: 'expense',
          date: DateTime(2026, 5, 10),
          categoryId: g,
        );
        final out = (await FinanceRepository(db).categorySpending(
          DateRange(from: DateTime(2026, 5, 1), to: DateTime(2026, 5, 31)),
        )).data;
        expect(out.single.amount, Decimal.fromInt(30));
        await db.close();
      },
    );

    test('categorySpending omits categories with nothing in range', () async {
      final db = await openTestDb();
      final g = await catId(db, 'Grocery');
      await insertTx(
        db,
        messageId: null,
        amount: '20',
        type: 'expense',
        date: DateTime(2026, 5, 1),
        categoryId: g,
      );
      final out = (await FinanceRepository(db).categorySpending(
        DateRange(from: DateTime(2026, 6, 1), to: DateTime(2026, 6, 30)),
      )).data;
      expect(out, isEmpty);
      await db.close();
    });

    final since = DateTime(2026, 12, 10, 12);

    test(
      'countNewUncategorized counts SMS expenses created after since',
      () async {
        final db = await openTestDb();
        final m1 = await insertSms(db, sender: 'A', ts: 1);
        final m2 = await insertSms(db, sender: 'B', ts: 2);
        final m3 = await insertSms(db, sender: 'C', ts: 3);
        for (final m in [m1, m2]) {
          await insertTx(
            db,
            messageId: m,
            amount: '5',
            type: 'expense',
            date: DateTime(2026, 12, 10, 13),
          );
        }
        // Created before since: not new.
        await insertTx(
          db,
          messageId: m3,
          amount: '5',
          type: 'expense',
          date: DateTime(2026, 12, 10, 11),
        );
        final r = await FinanceRepository(
          db,
        ).countNewUncategorized(since: since);
        expect(r.count, 2);
        await db.close();
      },
    );

    test(
      'countNewUncategorized ignores manual, categorized and income rows',
      () async {
        final db = await openTestDb();
        final g = await catId(db, 'Grocery');
        final m1 = await insertSms(db, sender: 'A', ts: 1);
        final m2 = await insertSms(db, sender: 'B', ts: 2);
        final d = DateTime(2026, 12, 10, 13);
        await insertTx(
          db,
          messageId: null,
          amount: '5',
          type: 'expense',
          date: d,
        );
        await insertTx(
          db,
          messageId: m1,
          amount: '5',
          type: 'expense',
          date: d,
          categoryId: g,
        );
        await insertTx(db, messageId: m2, amount: '5', type: 'income', date: d);
        final r = await FinanceRepository(
          db,
        ).countNewUncategorized(since: since);
        expect(r.count, 0);
        expect(r.oldest, isNull);
        await db.close();
      },
    );

    test(
      'countNewUncategorized ignores rows dated before the window',
      () async {
        final db = await openTestDb();
        final m = await insertSms(db, sender: 'A', ts: 1);
        await insertTx(
          db,
          messageId: m,
          amount: '5',
          type: 'expense',
          date: since.subtract(const Duration(days: 10)),
          createdAt: since.add(const Duration(hours: 1)).millisecondsSinceEpoch,
        );
        final r = await FinanceRepository(
          db,
        ).countNewUncategorized(since: since);
        expect(r.count, 0);
        await db.close();
      },
    );

    test('countNewUncategorized reports the oldest date', () async {
      final db = await openTestDb();
      final m1 = await insertSms(db, sender: 'A', ts: 1);
      final m2 = await insertSms(db, sender: 'B', ts: 2);
      final older = since.subtract(const Duration(days: 2));
      final newer = since.add(const Duration(hours: 2));
      final created = since
          .add(const Duration(hours: 3))
          .millisecondsSinceEpoch;
      await insertTx(
        db,
        messageId: m1,
        amount: '5',
        type: 'expense',
        date: newer,
        createdAt: created,
      );
      await insertTx(
        db,
        messageId: m2,
        amount: '5',
        type: 'expense',
        date: older,
        createdAt: created,
      );
      final r = await FinanceRepository(db).countNewUncategorized(since: since);
      expect(r.count, 2);
      expect(r.oldest, older);
      await db.close();
    });
  });
}
