import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:sqflite/sqflite.dart';

import '../../data/app_meta.dart';
import '../../data/category_rules.dart';
import '../../data/database.dart';
import 'category_key.dart';

/// Learns `message key -> category` rules from the categories the user set
/// by hand before auto-categorisation existed. Runs once per
/// [kCategoryKeyVersion]; a pass recorded under an older version discards its
/// rules and learns again, because those keys no longer match.
///
/// Per key the most-used category wins, ties going to the category on the
/// newest transaction. Rules that already exist are kept.
Future<void> runCategoryLearningPass(
  Database db, {
  int Function()? nowMs,
}) async {
  // Cheap pre-check so the usual launch never takes the exclusive lock.
  final already = await readMetaInt(db, AppDatabase.categoryLearningVersionKey);
  if (already == kCategoryKeyVersion) return;
  await db.transaction((txn) async {
    final done = await readMetaInt(txn, AppDatabase.categoryLearningVersionKey);
    if (done == kCategoryKeyVersion) return;
    if (done != null) {
      await CategoryRules(txn).clear();
    }

    final rows = await txn.rawQuery(
      'SELECT t.category_id, t.date, s.content '
      'FROM ${AppDatabase.transactionsTable} t '
      'JOIN ${AppDatabase.smsTable} s ON s.id = t.message_id '
      "WHERE t.message_id IS NOT NULL AND t.type = 'expense' "
      'AND t.category_id IS NOT NULL AND t.category_auto = 0',
    );

    // key -> category -> (count, newest date)
    final tally = <String, Map<int, ({int count, int newest})>>{};
    for (final row in rows) {
      final key = categoryKey(row['content'] as String);
      if (key == null) continue;
      final category = row['category_id'] as int;
      final date = row['date'] as int;
      final byCategory = tally.putIfAbsent(key, () => {});
      final seen = byCategory[category];
      byCategory[category] = (
        count: (seen?.count ?? 0) + 1,
        newest: seen == null || date > seen.newest ? date : seen.newest,
      );
    }

    final rules = CategoryRules(txn);
    final now = (nowMs ?? () => DateTime.now().millisecondsSinceEpoch)();
    for (final MapEntry(key: key, value: byCategory) in tally.entries) {
      final best = byCategory.entries.reduce((a, b) {
        if (a.value.count != b.value.count) {
          return a.value.count > b.value.count ? a : b;
        }
        return a.value.newest >= b.value.newest ? a : b;
      });
      await rules.insertIfAbsent(key, best.key, nowMs: now);
    }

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
