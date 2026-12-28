import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../theme/category_palette.dart';
import 'app_meta.dart';

/// Opens (and migrates) the shared sqflite database.
///
/// `sms_records` doubles as the message store: `transactions.message_id` and
/// `bills.message_id` reference `sms_records.id`, so a transaction/bill can read
/// its backing SMS (sender, content, received time) without a separate table.
class AppDatabase {
  const AppDatabase._();

  static const String fileName = 'pawlet.db';

  static const String smsTable = 'sms_records';
  static const String banksTable = 'banks';
  static const String transactionsTable = 'transactions';
  static const String billsTable = 'bills';

  /// A transaction with no category is never marked auto-categorised; every
  /// write that clears `category_id` must also clear `category_auto`.
  static const Map<String, Object?> clearedCategory = {
    'category_id': null,
    'category_auto': 0,
  };

  /// [clearedCategory] as an SQL `SET` fragment.
  static const String clearedCategorySql =
      'category_id = NULL, category_auto = 0';

  /// Key/value store for small operational metadata (e.g. the last prune time).
  static const String metaTable = 'app_meta';

  /// Per UTC day and app version, how the on-device model judged live
  /// messages (see `ModelStatsRepository`).
  static const String modelStatsTable = 'model_stats';

  /// One row per UTC day the app ran: whether it was opened, and the build
  /// running (see `HeartbeatRepository`).
  static const String heartbeatTable = 'heartbeat_days';

  /// Transaction pairs the user said are not a pair, so the pairing review
  /// never suggests them again. A row expires when its pair leaves the review
  /// window (see `PairingSuggester`) and is pruned by `SmsRepository.pruneIfDue`.
  static const String pairingRejectionsTable = 'pairing_rejections';

  /// User-defined expense categories; `transactions.category_id` points here.
  static const String categoriesTable = 'categories';

  /// What the user's past category picks taught the app: one row per message
  /// key (see `categoryKey`) naming the category to suggest for it.
  static const String categoryRulesTable = 'category_rules';

  /// Message templates the user blocked from auto-categorising: one row per
  /// message key, keeping a sample message so the user can recognise it.
  static const String categoryBlocksTable = 'category_blocks';

  /// [metaTable] key holding the version of the learning logic that last
  /// rebuilt [categoryRulesTable]; absent until the first rebuild.
  static const String categoryLearningVersionKey = 'category_learning_version';

  /// [metaTable] key set to 1 when an upgrade should show the one-time
  /// "what's new" feature popup (cleared by the UI once shown).
  static const String featurePopupPendingKey = 'feature_popup_pending';

  /// Schema version. Every bump needs a matching [onUpgrade] branch and a
  /// parity test — see the guard in `test/database_test.dart`.
  static const int version = 16;

  static Future<Database> open() async {
    final path = p.join(await getDatabasesPath(), fileName);
    return openDatabase(
      path,
      version: version,
      onCreate: createSchema,
      onUpgrade: onUpgrade,
    );
  }

  /// Creates the schema. Public so tests can build an in-memory database.
  static Future<void> createSchema(Database db, int version) async {
    await db.execute('''
      CREATE TABLE $smsTable (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        sender TEXT NOT NULL,
        contact_name TEXT,
        content TEXT NOT NULL,
        timestamp INTEGER NOT NULL,
        status TEXT NOT NULL,
        attempts INTEGER NOT NULL DEFAULT 0,
        last_error TEXT,
        updated_at INTEGER NOT NULL DEFAULT 0,
        next_attempt_at INTEGER,
        category TEXT,
        processed_at INTEGER,
        ignore_reason TEXT,
        failure_reason TEXT,
        parse_source TEXT,
        needs_llm INTEGER NOT NULL DEFAULT 0,
        local_verdict TEXT
      )
    ''');
    // Dedupe overlapping foreground / background / cold-start reads of one SMS.
    await db.execute('''
      CREATE UNIQUE INDEX idx_sms_unique
      ON $smsTable (sender, timestamp, content)
    ''');
    await _createSmsOpsIndexes(db);

    await db.execute('''
      CREATE TABLE $metaTable (
        key TEXT PRIMARY KEY,
        value INTEGER NOT NULL
      )
    ''');
    await _createModelStatsTable(db);
    await _createHeartbeatTable(db);
    await _createPairingRejectionsTable(db);
    await _createCategoryRulesTable(db);
    await _createCategoryBlocksTable(db);

    await db.execute('''
      CREATE TABLE $banksTable (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        account_type TEXT NOT NULL DEFAULT 'deposit',
        card_digits TEXT,
        last_balance TEXT,
        last_balance_at INTEGER,
        created_at INTEGER NOT NULL,
        matchers TEXT
      )
    ''');
    // A bank name may back one deposit AND one or more credit cards, so the
    // uniqueness is partial per account type: one deposit per name, and cards
    // unique by (name, card_digits).
    await db.execute('''
      CREATE UNIQUE INDEX idx_banks_deposit ON $banksTable (name)
      WHERE account_type = 'deposit'
    ''');
    await db.execute('''
      CREATE UNIQUE INDEX idx_banks_credit ON $banksTable (name, card_digits)
      WHERE account_type = 'credit'
    ''');

    await db.execute('''
      CREATE TABLE $transactionsTable (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        -- Nullable: manual (user-entered) transactions have no backing SMS.
        message_id INTEGER,
        bank_id INTEGER,
        paired_with_id INTEGER,
        bill_id INTEGER,
        normalized_amount TEXT NOT NULL,
        normalized_currency TEXT NOT NULL,
        original_amount TEXT,
        original_currency TEXT,
        type TEXT NOT NULL,
        date INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        category_id INTEGER,
        note TEXT,
        category_auto INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE UNIQUE INDEX idx_tx_message ON $transactionsTable (message_id)
    ''');
    await db.execute('''
      CREATE INDEX idx_tx_date ON $transactionsTable (date)
    ''');

    await db.execute('''
      CREATE TABLE $billsTable (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        message_id INTEGER NOT NULL,
        bank_id INTEGER,
        normalized_total_due TEXT NOT NULL,
        normalized_currency TEXT NOT NULL,
        original_amount TEXT,
        original_currency TEXT,
        statement_period INTEGER,
        paid_at INTEGER,
        created_at INTEGER NOT NULL,
        -- 1 once the user marks the bill paid/unpaid by hand; FinanceMatcher
        -- then leaves it alone.
        status_overridden INTEGER NOT NULL DEFAULT 0
      )
    ''');
    await db.execute('''
      CREATE UNIQUE INDEX idx_bill_message ON $billsTable (message_id)
    ''');
    await db.execute('''
      CREATE INDEX idx_bill_bank_period
      ON $billsTable (bank_id, statement_period)
    ''');
    await _createCategoriesTable(db);
  }

  /// The expense categories, seeded with [kDefaultCategories]. Shared by
  /// [createSchema] and the v12 upgrade so the two cannot drift. Names are
  /// unique ignoring case.
  static Future<void> _createCategoriesTable(DatabaseExecutor db) async {
    await db.execute('''
      CREATE TABLE $categoriesTable (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        color INTEGER NOT NULL,
        sort_order INTEGER NOT NULL,
        created_at INTEGER NOT NULL,
        icon TEXT NOT NULL DEFAULT '$kFallbackCategoryIcon'
      )
    ''');
    await db.execute('''
      CREATE UNIQUE INDEX idx_categories_name
      ON $categoriesTable (name COLLATE NOCASE)
    ''');
    for (var i = 0; i < kDefaultCategories.length; i++) {
      final (name, argb, icon) = kDefaultCategories[i];
      await db.insert(categoriesTable, {
        'name': name,
        'color': argb,
        'sort_order': i,
        'created_at': 0,
        'icon': icon,
      });
    }
  }

  /// The defaults the v14 step adds, frozen so the migration never depends
  /// on [kDefaultCategories], which may change later.
  static const List<(String name, int argb, String icon)> _v14Defaults = [
    ('Restaurants', 0xFFF0C6C6, 'restaurant'),
    ('Shopping', 0xFFEED49F, 'shopping_bag'),
  ];

  /// Inserts each of [defaults] at the end of the user's order, unless a
  /// category of that name, ignoring case, already exists.
  static Future<void> _addMissingDefaults(
    DatabaseExecutor db,
    List<(String name, int argb, String icon)> defaults,
  ) async {
    for (final (name, argb, icon) in defaults) {
      final exists = await db.rawQuery(
        'SELECT 1 FROM $categoriesTable WHERE name = ? COLLATE NOCASE',
        [name],
      );
      if (exists.isNotEmpty) continue;
      final max = await db.rawQuery(
        'SELECT MAX(sort_order) AS m FROM $categoriesTable',
      );
      await db.insert(categoriesTable, {
        'name': name,
        'color': argb,
        'sort_order': ((max.first['m'] as int?) ?? -1) + 1,
        'created_at': 0,
        'icon': icon,
      });
    }
  }

  /// Gives each default category that still carries the fallback icon its
  /// catalogue icon. Matches by name ignoring case, so a default the user
  /// renamed keeps the fallback and a user icon is never overwritten.
  /// [defaults] restricts which names are touched; it defaults to all of
  /// [kDefaultCategories].
  static Future<void> backfillDefaultCategoryIcons(
    DatabaseExecutor db, {
    List<(String name, int argb, String icon)>? defaults,
  }) async {
    for (final (name, _, icon) in defaults ?? kDefaultCategories) {
      await db.rawUpdate(
        'UPDATE $categoriesTable SET icon = ? '
        "WHERE name = ? COLLATE NOCASE AND icon = '$kFallbackCategoryIcon'",
        [icon, name],
      );
    }
  }

  /// Composite indexes on the almost-always status-filtered `sms_records`.
  /// `(status, updated_at)` serves History ordering, the ignored-prune delete,
  /// reclaimStale and counts; `(status, next_attempt_at)` serves the hot
  /// processing path (dueForDelivery + soonestQueuedAttempt).
  static Future<void> _createSmsOpsIndexes(Database db) async {
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_sms_status_updated
      ON $smsTable (status, updated_at)
    ''');
    await db.execute('''
      CREATE INDEX IF NOT EXISTS idx_sms_status_next
      ON $smsTable (status, next_attempt_at)
    ''');
  }

  /// The local-model stats tally. Shared by [createSchema] and the v7 upgrade
  /// so the two cannot drift. `day` is the UTC `YYYY-MM-DD` of the verdict;
  /// `updated_at` is bumped on every increment and `reported_at` holds the
  /// flush start time of the last send the server acknowledged.
  static Future<void> _createModelStatsTable(Database db) async {
    await db.execute('''
      CREATE TABLE $modelStatsTable (
        day TEXT NOT NULL,
        app_version_code INTEGER NOT NULL,
        accepted INTEGER NOT NULL DEFAULT 0,
        declined INTEGER NOT NULL DEFAULT 0,
        unavailable INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL,
        reported_at INTEGER,
        PRIMARY KEY (day, app_version_code)
      )
    ''');
  }

  /// The heartbeat log. Shared by [createSchema] and the v8 upgrade so the two
  /// cannot drift. `day` is the UTC `YYYY-MM-DD`; `updated_at` is bumped when
  /// a mark changes the row and `reported_at` holds the flush start time of
  /// the last send the server acknowledged, as for [modelStatsTable]. The v11
  /// upgrade adds `llm_group` for installs upgrading from v8-v10; fresh
  /// installs create the column directly.
  static Future<void> _createHeartbeatTable(Database db) async {
    await db.execute('''
      CREATE TABLE $heartbeatTable (
        day TEXT PRIMARY KEY,
        app_version_code INTEGER NOT NULL,
        opened INTEGER NOT NULL DEFAULT 0,
        alive INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL,
        reported_at INTEGER,
        llm_group TEXT
      )
    ''');
  }

  /// The pairing-review rejections. Shared by [createSchema] and the v9
  /// upgrade so the two cannot drift. `tx_low`/`tx_high` are the pair's
  /// transaction ids in ascending order; `expires_at` is the epoch-ms time the
  /// pair can no longer be suggested.
  static Future<void> _createPairingRejectionsTable(Database db) async {
    await db.execute('''
      CREATE TABLE $pairingRejectionsTable (
        tx_low INTEGER NOT NULL,
        tx_high INTEGER NOT NULL,
        expires_at INTEGER NOT NULL,
        PRIMARY KEY (tx_low, tx_high)
      )
    ''');
    await db.execute('''
      CREATE INDEX idx_pairing_rejections_expires
      ON $pairingRejectionsTable (expires_at)
    ''');
  }

  /// The learned category rules. Shared by [createSchema] and the v15 upgrade
  /// so the two cannot drift. `key` is the message key, `updated_at` is epoch ms.
  static Future<void> _createCategoryRulesTable(Database db) async {
    await db.execute('''
      CREATE TABLE $categoryRulesTable (
        key TEXT PRIMARY KEY,
        category_id INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
  }

  /// The blocked message templates. Shared by [createSchema] and the v16
  /// upgrade so the two cannot drift. Dates are epoch ms. The sample message is
  /// copied in (no foreign key) so it outlives the transaction it came from.
  static Future<void> _createCategoryBlocksTable(Database db) async {
    await db.execute('''
      CREATE TABLE $categoryBlocksTable (
        key TEXT PRIMARY KEY,
        sender TEXT NOT NULL,
        content TEXT NOT NULL,
        message_date INTEGER NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');
  }

  /// Upgrade policy: walk forward one step at a time, preserving data from
  /// every released version; rebuild destructively only from versions that
  /// predate release and so have no migration path.
  ///
  /// Installs in the wild carry hand-configured accounts and cards that cannot
  /// be re-derived from the SMS inbox, so every step from v5 onward needs a
  /// branch here.
  ///
  /// Keyed on [oldVersion] alone, and deliberately cumulative rather than an
  /// exact (old, new) match: a device that skips releases arrives with an
  /// arbitrarily old version and must still run every intervening step. An
  /// exact-pair match would silently drop such a device into the destructive
  /// rebuild the moment [version] moves again.
  ///
  /// Every new step needs a test in `test/database_test.dart` covering both
  /// halves: that rows survive, and that the resulting schema matches what
  /// [createSchema] would have produced.
  static Future<void> onUpgrade(
    Database db,
    int oldVersion,
    int newVersion,
  ) async {
    if (oldVersion < 5) {
      for (final table in const [
        smsTable,
        banksTable,
        transactionsTable,
        billsTable,
        metaTable,
        modelStatsTable,
        heartbeatTable,
        pairingRejectionsTable,
        categoriesTable,
      ]) {
        // Dropping a table also drops its indexes.
        await db.execute('DROP TABLE IF EXISTS $table');
      }
      await createSchema(db, newVersion);
      await writeMetaInt(db, featurePopupPendingKey, 1);
      // Load-bearing, not a stylistic early exit: falling through would ALTER
      // a needs_llm column that createSchema just created.
      return;
    }

    if (oldVersion < 6) {
      // Purely additive; existing rows take the default.
      await db.execute(
        'ALTER TABLE $smsTable '
        'ADD COLUMN needs_llm INTEGER NOT NULL DEFAULT 0',
      );
    }

    if (oldVersion < 7) {
      // Additive. Existing rows get no verdict and are never counted.
      await db.execute('ALTER TABLE $smsTable ADD COLUMN local_verdict TEXT');
      await _createModelStatsTable(db);
    }

    if (oldVersion < 8) {
      // Additive: a new, empty table.
      await _createHeartbeatTable(db);
    }

    if (oldVersion < 9) {
      // Additive: a new, empty table.
      await _createPairingRejectionsTable(db);
    }

    if (oldVersion < 10) {
      // Additive; existing bills start matcher-managed.
      await db.execute(
        'ALTER TABLE $billsTable '
        'ADD COLUMN status_overridden INTEGER NOT NULL DEFAULT 0',
      );
    }

    if (oldVersion >= 8 && oldVersion < 11) {
      // Additive; existing heartbeat_days rows get no group (null).
      // Devices upgrading from < 8 create the table fresh in the v8 step
      // (already with the llm_group column), so the ALTER must not run twice.
      await db.execute('ALTER TABLE $heartbeatTable ADD COLUMN llm_group TEXT');
    }

    if (oldVersion < 12) {
      // Additive; existing transactions start uncategorized and note-less.
      await db.execute(
        'ALTER TABLE $transactionsTable ADD COLUMN category_id INTEGER',
      );
      await db.execute('ALTER TABLE $transactionsTable ADD COLUMN note TEXT');
      await _createCategoriesTable(db);
      await writeMetaInt(db, featurePopupPendingKey, 1);
    }

    // Guarded on >= 12: devices below 12 create the table fresh, already with
    // the icon column, in the v12 step.
    if (oldVersion >= 12 && oldVersion < 13) {
      // Additive; existing categories take the fallback, then the defaults
      // get their catalogue icons.
      await db.execute(
        'ALTER TABLE $categoriesTable '
        "ADD COLUMN icon TEXT NOT NULL DEFAULT '$kFallbackCategoryIcon'",
      );
      await backfillDefaultCategoryIcons(db);
    }

    // Runs for every older version: devices below 12 already got all the
    // defaults from the create step, and the name check skips them.
    if (oldVersion < 14) {
      await _addMissingDefaults(db, _v14Defaults);
      // Only the two new names: a deliberate fallback icon on an older
      // default must survive.
      await backfillDefaultCategoryIcons(db, defaults: _v14Defaults);
    }

    if (oldVersion < 15) {
      // Existing categorised rows stay user-owned (0): nothing was auto-set.
      await db.execute(
        'ALTER TABLE $transactionsTable '
        'ADD COLUMN category_auto INTEGER NOT NULL DEFAULT 0',
      );
      await _createCategoryRulesTable(db);
    }

    if (oldVersion < 16) {
      await _createCategoryBlocksTable(db);
    }
  }
}
