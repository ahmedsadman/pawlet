import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/data/app_meta.dart';
import 'package:pawlet/data/database.dart';
import 'package:pawlet/data/finance_repository.dart';
import 'package:pawlet/data/settings_repository.dart';
import 'package:pawlet/services/home_visit.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/db_test_helpers.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  final t0 = DateTime(2026, 12, 10, 12);
  final now = DateTime(2026, 12, 11, 9);

  Future<SettingsRepository> settings({DateTime? lastVisit}) async {
    SharedPreferences.setMockInitialValues({});
    final repo = SettingsRepository(await SharedPreferences.getInstance());
    if (lastVisit != null) await repo.setLastHomeVisitAt(lastVisit);
    return repo;
  }

  test('first visit stores now and returns null', () async {
    final db = await openTestDb();
    final s = await settings();
    final r = await recordHomeVisit(
      settings: s,
      finance: FinanceRepository(db),
      db: db,
      now: now,
      stillOnScreen: () => true,
    );
    expect(r, isNull);
    expect(s.lastHomeVisitAt, now);
    await db.close();
  });

  test(
    'returns count and oldest for new uncategorized SMS expenses, then stores now',
    () async {
      final db = await openTestDb();
      final s = await settings(lastVisit: t0);
      final m1 = await insertSms(db, sender: 'A', ts: 1);
      final m2 = await insertSms(db, sender: 'B', ts: 2);
      final d1 = DateTime(2026, 12, 10, 13);
      final d2 = DateTime(2026, 12, 10, 14);
      await insertTx(db, messageId: m1, amount: '5', type: 'expense', date: d1);
      await insertTx(db, messageId: m2, amount: '5', type: 'expense', date: d2);
      final r = await recordHomeVisit(
        settings: s,
        finance: FinanceRepository(db),
        db: db,
        now: now,
        stillOnScreen: () => true,
      );
      expect(r?.count, 2);
      expect(r?.oldest, d1);
      expect(s.lastHomeVisitAt, now);
      await db.close();
    },
  );

  test('second call right after returns null', () async {
    final db = await openTestDb();
    final s = await settings(lastVisit: t0);
    final m = await insertSms(db, sender: 'A', ts: 1);
    await insertTx(
      db,
      messageId: m,
      amount: '5',
      type: 'expense',
      date: DateTime(2026, 12, 10, 13),
    );
    final fin = FinanceRepository(db);
    await recordHomeVisit(
      settings: s,
      finance: fin,
      db: db,
      now: now,
      stillOnScreen: () => true,
    );
    final again = await recordHomeVisit(
      settings: s,
      finance: fin,
      db: db,
      now: now.add(const Duration(seconds: 5)),
      stillOnScreen: () => true,
    );
    expect(again, isNull);
    await db.close();
  });

  test('does nothing while the feature popup is pending', () async {
    final db = await openTestDb();
    await writeMetaInt(db, AppDatabase.featurePopupPendingKey, 1);
    final s = await settings(lastVisit: t0);
    final m = await insertSms(db, sender: 'A', ts: 1);
    await insertTx(
      db,
      messageId: m,
      amount: '5',
      type: 'expense',
      date: DateTime(2026, 12, 10, 13),
    );
    final r = await recordHomeVisit(
      settings: s,
      finance: FinanceRepository(db),
      db: db,
      now: now,
      stillOnScreen: () => true,
    );
    expect(r, isNull);
    expect(s.lastHomeVisitAt, t0);
    await db.close();
  });

  test('records nothing when Home left the screen during the check', () async {
    final db = await openTestDb();
    final s = await settings(lastVisit: t0);
    final m = await insertSms(db, sender: 'A', ts: 1);
    await insertTx(
      db,
      messageId: m,
      amount: '5',
      type: 'expense',
      date: DateTime(2026, 12, 10, 13),
    );
    final r = await recordHomeVisit(
      settings: s,
      finance: FinanceRepository(db),
      db: db,
      now: now,
      stillOnScreen: () => false,
    );
    expect(r, isNull);
    expect(s.lastHomeVisitAt, t0);
    await db.close();
  });

  test('stores no first visit when Home left the screen', () async {
    final db = await openTestDb();
    final s = await settings();
    final r = await recordHomeVisit(
      settings: s,
      finance: FinanceRepository(db),
      db: db,
      now: now,
      stillOnScreen: () => false,
    );
    expect(r, isNull);
    expect(s.lastHomeVisitAt, isNull);
    await db.close();
  });
}
