import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/data/category_rules.dart';
import 'package:pawlet/data/database.dart';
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

  setUp(() async {
    db = await openTestDb();
    rules = CategoryRules(db);
    ids = await categoryIds(db);
  });

  tearDown(() => db.close());

  test('lookup ignores a blocked key', () async {
    await rules.upsert('k', ids[1], nowMs: 10);
    await db.insert(AppDatabase.categoryBlocksTable, {
      'key': 'k',
      'sender': 's',
      'content': 'c',
      'message_date': 1,
      'created_at': 1,
    });
    expect(await rules.lookup('k'), isNull);
  });

  Future<void> block(String key) => db.insert(AppDatabase.categoryBlocksTable, {
    'key': key,
    'sender': 's',
    'content': 'c',
    'message_date': 1,
    'created_at': 1,
  });

  test('upsert writes no row for a blocked key', () async {
    await block('k');
    await rules.upsert('k', ids[1], nowMs: 10);
    expect(await db.query(AppDatabase.categoryRulesTable), isEmpty);
  });

  test('insertIfAbsent writes no row for a blocked key', () async {
    await block('k');
    await rules.insertIfAbsent('k', ids[1], nowMs: 10);
    final batch = db.batch();
    await rules.insertIfAbsent('k', ids[1], nowMs: 10, batch: batch);
    await batch.commit(noResult: true);
    expect(await db.query(AppDatabase.categoryRulesTable), isEmpty);
  });

  test('upsert and insertIfAbsent still write an unblocked key', () async {
    await block('other');
    await rules.upsert('k', ids[1], nowMs: 10);
    await rules.insertIfAbsent('j', ids[2], nowMs: 10);
    final rows = await db.query(AppDatabase.categoryRulesTable, orderBy: 'key');
    expect(rows.map((r) => r['key']), ['j', 'k']);
  });

  test('upsert then lookup returns the category', () async {
    await rules.upsert('k', ids[1], nowMs: 10);
    expect(await rules.lookup('k'), ids[1]);
    expect(await rules.lookup('other'), isNull);
  });

  test(
    'upsert replaces the category and updated_at for an existing key',
    () async {
      await rules.upsert('k', ids[1], nowMs: 10);
      await rules.upsert('k', ids[2], nowMs: 20);
      final rows = await db.query(AppDatabase.categoryRulesTable);
      expect(rows, hasLength(1));
      expect(rows.single['category_id'], ids[2]);
      expect(rows.single['updated_at'], 20);
    },
  );

  test('lookup ignores a rule whose category no longer exists', () async {
    await db.insert(AppDatabase.categoryRulesTable, {
      'key': 'k',
      'category_id': 999,
      'updated_at': 1,
    });
    expect(await rules.lookup('k'), isNull);
  });

  test(
    'deleteIfPointsAt deletes only when the rule points at that category',
    () async {
      await rules.upsert('k', ids[1], nowMs: 1);
      await rules.deleteIfPointsAt('k', ids[2]);
      expect(await rules.lookup('k'), ids[1]);
      await rules.deleteIfPointsAt('k', ids[1]);
      expect(await rules.lookup('k'), isNull);
    },
  );

  test("deleteForCategory removes only that category's rules", () async {
    await rules.upsert('a', ids[1], nowMs: 1);
    await rules.upsert('b', ids[1], nowMs: 1);
    await rules.upsert('c', ids[2], nowMs: 1);
    await rules.deleteForCategory(ids[1]);
    expect(await rules.lookup('a'), isNull);
    expect(await rules.lookup('b'), isNull);
    expect(await rules.lookup('c'), ids[2]);
  });
}
