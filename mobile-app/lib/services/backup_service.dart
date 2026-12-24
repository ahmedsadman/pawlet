import 'dart:convert';

import 'package:sqflite/sqflite.dart';

import '../data/database.dart';
import '../data/settings_repository.dart';

/// Thrown when a backup file cannot be parsed or is not a supported backup.
class BackupFormatException implements Exception {
  BackupFormatException(this.message);
  final String message;
  @override
  String toString() => 'BackupFormatException: $message';
}

/// Serializes all local data to a single JSON document and restores it.
///
/// Scope: the four core SQLite tables, the optional pairing rejections, the
/// expense categories, plus user settings. Secrets (PIN, API key) live in SecureStore and are
/// deliberately excluded. Restore is replace-all: existing rows are wiped and
/// the backup's rows are re-inserted with their original ids (so
/// `transactions`/`bills` references stay intact), inside one DB transaction.
/// User settings are applied *after* that transaction commits
/// (SharedPreferences has no shared transaction); they are non-referential, so
/// a settings write failing after the DB restore leaves the DB intact.
class BackupService {
  BackupService({required this._db, required this._settings});

  final Database _db;
  final SettingsRepository _settings;

  /// Bumped when the on-disk format changes incompatibly.
  static const int backupVersion = 1;

  static const List<String> _tables = [
    AppDatabase.smsTable,
    AppDatabase.banksTable,
    AppDatabase.transactionsTable,
    AppDatabase.billsTable,
  ];

  /// Restored when present, not required, so backups exported before these
  /// tables existed still restore. Always wiped on restore: their rows
  /// reference transaction ids, which restore replaces.
  static const List<String> _optionalTables = [
    AppDatabase.pairingRejectionsTable,
  ];

  /// Always exported, but on restore replaced only when the backup contains
  /// the key; an older backup leaves the current rows untouched. Transactions
  /// whose category is missing afterwards are reset to uncategorized.
  static const List<String> _preservedTables = [AppDatabase.categoriesTable];

  /// Builds the backup JSON string. [nowMs] is injectable for deterministic
  /// tests; production passes null and the current time is stamped.
  Future<String> exportJson({int? nowMs}) async {
    final database = <String, Object?>{};
    for (final table in [..._tables, ..._optionalTables, ..._preservedTables]) {
      database[table] = await _db.query(table);
    }
    return jsonEncode({
      'pawlet_backup_version': backupVersion,
      'exported_at': nowMs ?? DateTime.now().millisecondsSinceEpoch,
      'database': database,
      'settings': _settings.exportAll(),
    });
  }

  /// Validates [jsonString] then replaces all local data with its contents.
  /// Throws [BackupFormatException] on any structural problem — the DB is only
  /// touched after every table has validated, so a bad file is a no-op.
  Future<void> importJson(String jsonString) async {
    final Object? decoded;
    try {
      decoded = jsonDecode(jsonString);
    } on FormatException {
      throw BackupFormatException('File is not valid JSON.');
    }
    if (decoded is! Map) {
      throw BackupFormatException('Backup root must be a JSON object.');
    }
    final root = decoded.cast<String, Object?>();
    if (root['pawlet_backup_version'] != backupVersion) {
      throw BackupFormatException(
        'Unsupported backup version: ${root['pawlet_backup_version']}.',
      );
    }
    final database = root['database'];
    if (database is! Map) {
      throw BackupFormatException('Backup is missing its "database" section.');
    }
    final db = database.cast<String, Object?>();

    // Fully validate every table before mutating anything.
    final tableRows = <String, List<Map<String, Object?>>>{};
    for (final table in _tables) {
      final raw = db[table];
      if (raw is! List) {
        throw BackupFormatException(
          'Backup table "$table" is missing or invalid.',
        );
      }
      tableRows[table] = [
        for (final row in raw) (row as Map).cast<String, Object?>(),
      ];
    }

    for (final table in _optionalTables) {
      final raw = db[table];
      if (raw == null) {
        tableRows[table] = const [];
        continue;
      }
      if (raw is! List) {
        throw BackupFormatException('Backup table "$table" is invalid.');
      }
      tableRows[table] = [
        for (final row in raw) (row as Map).cast<String, Object?>(),
      ];
    }

    for (final table in _preservedTables) {
      final raw = db[table];
      if (raw == null) continue;
      if (raw is! List) {
        throw BackupFormatException('Backup table "$table" is invalid.');
      }
      tableRows[table] = [
        for (final row in raw) (row as Map).cast<String, Object?>(),
      ];
    }

    await _db.transaction((txn) async {
      final batch = txn.batch();
      for (final table in [
        ..._tables,
        ..._optionalTables,
        ..._preservedTables,
      ]) {
        final rows = tableRows[table];
        if (rows == null) continue; // preserved table absent from the backup
        batch.delete(table);
        for (final row in rows) {
          batch.insert(
            table,
            row,
            conflictAlgorithm: ConflictAlgorithm.replace,
          );
        }
      }
      await batch.commit(noResult: true);
      await txn.rawUpdate(
        'UPDATE ${AppDatabase.transactionsTable} SET category_id = NULL '
        'WHERE category_id IS NOT NULL AND category_id NOT IN '
        '(SELECT id FROM ${AppDatabase.categoriesTable})',
      );
      // Backups made before category icons existed restore every row with the
      // column default, so give the default categories their icons back.
      final restoredCategories = tableRows[AppDatabase.categoriesTable];
      if (restoredCategories != null &&
          restoredCategories.any((row) => !row.containsKey('icon'))) {
        await AppDatabase.backfillDefaultCategoryIcons(txn);
      }
    });

    final settings = root['settings'];
    await _settings.importAll(
      settings is Map
          ? settings.cast<String, Object?>()
          : const <String, Object?>{},
    );
    // The restored database is an older snapshot, so a "new messages only"
    // import from the old scan time would skip everything in between.
    await _settings.clearLastInboxScanAt();
  }
}
