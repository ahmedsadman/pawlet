import 'package:sqflite/sqflite.dart';

import 'category_rules.dart';
import 'database.dart';

/// A message template the user blocked from auto-categorising, with the
/// message it was blocked from.
class BlockedTemplate {
  const BlockedTemplate({
    required this.key,
    required this.sender,
    required this.content,
    required this.messageDate,
    required this.createdAt,
  });

  final String key;
  final String sender;
  final String content;
  final DateTime messageDate;
  final DateTime createdAt;
}

/// Blocked message keys. A blocked key never has a rule. Works on a
/// [Database] or inside a [Transaction].
class CategoryBlocks {
  CategoryBlocks(this._db);

  final DatabaseExecutor _db;

  static const _table = AppDatabase.categoryBlocksTable;

  /// Blocks [t]'s key and drops its rule. A key that is already blocked keeps
  /// its first message.
  Future<void> add(BlockedTemplate t) async {
    await _db.insert(
      _table,
      _toRow(t),
      conflictAlgorithm: ConflictAlgorithm.ignore,
    );
    await CategoryRules(_db).delete(t.key);
  }

  Future<void> remove(String key) {
    return _db.delete(_table, where: 'key = ?', whereArgs: [key]);
  }

  Future<bool> isBlocked(String key) async {
    final rows = await _db.query(
      _table,
      columns: ['key'],
      where: 'key = ?',
      whereArgs: [key],
    );
    return rows.isNotEmpty;
  }

  /// Newest block first (later inserts first on equal timestamps).
  Future<List<BlockedTemplate>> list() async {
    final rows = await _db.query(
      _table,
      orderBy: 'created_at DESC, rowid DESC',
    );
    return [for (final r in rows) _fromRow(r)];
  }

  /// Replaces every block with [ts]. Delete-then-insert is not atomic on a
  /// plain [Database]: call it inside a transaction.
  Future<void> replaceAll(List<BlockedTemplate> ts) async {
    await _db.delete(_table);
    final batch = _db.batch();
    for (final t in ts) {
      batch.insert(
        _table,
        _toRow(t),
        conflictAlgorithm: ConflictAlgorithm.ignore,
      );
    }
    await batch.commit(noResult: true);
  }

  /// Recomputes every key from its stored message with [keyOf] (after the key
  /// algorithm changed). Rows whose message no longer yields a key are
  /// dropped; when several collapse onto one key the newest block wins. Not
  /// atomic on a plain [Database]: call it inside a transaction.
  Future<void> rekey(String? Function(String content) keyOf) async {
    final newestFirst = await list();
    final seen = <String>{};
    final kept = <BlockedTemplate>[];
    for (final t in newestFirst) {
      final key = keyOf(t.content);
      if (key == null || !seen.add(key)) continue;
      kept.add(
        BlockedTemplate(
          key: key,
          sender: t.sender,
          content: t.content,
          messageDate: t.messageDate,
          createdAt: t.createdAt,
        ),
      );
    }
    await replaceAll(kept);
    await purgeRules();
  }

  /// Deletes the rules whose key is blocked.
  Future<void> purgeRules() {
    return _db.rawDelete(
      'DELETE FROM ${AppDatabase.categoryRulesTable} '
      'WHERE key IN (SELECT key FROM $_table)',
    );
  }

  static Map<String, Object?> _toRow(BlockedTemplate t) => {
    'key': t.key,
    'sender': t.sender,
    'content': t.content,
    'message_date': t.messageDate.millisecondsSinceEpoch,
    'created_at': t.createdAt.millisecondsSinceEpoch,
  };

  static BlockedTemplate _fromRow(Map<String, Object?> r) => BlockedTemplate(
    key: r['key'] as String,
    sender: r['sender'] as String,
    content: r['content'] as String,
    messageDate: DateTime.fromMillisecondsSinceEpoch(r['message_date'] as int),
    createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
  );
}
