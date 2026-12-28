import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/services/finance/bill_actions.dart';
import 'package:pawlet/services/finance/finance_matcher.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/db_test_helpers.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  var msgCounter = 0;
  int nextMsg() => ++msgCounter;

  Future<int> tx(
    db, {
    int? bankId,
    int? pairedWithId,
    int? billId,
    required String amount,
    required String type,
    required DateTime date,
  }) => insertTx(
    db,
    messageId: nextMsg(),
    bankId: bankId,
    pairedWithId: pairedWithId,
    billId: billId,
    amount: amount,
    type: type,
    date: date,
  );

  Future<Map<String, Object?>> txRow(db, int id) async =>
      (await db.query('transactions', where: 'id = ?', whereArgs: [id])).first;

  group('transfer pairing', () {
    test('pairs a transfer with the closest matching expense', () async {
      final db = await openTestDb();
      final t = DateTime(2026, 7, 1, 12, 0);
      final transfer = await tx(db, amount: '5000', type: 'transfer', date: t);
      final expense = await tx(
        db,
        amount: '5000',
        type: 'expense',
        date: t.add(const Duration(minutes: 5)),
      );

      expect(await findAndPairTransferCounterpart(db, transfer), expense);
      final tr = await txRow(db, transfer);
      final ex = await txRow(db, expense);
      expect(tr['paired_with_id'], expense);
      expect(ex['paired_with_id'], transfer);
      expect(ex['type'], 'transfer'); // flipped from expense
      await db.close();
    });

    test('honors the ±1.00 amount tolerance', () async {
      final db = await openTestDb();
      final t = DateTime(2026, 7, 1, 12, 0);
      final transfer = await tx(
        db,
        amount: '5000.00',
        type: 'transfer',
        date: t,
      );
      await tx(
        db,
        amount: '5001.01',
        type: 'expense',
        date: t.add(const Duration(minutes: 1)),
      );
      expect(await findAndPairTransferCounterpart(db, transfer), isNull);

      final within = await tx(
        db,
        amount: '5001.00',
        type: 'expense',
        date: t.add(const Duration(minutes: 2)),
      );
      expect(await findAndPairTransferCounterpart(db, transfer), within);
      await db.close();
    });

    test('does not pair outside the ±15 min window', () async {
      final db = await openTestDb();
      final t = DateTime(2026, 7, 1, 12, 0);
      final transfer = await tx(db, amount: '5000', type: 'transfer', date: t);
      await tx(
        db,
        amount: '5000',
        type: 'expense',
        date: t.add(const Duration(minutes: 16)),
      );
      expect(await findAndPairTransferCounterpart(db, transfer), isNull);
      await db.close();
    });

    test('skips an ambiguous (equidistant) match', () async {
      final db = await openTestDb();
      final t = DateTime(2026, 7, 1, 12, 0);
      final transfer = await tx(db, amount: '5000', type: 'transfer', date: t);
      await tx(
        db,
        amount: '5000',
        type: 'expense',
        date: t.subtract(const Duration(minutes: 5)),
      );
      await tx(
        db,
        amount: '5000',
        type: 'expense',
        date: t.add(const Duration(minutes: 5)),
      );
      expect(await findAndPairTransferCounterpart(db, transfer), isNull);
      // Neither expense was flipped.
      final expenses = await db.query(
        'transactions',
        where: "type = 'expense'",
      );
      expect(expenses.length, 2);
      await db.close();
    });

    test(
      "copies the card leg's bill link onto the debit it pairs with",
      () async {
        final db = await openTestDb();
        final ebl = await insertBank(
          db,
          name: 'EBL',
          accountType: 'credit',
          cardDigits: '4238|3241',
        );
        final billMsg = await insertSms(
          db,
          sender: 'EBL',
          ts: DateTime(2026, 7, 5).millisecondsSinceEpoch,
        );
        final bill = await insertBill(
          db,
          messageId: billMsg,
          bankId: ebl,
          totalDue: '8020',
        );
        final pay = DateTime(2026, 7, 8, 10, 0);
        // Linked to its bill in an earlier pass, before the funding debit existed.
        final transfer = await tx(
          db,
          bankId: ebl,
          billId: bill,
          amount: '8020',
          type: 'transfer',
          date: pay,
        );
        final expense = await tx(
          db,
          amount: '8020',
          type: 'expense',
          date: pay.add(const Duration(minutes: 5)),
        );

        expect(await findAndPairTransferCounterpart(db, transfer), expense);
        expect((await txRow(db, expense))['bill_id'], bill);
        expect((await txRow(db, transfer))['bill_id'], bill);
        await db.close();
      },
    );

    test('pairing an unlinked transfer leaves both legs unlinked', () async {
      final db = await openTestDb();
      final pay = DateTime(2026, 7, 8, 10, 0);
      final transfer = await tx(
        db,
        bankId: null,
        amount: '500',
        type: 'transfer',
        date: pay,
      );
      final expense = await tx(
        db,
        amount: '500',
        type: 'expense',
        date: pay.add(const Duration(minutes: 1)),
      );

      expect(await findAndPairTransferCounterpart(db, transfer), expense);
      expect((await txRow(db, expense))['bill_id'], isNull);
      expect((await txRow(db, transfer))['bill_id'], isNull);
      await db.close();
    });
  });

  group('bill-payment linking', () {
    test(
      'links a bill to its paying transfer (and the paired counterpart)',
      () async {
        final db = await openTestDb();
        final ebl = await insertBank(
          db,
          name: 'EBL',
          accountType: 'credit',
          cardDigits: '4238|3241',
        );
        final billMsg = await insertSms(
          db,
          sender: 'EBL',
          ts: DateTime(2026, 7, 5).millisecondsSinceEpoch,
        );
        final bill = await insertBill(
          db,
          messageId: billMsg,
          bankId: ebl,
          totalDue: '8020',
        );

        final pay = DateTime(2026, 7, 8, 10, 0);
        final expense = await tx(
          db,
          bankId: null,
          amount: '8020',
          type: 'transfer',
          date: pay,
        );
        final transfer = await tx(
          db,
          bankId: ebl,
          pairedWithId: expense,
          amount: '8020',
          type: 'transfer',
          date: pay,
        );
        // Mirror the pairing.
        await db.update(
          'transactions',
          {'paired_with_id': transfer},
          where: 'id = ?',
          whereArgs: [expense],
        );

        expect(await findAndLinkBillForPayment(db, transfer), bill);
        expect((await txRow(db, transfer))['bill_id'], bill);
        expect(
          (await txRow(db, expense))['bill_id'],
          bill,
        ); // counterpart linked too
        final billRow = (await db.query(
          'bills',
          where: 'id = ?',
          whereArgs: [bill],
        )).first;
        expect(billRow['paid_at'], pay.millisecondsSinceEpoch);
        await db.close();
      },
    );

    test(
      'links a payment to a pre-existing bill (symmetric entry point)',
      () async {
        final db = await openTestDb();
        final ebl = await insertBank(
          db,
          name: 'EBL',
          accountType: 'credit',
          cardDigits: '4238|3241',
        );
        final billMsg = await insertSms(
          db,
          sender: 'EBL',
          ts: DateTime(2026, 7, 5).millisecondsSinceEpoch,
        );
        final bill = await insertBill(
          db,
          messageId: billMsg,
          bankId: ebl,
          totalDue: '8020',
        );
        final transfer = await tx(
          db,
          bankId: ebl,
          amount: '8020',
          type: 'transfer',
          date: DateTime(2026, 7, 8),
        );

        expect(await findAndLinkPaymentForBill(db, bill), transfer);
        expect((await txRow(db, transfer))['bill_id'], bill);
        await db.close();
      },
    );
  });

  group('bill-linking edge cases', () {
    test('prefers a bill received before the payment', () async {
      final db = await openTestDb();
      final ebl = await insertBank(
        db,
        name: 'EBL',
        accountType: 'credit',
        cardDigits: '4238|3241',
      );
      final pay = DateTime(2026, 7, 10);
      final beforeMsg = await insertSms(
        db,
        sender: 'EBL',
        content: 'a',
        ts: pay.subtract(const Duration(days: 2)).millisecondsSinceEpoch,
      );
      final afterMsg = await insertSms(
        db,
        sender: 'EBL',
        content: 'b',
        ts: pay.add(const Duration(days: 2)).millisecondsSinceEpoch,
      );
      final billBefore = await insertBill(
        db,
        messageId: beforeMsg,
        bankId: ebl,
        totalDue: '8020',
      );
      await insertBill(db, messageId: afterMsg, bankId: ebl, totalDue: '8020');
      final transfer = await tx(
        db,
        bankId: ebl,
        amount: '8020',
        type: 'transfer',
        date: pay,
      );

      expect(await findAndLinkBillForPayment(db, transfer), billBefore);
      await db.close();
    });

    test('prefers a payment at/after the bill', () async {
      final db = await openTestDb();
      final ebl = await insertBank(
        db,
        name: 'EBL',
        accountType: 'credit',
        cardDigits: '4238|3241',
      );
      final billMsg = await insertSms(
        db,
        sender: 'EBL',
        ts: DateTime(2026, 7, 10).millisecondsSinceEpoch,
      );
      final bill = await insertBill(
        db,
        messageId: billMsg,
        bankId: ebl,
        totalDue: '8020',
      );
      await tx(
        db,
        bankId: ebl,
        amount: '8020',
        type: 'transfer',
        date: DateTime(2026, 7, 8),
      );
      final after = await tx(
        db,
        bankId: ebl,
        amount: '8020',
        type: 'transfer',
        date: DateTime(2026, 7, 12),
      );

      expect(await findAndLinkPaymentForBill(db, bill), after);
      await db.close();
    });

    test('does not link across a currency mismatch', () async {
      final db = await openTestDb();
      final ebl = await insertBank(
        db,
        name: 'EBL',
        accountType: 'credit',
        cardDigits: '4238|3241',
      );
      final billMsg = await insertSms(
        db,
        sender: 'EBL',
        ts: DateTime(2026, 7, 10).millisecondsSinceEpoch,
      );
      final bill = await insertBill(
        db,
        messageId: billMsg,
        bankId: ebl,
        totalDue: '8020',
        currency: 'USD',
      );
      await tx(
        db,
        bankId: ebl,
        amount: '8020',
        type: 'transfer',
        date: DateTime(2026, 7, 11),
      ); // BDT
      expect(await findAndLinkPaymentForBill(db, bill), isNull);
      await db.close();
    });

    test('a transfer on a non-credit bank does not link to a bill', () async {
      final db = await openTestDb();
      final dep = await insertBank(db, name: 'Dep', accountType: 'deposit');
      final transfer = await tx(
        db,
        bankId: dep,
        amount: '8020',
        type: 'transfer',
        date: DateTime(2026, 7, 10),
      );
      expect(await findAndLinkBillForPayment(db, transfer), isNull);
      await db.close();
    });

    test('skips a bill that already has a linked transaction', () async {
      final db = await openTestDb();
      final ebl = await insertBank(
        db,
        name: 'EBL',
        accountType: 'credit',
        cardDigits: '4238|3241',
      );
      final billMsg = await insertSms(
        db,
        sender: 'EBL',
        ts: DateTime(2026, 7, 10).millisecondsSinceEpoch,
      );
      final bill = await insertBill(
        db,
        messageId: billMsg,
        bankId: ebl,
        totalDue: '8020',
      );
      await tx(
        db,
        bankId: ebl,
        billId: bill,
        amount: '8020',
        type: 'transfer',
        date: DateTime(2026, 7, 11),
      );
      final second = await tx(
        db,
        bankId: ebl,
        amount: '8020',
        type: 'transfer',
        date: DateTime(2026, 7, 11),
      );
      expect(await findAndLinkBillForPayment(db, second), isNull);
      await db.close();
    });
  });

  test('runPending is idempotent across repeated passes', () async {
    final db = await openTestDb();
    final now = DateTime(2026, 7, 10, 12, 0);
    final ebl = await insertBank(
      db,
      name: 'EBL',
      accountType: 'credit',
      cardDigits: '4238|3241',
    );
    final billMsg = await insertSms(
      db,
      sender: 'EBL',
      ts: DateTime(2026, 7, 7).millisecondsSinceEpoch,
    );
    final bill = await insertBill(
      db,
      messageId: billMsg,
      bankId: ebl,
      totalDue: '8020',
    );
    final pay = now.subtract(const Duration(minutes: 10));
    final transfer = await tx(
      db,
      bankId: ebl,
      amount: '8020',
      type: 'transfer',
      date: pay,
    );
    await tx(
      db,
      amount: '8020',
      type: 'expense',
      date: pay.add(const Duration(minutes: 5)),
    );

    final matcher = FinanceMatcher(db, nowMs: () => now.millisecondsSinceEpoch);
    await matcher.runPending();
    await matcher.runPending(); // second pass must not change anything or throw

    expect((await txRow(db, transfer))['bill_id'], bill);
    expect(
      (await db.query(
        'bills',
        where: 'id = ?',
        whereArgs: [bill],
      )).first['paid_at'],
      pay.millisecondsSinceEpoch,
    );
    await db.close();
  });

  test('runPending copies a bill link across an already-paired gap', () async {
    final db = await openTestDb();
    final now = DateTime(2026, 7, 10, 12, 0);
    final ebl = await insertBank(
      db,
      name: 'EBL',
      accountType: 'credit',
      cardDigits: '4238|3241',
    );
    final billMsg = await insertSms(
      db,
      sender: 'EBL',
      ts: DateTime(2026, 7, 7).millisecondsSinceEpoch,
    );
    final bill = await insertBill(
      db,
      messageId: billMsg,
      bankId: ebl,
      totalDue: '8020',
    );
    final pay = now.subtract(const Duration(minutes: 10));
    // A pair written before pairing copied the link: only the card leg has it.
    final transfer = await tx(
      db,
      bankId: ebl,
      billId: bill,
      amount: '8020',
      type: 'transfer',
      date: pay,
    );
    final debit = await tx(
      db,
      pairedWithId: transfer,
      amount: '8020',
      type: 'transfer',
      date: pay.add(const Duration(minutes: 5)),
    );
    await db.update(
      'transactions',
      {'paired_with_id': debit},
      where: 'id = ?',
      whereArgs: [transfer],
    );
    // A pair with no bill at all must stay unlinked.
    final a = await tx(db, amount: '500', type: 'transfer', date: pay);
    final b = await tx(
      db,
      pairedWithId: a,
      amount: '500',
      type: 'transfer',
      date: pay,
    );
    await db.update(
      'transactions',
      {'paired_with_id': b},
      where: 'id = ?',
      whereArgs: [a],
    );

    final matcher = FinanceMatcher(db, nowMs: () => now.millisecondsSinceEpoch);
    await matcher.runPending();

    expect((await txRow(db, debit))['bill_id'], bill);
    expect((await txRow(db, transfer))['bill_id'], bill);
    expect((await txRow(db, a))['bill_id'], isNull);
    expect((await txRow(db, b))['bill_id'], isNull);

    await matcher.runPending(); // a second pass changes nothing
    expect((await txRow(db, debit))['bill_id'], bill);
    expect((await txRow(db, a))['bill_id'], isNull);
    await db.close();
  });

  test(
    'runPending does not re-link a pair whose bill was marked unpaid',
    () async {
      final db = await openTestDb();
      final now = DateTime(2026, 7, 10, 12, 0);
      final ebl = await insertBank(
        db,
        name: 'EBL',
        accountType: 'credit',
        cardDigits: '4238|3241',
      );
      final billMsg = await insertSms(
        db,
        sender: 'EBL',
        ts: DateTime(2026, 7, 7).millisecondsSinceEpoch,
      );
      final bill = await insertBill(
        db,
        messageId: billMsg,
        bankId: ebl,
        totalDue: '8020',
      );
      final pay = now.subtract(const Duration(minutes: 10));
      // Both legs already linked and paired.
      final transfer = await tx(
        db,
        bankId: ebl,
        billId: bill,
        amount: '8020',
        type: 'transfer',
        date: pay,
      );
      final debit = await tx(
        db,
        pairedWithId: transfer,
        billId: bill,
        amount: '8020',
        type: 'transfer',
        date: pay.add(const Duration(minutes: 5)),
      );
      await db.update(
        'transactions',
        {'paired_with_id': debit},
        where: 'id = ?',
        whereArgs: [transfer],
      );

      // User marks the bill unpaid.
      await BillActions(db).setPaid(bill, paid: false);

      await FinanceMatcher(
        db,
        nowMs: () => now.millisecondsSinceEpoch,
      ).runPending();

      expect((await txRow(db, transfer))['bill_id'], isNull);
      expect((await txRow(db, debit))['bill_id'], isNull);
      await db.close();
    },
  );

  test("runPending leaves an unpaired leg's missing link alone", () async {
    final db = await openTestDb();
    final now = DateTime(2026, 7, 10, 12, 0);
    final ebl = await insertBank(
      db,
      name: 'EBL',
      accountType: 'credit',
      cardDigits: '4238|3241',
    );
    final billMsg = await insertSms(
      db,
      sender: 'EBL',
      ts: DateTime(2026, 7, 7).millisecondsSinceEpoch,
    );
    final bill = await insertBill(
      db,
      messageId: billMsg,
      bankId: ebl,
      totalDue: '8020',
    );
    final pay = now.subtract(const Duration(minutes: 10));
    // An unpaired transfer with a bill link.
    await tx(
      db,
      bankId: ebl,
      billId: bill,
      amount: '8020',
      type: 'transfer',
      date: pay,
    );
    // An unrelated unpaired expense with different amount (won't pair).
    final expense = await tx(
      db,
      amount: '5000',
      type: 'expense',
      date: pay.add(const Duration(minutes: 5)),
    );

    await FinanceMatcher(
      db,
      nowMs: () => now.millisecondsSinceEpoch,
    ).runPending();

    expect((await txRow(db, expense))['bill_id'], isNull);
    await db.close();
  });

  test('runPending pairs and links in one sweep', () async {
    final db = await openTestDb();
    final now = DateTime(2026, 7, 10, 12, 0);
    final ebl = await insertBank(
      db,
      name: 'EBL',
      accountType: 'credit',
      cardDigits: '4238|3241',
    );
    final billMsg = await insertSms(
      db,
      sender: 'EBL',
      ts: DateTime(2026, 7, 7).millisecondsSinceEpoch,
    );
    final bill = await insertBill(
      db,
      messageId: billMsg,
      bankId: ebl,
      totalDue: '8020',
    );

    final pay = now.subtract(const Duration(minutes: 10));
    final transfer = await tx(
      db,
      bankId: ebl,
      amount: '8020',
      type: 'transfer',
      date: pay,
    );
    final expense = await tx(
      db,
      amount: '8020',
      type: 'expense',
      date: pay.add(const Duration(minutes: 5)),
    );

    await FinanceMatcher(
      db,
      nowMs: () => now.millisecondsSinceEpoch,
    ).runPending();

    final tr = await txRow(db, transfer);
    final ex = await txRow(db, expense);
    expect(tr['paired_with_id'], expense);
    expect(ex['type'], 'transfer');
    expect(tr['bill_id'], bill);
    expect(ex['bill_id'], bill);
    expect(
      (await db.query(
        'bills',
        where: 'id = ?',
        whereArgs: [bill],
      )).first['paid_at'],
      pay.millisecondsSinceEpoch,
    );
    await db.close();
  });

  test(
    'runPending(since:) reaches rows older than the default look-back',
    () async {
      final db = await openTestDb();
      final now = DateTime(2026, 7, 10, 12, 0);
      // Two years back — far outside the default `now - 45 days` floor.
      final billAt = DateTime(2024, 3, 1);
      final pay = DateTime(2024, 3, 11);

      final ebl = await insertBank(
        db,
        name: 'EBL',
        accountType: 'credit',
        cardDigits: '4238|3241',
      );
      final billMsg = await insertSms(
        db,
        sender: 'EBL',
        ts: billAt.millisecondsSinceEpoch,
      );
      final bill = await insertBill(
        db,
        messageId: billMsg,
        bankId: ebl,
        totalDue: '8020',
      );
      final transfer = await tx(
        db,
        bankId: ebl,
        amount: '8020',
        type: 'transfer',
        date: pay,
      );

      final matcher = FinanceMatcher(
        db,
        nowMs: () => now.millisecondsSinceEpoch,
      );

      // The default sweep cannot see these rows at all.
      await matcher.runPending();
      expect((await txRow(db, transfer))['bill_id'], isNull);

      // Floored at the oldest row (minus the bill window, so a payment can still
      // reach a statement that predates it), the same pass links them.
      await matcher.runPending(
        since:
            billAt.millisecondsSinceEpoch -
            FinanceMatcher.billWindow.inMilliseconds,
      );
      expect((await txRow(db, transfer))['bill_id'], bill);
      expect(
        (await db.query(
          'bills',
          where: 'id = ?',
          whereArgs: [bill],
        )).first['paid_at'],
        pay.millisecondsSinceEpoch,
      );
      await db.close();
    },
  );

  group('user-overridden bills', () {
    Future<(Database, int, int)> overriddenBillAndPayment({
      DateTime? paidAt,
    }) async {
      final db = await openTestDb();
      final ebl = await insertBank(
        db,
        name: 'EBL',
        accountType: 'credit',
        cardDigits: '4238|3241',
      );
      final billMsg = await insertSms(
        db,
        sender: 'EBL',
        ts: DateTime(2026, 7, 5).millisecondsSinceEpoch,
      );
      final bill = await insertBill(
        db,
        messageId: billMsg,
        bankId: ebl,
        totalDue: '8020',
        paidAt: paidAt,
        statusOverridden: true,
      );
      final transfer = await tx(
        db,
        bankId: ebl,
        amount: '8020',
        type: 'transfer',
        date: DateTime(2026, 7, 8),
      );
      return (db, bill, transfer);
    }

    test('payment-side linking skips an overridden bill', () async {
      final (db, _, transfer) = await overriddenBillAndPayment();
      expect(await findAndLinkBillForPayment(db, transfer), isNull);
      expect((await txRow(db, transfer))['bill_id'], isNull);
      await db.close();
    });

    test('bill-side linking skips an overridden bill', () async {
      final (db, bill, transfer) = await overriddenBillAndPayment();
      expect(await findAndLinkPaymentForBill(db, bill), isNull);
      expect((await txRow(db, transfer))['bill_id'], isNull);
      await db.close();
    });

    test('runPending leaves a bill the user marked unpaid unpaid', () async {
      final (db, bill, transfer) = await overriddenBillAndPayment();
      await FinanceMatcher(
        db,
        nowMs: () => DateTime(2026, 7, 10).millisecondsSinceEpoch,
      ).runPending();

      expect((await txRow(db, transfer))['bill_id'], isNull);
      final row = (await db.query(
        'bills',
        where: 'id = ?',
        whereArgs: [bill],
      )).single;
      expect(row['paid_at'], isNull);
      await db.close();
    });

    test(
      'payment-side linking leaves a bill the user marked paid alone',
      () async {
        final (db, bill, transfer) = await overriddenBillAndPayment(
          paidAt: DateTime(2026, 7, 6),
        );
        expect(await findAndLinkBillForPayment(db, transfer), isNull);
        expect((await txRow(db, transfer))['bill_id'], isNull);
        final row = (await db.query(
          'bills',
          where: 'id = ?',
          whereArgs: [bill],
        )).single;
        expect(row['paid_at'], DateTime(2026, 7, 6).millisecondsSinceEpoch);
        await db.close();
      },
    );
  });

  group('bank-less manual rows', () {
    final t = DateTime(2026, 7, 1, 12, 0);
    final later = t.add(const Duration(minutes: 5));

    test('a bank-less manual transfer is never paired', () async {
      final db = await openTestDb();
      final manual = await insertTx(
        db,
        messageId: null,
        amount: '500',
        type: 'transfer',
        date: t,
      );
      final expense = await tx(db, amount: '500', type: 'expense', date: later);

      expect(await findAndPairTransferCounterpart(db, manual), isNull);
      expect((await txRow(db, expense))['type'], 'expense');
      expect((await txRow(db, manual))['paired_with_id'], isNull);
      await db.close();
    });

    test('a bank-less manual expense is never chosen as counterpart', () async {
      final db = await openTestDb();
      final card = await tx(db, amount: '500', type: 'transfer', date: t);
      final manual = await insertTx(
        db,
        messageId: null,
        amount: '500',
        type: 'expense',
        date: later,
      );

      expect(await findAndPairTransferCounterpart(db, card), isNull);
      final row = await txRow(db, manual);
      expect(row['type'], 'expense');
      expect(row['paired_with_id'], isNull);
      await db.close();
    });

    test('an old bank-attached manual expense still pairs', () async {
      final db = await openTestDb();
      final deposit = await insertBank(db, name: 'Deposit');
      final card = await tx(db, amount: '500', type: 'transfer', date: t);
      final manual = await insertTx(
        db,
        messageId: null,
        bankId: deposit,
        amount: '500',
        type: 'expense',
        date: later,
      );

      expect(await findAndPairTransferCounterpart(db, card), manual);
      expect((await txRow(db, manual))['type'], 'transfer');
      await db.close();
    });

    test('runPending skips bank-less manual transfers', () async {
      final db = await openTestDb();
      final manual = await insertTx(
        db,
        messageId: null,
        amount: '500',
        type: 'transfer',
        date: t,
      );
      final expense = await tx(db, amount: '500', type: 'expense', date: later);

      await FinanceMatcher(
        db,
        nowMs: () => later.millisecondsSinceEpoch,
      ).runPending();

      expect((await txRow(db, manual))['paired_with_id'], isNull);
      expect((await txRow(db, expense))['type'], 'expense');
      await db.close();
    });

    test('pairing clears category_auto with the category', () async {
      final db = await openTestDb();
      final categoryId = (await db.query('categories', limit: 1)).first['id'];
      final transfer = await tx(db, amount: '500', type: 'transfer', date: t);
      final expense = await insertTx(
        db,
        messageId: nextMsg(),
        amount: '500',
        type: 'expense',
        date: later,
        categoryId: categoryId as int,
        categoryAuto: true,
      );

      expect(await findAndPairTransferCounterpart(db, transfer), expense);
      final row = await txRow(db, expense);
      expect(row['category_id'], isNull);
      expect(row['category_auto'], 0);
      await db.close();
    });

    test("auto-pairing clears the funding expense's category", () async {
      final db = await openTestDb();
      final categoryId = (await db.query('categories', limit: 1)).first['id'];
      final transfer = await tx(db, amount: '500', type: 'transfer', date: t);
      final expense = await insertTx(
        db,
        messageId: nextMsg(),
        amount: '500',
        type: 'expense',
        date: later,
        categoryId: categoryId as int,
      );

      expect(await findAndPairTransferCounterpart(db, transfer), expense);
      final row = await txRow(db, expense);
      expect(row['category_id'], isNull);
      expect(row['type'], 'transfer');
      await db.close();
    });
  });
}
