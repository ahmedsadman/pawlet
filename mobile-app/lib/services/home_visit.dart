import 'package:sqflite/sqflite.dart';

import '../data/app_meta.dart';
import '../data/database.dart';
import '../data/finance_repository.dart';
import '../data/settings_repository.dart';

/// Records that Home is on screen at [now] and returns the new uncategorized
/// SMS expenses that arrived since the previous visit, or null when there is
/// nothing to remind about.
///
/// Does nothing (and records nothing) while the one-time feature popup is
/// pending, so the first post-upgrade launch doesn't also nudge. With no
/// stored visit it only stores [now].
///
/// [stillOnScreen] is asked after each read, before anything is stored: when
/// Home left the screen meanwhile (the lock engaged, another tab), nothing is
/// recorded and null is returned, so the next visit still finds these rows.
Future<({int count, DateTime? oldest})?> recordHomeVisit({
  required SettingsRepository settings,
  required FinanceRepository finance,
  required Database db,
  required DateTime now,
  required bool Function() stillOnScreen,
}) async {
  if (await readMetaInt(db, AppDatabase.featurePopupPendingKey) == 1) {
    return null;
  }
  if (!stillOnScreen()) return null;
  final last = settings.lastHomeVisitAt;
  if (last == null) {
    await settings.setLastHomeVisitAt(now);
    return null;
  }
  final result = await finance.countNewUncategorized(since: last);
  if (!stillOnScreen()) return null;
  await settings.setLastHomeVisitAt(now);
  return result.count > 0 ? result : null;
}
