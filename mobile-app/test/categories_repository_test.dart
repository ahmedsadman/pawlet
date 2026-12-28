import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/data/categories_repository.dart';
import 'package:pawlet/data/category_rules.dart';
import 'package:pawlet/data/database.dart';
import 'package:pawlet/theme/category_palette.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/db_test_helpers.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  group('CategoriesRepository', () {
    test('list returns defaults in sort order', () async {
      final r = CategoriesRepository(await openTestDb());
      final list = await r.list();
      expect(list.map((c) => c.name), [
        for (final d in kDefaultCategories) d.$1,
      ]);
      expect(list.map((c) => c.argb), [
        for (final d in kDefaultCategories) d.$2,
      ]);
      expect(list.map((c) => c.sortOrder), [0, 1, 2, 3, 4, 5, 6, 7]);
    });

    test('insert appends with next sort_order and trims name', () async {
      final r = CategoriesRepository(await openTestDb());
      final c = await r.insert(name: '  Pets ', argb: 1);
      expect(c.name, 'Pets');
      expect(c.argb, 1);
      expect(c.sortOrder, 8);
      expect((await r.list()).last, c);
    });

    test('insert rejects a duplicate name ignoring case', () async {
      final r = CategoriesRepository(await openTestDb());
      expect(
        () => r.insert(name: 'GROCERY', argb: 1),
        throwsA(isA<DuplicateCategoryNameException>()),
      );
    });

    test('insert rejects empty and over-length names', () async {
      final r = CategoriesRepository(await openTestDb());
      expect(() => r.insert(name: '   ', argb: 1), throwsArgumentError);
      expect(() => r.insert(name: 'x' * 25, argb: 1), throwsArgumentError);
      final ok = await r.insert(name: 'x' * kCategoryNameMaxLength, argb: 1);
      expect(ok.name.length, 24);
    });

    test('insert counts length in characters, not UTF-16 units', () async {
      final r = CategoriesRepository(await openTestDb());
      final name = '${'x' * 23}😀';
      expect(name.length, 25);
      final c = await r.insert(name: name, argb: 1);
      expect(c.name, name);
    });

    test('list returns iconKey', () async {
      final r = CategoriesRepository(await openTestDb());
      expect((await r.list()).map((c) => c.iconKey), [
        for (final d in kDefaultCategories) d.$3,
      ]);
    });

    test('insert defaults the icon to category', () async {
      final r = CategoriesRepository(await openTestDb());
      final c = await r.insert(name: 'Pets', argb: 1);
      expect(c.iconKey, 'category');
      expect((await r.list()).last.iconKey, 'category');
    });

    test('insert stores the given icon', () async {
      final r = CategoriesRepository(await openTestDb());
      final c = await r.insert(name: 'Pets', argb: 1, iconKey: 'pets');
      expect(c.iconKey, 'pets');
      expect((await r.list()).last.iconKey, 'pets');
    });

    test('update renames and recolors', () async {
      final r = CategoriesRepository(await openTestDb());
      final id = (await r.list()).first.id;
      await r.update(id, name: ' Food ', argb: 42, iconKey: 'restaurant');
      final c = (await r.list()).first;
      expect((c.id, c.name, c.argb, c.iconKey), (id, 'Food', 42, 'restaurant'));
      expect(
        () => r.update(id, name: '', argb: 1, iconKey: 'category'),
        throwsArgumentError,
      );
      expect(
        () => r.update(id, name: 'health', argb: 1, iconKey: 'category'),
        throwsA(isA<DuplicateCategoryNameException>()),
      );
    });

    test('delete unlinks transactions then removes the category', () async {
      final db = await openTestDb();
      final r = CategoriesRepository(db);
      final groceryId = (await r.list()).first.id;
      final txId = await insertTx(
        db,
        messageId: null,
        amount: '10',
        type: 'expense',
        date: DateTime(2026, 1, 1),
        categoryId: groceryId,
      );
      await r.delete(groceryId);
      final rows = await db.query(
        AppDatabase.transactionsTable,
        where: 'id = ?',
        whereArgs: [txId],
      );
      expect(rows.single['category_id'], isNull);
      expect(await r.list(), hasLength(kDefaultCategories.length - 1));
    });

    test('delete clears category_auto and the category\'s rules', () async {
      final db = await openTestDb();
      final r = CategoriesRepository(db);
      final cats = await r.list();
      final c = cats[0].id;
      final other = cats[1].id;
      final txId = await insertTx(
        db,
        messageId: null,
        amount: '10',
        type: 'expense',
        date: DateTime(2026, 1, 1),
        categoryId: c,
        categoryAuto: true,
      );
      final rules = CategoryRules(db);
      await rules.upsert('mine', c, nowMs: 1);
      await rules.upsert('theirs', other, nowMs: 1);

      await r.delete(c);

      final row = (await db.query(
        AppDatabase.transactionsTable,
        where: 'id = ?',
        whereArgs: [txId],
      )).single;
      expect(row['category_id'], isNull);
      expect(row['category_auto'], 0);
      final left = await db.query(AppDatabase.categoryRulesTable);
      expect([for (final x in left) x['key']], ['theirs']);
    });

    test('suggestColor picks an unused pool color', () async {
      final r = CategoriesRepository(await openTestDb(), random: Random(1));
      final color = await r.suggestColor();
      expect(kCategoryAccentPool, contains(color));
      expect([
        for (final d in kDefaultCategories) d.$2,
      ], isNot(contains(color)));
    });

    test('suggestColor falls back to a generated color when the pool is '
        'exhausted', () async {
      final r = CategoriesRepository(await openTestDb(), random: Random(1));
      final used = {for (final d in kDefaultCategories) d.$2};
      var i = 0;
      for (final argb in kCategoryAccentPool) {
        if (used.contains(argb)) continue;
        await r.insert(name: 'c${i++}', argb: argb);
      }
      final color = await r.suggestColor();
      expect(kCategoryAccentPool, isNot(contains(color)));
    });
  });
}
