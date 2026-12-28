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
    // A deliberate read-side guard: restore writes rules with a raw batch
    // before purging the blocked ones.
    final rows = await _db.rawQuery(
      'SELECT r.category_id FROM $_table r '
      'JOIN ${AppDatabase.categoriesTable} c ON c.id = r.category_id '
      'WHERE r.key = ? '
      'AND r.key NOT IN (SELECT key FROM ${AppDatabase.categoryBlocksTable})',
      [key],
    );
    return rows.isEmpty ? null : rows.first['category_id'] as int;
  }

  static const _notBlocked =
      'WHERE NOT EXISTS (SELECT 1 FROM ${AppDatabase.categoryBlocksTable} '
      'WHERE key = ?)';

  /// Sets the rule for [key], replacing any existing one. Does nothing for a
  /// blocked key: a blocked key never has a rule.
  Future<void> upsert(String key, int categoryId, {required int nowMs}) {
    return _db.rawInsert(
      'INSERT OR REPLACE INTO $_table (key, category_id, updated_at) '
      'SELECT ?, ?, ? $_notBlocked',
      [key, categoryId, nowMs, key],
    );
  }

  /// Adds a rule unless [key] already has one (which is left untouched) or is
  /// blocked. With a [batch] the statement is queued instead of run.
  Future<void> insertIfAbsent(
    String key,
    int categoryId, {
    required int nowMs,
    Batch? batch,
  }) async {
    const sql =
        'INSERT OR IGNORE INTO $_table (key, category_id, updated_at) '
        'SELECT ?, ?, ? $_notBlocked';
    final args = [key, categoryId, nowMs, key];
    if (batch != null) {
      batch.rawInsert(sql, args);
    } else {
      await _db.rawInsert(sql, args);
    }
  }

  /// Applies the category the user just saved for the message [key]: a new
  /// pick (or a confirmed auto pick) becomes the rule, and clearing the
  /// category drops the rule that pointed at the old one.
  Future<void> applyUserPick({
    required String key,
    required int? oldCategory,
    required int? newCategory,
    required bool wasAuto,
    required int nowMs,
  }) async {
    if (newCategory == null) {
      if (oldCategory != null) await deleteIfPointsAt(key, oldCategory);
    } else if (wasAuto || newCategory != oldCategory) {
      await upsert(key, newCategory, nowMs: nowMs);
    }
  }

  /// Removes the rule for [key] only if it still points at [categoryId].
  Future<void> deleteIfPointsAt(String key, int categoryId) {
    return _db.delete(
      _table,
      where: 'key = ? AND category_id = ?',
      whereArgs: [key, categoryId],
    );
  }

  /// Removes the rule for [key], whatever category it points at.
  Future<void> delete(String key) {
    return _db.delete(_table, where: 'key = ?', whereArgs: [key]);
  }

  Future<void> clear() => _db.delete(_table);

  /// Removes rules whose category no longer exists.
  Future<void> deleteOrphans() {
    return _db.rawDelete(
      'DELETE FROM $_table WHERE category_id NOT IN '
      '(SELECT id FROM ${AppDatabase.categoriesTable})',
    );
  }

  /// Removes the rules whose key is blocked.
  Future<void> deleteBlocked() {
    return _db.rawDelete(
      'DELETE FROM $_table '
      'WHERE key IN (SELECT key FROM ${AppDatabase.categoryBlocksTable})',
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
