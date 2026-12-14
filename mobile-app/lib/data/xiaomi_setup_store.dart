import 'package:shared_preferences/shared_preferences.dart';

/// Bookkeeping for the Xiaomi checklist. Install-scoped (it describes this
/// phone's settings), so outside Backup & Restore. Written by the UI isolate
/// only.
class XiaomiSetupStore {
  XiaomiSetupStore(this._prefs);

  final SharedPreferences _prefs;

  static const _kConfirmedAt = 'xiaomi_setup_confirmed_at';
  static const _kSnoozedUntil = 'xiaomi_setup_snoozed_until';

  /// When the user last tapped Done (epoch ms). Null until they first do.
  /// Misses only count against the checklist after this.
  int? get confirmedAt => _prefs.getInt(_kConfirmedAt);
  Future<void> setConfirmedAt(int ms) => _prefs.setInt(_kConfirmedAt, ms);

  /// The checklist stays quiet until this time (epoch ms).
  int? get snoozedUntil => _prefs.getInt(_kSnoozedUntil);
  Future<void> setSnoozedUntil(int ms) => _prefs.setInt(_kSnoozedUntil, ms);
}
