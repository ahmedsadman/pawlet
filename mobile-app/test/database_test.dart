import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/data/app_meta.dart';
import 'package:pawlet/data/database.dart';
import 'package:pawlet/theme/category_palette.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/db_test_helpers.dart';

Future<Set<String>> _indexNames(Database db, [String table = 'banks']) async {
  final rows = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type='index' AND tbl_name=?",
    [table],
  );
  return rows.map((r) => r['name'] as String).toSet();
}

Future<Set<String>> _columnNames(Database db, String table) async {
  final rows = await db.rawQuery('PRAGMA table_info($table)');
  return rows.map((r) => r['name'] as String).toSet();
}

/// Full column definitions, not just names, so a hand-written migration that
/// drifts from [AppDatabase.createSchema] on a type, a NOT NULL or a default is
/// caught instead of passing a names-only comparison.
Future<List<Map<String, Object?>>> _columnSpecs(
  Database db,
  String table,
) async {
  final rows = await db.rawQuery('PRAGMA table_info($table)');
  return rows
      .map(
        (r) => {
          'name': r['name'],
          'type': r['type'],
          'notnull': r['notnull'],
          'dflt_value': r['dflt_value'],
          'pk': r['pk'],
        },
      )
      .toList();
}

/// Index name -> its CREATE statement, so a same-named index rebuilt over
/// different columns is caught rather than passing a names-only comparison.
///
/// Whitespace is collapsed because the frozen v5 fixture writes its index DDL
/// on one line while createSchema uses multi-line blocks; SQL whitespace is
/// insignificant here, so normalizing it compares structure rather than layout.
///
/// Indexes SQLite creates for itself (a PRIMARY KEY or UNIQUE constraint in the
/// table body, e.g. `app_meta.key`) carry a null `sql`. They are still worth
/// comparing by name — losing one means the constraint went with it — so they
/// are kept under a marker rather than dropped.
Future<Map<String, String>> _indexDdl(Database db, String table) async {
  final rows = await db.rawQuery(
    "SELECT name, sql FROM sqlite_master WHERE type='index' AND tbl_name=?",
    [table],
  );
  return {
    for (final r in rows)
      r['name'] as String:
          (r['sql'] as String?)?.replaceAll(RegExp(r'\s+'), ' ').trim() ??
          '<implicit>',
  };
}

Future<Set<String>> _tableNames(Database db) async {
  final rows = await db.rawQuery(
    "SELECT name FROM sqlite_master WHERE type='table'",
  );
  return rows.map((r) => r['name'] as String).toSet();
}

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  test('a schema bump needs a migration branch and a parity test', () {
    // Deliberately brittle. onUpgrade falls through to a silent no-op for any
    // version pair it has no branch for, so a bump that forgets its branch
    // ships a database the app queries with the wrong schema and no failing
    // test. Update this only together with the branch and its parity test.
    expect(AppDatabase.version, 16);
  });

  test('schema creates all tables', () async {
    final db = await openTestDb();
    final rows = await db.rawQuery(
      "SELECT name FROM sqlite_master WHERE type='table'",
    );
    final tables = rows.map((r) => r['name'] as String).toSet();
    expect(
      tables,
      containsAll(['sms_records', 'banks', 'transactions', 'bills']),
    );
    await db.close();
  });

  test('sms_records enforces the dedupe unique index', () async {
    final db = await openTestDb();
    await insertSms(db, sender: 'A', content: 'x', ts: 1);
    // Same (sender, timestamp, content) must be rejected.
    await expectLater(
      insertSms(db, sender: 'A', content: 'x', ts: 1),
      throwsA(isA<Exception>()),
    );
    await db.close();
  });

  group('banks partial unique indexes (v2)', () {
    test(
      'fresh schema carries the two partial indexes, not idx_banks_name',
      () async {
        final db = await openTestDb();
        final names = await _indexNames(db);
        expect(names, containsAll(['idx_banks_deposit', 'idx_banks_credit']));
        expect(names, isNot(contains('idx_banks_name')));
        await db.close();
      },
    );

    test(
      'one deposit per bank name, but many cards under the same name',
      () async {
        final db = await openTestDb();
        await insertBank(db, name: 'EBL', accountType: 'deposit');
        // A deposit + two credit cards (distinct digits) all coexist under 'EBL'.
        await insertBank(
          db,
          name: 'EBL',
          accountType: 'credit',
          cardDigits: '4238|3241',
        );
        await insertBank(
          db,
          name: 'EBL',
          accountType: 'credit',
          cardDigits: '5100|9999',
        );
        expect((await db.query('banks')).length, 3);

        // A second EBL deposit is rejected by idx_banks_deposit.
        await expectLater(
          insertBank(db, name: 'EBL', accountType: 'deposit'),
          throwsA(isA<Exception>()),
        );
        // A duplicate card (same name + digits) is rejected by idx_banks_credit.
        await expectLater(
          insertBank(
            db,
            name: 'EBL',
            accountType: 'credit',
            cardDigits: '4238|3241',
          ),
          throwsA(isA<Exception>()),
        );
        await db.close();
      },
    );
  });

  group('sms_records retention schema (v3)', () {
    test('fresh schema carries the reason columns', () async {
      final db = await openTestDb();
      final cols = await _columnNames(db, 'sms_records');
      expect(cols, containsAll(['ignore_reason', 'failure_reason']));
      await db.close();
    });

    test('fresh schema creates app_meta', () async {
      final db = await openTestDb();
      expect(await _tableNames(db), contains('app_meta'));
      // Its PK/value shape lets pruneIfDue upsert an integer timestamp.
      await db.insert('app_meta', {'key': 'last_prune_at', 'value': 42});
      final rows = await db.query(
        'app_meta',
        where: 'key = ?',
        whereArgs: ['last_prune_at'],
      );
      expect(rows.single['value'], 42);
      await db.close();
    });

    test('fresh schema carries the two operational indexes', () async {
      final db = await openTestDb();
      final names = await _indexNames(db, 'sms_records');
      expect(
        names,
        containsAll(['idx_sms_status_updated', 'idx_sms_status_next']),
      );
      await db.close();
    });
  });

  group('sms_records parse_source schema (v4)', () {
    test('fresh schema carries the parse_source column', () async {
      final db = await openTestDb();
      final cols = await _columnNames(db, 'sms_records');
      expect(cols, contains('parse_source'));
      await db.close();
    });
  });

  group('transactions manual-entry schema', () {
    test('fresh schema allows a null message_id', () async {
      final db = await openTestDb();
      final bank = await insertBank(db, name: 'City', accountType: 'deposit');
      final id = await db.insert('transactions', {
        'message_id': null,
        'bank_id': bank,
        'normalized_amount': '10.00',
        'normalized_currency': 'BDT',
        'type': 'expense',
        'date': 1,
        'created_at': 1,
      });
      expect(id, greaterThan(0));
      final row = (await db.query(
        'transactions',
        where: 'id = ?',
        whereArgs: [id],
      )).single;
      expect(row['message_id'], isNull);
      await db.close();
    });
  });

  group('destructive onUpgrade (unmigrated version jumps)', () {
    test(
      'a pre-release version drops old tables and rebuilds the current schema',
      () async {
        // Simulate an old install: a legacy transactions table with a NOT NULL
        // message_id and a stray row. onUpgrade must wipe and rebuild.
        final db = await databaseFactory.openDatabase(
          inMemoryDatabasePath,
          options: OpenDatabaseOptions(singleInstance: false),
        );
        await db.execute('''
        CREATE TABLE transactions (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          message_id INTEGER NOT NULL,
          normalized_amount TEXT NOT NULL,
          normalized_currency TEXT NOT NULL,
          type TEXT NOT NULL,
          date INTEGER NOT NULL,
          created_at INTEGER NOT NULL
        )
      ''');
        await db.insert('transactions', {
          'message_id': 42,
          'normalized_amount': '99.00',
          'normalized_currency': 'BDT',
          'type': 'income',
          'date': 5,
          'created_at': 5,
        });

        await AppDatabase.onUpgrade(db, 1, 6);

        // Rebuilt from scratch: old row is gone, all current tables exist.
        final tables = await _tableNames(db);
        expect(
          tables,
          containsAll([
            'sms_records',
            'banks',
            'transactions',
            'bills',
            'app_meta',
          ]),
        );
        expect((await db.query('transactions')).isEmpty, isTrue);

        // The rebuilt schema allows a null message_id.
        final id = await db.insert('transactions', {
          'message_id': null,
          'normalized_amount': '1.00',
          'normalized_currency': 'BDT',
          'type': 'expense',
          'date': 6,
          'created_at': 6,
        });
        expect(id, greaterThan(0));
        await db.close();
      },
    );
  });

  // The complete v5 shape, frozen here because createSchema now describes
  // v6: an upgrade test needs the schema it is upgrading FROM. Every table
  // is reproduced, not just the one v6 alters — the parity check below is
  // only as wide as this fixture, and a future migration that forgets to
  // touch `banks`/`transactions`/`bills`/`app_meta` has to have something to
  // drift away from.
  Future<Database> openV5() async {
    final db = await databaseFactory.openDatabase(
      inMemoryDatabasePath,
      options: OpenDatabaseOptions(singleInstance: false),
    );
    // The only table whose v5 shape differs from v6: no needs_llm.
    await db.execute('''
        CREATE TABLE sms_records (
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
          parse_source TEXT
        )
      ''');
    await db.execute(
      'CREATE UNIQUE INDEX idx_sms_unique '
      'ON sms_records (sender, timestamp, content)',
    );
    await db.execute(
      'CREATE INDEX idx_sms_status_updated ON sms_records (status, updated_at)',
    );
    await db.execute(
      'CREATE INDEX idx_sms_status_next ON sms_records (status, next_attempt_at)',
    );

    await db.execute('''
        CREATE TABLE app_meta (
          key TEXT PRIMARY KEY,
          value INTEGER NOT NULL
        )
      ''');

    await db.execute('''
        CREATE TABLE banks (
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
    await db.execute(
      "CREATE UNIQUE INDEX idx_banks_deposit ON banks (name) "
      "WHERE account_type = 'deposit'",
    );
    await db.execute(
      "CREATE UNIQUE INDEX idx_banks_credit ON banks (name, card_digits) "
      "WHERE account_type = 'credit'",
    );

    await db.execute('''
        CREATE TABLE transactions (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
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
          created_at INTEGER NOT NULL
        )
      ''');
    await db.execute(
      'CREATE UNIQUE INDEX idx_tx_message ON transactions (message_id)',
    );
    await db.execute('CREATE INDEX idx_tx_date ON transactions (date)');

    await db.execute('''
        CREATE TABLE bills (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          message_id INTEGER NOT NULL,
          bank_id INTEGER,
          normalized_total_due TEXT NOT NULL,
          normalized_currency TEXT NOT NULL,
          original_amount TEXT,
          original_currency TEXT,
          statement_period INTEGER,
          paid_at INTEGER,
          created_at INTEGER NOT NULL
        )
      ''');
    await db.execute(
      'CREATE UNIQUE INDEX idx_bill_message ON bills (message_id)',
    );
    await db.execute(
      'CREATE INDEX idx_bill_bank_period ON bills (bank_id, statement_period)',
    );
    return db;
  }

  // v8 is v5 plus needs_llm, local_verdict, model_stats and heartbeat_days.
  // Built by hand rather than through onUpgrade, which now runs the v9 step
  // as well.
  Future<Database> openV8() async {
    final db = await openV5();
    await db.execute(
      'ALTER TABLE sms_records '
      'ADD COLUMN needs_llm INTEGER NOT NULL DEFAULT 0',
    );
    await db.execute('ALTER TABLE sms_records ADD COLUMN local_verdict TEXT');
    await db.execute('''
      CREATE TABLE model_stats (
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
    await db.execute('''
      CREATE TABLE heartbeat_days (
        day TEXT PRIMARY KEY,
        app_version_code INTEGER NOT NULL,
        opened INTEGER NOT NULL DEFAULT 0,
        alive INTEGER NOT NULL DEFAULT 0,
        updated_at INTEGER NOT NULL,
        reported_at INTEGER
      )
    ''');
    return db;
  }

  // v9 is v8 plus pairing_rejections. Shared helper for v10/v11 upgrade tests.
  Future<Database> openV9() async {
    final db = await openV8();
    await db.execute('''
      CREATE TABLE pairing_rejections (
        tx_low INTEGER NOT NULL,
        tx_high INTEGER NOT NULL,
        expires_at INTEGER NOT NULL,
        PRIMARY KEY (tx_low, tx_high)
      )
    ''');
    await db.execute('''
      CREATE INDEX idx_pairing_rejections_expires
      ON pairing_rejections (expires_at)
    ''');
    return db;
  }

  group('needs_llm migration (v5 -> v6)', () {
    test('preserves messages and hand-configured accounts', () async {
      final db = await openV5();
      await db.insert('sms_records', {
        'sender': 'CHK',
        'content': 'debit 50',
        'timestamp': 1,
        'status': 'success',
        'updated_at': 1,
        'category': 'transaction',
      });
      await db.insert('banks', {
        'name': 'My Card',
        'account_type': 'credit',
        'card_digits': '4238|3241',
        'created_at': 1,
      });

      await AppDatabase.onUpgrade(db, 5, 6);

      final sms = (await db.query('sms_records')).single;
      expect(sms['sender'], 'CHK');
      expect(sms['category'], 'transaction');
      expect(sms['needs_llm'], 0); // backfilled by the column default
      final bank = (await db.query('banks')).single;
      expect(bank['name'], 'My Card');
      expect(bank['card_digits'], '4238|3241');
      await db.close();
    });

    test('lands on the same shape as a fresh v6 create', () async {
      // Every table, not just the altered one: onUpgrade silently no-ops for a
      // version pair it has no branch for, so a future migration that forgets
      // a branch leaves whichever table it meant to change behind. Checking
      // only sms_records would pass right through that.
      final migrated = await openV5();
      await AppDatabase.onUpgrade(migrated, 5, 6);
      final fresh = await openTestDb();

      for (final table in const [
        'sms_records',
        'banks',
        'transactions',
        'bills',
        'app_meta',
      ]) {
        expect(
          await _columnSpecs(migrated, table),
          await _columnSpecs(fresh, table),
          reason: 'columns of $table drifted from a fresh create',
        );
        expect(
          await _indexDdl(migrated, table),
          await _indexDdl(fresh, table),
          reason: 'indexes of $table drifted from a fresh create',
        );
      }
      await migrated.close();
      await fresh.close();
    });

    test('a version-skipping upgrade from v5 still preserves data', () async {
      // The trap this guard exists for: once _version moves past 6, a device
      // that skipped a release arrives as (5, 7) and must still migrate rather
      // than get wiped.
      final db = await openV5();
      await db.insert('banks', {
        'name': 'My Card',
        'account_type': 'credit',
        'card_digits': '4238|3241',
        'created_at': 1,
      });

      await AppDatabase.onUpgrade(db, 5, 7);

      expect((await db.query('banks')).single['name'], 'My Card');
      expect(await _columnNames(db, 'sms_records'), contains('needs_llm'));
      await db.close();
    });

    test('a pre-release version still rebuilds destructively', () async {
      final db = await openV5();
      await db.insert('sms_records', {
        'sender': 'OLD',
        'content': 'x',
        'timestamp': 1,
        'status': 'success',
        'updated_at': 1,
      });

      await AppDatabase.onUpgrade(db, 4, 6);

      expect(await db.query('sms_records'), isEmpty);
      expect(await _columnNames(db, 'sms_records'), contains('needs_llm'));
      await db.close();
    });
  });

  group('local model stats migration (v6 -> v7)', () {
    // v6 is v5 plus needs_llm. Built by hand from the frozen v5 fixture rather
    // than onUpgrade(5, 6), which now runs the v7 step as well.
    Future<Database> openV6() async {
      final db = await openV5();
      await db.execute(
        'ALTER TABLE sms_records '
        'ADD COLUMN needs_llm INTEGER NOT NULL DEFAULT 0',
      );
      return db;
    }

    test(
      'preserves messages and accounts, and old rows carry no verdict',
      () async {
        final db = await openV6();
        await db.insert('sms_records', {
          'sender': 'CHK',
          'content': 'debit 50',
          'timestamp': 1,
          'status': 'queued',
          'updated_at': 1,
          'needs_llm': 1,
        });
        await db.insert('banks', {
          'name': 'My Card',
          'account_type': 'credit',
          'card_digits': '4238|3241',
          'created_at': 1,
        });

        await AppDatabase.onUpgrade(db, 6, 7);

        final sms = (await db.query('sms_records')).single;
        expect(sms['needs_llm'], 1);
        // Legacy rows have no verdict, so they are never counted.
        expect(sms['local_verdict'], isNull);
        expect((await db.query('banks')).single['name'], 'My Card');
        expect(await db.query('model_stats'), isEmpty);
        await db.close();
      },
    );

    test('lands on the same shape as a fresh v7 create', () async {
      final migrated = await openV6();
      await AppDatabase.onUpgrade(migrated, 6, 7);
      final fresh = await openTestDb();

      for (final table in const [
        'sms_records',
        'banks',
        'transactions',
        'bills',
        'app_meta',
        'model_stats',
      ]) {
        expect(
          await _columnSpecs(migrated, table),
          await _columnSpecs(fresh, table),
          reason: 'columns of $table drifted from a fresh create',
        );
        expect(
          await _indexDdl(migrated, table),
          await _indexDdl(fresh, table),
          reason: 'indexes of $table drifted from a fresh create',
        );
      }
      await migrated.close();
      await fresh.close();
    });

    test('model_stats is keyed on (day, app_version_code)', () async {
      final db = await openTestDb();
      final row = {
        'day': '2026-10-10',
        'app_version_code': 21,
        'updated_at': 1,
      };
      await db.insert('model_stats', row);
      await db.insert('model_stats', {...row, 'app_version_code': 22});
      await expectLater(
        db.insert('model_stats', row),
        throwsA(isA<Exception>()),
      );

      final stored = (await db.query(
        'model_stats',
        where: 'app_version_code = ?',
        whereArgs: [21],
      )).single;
      expect(
        [stored['accepted'], stored['declined'], stored['unavailable']],
        [0, 0, 0],
      );
      expect(stored['reported_at'], isNull);
      await db.close();
    });
  });

  group('heartbeat log migration (v7 -> v8)', () {
    // v7 is v6 plus local_verdict and model_stats. Built by hand rather than
    // through onUpgrade(6, 7), which now runs the v8 step as well.
    Future<Database> openV7() async {
      final db = await openV5();
      await db.execute(
        'ALTER TABLE sms_records '
        'ADD COLUMN needs_llm INTEGER NOT NULL DEFAULT 0',
      );
      await db.execute('ALTER TABLE sms_records ADD COLUMN local_verdict TEXT');
      await db.execute('''
        CREATE TABLE model_stats (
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
      return db;
    }

    test('preserves messages, accounts and model stats', () async {
      final db = await openV7();
      await db.insert('sms_records', {
        'sender': 'CHK',
        'content': 'debit 50',
        'timestamp': 1,
        'status': 'queued',
        'updated_at': 1,
      });
      await db.insert('banks', {
        'name': 'My Card',
        'account_type': 'credit',
        'created_at': 1,
      });
      await db.insert('model_stats', {
        'day': '2026-10-10',
        'app_version_code': 25,
        'updated_at': 1,
      });

      await AppDatabase.onUpgrade(db, 7, 8);

      expect((await db.query('sms_records')).single['content'], 'debit 50');
      expect((await db.query('banks')).single['name'], 'My Card');
      expect((await db.query('model_stats')).single['app_version_code'], 25);
      expect(await db.query('heartbeat_days'), isEmpty);
      await db.close();
    });

    test('lands on the same shape as a fresh v8 create', () async {
      final migrated = await openV7();
      await AppDatabase.onUpgrade(migrated, 7, 8);
      final fresh = await openTestDb();

      for (final table in const [
        'sms_records',
        'banks',
        'transactions',
        'bills',
        'app_meta',
        'model_stats',
        'heartbeat_days',
      ]) {
        expect(
          await _columnSpecs(migrated, table),
          await _columnSpecs(fresh, table),
          reason: 'columns of $table drifted from a fresh create',
        );
        expect(
          await _indexDdl(migrated, table),
          await _indexDdl(fresh, table),
          reason: 'indexes of $table drifted from a fresh create',
        );
      }
      await migrated.close();
      await fresh.close();
    });

    test('heartbeat_days is keyed on day', () async {
      final db = await openTestDb();
      final row = {
        'day': '2026-10-13',
        'app_version_code': 28,
        'updated_at': 1,
      };
      await db.insert('heartbeat_days', row);
      await expectLater(
        db.insert('heartbeat_days', {...row, 'app_version_code': 29}),
        throwsA(isA<Exception>()),
      );
      final stored = (await db.query('heartbeat_days')).single;
      expect([stored['opened'], stored['alive']], [0, 0]);
      expect(stored['reported_at'], isNull);
      await db.close();
    });

    test(
      'a version-skipping upgrade from v5 to v8 still preserves data',
      () async {
        // A device that skipped v6 and v7 arrives as (5, 8) and must still
        // migrate rather than get wiped.
        final db = await openV5();
        await db.insert('banks', {
          'name': 'My Card',
          'account_type': 'credit',
          'card_digits': '4238|3241',
          'created_at': 1,
        });

        await AppDatabase.onUpgrade(db, 5, 8);

        expect((await db.query('banks')).single['name'], 'My Card');
        // v6 added needs_llm column
        expect(await _columnNames(db, 'sms_records'), contains('needs_llm'));
        // v7 added local_verdict column and model_stats table
        expect(
          await _columnNames(db, 'sms_records'),
          contains('local_verdict'),
        );
        expect(await _tableNames(db), contains('model_stats'));
        // v8 added heartbeat_days table
        expect(await _tableNames(db), contains('heartbeat_days'));
        await db.close();
      },
    );
  });

  group('pairing rejections migration (v8 -> v9)', () {
    test('preserves messages, accounts and transactions', () async {
      final db = await openV8();
      await db.insert('sms_records', {
        'sender': 'CHK',
        'content': 'debit 50',
        'timestamp': 1,
        'status': 'queued',
        'updated_at': 1,
      });
      await db.insert('banks', {
        'name': 'My Card',
        'account_type': 'credit',
        'created_at': 1,
      });
      await db.insert('transactions', {
        'message_id': 1,
        'normalized_amount': '50.00',
        'normalized_currency': 'BDT',
        'type': 'expense',
        'date': 1,
        'created_at': 1,
      });

      await AppDatabase.onUpgrade(db, 8, 9);

      expect((await db.query('sms_records')).single['content'], 'debit 50');
      expect((await db.query('banks')).single['name'], 'My Card');
      expect((await db.query('transactions')).single['type'], 'expense');
      expect(await db.query('pairing_rejections'), isEmpty);
      await db.close();
    });

    test('lands on the same shape as a fresh v9 create', () async {
      final migrated = await openV8();
      await AppDatabase.onUpgrade(migrated, 8, 9);
      final fresh = await openTestDb();

      for (final table in const [
        'sms_records',
        'banks',
        'transactions',
        'bills',
        'app_meta',
        'model_stats',
        'heartbeat_days',
        'pairing_rejections',
      ]) {
        expect(
          await _columnSpecs(migrated, table),
          await _columnSpecs(fresh, table),
          reason: 'columns of $table drifted from a fresh create',
        );
        expect(
          await _indexDdl(migrated, table),
          await _indexDdl(fresh, table),
          reason: 'indexes of $table drifted from a fresh create',
        );
      }
      await migrated.close();
      await fresh.close();
    });

    test('pairing_rejections is keyed on the id pair', () async {
      final db = await openTestDb();
      final row = {'tx_low': 1, 'tx_high': 2, 'expires_at': 10};
      await db.insert('pairing_rejections', row);
      await expectLater(
        db.insert('pairing_rejections', {...row, 'expires_at': 20}),
        throwsA(isA<Exception>()),
      );
      await db.insert('pairing_rejections', {...row, 'tx_high': 3});
      expect(await db.query('pairing_rejections'), hasLength(2));
      await db.close();
    });

    test(
      'a version-skipping upgrade from v5 to v9 still preserves data',
      () async {
        final db = await openV5();
        await db.insert('banks', {
          'name': 'My Card',
          'account_type': 'credit',
          'card_digits': '4238|3241',
          'created_at': 1,
        });

        await AppDatabase.onUpgrade(db, 5, 9);

        expect((await db.query('banks')).single['name'], 'My Card');
        expect(await _tableNames(db), contains('heartbeat_days'));
        expect(await _tableNames(db), contains('pairing_rejections'));
        await db.close();
      },
    );
  });

  group('bill status override migration (v9 -> v10)', () {
    test('preserves bills, which start matcher-managed', () async {
      final db = await openV9();
      await db.insert('sms_records', {
        'sender': 'EBL',
        'content': 'bill 8020',
        'timestamp': 1,
        'status': 'success',
        'updated_at': 1,
      });
      await db.insert('bills', {
        'message_id': 1,
        'normalized_total_due': '8020',
        'normalized_currency': 'BDT',
        'paid_at': 5,
        'created_at': 1,
      });

      await AppDatabase.onUpgrade(db, 9, 10);

      final bill = (await db.query('bills')).single;
      expect(bill['paid_at'], 5);
      expect(bill['status_overridden'], 0);
      await db.close();
    });

    test('lands on the same shape as a fresh v10 create', () async {
      final migrated = await openV9();
      await AppDatabase.onUpgrade(migrated, 9, 10);
      final fresh = await openTestDb();

      for (final table in const [
        'sms_records',
        'banks',
        'transactions',
        'bills',
        'app_meta',
        'model_stats',
        'heartbeat_days',
        'pairing_rejections',
      ]) {
        expect(
          await _columnSpecs(migrated, table),
          await _columnSpecs(fresh, table),
          reason: 'columns of $table drifted from a fresh create',
        );
        expect(
          await _indexDdl(migrated, table),
          await _indexDdl(fresh, table),
          reason: 'indexes of $table drifted from a fresh create',
        );
      }
      await migrated.close();
      await fresh.close();
    });

    test(
      'a version-skipping upgrade from v5 to v10 still preserves data',
      () async {
        final db = await openV5();
        await db.insert('banks', {
          'name': 'My Card',
          'account_type': 'credit',
          'card_digits': '4238|3241',
          'created_at': 1,
        });

        await AppDatabase.onUpgrade(db, 5, 10);

        expect((await db.query('banks')).single['name'], 'My Card');
        expect(await _columnNames(db, 'bills'), contains('status_overridden'));
        await db.close();
      },
    );
  });

  // v10 is v9 plus bills.status_overridden. Built by hand rather than through
  // onUpgrade, which now runs the later steps as well.
  Future<Database> openV10() async {
    final db = await openV9();
    await db.execute(
      'ALTER TABLE bills '
      'ADD COLUMN status_overridden INTEGER NOT NULL DEFAULT 0',
    );
    return db;
  }

  group('heartbeat LLM group migration (v10 -> v11)', () {
    test('preserves heartbeat_days rows and adds llm_group', () async {
      final db = await openV10();
      await db.insert('heartbeat_days', {
        'day': '2026-10-20',
        'app_version_code': 30,
        'opened': 1,
        'alive': 1,
        'updated_at': 1000,
      });
      await db.insert('heartbeat_days', {
        'day': '2026-10-21',
        'app_version_code': 30,
        'opened': 0,
        'alive': 1,
        'updated_at': 2000,
      });

      await AppDatabase.onUpgrade(db, 10, 11);

      final rows = await db.query('heartbeat_days', orderBy: 'day');
      expect(rows, hasLength(2));
      expect(rows[0]['day'], '2026-10-20');
      expect(rows[0]['opened'], 1);
      expect(rows[0]['llm_group'], isNull);
      expect(rows[1]['day'], '2026-10-21');
      expect(rows[1]['llm_group'], isNull);
      await db.close();
    });

    test('lands on the same shape as a fresh v11 create', () async {
      final migrated = await openV10();
      await AppDatabase.onUpgrade(migrated, 10, 11);
      final fresh = await openTestDb();

      for (final table in const [
        'sms_records',
        'banks',
        'transactions',
        'bills',
        'app_meta',
        'model_stats',
        'heartbeat_days',
        'pairing_rejections',
      ]) {
        expect(
          await _columnSpecs(migrated, table),
          await _columnSpecs(fresh, table),
          reason: 'columns of $table drifted from a fresh create',
        );
        expect(
          await _indexDdl(migrated, table),
          await _indexDdl(fresh, table),
          reason: 'indexes of $table drifted from a fresh create',
        );
      }
      await migrated.close();
      await fresh.close();
    });

    test(
      'a version-skipping upgrade from v5 to v11 still preserves data',
      () async {
        final db = await openV5();
        await db.insert('banks', {
          'name': 'My Card',
          'account_type': 'credit',
          'card_digits': '4238|3241',
          'created_at': 1,
        });

        await AppDatabase.onUpgrade(db, 5, 11);

        expect((await db.query('banks')).single['name'], 'My Card');
        expect(await _tableNames(db), contains('heartbeat_days'));
        // v8 added heartbeat_days, v11 adds llm_group to it
        expect(await _columnNames(db, 'heartbeat_days'), contains('llm_group'));
        await db.close();
      },
    );
  });

  // v11 is v10 plus heartbeat_days.llm_group. Built by hand rather than
  // through onUpgrade, which now runs the later steps as well.
  Future<Database> openV11() async {
    final db = await openV10();
    await db.execute('ALTER TABLE heartbeat_days ADD COLUMN llm_group TEXT');
    return db;
  }

  // Note: onUpgrade is cumulative, so upgrades here also run later steps and
  // assert the final (v14) result.
  group('expense categories migration (v11 -> v12)', () {
    test('fresh schema seeds eight defaults in order', () async {
      final db = await openTestDb();
      final rows = await db.query('categories', orderBy: 'sort_order');
      expect(rows.map((r) => r['name']), kDefaultCategories.map((c) => c.$1));
      expect(rows.map((r) => r['color']), kDefaultCategories.map((c) => c.$2));
      await db.close();
    });

    test('fresh schema does not set the feature popup flag', () async {
      final db = await openTestDb();
      expect(await readMetaInt(db, 'feature_popup_pending'), isNull);
      await db.close();
    });

    test('preserves transactions, adds null category_id and note, seeds '
        'defaults, sets popup flag', () async {
      final db = await openV11();
      await db.insert('transactions', {
        'message_id': null,
        'normalized_amount': '5.00',
        'normalized_currency': 'BDT',
        'type': 'expense',
        'date': 7,
        'created_at': 7,
      });

      await AppDatabase.onUpgrade(db, 11, 12);

      final tx = (await db.query('transactions')).single;
      expect(tx['normalized_amount'], '5.00');
      expect(tx['category_id'], isNull);
      expect(tx['note'], isNull);
      expect(await db.query('categories'), hasLength(8));
      expect(await readMetaInt(db, 'feature_popup_pending'), 1);
      await db.close();
    });

    test('lands on the same shape as a fresh v12 create', () async {
      final migrated = await openV11();
      await AppDatabase.onUpgrade(migrated, 11, 12);
      final fresh = await openTestDb();

      for (final table in const [
        'sms_records',
        'banks',
        'transactions',
        'bills',
        'app_meta',
        'model_stats',
        'heartbeat_days',
        'pairing_rejections',
        'categories',
      ]) {
        expect(
          await _columnSpecs(migrated, table),
          await _columnSpecs(fresh, table),
          reason: 'columns of $table drifted from a fresh create',
        );
        expect(
          await _indexDdl(migrated, table),
          await _indexDdl(fresh, table),
          reason: 'indexes of $table drifted from a fresh create',
        );
      }
      await migrated.close();
      await fresh.close();
    });

    test('category names are unique ignoring case', () async {
      final db = await openTestDb();
      await expectLater(
        db.insert('categories', {
          'name': 'grocery',
          'color': 1,
          'sort_order': 9,
          'created_at': 1,
        }),
        throwsA(isA<Exception>()),
      );
      await db.close();
    });

    test('a version-skipping upgrade from v5 to v12 seeds categories and sets '
        'the flag', () async {
      final db = await openV5();
      await AppDatabase.onUpgrade(db, 5, 12);

      expect(await db.query('categories'), hasLength(8));
      expect(await readMetaInt(db, 'feature_popup_pending'), 1);
      expect(await _columnNames(db, 'transactions'), contains('category_id'));
      await db.close();
    });

    test('a pre-release (<5) rebuild sets the popup flag', () async {
      final db = await databaseFactory.openDatabase(
        inMemoryDatabasePath,
        options: OpenDatabaseOptions(singleInstance: false),
      );
      await db.execute('''
        CREATE TABLE transactions (
          id INTEGER PRIMARY KEY AUTOINCREMENT,
          message_id INTEGER NOT NULL,
          normalized_amount TEXT NOT NULL,
          normalized_currency TEXT NOT NULL,
          type TEXT NOT NULL,
          date INTEGER NOT NULL,
          created_at INTEGER NOT NULL
        )
      ''');

      await AppDatabase.onUpgrade(db, 4, 12);

      expect(await readMetaInt(db, 'feature_popup_pending'), 1);
      expect(await db.query('categories'), hasLength(8));
      await db.close();
    });
  });

  // v12 is v11 plus transactions.category_id/note and the icon-less
  // categories table with the six defaults.
  // The six defaults of v12/v13, frozen: kDefaultCategories has since grown.
  const v13Defaults = <(String, int, String)>[
    ('Grocery', 0xFFA6DA95, 'shopping_cart'),
    ('Bills & Fees', 0xFFF5A97F, 'receipt_long'),
    ('Transportation', 0xFF8AADF4, 'directions_car'),
    ('Entertainment', 0xFFC6A0F6, 'movie'),
    ('Health', 0xFF8BD5CA, 'local_hospital'),
    ('Donation', 0xFFF5BDE6, 'volunteer_activism'),
  ];

  Future<Database> openV12() async {
    final db = await openV11();
    await db.execute('ALTER TABLE transactions ADD COLUMN category_id INTEGER');
    await db.execute('ALTER TABLE transactions ADD COLUMN note TEXT');
    await db.execute('''
      CREATE TABLE categories (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        name TEXT NOT NULL,
        color INTEGER NOT NULL,
        sort_order INTEGER NOT NULL,
        created_at INTEGER NOT NULL
      )
    ''');
    await db.execute('''
      CREATE UNIQUE INDEX idx_categories_name
      ON categories (name COLLATE NOCASE)
    ''');
    for (var i = 0; i < v13Defaults.length; i++) {
      await db.insert('categories', {
        'name': v13Defaults[i].$1,
        'color': v13Defaults[i].$2,
        'sort_order': i,
        'created_at': 0,
      });
    }
    return db;
  }

  // Note: upgrades here also run the v14 step, so assertions are cumulative.
  group('category icons migration (v12 -> v13)', () {
    final defaultIcons = v13Defaults.map((c) => c.$3).toList();

    Future<List<Object?>> iconsOf(Database db) async => (await db.query(
      'categories',
      orderBy: 'sort_order, id',
    )).map((r) => r['icon']).toList();

    test('fresh schema seeds default icons in order', () async {
      final db = await openTestDb();
      expect(await iconsOf(db), kDefaultCategories.map((c) => c.$3).toList());
      await db.close();
    });

    test('preserves categories and sets default icons', () async {
      final db = await openV12();
      final tour = await db.insert('categories', {
        'name': 'Tour',
        'color': 77,
        'sort_order': 6,
        'created_at': 5,
      });
      final before = await db.query('categories', orderBy: 'id');

      await AppDatabase.onUpgrade(db, 12, 13);

      final after = await db.query('categories', orderBy: 'id');
      expect(await iconsOf(db), [
        ...defaultIcons,
        'category',
        'restaurant',
        'shopping_bag',
      ]);
      expect(after[before.length - 1]['id'], tour);
      for (var i = 0; i < before.length; i++) {
        for (final col in const ['id', 'name', 'color', 'sort_order']) {
          expect(after[i][col], before[i][col]);
        }
      }
      await db.close();
    });

    test('a renamed default keeps the fallback icon', () async {
      final db = await openV12();
      await db.update('categories', {
        'name': 'Groceries',
      }, where: "name = 'Grocery'");

      await AppDatabase.onUpgrade(db, 12, 13);

      final row = (await db.query(
        'categories',
        where: "name = 'Groceries'",
      )).single;
      expect(row['icon'], 'category');
      await db.close();
    });

    test('lands on the same shape as a fresh v13 create', () async {
      final migrated = await openV12();
      await AppDatabase.onUpgrade(migrated, 12, 13);
      final fresh = await openTestDb();

      expect(await _tableNames(migrated), await _tableNames(fresh));
      for (final table in const [
        'sms_records',
        'banks',
        'transactions',
        'bills',
        'app_meta',
        'model_stats',
        'heartbeat_days',
        'pairing_rejections',
        'categories',
      ]) {
        expect(
          await _columnSpecs(migrated, table),
          await _columnSpecs(fresh, table),
          reason: 'columns of $table drifted from a fresh create',
        );
        expect(
          await _indexDdl(migrated, table),
          await _indexDdl(fresh, table),
          reason: 'indexes of $table drifted from a fresh create',
        );
      }
      await migrated.close();
      await fresh.close();
    });

    test('a version-skipping upgrade from v11 to v13 seeds icons', () async {
      final db = await openV11();
      await AppDatabase.onUpgrade(db, 11, 13);
      expect(await iconsOf(db), kDefaultCategories.map((c) => c.$3).toList());
      await db.close();
    });

    test('a version-skipping upgrade from v5 to v13 seeds icons', () async {
      final db = await openV5();
      await AppDatabase.onUpgrade(db, 5, 13);
      expect(await iconsOf(db), kDefaultCategories.map((c) => c.$3).toList());
      await db.close();
    });
  });

  // v13 is v12 plus categories.icon with the six original icons set.
  Future<Database> openV13() async {
    final db = await openV12();
    await db.execute(
      "ALTER TABLE categories ADD COLUMN icon TEXT NOT NULL DEFAULT 'category'",
    );
    for (final (name, _, icon) in v13Defaults) {
      await db.update(
        'categories',
        {'icon': icon},
        where: 'name = ?',
        whereArgs: [name],
      );
    }
    return db;
  }

  group('new default categories migration (v13 -> v14)', () {
    Future<List<Map<String, Object?>>> rows(Database db) =>
        db.query('categories', orderBy: 'sort_order, id');

    test('fresh schema seeds eight defaults in order', () async {
      final db = await openTestDb();
      final got = await rows(db);
      expect(got.map((r) => r['name']), kDefaultCategories.map((c) => c.$1));
      expect(got.map((r) => r['icon']), kDefaultCategories.map((c) => c.$3));
      expect(got, hasLength(8));
      await db.close();
    });

    test(
      "adds Restaurants and Shopping at the end of the user's order",
      () async {
        final db = await openV13();
        await db.insert('categories', {
          'name': 'Tour',
          'color': 77,
          'sort_order': 6,
          'created_at': 5,
        });
        final before = await rows(db);

        await AppDatabase.onUpgrade(db, 13, 14);

        final after = await rows(db);
        expect(after, hasLength(9));
        for (var i = 0; i < before.length; i++) {
          expect(after[i], before[i]);
        }
        expect(after[7]['name'], 'Restaurants');
        expect(after[7]['sort_order'], 7);
        expect(after[7]['color'], 0xFFF0C6C6);
        expect(after[7]['icon'], 'restaurant');
        expect(after[7]['created_at'], 0);
        expect(after[8]['name'], 'Shopping');
        expect(after[8]['sort_order'], 8);
        expect(after[8]['color'], 0xFFEED49F);
        expect(after[8]['icon'], 'shopping_bag');
        await db.close();
      },
    );

    test('skips a name the user already has, ignoring case, and gives it '
        'its icon', () async {
      final db = await openV13();
      await db.insert('categories', {
        'name': 'restaurants',
        'color': 4242,
        'sort_order': 6,
        'created_at': 5,
      });

      await AppDatabase.onUpgrade(db, 13, 14);

      final got = await rows(db);
      final r = got.where(
        (c) => (c['name'] as String).toLowerCase() == 'restaurants',
      );
      expect(r, hasLength(1));
      expect(r.single['name'], 'restaurants');
      expect(r.single['icon'], 'restaurant');
      expect(r.single['color'], 4242);
      expect(got.where((c) => c['name'] == 'Shopping'), hasLength(1));
      expect(got, hasLength(8));
      await db.close();
    });

    test('leaves a deliberately chosen fallback icon alone but fills a '
        "user's own restaurants", () async {
      final db = await openV13();
      await db.update('categories', {
        'icon': 'category',
      }, where: "name = 'Grocery'");
      await db.insert('categories', {
        'name': 'restaurants',
        'color': 1,
        'sort_order': 6,
        'created_at': 5,
        'icon': 'category',
      });

      await AppDatabase.onUpgrade(db, 13, 14);

      final got = {for (final r in await rows(db)) r['name']: r['icon']};
      expect(got['Grocery'], 'category');
      expect(got['restaurants'], 'restaurant');
      await db.close();
    });

    test('v14 adds only Restaurants and Shopping', () async {
      final db = await openV13();
      await db.update('categories', {
        'name': 'Groceries',
      }, where: "name = 'Grocery'");

      await AppDatabase.onUpgrade(db, 13, 14);

      final names = (await rows(db)).map((r) => r['name']).toList();
      expect(names, isNot(contains('Grocery')));
      expect(names, contains('Groceries'));
      expect(names, hasLength(8));
      await db.close();
    });

    test('lands on the same shape as a fresh v14 create', () async {
      final migrated = await openV13();
      await AppDatabase.onUpgrade(migrated, 13, 14);
      final fresh = await openTestDb();

      expect(await _tableNames(migrated), await _tableNames(fresh));
      for (final table in const [
        'sms_records',
        'banks',
        'transactions',
        'bills',
        'app_meta',
        'model_stats',
        'heartbeat_days',
        'pairing_rejections',
        'categories',
      ]) {
        expect(
          await _columnSpecs(migrated, table),
          await _columnSpecs(fresh, table),
          reason: 'columns of $table drifted from a fresh create',
        );
        expect(
          await _indexDdl(migrated, table),
          await _indexDdl(fresh, table),
          reason: 'indexes of $table drifted from a fresh create',
        );
      }
      final m = await rows(migrated);
      expect(m.map((r) => r['name']).toSet(), {
        for (final d in kDefaultCategories) d.$1,
      });
      await migrated.close();
      await fresh.close();
    });

    for (final from in [5, 11, 12]) {
      test('version-skipping upgrade from v$from to v14 ends with 8 '
          'categories and no duplicates', () async {
        final db = await (from == 5
            ? openV5()
            : from == 11
            ? openV11()
            : openV12());
        await AppDatabase.onUpgrade(db, from, 14);

        final names = (await db.query(
          'categories',
        )).map((r) => (r['name'] as String).toLowerCase()).toList();
        expect(names, hasLength(8));
        expect(names.toSet(), hasLength(8));
        await db.close();
      });
    }
  });

  // v14 is v13 plus the Restaurants and Shopping defaults, inserted by hand
  // because onUpgrade is cumulative.
  Future<Database> openV14() async {
    final db = await openV13();
    final next =
        ((await db.rawQuery(
              'SELECT MAX(sort_order) AS m FROM categories',
            )).first['m']
            as int) +
        1;
    await db.insert('categories', {
      'name': 'Restaurants',
      'color': 0xFFF0C6C6,
      'icon': 'restaurant',
      'sort_order': next,
      'created_at': 0,
    });
    await db.insert('categories', {
      'name': 'Shopping',
      'color': 0xFFEED49F,
      'icon': 'shopping_bag',
      'sort_order': next + 1,
      'created_at': 0,
    });
    return db;
  }

  group('category learning migration (v14 -> v15)', () {
    test('fresh schema has category_auto defaulting to 0 and an empty '
        'category_rules', () async {
      final db = await openTestDb();
      final id = await db.insert('transactions', {
        'normalized_amount': '10',
        'normalized_currency': 'BDT',
        'type': 'debit',
        'date': 1,
        'created_at': 1,
      });
      final row = (await db.query(
        'transactions',
        where: 'id = ?',
        whereArgs: [id],
      )).single;
      expect(row['category_auto'], 0);
      expect(await _tableNames(db), contains('category_rules'));
      expect(await db.query('category_rules'), isEmpty);
      await db.close();
    });

    test('preserves categorised transactions, which stay user-owned', () async {
      final db = await openV14();
      // Raw insert: insertTx writes category_auto, which a v14 db lacks.
      final id = await db.insert('transactions', {
        'normalized_amount': '10',
        'normalized_currency': 'BDT',
        'type': 'debit',
        'date': 1,
        'created_at': 1,
        'category_id': 3,
      });

      await AppDatabase.onUpgrade(db, 14, 15);

      final row = (await db.query(
        'transactions',
        where: 'id = ?',
        whereArgs: [id],
      )).single;
      expect(row['category_id'], 3);
      expect(row['category_auto'], 0);
      expect(await db.query('category_rules'), isEmpty);
      expect(
        await readMetaInt(db, AppDatabase.categoryLearningVersionKey),
        isNull,
      );
      await db.close();
    });

    test('lands on the same shape as a fresh v15 create', () async {
      final migrated = await openV14();
      await AppDatabase.onUpgrade(migrated, 14, 15);
      final fresh = await openTestDb();

      final tables = await _tableNames(fresh);
      expect(await _tableNames(migrated), tables);
      for (final table in tables.where((t) => !t.startsWith('sqlite_'))) {
        expect(
          await _columnSpecs(migrated, table),
          await _columnSpecs(fresh, table),
          reason: 'columns of $table drifted from a fresh create',
        );
        expect(
          await _indexDdl(migrated, table),
          await _indexDdl(fresh, table),
          reason: 'indexes of $table drifted from a fresh create',
        );
      }
      await migrated.close();
      await fresh.close();
    });
  });

  // v15 is v14 plus the v15 step applied by hand because onUpgrade is
  // cumulative.
  Future<Database> openV15() async {
    final db = await openV14();
    await db.execute(
      'ALTER TABLE transactions '
      'ADD COLUMN category_auto INTEGER NOT NULL DEFAULT 0',
    );
    await db.execute('''
      CREATE TABLE category_rules (
        key TEXT PRIMARY KEY,
        category_id INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )
    ''');
    return db;
  }

  group('category blocks migration (v15 -> v16)', () {
    test('guards the schema version', () {
      expect(AppDatabase.version, 16);
    });

    test('preserves rules and transactions', () async {
      final db = await openV15();
      final id = await insertTx(
        db,
        messageId: null,
        amount: '10',
        type: 'debit',
        date: DateTime.fromMillisecondsSinceEpoch(1),
        categoryId: 3,
        categoryAuto: true,
      );
      await db.insert('category_rules', {
        'key': 'k',
        'category_id': 3,
        'updated_at': 7,
      });

      await AppDatabase.onUpgrade(db, 15, 16);

      final row = await txRow(db, id);
      expect(row['category_id'], 3);
      expect(row['category_auto'], 1);
      expect(await db.query('category_rules'), hasLength(1));
      expect(await db.query('category_blocks'), isEmpty);
      await db.close();
    });

    test('lands on the same shape as a fresh v16 create', () async {
      final migrated = await openV15();
      await AppDatabase.onUpgrade(migrated, 15, 16);
      final fresh = await openTestDb();

      final tables = await _tableNames(fresh);
      expect(tables, contains('category_blocks'));
      expect(await _tableNames(migrated), tables);
      for (final table in tables.where((t) => !t.startsWith('sqlite_'))) {
        expect(
          await _columnSpecs(migrated, table),
          await _columnSpecs(fresh, table),
          reason: 'columns of $table drifted from a fresh create',
        );
        expect(
          await _indexDdl(migrated, table),
          await _indexDdl(fresh, table),
          reason: 'indexes of $table drifted from a fresh create',
        );
      }
      await migrated.close();
      await fresh.close();
    });
  });
}
