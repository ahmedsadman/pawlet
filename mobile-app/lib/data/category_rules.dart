import 'package:sqflite/sqflite.dart';

import 'database.dart';

/// Learned `message key -> category` rules. Works on a [Database] or inside a
/// [Transaction].
class CategoryRules {
  CategoryRules(this._db);

  final DatabaseExecutor _db;

  static const _table = AppDatabase.categoryRulesTable;

  /// The category [key] points at, or null when there is no rule or its
  /// category no longer exists.
  Future<int?> lookup(String key) async {
    final rows = await _db.rawQuery(
      'SELECT r.category_id FROM $_table r '
      'JOIN ${AppDatabase.categoriesTable} c ON c.id = r.category_id '
      'WHERE r.key = ?',
      [key],
    );
    return rows.isEmpty ? null : rows.first['category_id'] as int;
  }

  Future<void> upsert(String key, int categoryId, {required int nowMs}) {
    return _db.insert(_table, {
      'key': key,
      'category_id': categoryId,
      'updated_at': nowMs,
    }, conflictAlgorithm: ConflictAlgorithm.replace);
  }

  /// Removes the rule for [key] only if it still points at [categoryId].
  Future<void> deleteIfPointsAt(String key, int categoryId) {
    return _db.delete(
      _table,
      where: 'key = ? AND category_id = ?',
      whereArgs: [key, categoryId],
    );
  }

  Future<void> deleteForCategory(int categoryId) {
    return _db.delete(
      _table,
      where: 'category_id = ?',
      whereArgs: [categoryId],
    );
  }
}
