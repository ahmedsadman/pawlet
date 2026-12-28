import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/data/app_meta.dart';
import 'package:pawlet/data/category_rules.dart';
import 'package:pawlet/data/database.dart';
import 'package:pawlet/services/categorization/category_key.dart';
import 'package:pawlet/services/categorization/category_learning.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/db_test_helpers.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  late Database db;
  late CategoryRules rules;
  late List<int> ids;
  var n = 0;

  final k = categoryKey('shop alpha 100')!;
  final l = categoryKey('cafe beta 200')!;

  setUp(() async {
    db = await openTestDb();
    rules = CategoryRules(db);
    ids = [
      for (final r in await db.query('categories', orderBy: 'id'))
        r['id'] as int,
    ];
  });

  tearDown(() => db.close());

  Future<void> expense(
    String content,
    int? category, {
    DateTime? date,
    bool auto = false,
    String type = 'expense',
  }) async {
    final ts = 1000 + n++;
    final sms = await insertSms(db, sender: 'B', content: content, ts: ts);
    await insertTx(
      db,
      messageId: sms,
      amount: '1',
      type: type,
      date: date ?? DateTime.fromMillisecondsSinceEpoch(ts),
      categoryId: category,
      categoryAuto: auto,
    );
  }

  test('learns the most-used category per key', () async {
    final (a, b) = (ids[0], ids[1]);
    await expense('shop alpha 102', b);
    await expense('shop alpha 100', a);
    await expense('shop alpha 101', a);
    await runCategoryLearningPass(db);
    expect(await rules.lookup(k), a);
  });

  test('a tie goes to the category on the newest transaction', () async {
    final (a, b) = (ids[0], ids[1]);
    // Newer row inserted first, so neither first-wins nor last-wins passes.
    await expense('shop alpha 101', b, date: DateTime(2026, 2, 1));
    await expense('shop alpha 100', a, date: DateTime(2026, 1, 1));
    await runCategoryLearningPass(db);
    expect(await rules.lookup(k), b);
  });

  test('ignores auto rows, manual rows and non-expenses', () async {
    final a = ids[0];
    await expense('shop alpha 100', a, auto: true);
    await expense('shop alpha 101', null);
    await expense('shop alpha 102', a, type: 'income');
    await runCategoryLearningPass(db);
    expect(await db.query(AppDatabase.categoryRulesTable), isEmpty);
  });

  test('keeps a rule that already exists', () async {
    final (a, b) = (ids[0], ids[1]);
    await rules.upsert(k, b, nowMs: 1);
    await expense('shop alpha 100', a);
    await runCategoryLearningPass(db);
    expect(await rules.lookup(k), b);
  });

  test('marks itself done and does not run again', () async {
    final a = ids[0];
    await expense('shop alpha 100', a);
    await runCategoryLearningPass(db);
    expect(
      await readMetaInt(db, AppDatabase.categoryLearningVersionKey),
      kCategoryKeyVersion,
    );
    await expense('cafe beta 200', a);
    await runCategoryLearningPass(db);
    expect(await rules.lookup(l), isNull);
  });

  test('an older version clears and rebuilds', () async {
    final a = ids[0];
    await writeMetaInt(
      db,
      AppDatabase.categoryLearningVersionKey,
      kCategoryKeyVersion - 1,
    );
    await rules.upsert('zzz', a, nowMs: 1);
    await expense('shop alpha 100', a);
    await runCategoryLearningPass(db);
    expect(await rules.lookup('zzz'), isNull);
    expect(await rules.lookup(k), a);
    expect(
      await readMetaInt(db, AppDatabase.categoryLearningVersionKey),
      kCategoryKeyVersion,
    );
  });

  test('the safe variant swallows errors', () async {
    await db.close();
    await runCategoryLearningPassSafely(db);
    db = await openTestDb();
  });
}
