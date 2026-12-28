import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/data/banks_repository.dart';
import 'package:pawlet/data/category_rules.dart';
import 'package:pawlet/models/sms_record.dart';
import 'package:pawlet/services/categorization/category_key.dart';
import 'package:pawlet/services/classification/classifier.dart';
import 'package:pawlet/services/finance/finance_writer.dart';
import 'package:pawlet/services/llm/llm_provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/db_test_helpers.dart';

const _feb = 1770000000000; // fixed "recent" epoch ms
const _jan = 1767000000000; // fixed "older" epoch ms

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<SmsRecord> seedSms(
    Database db, {
    required String sender,
    required String content,
    int ts = _feb,
  }) async {
    final id = await insertSms(db, sender: sender, content: content, ts: ts);
    return SmsRecord(id: id, sender: sender, content: content, timestamp: ts);
  }

  ClassificationOutcome tx(MetadataResult m) => ClassificationOutcome(
    category: SmsCategory.transaction,
    transaction: m,
    parseSource: ParseSource.llm,
  );
  ClassificationOutcome bill(BillMetadataResult b) => ClassificationOutcome(
    category: SmsCategory.bill,
    bill: b,
    parseSource: ParseSource.llm,
  );

  group('transactions', () {
    test(
      'records a transaction, matches the bank by sender, updates balance',
      () async {
        final db = await openTestDb();
        final checking = await BanksRepository(db).create(
          name: 'Checking',
          matchers: const ['chk'],
          lastBalance: '1000.00',
          lastBalanceAt: _jan,
        );
        final rec = await seedSms(db, sender: 'CHK', content: 'debit 50');
        final cat = await FinanceWriter(db, nowMs: () => 0).apply(
          record: rec,
          outcome: tx(
            const MetadataResult(
              balance: '1950.00',
              amount: '50',
              originalAmount: '50',
              transactionType: 'expense',
              originalCurrency: 'BDT',
            ),
          ),
          banks: [checking],
          currency: 'BDT',
        );

        expect(cat, 'transaction');
        final rows = await db.query('transactions');
        expect(rows.length, 1);
        expect(rows.first['bank_id'], checking.id); // linked via sender match
        expect(rows.first['type'], 'expense');
        final bank = (await db.query(
          'banks',
          where: 'id = ?',
          whereArgs: [checking.id],
        )).first;
        expect(bank['last_balance'], '1950.00'); // newer timestamp → updated
        await db.close();
      },
    );

    test('dedupes by message_id', () async {
      final db = await openTestDb();
      final checking = await BanksRepository(
        db,
      ).create(name: 'Checking', matchers: const ['chk']);
      final rec = await seedSms(db, sender: 'CHK', content: 'debit 50');
      final w = FinanceWriter(db, nowMs: () => 0);
      final m = tx(
        const MetadataResult(
          amount: '50',
          originalAmount: '50',
          transactionType: 'expense',
          originalCurrency: 'BDT',
        ),
      );
      expect(
        await w.apply(
          record: rec,
          outcome: m,
          banks: [checking],
          currency: 'BDT',
        ),
        'transaction',
      );
      expect(
        await w.apply(
          record: rec,
          outcome: m,
          banks: [checking],
          currency: 'BDT',
        ),
        'ignored',
      );
      expect((await db.query('transactions')).length, 1);
      await db.close();
    });

    test('matches a credit card by digits in the content', () async {
      final db = await openTestDb();
      final ebl = await BanksRepository(db).create(
        name: 'EBL Card',
        accountType: 'credit',
        cardDigits: '4238|3241',
      );
      final rec = await seedSms(
        db,
        sender: 'RANDOM',
        content: 'purchase 4238****3241 for 200',
      );
      await FinanceWriter(db, nowMs: () => 0).apply(
        record: rec,
        outcome: tx(
          const MetadataResult(
            amount: '200',
            originalAmount: '200',
            transactionType: 'expense',
            originalCurrency: 'BDT',
          ),
        ),
        banks: [ebl],
        currency: 'BDT',
      );
      expect((await db.query('transactions')).first['bank_id'], ebl.id);
      await db.close();
    });

    test('a loose card match yields to a confident sender match', () async {
      // A deposit SMS printing a masked account number can loosely resemble a
      // card. The sender is the stronger signal, so it wins — otherwise the
      // row lands on the card and the deposit's balance silently stops
      // updating (_maybeUpdateBalance skips credit accounts).
      final db = await openTestDb();
      final repo = BanksRepository(db);
      final checking = await repo.create(
        name: 'Checking',
        matchers: const ['brac'],
        lastBalance: '1000.00',
        lastBalanceAt: _jan,
      );
      final card = await repo.create(
        name: 'Brac Card',
        accountType: 'credit',
        cardDigits: '1234|5678',
      );
      final rec = await seedSms(
        db,
        sender: 'BRAC',
        content: 'A/C 123***678 debited BDT 50. Bal 950.00',
      );
      await FinanceWriter(db, nowMs: () => 0).apply(
        record: rec,
        outcome: tx(
          const MetadataResult(
            balance: '950.00',
            amount: '50',
            originalAmount: '50',
            transactionType: 'expense',
            originalCurrency: 'BDT',
          ),
        ),
        banks: [checking, card],
        currency: 'BDT',
      );
      expect((await db.query('transactions')).first['bank_id'], checking.id);
      final bank = (await db.query(
        'banks',
        where: 'id = ?',
        whereArgs: [checking.id],
      )).first;
      expect(bank['last_balance'], '950.00');
      await db.close();
    });

    test('an exact card match still beats a sender match', () async {
      final db = await openTestDb();
      final repo = BanksRepository(db);
      final checking = await repo.create(
        name: 'Checking',
        matchers: const ['ebl'],
      );
      final card = await repo.create(
        name: 'EBL Card',
        accountType: 'credit',
        cardDigits: '4238|3241',
      );
      final rec = await seedSms(
        db,
        sender: 'EBL',
        content: 'purchase 4238****3241 for 200',
      );
      await FinanceWriter(db, nowMs: () => 0).apply(
        record: rec,
        outcome: tx(
          const MetadataResult(
            amount: '200',
            originalAmount: '200',
            transactionType: 'expense',
            originalCurrency: 'BDT',
          ),
        ),
        banks: [checking, card],
        currency: 'BDT',
      );
      expect((await db.query('transactions')).first['bank_id'], card.id);
      await db.close();
    });

    test(
      'a BRAC card SMS showing only the last four lands on the card',
      () async {
        // Without last-four matching the sender routes this to the BRAC deposit
        // and the card's available credit overwrites the deposit balance.
        final db = await openTestDb();
        final repo = BanksRepository(db);
        final deposit = await repo.create(
          name: 'BRAC Bank',
          matchers: const ['brac', 'brac-bank'],
          lastBalance: '1000.00',
          lastBalanceAt: _jan,
        );
        final card = await repo.create(
          name: 'BRAC Bank',
          accountType: 'credit',
          cardDigits: '4111|0000',
        );
        final rec = await seedSms(
          db,
          sender: 'BRACBANK',
          content:
              'BDT 12,000 transacted at SHWAPNO on 17/09/26 [11:00:10 AM BST] '
              'using Card#***0000. Available balance: BDT 88,000. '
              'Helpline 16221.',
        );
        await FinanceWriter(db, nowMs: () => 0).apply(
          record: rec,
          outcome: tx(
            const MetadataResult(
              balance: '88000',
              amount: '12000',
              originalAmount: '12000',
              transactionType: 'expense',
              originalCurrency: 'BDT',
            ),
          ),
          banks: [deposit, card],
          currency: 'BDT',
        );
        expect((await db.query('transactions')).first['bank_id'], card.id);
        final row = (await db.query(
          'banks',
          where: 'id = ?',
          whereArgs: [deposit.id],
        )).first;
        expect(row['last_balance'], '1000.00');
        await db.close();
      },
    );

    test('a loose card match still wins when no sender matches', () async {
      final db = await openTestDb();
      final card = await BanksRepository(db).create(
        name: 'Brac Card',
        accountType: 'credit',
        cardDigits: '0009|4111',
      );
      final rec = await seedSms(
        db,
        sender: 'RANDOM',
        content: 'purchase 000***111 for 200',
      );
      await FinanceWriter(db, nowMs: () => 0).apply(
        record: rec,
        outcome: tx(
          const MetadataResult(
            amount: '200',
            originalAmount: '200',
            transactionType: 'expense',
            originalCurrency: 'BDT',
          ),
        ),
        banks: [card],
        currency: 'BDT',
      );
      expect((await db.query('transactions')).first['bank_id'], card.id);
      await db.close();
    });

    test('records the transaction unlinked when no bank matches', () async {
      final db = await openTestDb();
      final checking = await BanksRepository(
        db,
      ).create(name: 'Checking', matchers: const ['chk']);
      final rec = await seedSms(db, sender: 'SOMEONE', content: 'debit 50');
      await FinanceWriter(db, nowMs: () => 0).apply(
        record: rec,
        outcome: tx(
          const MetadataResult(
            amount: '50',
            originalAmount: '50',
            transactionType: 'expense',
            originalCurrency: 'BDT',
          ),
        ),
        banks: [checking],
        currency: 'BDT',
      );
      final rows = await db.query('transactions');
      expect(rows.length, 1);
      expect(rows.first['bank_id'], isNull); // sender matched nothing
      await db.close();
    });

    test(
      'deposit + card of the same bank: sender routes to deposit, digits to card',
      () async {
        final db = await openTestDb();
        final repo = BanksRepository(db);
        // Same bank name; the deposit carries the sender matchers, the credit
        // card carries NONE (it routes purely by card digits). This is what lets
        // a non-card SMS fall back to the deposit instead of going ambiguous.
        final deposit = await repo.create(name: 'EBL', matchers: const ['ebl']);
        final card = await repo.create(
          name: 'EBL',
          accountType: 'credit',
          cardDigits: '4238|3241',
          matchers: const [],
        );
        final w = FinanceWriter(db, nowMs: () => 0);
        final meta = tx(
          const MetadataResult(
            amount: '50',
            originalAmount: '50',
            transactionType: 'expense',
            originalCurrency: 'BDT',
          ),
        );

        // Non-card SMS from EBL → deposit (sender fallback, unambiguous).
        final plain = await seedSms(db, sender: 'AD-EBL', content: 'debit 50');
        await w.apply(
          record: plain,
          outcome: meta,
          banks: [deposit, card],
          currency: 'BDT',
        );
        // Card SMS (digits in body) → the card.
        final withCard = await seedSms(
          db,
          sender: 'AD-EBL',
          content: 'purchase 4238****3241 for 50',
        );
        await w.apply(
          record: withCard,
          outcome: meta,
          banks: [deposit, card],
          currency: 'BDT',
        );

        final byMsg = {
          for (final r in await db.query('transactions'))
            r['message_id'] as int: r['bank_id'],
        };
        expect(byMsg[plain.id], deposit.id);
        expect(byMsg[withCard.id], card.id);
        await db.close();
      },
    );

    test(
      'records unlinked when the sender is ambiguous (two banks match)',
      () async {
        final db = await openTestDb();
        final repo = BanksRepository(db);
        final a = await repo.create(
          name: 'EBL Savings',
          matchers: const ['ebl'],
        );
        final b = await repo.create(
          name: 'EBL Current',
          matchers: const ['ebl'],
        );
        final rec = await seedSms(db, sender: 'EBL', content: 'debit 50');
        await FinanceWriter(db, nowMs: () => 0).apply(
          record: rec,
          outcome: tx(
            const MetadataResult(
              amount: '50',
              originalAmount: '50',
              transactionType: 'expense',
              originalCurrency: 'BDT',
            ),
          ),
          banks: [a, b],
          currency: 'BDT',
        );
        final rows = await db.query('transactions');
        expect(rows.length, 1);
        expect(rows.first['bank_id'], isNull); // ambiguous → not guessed
        await db.close();
      },
    );

    test(
      'skips balance update on currency mismatch / credit / older ts',
      () async {
        final db = await openTestDb();
        final repo = BanksRepository(db);
        final deposit = await repo.create(
          name: 'Dep',
          matchers: const ['dep'],
          lastBalance: '100.00',
          lastBalanceAt: _feb,
        );
        final credit = await repo.create(
          name: 'Cred',
          accountType: 'credit',
          cardDigits: '1111|2222',
        );
        final w = FinanceWriter(db, nowMs: () => 0);

        // Currency mismatch → no update.
        await w.apply(
          record: await seedSms(db, sender: 'DEP', content: 'x'),
          outcome: tx(
            const MetadataResult(
              balance: '999.00',
              amount: '5',
              originalAmount: '5',
              transactionType: 'expense',
              originalCurrency: 'USD',
            ),
          ),
          banks: [deposit],
          currency: 'BDT',
        );
        var dep = (await db.query(
          'banks',
          where: 'id = ?',
          whereArgs: [deposit.id],
        )).first;
        expect(dep['last_balance'], '100.00');

        // Older timestamp than last_balance_at → no update.
        await w.apply(
          record: await seedSms(db, sender: 'DEP', content: 'y', ts: _jan),
          outcome: tx(
            const MetadataResult(
              balance: '5.00',
              amount: '5',
              originalAmount: '5',
              transactionType: 'expense',
              originalCurrency: 'BDT',
            ),
          ),
          banks: [deposit],
          currency: 'BDT',
        );
        dep = (await db.query(
          'banks',
          where: 'id = ?',
          whereArgs: [deposit.id],
        )).first;
        expect(dep['last_balance'], '100.00');

        // Credit account (matched by card digits) → never updates balance.
        await w.apply(
          record: await seedSms(db, sender: 'CRD', content: '1111 2222'),
          outcome: tx(
            const MetadataResult(
              balance: '50.00',
              amount: '5',
              originalAmount: '5',
              transactionType: 'expense',
              originalCurrency: 'BDT',
            ),
          ),
          banks: [credit],
          currency: 'BDT',
        );
        final crd = (await db.query(
          'banks',
          where: 'id = ?',
          whereArgs: [credit.id],
        )).first;
        expect(crd['last_balance'], isNull);
        await db.close();
      },
    );

    test('a transaction with no amount records nothing', () async {
      final db = await openTestDb();
      final checking = await BanksRepository(
        db,
      ).create(name: 'Checking', matchers: const ['chk']);
      final rec = await seedSms(db, sender: 'CHK', content: 'balance is 100');
      final cat = await FinanceWriter(db, nowMs: () => 0).apply(
        record: rec,
        outcome: tx(const MetadataResult(balance: '100')),
        banks: [checking],
        currency: 'BDT',
      );
      expect(cat, 'ignored');
      expect(await db.query('transactions'), isEmpty);
      await db.close();
    });
  });

  group('auto-categorisation', () {
    const shop = 'Purchase BDT 120.00 at GREEN GROCER on 29-Aug-26';

    Future<Map<String, Object?>> applyType(
      db,
      String type,
      String content,
    ) async {
      final rec = await seedSms(db, sender: 'CHK', content: content);
      await FinanceWriter(db, nowMs: () => 0).apply(
        record: rec,
        outcome: tx(MetadataResult(amount: '50', transactionType: type)),
        banks: const [],
        currency: 'BDT',
      );
      return (await db.query('transactions')).single;
    }

    test(
      'an expense whose key has a rule is inserted with that category and category_auto 1',
      () async {
        final db = await openTestDb();
        final id = (await categoryIds(db)).first;
        await CategoryRules(db).upsert(categoryKey(shop)!, id, nowMs: 0);
        final row = await applyType(
          db,
          'expense',
          'Purchase BDT 999.50 at GREEN GROCER on 30-Aug-26',
        );
        expect(row['category_id'], id);
        expect(row['category_auto'], 1);
        await db.close();
      },
    );

    test('an expense with no rule stays uncategorised', () async {
      final db = await openTestDb();
      final row = await applyType(db, 'expense', shop);
      expect(row['category_id'], isNull);
      expect(row['category_auto'], 0);
      await db.close();
    });

    for (final type in ['income', 'transfer']) {
      test(
        '$type never gets a category even when the key has a rule',
        () async {
          final db = await openTestDb();
          await CategoryRules(
            db,
          ).upsert(categoryKey(shop)!, (await categoryIds(db)).first, nowMs: 0);
          final row = await applyType(db, type, shop);
          expect(row['category_id'], isNull);
          expect(row['category_auto'], 0);
          await db.close();
        },
      );
    }

    test('switch off leaves a matching expense uncategorised', () async {
      final db = await openTestDb();
      await CategoryRules(
        db,
      ).upsert(categoryKey(shop)!, (await categoryIds(db)).first, nowMs: 0);
      final rec = await seedSms(db, sender: 'CHK', content: shop);
      await FinanceWriter(
        db,
        nowMs: () => 0,
        autoCategorizeEnabled: () async => false,
      ).apply(
        record: rec,
        outcome: tx(
          const MetadataResult(amount: '50', transactionType: 'expense'),
        ),
        banks: const [],
        currency: 'BDT',
      );
      final row = (await db.query('transactions')).single;
      expect(row['category_id'], isNull);
      expect(row['category_auto'], 0);
      await db.close();
    });

    test('the switch is read on every apply', () async {
      final db = await openTestDb();
      final id = (await categoryIds(db)).first;
      await CategoryRules(db).upsert(categoryKey(shop)!, id, nowMs: 0);
      final answers = [false, true];
      final w = FinanceWriter(
        db,
        nowMs: () => 0,
        autoCategorizeEnabled: () async => answers.removeAt(0),
      );
      for (final content in [
        'Purchase BDT 120.00 at GREEN GROCER on 29-Aug-26',
        'Purchase BDT 130.00 at GREEN GROCER on 30-Aug-26',
      ]) {
        final rec = await seedSms(db, sender: 'CHK', content: content);
        await w.apply(
          record: rec,
          outcome: tx(
            const MetadataResult(amount: '50', transactionType: 'expense'),
          ),
          banks: const [],
          currency: 'BDT',
        );
      }
      final rows = await db.query('transactions', orderBy: 'id');
      expect(rows[0]['category_id'], isNull);
      expect(rows[1]['category_id'], id);
      expect(rows[1]['category_auto'], 1);
      await db.close();
    });

    test('content with no key (numbers only) is not categorised', () async {
      final db = await openTestDb();
      final row = await applyType(db, 'expense', '1234 5678.90');
      expect(row['category_id'], isNull);
      expect(row['category_auto'], 0);
      await db.close();
    });
  });

  group('bills (strict)', () {
    final billMeta = const BillMetadataResult(
      normalizedTotalDue: '8020',
      originalAmount: '8020',
      originalCurrency: 'BDT',
      statementMonth: 7,
      statementYear: 2026,
    );

    test(
      'records a bill only when the card digits appear in the content',
      () async {
        final db = await openTestDb();
        final ebl = await BanksRepository(db).create(
          name: 'EBL Card',
          accountType: 'credit',
          cardDigits: '4238|3241',
        );
        final rec = await seedSms(
          db,
          sender: 'EBL',
          content: 'Monthly bill 4238****3241 Total Due 8020',
        );
        final cat = await FinanceWriter(db, nowMs: () => 0).apply(
          record: rec,
          outcome: bill(billMeta),
          banks: [ebl],
          currency: 'BDT',
        );
        expect(cat, 'bill');
        final rows = await db.query('bills');
        expect(rows.length, 1);
        expect(rows.first['bank_id'], ebl.id);
        await db.close();
      },
    );

    test('records a bill whose card is masked to 3 visible digits', () async {
      final db = await openTestDb();
      final card = await BanksRepository(db).create(
        name: 'Brac Card',
        accountType: 'credit',
        cardDigits: '0009|4111',
      );
      final rec = await seedSms(
        db,
        sender: 'BRAC',
        content: 'Monthly bill 000***111 Total Due 8020',
      );
      final cat = await FinanceWriter(db, nowMs: () => 0).apply(
        record: rec,
        outcome: bill(billMeta),
        banks: [card],
        currency: 'BDT',
      );
      expect(cat, 'bill');
      final rows = await db.query('bills');
      expect(rows.length, 1);
      expect(rows.first['bank_id'], card.id);
      await db.close();
    });

    test('records a BRAC bill that shows only the last four', () async {
      final db = await openTestDb();
      final card = await BanksRepository(db).create(
        name: 'BRAC Bank',
        accountType: 'credit',
        cardDigits: '4111|0000',
      );
      final rec = await seedSms(
        db,
        sender: 'BRACBANK',
        content: 'Card#***0000 statement: Total Due BDT 8,020',
      );
      final cat = await FinanceWriter(db, nowMs: () => 0).apply(
        record: rec,
        outcome: bill(billMeta),
        banks: [card],
        currency: 'BDT',
      );
      expect(cat, 'bill');
      expect((await db.query('bills')).first['bank_id'], card.id);
      await db.close();
    });

    test('drops a 3-digit-masked bill that fits two cards', () async {
      final db = await openTestDb();
      final repo = BanksRepository(db);
      final a = await repo.create(
        name: 'Card A',
        accountType: 'credit',
        cardDigits: '0009|4111',
      );
      final b = await repo.create(
        name: 'Card B',
        accountType: 'credit',
        cardDigits: '0008|3111',
      );
      final rec = await seedSms(
        db,
        sender: 'BRAC',
        content: 'Monthly bill 000***111 Total Due 8020',
      );
      final cat = await FinanceWriter(db, nowMs: () => 0).apply(
        record: rec,
        outcome: bill(billMeta),
        banks: [a, b],
        currency: 'BDT',
      );
      expect(cat, isNot('bill'));
      expect(await db.query('bills'), isEmpty);
      await db.close();
    });

    test('ignores a bill with no matching card digits', () async {
      final db = await openTestDb();
      final ebl = await BanksRepository(db).create(
        name: 'EBL Card',
        accountType: 'credit',
        cardDigits: '4238|3241',
      );
      final rec = await seedSms(
        db,
        sender: 'EBL',
        content: 'Your statement is ready, total due 8020',
      );
      final cat = await FinanceWriter(db, nowMs: () => 0).apply(
        record: rec,
        outcome: bill(billMeta),
        banks: [ebl],
        currency: 'BDT',
      );
      expect(cat, 'ignored');
      expect(await db.query('bills'), isEmpty);
      await db.close();
    });

    test('de-dupes a re-sent statement for the same card + period', () async {
      final db = await openTestDb();
      final ebl = await BanksRepository(db).create(
        name: 'EBL Card',
        accountType: 'credit',
        cardDigits: '4238|3241',
      );
      final w = FinanceWriter(db, nowMs: () => 0);
      final first = await seedSms(
        db,
        sender: 'EBL',
        content: 'bill 4238****3241 due 8020',
      );
      expect(
        await w.apply(
          record: first,
          outcome: bill(billMeta),
          banks: [ebl],
          currency: 'BDT',
        ),
        'bill',
      );

      final resend = await seedSms(
        db,
        sender: 'EBL',
        content: 'reminder 4238****3241 due 8020',
        ts: _feb + 1000,
      );
      expect(
        await w.apply(
          record: resend,
          outcome: bill(billMeta),
          banks: [ebl],
          currency: 'BDT',
        ),
        'bill',
      );
      expect((await db.query('bills')).length, 1); // same period → no new row
      await db.close();
    });
  });
}
