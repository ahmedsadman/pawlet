import 'dart:math';

import 'package:flutter/widgets.dart' show StringCharacters;
import 'package:flutter/painting.dart';
import 'package:sqflite/sqflite.dart';

import '../models/finance/category.dart';
import '../theme/category_palette.dart';
import 'category_rules.dart';
import 'database.dart';

const int kCategoryNameMaxLength = 24;

/// Thrown when a category name collides (case-insensitively) with another.
class DuplicateCategoryNameException implements Exception {
  const DuplicateCategoryNameException();

  @override
  String toString() => 'DuplicateCategoryNameException';
}

/// CRUD for expense categories.
class CategoriesRepository {
  CategoriesRepository(this._db, {Random? random})
    : _random = random ?? Random();

  final Database _db;
  final Random _random;

  static const _table = AppDatabase.categoriesTable;

  Future<List<Category>> list() async {
    final rows = await _db.query(_table, orderBy: 'sort_order, id');
    return [for (final r in rows) _fromRow(r)];
  }

  Future<Category> insert({
    required String name,
    required int argb,
    String iconKey = kFallbackCategoryIcon,
  }) async {
    final clean = _validate(name);
    return _mapDuplicateName(() async {
      final id = await _db.transaction((txn) async {
        final max = Sqflite.firstIntValue(
          await txn.rawQuery('SELECT MAX(sort_order) FROM $_table'),
        );
        return txn.insert(_table, {
          'name': clean,
          'color': argb,
          'sort_order': (max ?? -1) + 1,
          'created_at': DateTime.now().millisecondsSinceEpoch,
          'icon': iconKey,
        });
      });
      final rows = await _db.query(_table, where: 'id = ?', whereArgs: [id]);
      return _fromRow(rows.single);
    });
  }

  Future<void> update(
    int id, {
    required String name,
    required int argb,
    required String iconKey,
  }) async {
    final clean = _validate(name);
    return _mapDuplicateName(
      () => _db.update(
        _table,
        {'name': clean, 'color': argb, 'icon': iconKey},
        where: 'id = ?',
        whereArgs: [id],
      ),
    );
  }

  /// Runs [body], surfacing a unique-name violation as
  /// [DuplicateCategoryNameException]; other errors propagate unchanged.
  static Future<T> _mapDuplicateName<T>(Future<T> Function() body) async {
    try {
      return await body();
    } on DatabaseException catch (e) {
      if (e.isUniqueConstraintError()) {
        throw const DuplicateCategoryNameException();
      }
      rethrow;
    }
  }

  /// Unlinks the category's transactions, then removes it, atomically.
  Future<void> delete(int id) {
    return _db.transaction((txn) async {
      await txn.rawUpdate(
        'UPDATE ${AppDatabase.transactionsTable} '
        'SET category_id = NULL, category_auto = 0 '
        'WHERE category_id = ?',
        [id],
      );
      await CategoryRules(txn).deleteForCategory(id);
      await txn.delete(_table, where: 'id = ?', whereArgs: [id]);
    });
  }

  /// A random pool color no category uses yet, or a generated pastel once the
  /// pool is exhausted.
  Future<int> suggestColor() async {
    final rows = await _db.query(_table, columns: ['color']);
    final used = {for (final r in rows) r['color'] as int};
    final free = [
      for (final c in kCategoryAccentPool)
        if (!used.contains(c)) c,
    ];
    if (free.isNotEmpty) return free[_random.nextInt(free.length)];
    return HSLColor.fromAHSL(
      1,
      _random.nextDouble() * 360,
      0.75,
      0.78,
    ).toColor().toARGB32();
  }

  String _validate(String name) {
    final clean = name.trim();
    if (clean.isEmpty || clean.characters.length > kCategoryNameMaxLength) {
      throw ArgumentError.value(name, 'name', 'must be 1-24 characters');
    }
    return clean;
  }

  Category _fromRow(Map<String, Object?> r) => Category(
    id: r['id'] as int,
    name: r['name'] as String,
    argb: r['color'] as int,
    sortOrder: r['sort_order'] as int,
    iconKey: r['icon'] as String,
  );
}
