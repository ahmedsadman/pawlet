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

  /// This block under another [key].
  BlockedTemplate withKey(String key) => BlockedTemplate(
    key: key,
    sender: sender,
    content: content,
    messageDate: messageDate,
    createdAt: createdAt,
  );

  factory BlockedTemplate.fromRow(Map<String, Object?> r) => BlockedTemplate(
    key: r['key'] as String,
    sender: r['sender'] as String,
    content: r['content'] as String,
    messageDate: DateTime.fromMillisecondsSinceEpoch(r['message_date'] as int),
    createdAt: DateTime.fromMillisecondsSinceEpoch(r['created_at'] as int),
  );

  Map<String, Object?> toRow() => {
    'key': key,
    'sender': sender,
    'content': content,
    'message_date': messageDate.millisecondsSinceEpoch,
    'created_at': createdAt.millisecondsSinceEpoch,
  };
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
      t.toRow(),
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
    return [for (final r in rows) BlockedTemplate.fromRow(r)];
  }

  /// Replaces every block with [ts]. Delete-then-insert is not atomic on a
  /// plain [Database]: call it inside a transaction.
  Future<void> replaceAll(List<BlockedTemplate> ts) async {
    await _db.delete(_table);
    final batch = _db.batch();
    for (final t in ts) {
      batch.insert(
        _table,
        t.toRow(),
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
      kept.add(t.withKey(key));
    }
    await replaceAll(kept);
    await CategoryRules(_db).deleteBlocked();
  }
}
