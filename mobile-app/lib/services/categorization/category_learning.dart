import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:sqflite/sqflite.dart';

import '../../data/app_meta.dart';
import '../../data/category_blocks.dart';
import '../../data/category_rules.dart';
import '../../data/database.dart';
import 'category_key.dart';

/// Learns `message key -> category` rules from the categories the user set
/// by hand before auto-categorisation existed. Runs once per
/// [kCategoryKeyVersion]; a pass recorded under an older version discards its
/// rules and learns again, because those keys no longer match.
///
/// Per key the most-used category wins, ties going to the category on the
/// newest transaction. Rules that already exist are kept, and blocked keys
/// are never learned (the blocks are re-keyed first). The exclusive lock is
/// held only for the writes; reading and tallying happen before it.
Future<void> runCategoryLearningPass(Database db) async {
  // Cheap pre-check so the usual launch never reads or locks anything.
  final already = await readMetaInt(db, AppDatabase.categoryLearningVersionKey);
  if (already == kCategoryKeyVersion) return;

  // Newest first, so each key's categories are inserted in order of their
  // newest transaction.
  final rows = await db.rawQuery(
    'SELECT t.category_id, s.content '
    'FROM ${AppDatabase.transactionsTable} t '
    'JOIN ${AppDatabase.smsTable} s ON s.id = t.message_id '
    "WHERE t.message_id IS NOT NULL AND t.type = 'expense' "
    'AND t.category_id IS NOT NULL AND t.category_auto = 0 '
    'ORDER BY t.date DESC',
  );

  // key -> category -> count; a map iterates in insertion order.
  final counts = <String, Map<int, int>>{};
  for (final row in rows) {
    final key = categoryKey(row['content'] as String);
    if (key == null) continue;
    final category = row['category_id'] as int;
    counts.update(
      key,
      (byCategory) =>
          byCategory..update(category, (n) => n + 1, ifAbsent: () => 1),
      ifAbsent: () => {category: 1},
    );
  }

  // Replacing only on a strictly greater count leaves ties to the category
  // seen first, i.e. the one on the newest transaction.
  final winners = <String, int>{};
  for (final MapEntry(key: key, value: byCategory) in counts.entries) {
    var best = byCategory.entries.first;
    for (final entry in byCategory.entries.skip(1)) {
      if (entry.value > best.value) best = entry;
    }
    winners[key] = best.key;
  }

  final now = DateTime.now().millisecondsSinceEpoch;
  await db.transaction((txn) async {
    final done = await readMetaInt(txn, AppDatabase.categoryLearningVersionKey);
    if (done == kCategoryKeyVersion) return;
    final rules = CategoryRules(txn);
    final blocks = CategoryBlocks(txn);
    // Re-keying is idempotent, so it runs on every pass: a restore that
    // cleared the marker may still have brought blocks under older keys.
    await blocks.rekey(categoryKey);
    if (done != null) await rules.clear();
    final blocked = {for (final t in await blocks.list()) t.key};
    final batch = txn.batch();
    for (final MapEntry(key: key, value: category) in winners.entries) {
      if (blocked.contains(key)) continue;
      await rules.insertIfAbsent(key, category, nowMs: now, batch: batch);
    }
    await batch.commit(noResult: true);
    await writeMetaInt(
      txn,
      AppDatabase.categoryLearningVersionKey,
      kCategoryKeyVersion,
    );
  }, exclusive: true);
}

/// Forgets that the learning pass ran, so the next one starts over.
Future<void> clearCategoryLearningMarker(DatabaseExecutor db) =>
    deleteMeta(db, AppDatabase.categoryLearningVersionKey);

/// [runCategoryLearningPass] that never throws, so startup cannot fail on it
/// (e.g. SQLITE_BUSY from another isolate's connection). A failed pass is
/// retried on the next launch.
Future<void> runCategoryLearningPassSafely(Database db) async {
  try {
    await runCategoryLearningPass(db);
  } catch (e) {
    if (kDebugMode) debugPrint('category learning: pass failed: $e');
  }
}
