import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/data/app_meta.dart';
import 'package:pawlet/data/category_blocks.dart';
import 'package:pawlet/data/category_rules.dart';
import 'package:pawlet/data/database.dart';
import 'package:pawlet/data/settings_repository.dart';
import 'package:pawlet/services/backup_service.dart';
import 'package:pawlet/services/categorization/category_key.dart';
import 'package:pawlet/theme/category_palette.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'support/db_test_helpers.dart';

void main() {
  setUpAll(() {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
  });

  Future<SettingsRepository> settings([
    Map<String, Object> seed = const {},
  ]) async {
    SharedPreferences.setMockInitialValues(seed);
    return SettingsRepository(await SharedPreferences.getInstance());
  }

  test('exports and restores all tables, preserving ids (replace)', () async {
    final src = await openTestDb();
    final msgId = await insertSms(src, sender: 'BRAC', content: 'hi', ts: 100);
    final bankId = await insertBank(src, name: 'BRAC Bank', createdAt: 1);
    await insertTx(
      src,
      messageId: msgId,
      bankId: bankId,
      amount: '10.00',
      type: 'expense',
      date: DateTime(2026, 1, 1),
    );
    await insertBill(src, messageId: msgId, bankId: bankId, totalDue: '5.00');

    final settingsRepo = await settings();
    final json = await BackupService(
      db: src,
      settings: settingsRepo,
    ).exportJson(nowMs: 123);

    // Destination pre-seeded with junk that restore must wipe.
    final dst = await openTestDb();
    await insertSms(dst, sender: 'JUNK', ts: 999);
    await BackupService(db: dst, settings: settingsRepo).importJson(json);

    for (final table in const [
      AppDatabase.smsTable,
      AppDatabase.banksTable,
      AppDatabase.transactionsTable,
      AppDatabase.billsTable,
    ]) {
      final want = await src.query(table, orderBy: 'id');
      final got = await dst.query(table, orderBy: 'id');
      expect(got, want, reason: 'table $table should round-trip exactly');
    }

    await src.close();
    await dst.close();
  });

  test('restore replaces settings with the backup snapshot', () async {
    final prefs = await settings({
      'tx_sort': 'amount',
      'tx_type_hint_seen': true,
    });
    final db = await openTestDb();
    final json = await BackupService(db: db, settings: prefs).exportJson();

    await prefs.setTxSort('date'); // mutate after the snapshot
    await prefs.setTxTypeHintSeen(false);

    await BackupService(db: db, settings: prefs).importJson(json);
    expect(prefs.txSort, 'amount');
    expect(prefs.txTypeHintSeen, isTrue);

    await db.close();
  });

  test('a restore clears the last inbox scan time', () async {
    final prefs = await settings({'last_inbox_scan_at': 1765800000000});
    final db = await openTestDb();
    final json = await BackupService(db: db, settings: prefs).exportJson();

    await BackupService(db: db, settings: prefs).importJson(json);
    expect(prefs.lastInboxScanAt, isNull);

    await db.close();
  });

  test('rejects an unknown backup version', () async {
    final db = await openTestDb();
    final svc = BackupService(db: db, settings: await settings());
    final bad = jsonEncode({'pawlet_backup_version': 999, 'database': {}});
    expect(() => svc.importJson(bad), throwsA(isA<BackupFormatException>()));
    await db.close();
  });

  test('rejects malformed JSON', () async {
    final db = await openTestDb();
    final svc = BackupService(db: db, settings: await settings());
    expect(
      () => svc.importJson('not json {'),
      throwsA(isA<BackupFormatException>()),
    );
    await db.close();
  });

  test('rejects a valid-version backup missing a table', () async {
    final db = await openTestDb();
    final svc = BackupService(db: db, settings: await settings());
    // Correct version but the `database` section omits the required tables.
    final bad = jsonEncode({
      'pawlet_backup_version': 1,
      'database': {AppDatabase.smsTable: <Object?>[]},
    });
    expect(() => svc.importJson(bad), throwsA(isA<BackupFormatException>()));
    await db.close();
  });

  test(
    'a failing learning pass does not fail the restore or skip settings',
    () async {
      final prefs = await settings({'tx_sort': 'amount'});
      final db = await openTestDb();
      // Makes the learning pass fail when it records its marker.
      await db.execute(
        'CREATE TRIGGER fail_marker BEFORE INSERT ON ${AppDatabase.metaTable} '
        "BEGIN SELECT RAISE(ABORT, 'busy'); END",
      );
      final json = jsonEncode({
        'pawlet_backup_version': 1,
        'database': {
          AppDatabase.smsTable: <Object?>[],
          AppDatabase.banksTable: <Object?>[],
          AppDatabase.transactionsTable: <Object?>[],
          AppDatabase.billsTable: <Object?>[],
        },
      });

      await BackupService(db: db, settings: prefs).importJson(json);

      expect(prefs.txSort, isNull);
      await db.close();
    },
  );

  test('clears settings when the backup omits the settings section', () async {
    final prefs = await settings({
      'tx_sort': 'amount',
      'tx_type_hint_seen': true,
    });
    final db = await openTestDb();
    // Well-formed DB payload (all four tables empty) but no `settings` key.
    final json = jsonEncode({
      'pawlet_backup_version': 1,
      'database': {
        AppDatabase.smsTable: <Object?>[],
        AppDatabase.banksTable: <Object?>[],
        AppDatabase.transactionsTable: <Object?>[],
        AppDatabase.billsTable: <Object?>[],
      },
    });

    await BackupService(db: db, settings: prefs).importJson(json);
    // Absent settings section => managed keys reset to their defaults (replace).
    expect(prefs.txSort, isNull);
    expect(prefs.txTypeHintSeen, isFalse);

    await db.close();
  });

  test('round-trips pairing rejections', () async {
    final src = await openTestDb();
    await src.insert('pairing_rejections', {
      'tx_low': 1,
      'tx_high': 2,
      'expires_at': 99,
    });
    final settingsRepo = await settings();
    final json = await BackupService(
      db: src,
      settings: settingsRepo,
    ).exportJson(nowMs: 1);

    final dst = await openTestDb();
    await BackupService(db: dst, settings: settingsRepo).importJson(json);

    expect(await dst.query('pairing_rejections'), [
      {'tx_low': 1, 'tx_high': 2, 'expires_at': 99},
    ]);
  });

  test(
    'restores a backup without pairing rejections and clears local ones',
    () async {
      final src = await openTestDb();
      final settingsRepo = await settings();
      final exported = await BackupService(
        db: src,
        settings: settingsRepo,
      ).exportJson(nowMs: 1);
      // An export from before the table existed.
      final root = jsonDecode(exported) as Map<String, dynamic>;
      (root['database'] as Map<String, dynamic>).remove('pairing_rejections');

      final dst = await openTestDb();
      // Left over on the device; would point at unrelated restored ids.
      await dst.insert('pairing_rejections', {
        'tx_low': 7,
        'tx_high': 8,
        'expires_at': 99,
      });
      await BackupService(
        db: dst,
        settings: settingsRepo,
      ).importJson(jsonEncode(root));

      expect(await dst.query('pairing_rejections'), isEmpty);
    },
  );

  test('rejects a pairing rejections section that is not a list', () async {
    final src = await openTestDb();
    final settingsRepo = await settings();
    final exported = await BackupService(
      db: src,
      settings: settingsRepo,
    ).exportJson(nowMs: 1);
    final root = jsonDecode(exported) as Map<String, dynamic>;
    (root['database'] as Map<String, dynamic>)['pairing_rejections'] = 'oops';

    final dst = await openTestDb();
    await expectLater(
      BackupService(
        db: dst,
        settings: settingsRepo,
      ).importJson(jsonEncode(root)),
      throwsA(isA<BackupFormatException>()),
    );
  });

  test('a backup from before status_overridden restores it as 0', () async {
    final src = await openTestDb();
    final msgId = await insertSms(src, sender: 'EBL', ts: 100);
    await insertBill(src, messageId: msgId, totalDue: '5.00');
    final settingsRepo = await settings();
    final root =
        jsonDecode(
              await BackupService(db: src, settings: settingsRepo).exportJson(),
            )
            as Map<String, Object?>;
    // Simulate a pre-v10 export: drop the column from every bill row.
    final bills = ((root['database'] as Map)['bills'] as List)
        .cast<Map<String, Object?>>();
    for (final row in bills) {
      row.remove('status_overridden');
    }

    final dst = await openTestDb();
    await BackupService(
      db: dst,
      settings: settingsRepo,
    ).importJson(jsonEncode(root));

    expect((await dst.query('bills')).single['status_overridden'], 0);
    await src.close();
    await dst.close();
  });

  test('round-trips a user-overridden bill', () async {
    final src = await openTestDb();
    final msgId = await insertSms(src, sender: 'EBL', ts: 100);
    await insertBill(
      src,
      messageId: msgId,
      totalDue: '5.00',
      statusOverridden: true,
    );
    final settingsRepo = await settings();
    final json = await BackupService(
      db: src,
      settings: settingsRepo,
    ).exportJson();

    final dst = await openTestDb();
    await BackupService(db: dst, settings: settingsRepo).importJson(json);

    expect((await dst.query('bills')).single['status_overridden'], 1);
    await src.close();
    await dst.close();
  });

  group('categories', () {
    Future<Map<String, Object?>> exported(
      Database db,
      SettingsRepository s,
    ) async {
      return jsonDecode(await BackupService(db: db, settings: s).exportJson())
          as Map<String, Object?>;
    }

    test('export includes categories', () async {
      final db = await openTestDb();
      final root = await exported(db, await settings());
      final cats = (root['database'] as Map)[AppDatabase.categoriesTable];
      expect(cats, isA<List>());
      expect(cats, hasLength(8));
      await db.close();
    });

    test('export includes category icons', () async {
      final db = await openTestDb();
      final root = await exported(db, await settings());
      final cats =
          (root['database'] as Map)[AppDatabase.categoriesTable] as List;
      for (final c in cats) {
        expect((c as Map).containsKey('icon'), isTrue);
      }
      await db.close();
    });

    test('restoring a pre-icon backup gives defaults their icons', () async {
      final src = await openTestDb();
      final prefs = await settings();
      final root = await exported(src, prefs);
      final cats =
          (root['database'] as Map)[AppDatabase.categoriesTable] as List;
      for (final c in cats) {
        (c as Map).remove('icon');
      }
      cats.add({
        'id': 999,
        'name': 'Tour',
        'color': 1,
        'sort_order': 99,
        'created_at': 1,
      });

      final dst = await openTestDb();
      await BackupService(
        db: dst,
        settings: prefs,
      ).importJson(jsonEncode(root));

      final got = {
        for (final r in await dst.query(AppDatabase.categoriesTable))
          (r['name'] as String).toLowerCase(): r['icon'],
      };
      for (final (name, _, icon) in kDefaultCategories) {
        expect(got[name.toLowerCase()], icon, reason: name);
      }
      expect(got['tour'], 'category');
      await src.close();
      await dst.close();
    });

    test('restoring a backup with icons keeps them verbatim', () async {
      final src = await openTestDb();
      await src.update(
        AppDatabase.categoriesTable,
        {'icon': 'category'},
        where: 'name = ?',
        whereArgs: ['Grocery'],
      );
      final prefs = await settings();
      final json = await BackupService(db: src, settings: prefs).exportJson();

      final dst = await openTestDb();
      await BackupService(db: dst, settings: prefs).importJson(json);

      final rows = await dst.query(
        AppDatabase.categoriesTable,
        where: 'name = ?',
        whereArgs: ['Grocery'],
      );
      expect(rows.single['icon'], 'category');
      await src.close();
      await dst.close();
    });

    test('restore replaces categories when the backup has them', () async {
      final src = await openTestDb();
      await src.delete(AppDatabase.categoriesTable);
      await src.insert(AppDatabase.categoriesTable, {
        'id': 50,
        'name': 'Pets',
        'color': 1,
        'sort_order': 0,
        'created_at': 1,
      });
      final prefs = await settings();
      final json = await BackupService(db: src, settings: prefs).exportJson();

      final dst = await openTestDb();
      await BackupService(db: dst, settings: prefs).importJson(json);

      final got = await dst.query(AppDatabase.categoriesTable);
      expect(got, await src.query(AppDatabase.categoriesTable));
      expect(got.single['name'], 'Pets');
      await src.close();
      await dst.close();
    });

    test(
      'restore keeps current categories when the backup predates them',
      () async {
        final src = await openTestDb();
        final prefs = await settings();
        final root = await exported(src, prefs);
        (root['database'] as Map).remove(AppDatabase.categoriesTable);

        final dst = await openTestDb();
        final before = await dst.query(AppDatabase.categoriesTable);
        await BackupService(
          db: dst,
          settings: prefs,
        ).importJson(jsonEncode(root));

        expect(await dst.query(AppDatabase.categoriesTable), before);
        await src.close();
        await dst.close();
      },
    );

    test('restore nulls dangling category references', () async {
      final src = await openTestDb();
      final msgId = await insertSms(src, sender: 'X', ts: 1);
      final okCat =
          (await src.query(AppDatabase.categoriesTable)).first['id'] as int;
      await insertTx(
        src,
        messageId: msgId,
        amount: '1.00',
        type: 'expense',
        date: DateTime(2026, 1, 1),
        categoryId: 999,
      );
      final msgId2 = await insertSms(src, sender: 'Y', ts: 2);
      await insertTx(
        src,
        messageId: msgId2,
        amount: '2.00',
        type: 'expense',
        date: DateTime(2026, 1, 2),
        categoryId: okCat,
      );
      final prefs = await settings();
      final json = await BackupService(db: src, settings: prefs).exportJson();

      final dst = await openTestDb();
      await BackupService(db: dst, settings: prefs).importJson(json);

      final rows = await dst.query(
        AppDatabase.transactionsTable,
        orderBy: 'id',
      );
      expect(rows[0]['category_id'], isNull);
      expect(rows[1]['category_id'], okCat);
      await src.close();
      await dst.close();
    });

    test(
      'old backup without category_id/note columns restores with nulls',
      () async {
        final src = await openTestDb();
        final msgId = await insertSms(src, sender: 'X', ts: 1);
        await insertTx(
          src,
          messageId: msgId,
          amount: '1.00',
          type: 'expense',
          date: DateTime(2026, 1, 1),
          categoryId: 1,
          note: 'hello',
        );
        final prefs = await settings();
        final root = await exported(src, prefs);
        final db = root['database'] as Map;
        db.remove(AppDatabase.categoriesTable);
        for (final row in db[AppDatabase.transactionsTable] as List) {
          (row as Map).remove('category_id');
          row.remove('note');
        }

        final dst = await openTestDb();
        await BackupService(
          db: dst,
          settings: prefs,
        ).importJson(jsonEncode(root));

        final row = (await dst.query(AppDatabase.transactionsTable)).single;
        expect(row['category_id'], isNull);
        expect(row['note'], isNull);
        await src.close();
        await dst.close();
      },
    );
  });

  group('category rules', () {
    Future<BackupService> svc(Database db) async =>
        BackupService(db: db, settings: await settings());

    Future<Map<String, Object?>> exported(Database db) async =>
        jsonDecode(await (await svc(db)).exportJson()) as Map<String, Object?>;

    Future<void> restore(Database db, Map<String, Object?> root) async =>
        (await svc(db)).importJson(jsonEncode(root));

    test('exports category_rules and the key version', () async {
      final db = await openTestDb();
      final cat = (await categoryIds(db)).first;
      await CategoryRules(db).upsert('k', cat, nowMs: 5);

      final root = await exported(db);
      expect(root['category_key_version'], kCategoryKeyVersion);
      final rules = (root['database'] as Map)[AppDatabase.categoryRulesTable];
      expect(rules, [
        {'key': 'k', 'category_id': cat, 'updated_at': 5},
      ]);
      await db.close();
    });

    test('restores rules from a backup with the same key version', () async {
      final src = await openTestDb();
      final cat = (await categoryIds(src)).first;
      await CategoryRules(src).upsert('k', cat, nowMs: 5);
      final root = await exported(src);

      await src.delete(AppDatabase.categoryRulesTable);
      await restore(src, root);

      expect(await CategoryRules(src).lookup('k'), cat);
      await src.close();
    });

    test('drops restored rules whose category is missing', () async {
      final src = await openTestDb();
      final cat = (await categoryIds(src)).first;
      await CategoryRules(src).upsert('ok', cat, nowMs: 5);
      await CategoryRules(src).upsert('gone', 9999, nowMs: 5);
      final root = await exported(src);

      await src.delete(AppDatabase.categoryRulesTable);
      await restore(src, root);

      expect(await CategoryRules(src).lookup('ok'), cat);
      expect(await CategoryRules(src).lookup('gone'), isNull);
      await src.close();
    });

    Future<(Database, int, String, Map<String, Object?>)>
    staleDbAndOldBackup() async {
      final src = await openTestDb();
      final cat = (await categoryIds(src)).first;
      const content = 'Purchase BDT 10.00 at SHOP';
      final msg = await insertSms(src, sender: 'B', content: content, ts: 1);
      await insertTx(
        src,
        messageId: msg,
        amount: '10.00',
        type: 'expense',
        date: DateTime(2026, 1, 1),
        categoryId: cat,
      );
      final root = await exported(src);
      root.remove('category_key_version');
      (root['database'] as Map).remove(AppDatabase.categoryRulesTable);
      await src.close();

      final dst = await openTestDb();
      await CategoryRules(dst).upsert('stale', cat, nowMs: 1);
      await writeMetaInt(
        dst,
        AppDatabase.categoryLearningVersionKey,
        kCategoryKeyVersion,
      );
      addTearDown(dst.close);
      return (dst, cat, categoryKey(content)!, root);
    }

    test('a backup without rules clears current rules and rebuilds them '
        'from restored transactions', () async {
      final (dst, cat, key, oldRoot) = await staleDbAndOldBackup();
      await restore(dst, oldRoot);

      final rules = CategoryRules(dst);
      expect(await rules.lookup('stale'), isNull);
      expect(await rules.lookup(key), cat);
      expect(
        await readMetaInt(dst, AppDatabase.categoryLearningVersionKey),
        kCategoryKeyVersion,
      );
    });

    test('a backup with an older key version is treated as having no '
        'rules', () async {
      final (dst, cat, key, oldRoot) = await staleDbAndOldBackup();
      oldRoot['category_key_version'] = kCategoryKeyVersion - 1;
      (oldRoot['database'] as Map)[AppDatabase.categoryRulesTable] = [
        {'key': 'old', 'category_id': cat, 'updated_at': 1},
      ];
      await restore(dst, oldRoot);

      final rules = CategoryRules(dst);
      expect(await rules.lookup('old'), isNull);
      expect(await rules.lookup('stale'), isNull);
      expect(await rules.lookup(key), cat);
    });

    test('restored orphaned categories also clear category_auto', () async {
      final src = await openTestDb();
      final msg = await insertSms(src, sender: 'X', ts: 1);
      await insertTx(
        src,
        messageId: msg,
        amount: '1.00',
        type: 'expense',
        date: DateTime(2026, 1, 1),
        categoryId: 999,
        categoryAuto: true,
      );
      final root = await exported(src);

      final dst = await openTestDb();
      await restore(dst, root);

      final row = (await dst.query(AppDatabase.transactionsTable)).single;
      expect(row['category_id'], isNull);
      expect(row['category_auto'], 0);
      await src.close();
      await dst.close();
    });

    test('an old backup without category_auto restores rows as 0', () async {
      final src = await openTestDb();
      final msg = await insertSms(src, sender: 'X', ts: 1);
      await insertTx(
        src,
        messageId: msg,
        amount: '1.00',
        type: 'expense',
        date: DateTime(2026, 1, 1),
        categoryId: (await categoryIds(src)).first,
        categoryAuto: true,
      );
      final root = await exported(src);
      for (final row
          in (root['database'] as Map)[AppDatabase.transactionsTable] as List) {
        (row as Map).remove('category_auto');
      }

      final dst = await openTestDb();
      await restore(dst, root);

      final row = (await dst.query(AppDatabase.transactionsTable)).single;
      expect(row['category_auto'], 0);
      await src.close();
      await dst.close();
    });
  });

  group('category blocks', () {
    const content = 'Purchase BDT 10.00 at SHOP';

    Future<BackupService> svc(Database db) async =>
        BackupService(db: db, settings: await settings());

    Future<Map<String, Object?>> exported(Database db) async =>
        jsonDecode(await (await svc(db)).exportJson()) as Map<String, Object?>;

    Future<void> restore(Database db, Map<String, Object?> root) async =>
        (await svc(db)).importJson(jsonEncode(root));

    BlockedTemplate block(String key, {String text = content, int at = 5}) =>
        BlockedTemplate(
          key: key,
          sender: 'B',
          content: text,
          messageDate: DateTime.fromMillisecondsSinceEpoch(at),
          createdAt: DateTime.fromMillisecondsSinceEpoch(at),
        );

    test('exports category_blocks', () async {
      final db = await openTestDb();
      await CategoryBlocks(db).add(block('k'));

      final root = await exported(db);
      expect((root['database'] as Map)[AppDatabase.categoryBlocksTable], [
        {
          'key': 'k',
          'sender': 'B',
          'content': content,
          'message_date': 5,
          'created_at': 5,
        },
      ]);
      await db.close();
    });

    test('restores blocks from a backup that has them, replacing current '
        'ones', () async {
      final src = await openTestDb();
      await CategoryBlocks(src).add(block(categoryKey(content)!));
      final root = await exported(src);

      final dst = await openTestDb();
      await CategoryBlocks(dst).add(block('current', text: 'other'));
      await restore(dst, root);

      final keys = [for (final b in await CategoryBlocks(dst).list()) b.key];
      expect(keys, [categoryKey(content)]);
      await src.close();
      await dst.close();
    });

    test('re-keys restored blocks when the key version differs', () async {
      final src = await openTestDb();
      await CategoryBlocks(src).add(block('legacy-key'));
      final root = await exported(src);
      root['category_key_version'] = kCategoryKeyVersion - 1;

      final dst = await openTestDb();
      await restore(dst, root);

      final blocks = await CategoryBlocks(dst).list();
      expect([for (final b in blocks) b.key], [categoryKey(content)]);
      await src.close();
      await dst.close();
    });

    test('an older backup without blocks keeps the current blocks', () async {
      final src = await openTestDb();
      final root = await exported(src);
      (root['database'] as Map).remove(AppDatabase.categoryBlocksTable);

      final dst = await openTestDb();
      await CategoryBlocks(dst).add(block(categoryKey(content)!));
      await restore(dst, root);

      expect(
        [for (final b in await CategoryBlocks(dst).list()) b.key],
        [categoryKey(content)],
      );
      await src.close();
      await dst.close();
    });

    test('restore leaves no rule for a blocked key', () async {
      final src = await openTestDb();
      final cat = (await categoryIds(src)).first;
      await CategoryRules(src).upsert('K', cat, nowMs: 5);
      final root = await exported(src);
      (root['database'] as Map)[AppDatabase.categoryBlocksTable] = [
        {
          'key': 'K',
          'sender': 'B',
          'content': content,
          'message_date': 5,
          'created_at': 5,
        },
      ];

      final dst = await openTestDb();
      await restore(dst, root);

      expect(await CategoryRules(dst).lookup('K'), isNull);
      expect(
        await dst.query(AppDatabase.categoryRulesTable, where: "key = 'K'"),
        isEmpty,
      );
      await src.close();
      await dst.close();
    });

    test(
      'an older backup without blocks drops a rule for a blocked key',
      () async {
        final key = categoryKey(content)!;
        final src = await openTestDb();
        final cat = (await categoryIds(src)).first;
        await CategoryRules(src).upsert(key, cat, nowMs: 5);
        final root = await exported(src);
        (root['database'] as Map).remove(AppDatabase.categoryBlocksTable);

        final dst = await openTestDb();
        await CategoryBlocks(dst).add(block(key));
        await restore(dst, root);

        expect(
          await dst.query(
            AppDatabase.categoryRulesTable,
            where: 'key = ?',
            whereArgs: [key],
          ),
          isEmpty,
        );
        expect(
          [for (final b in await CategoryBlocks(dst).list()) b.key],
          [key],
        );
        await src.close();
        await dst.close();
      },
    );

    test(
      'invalid category_blocks fails validation before any change',
      () async {
        final src = await openTestDb();
        final root = await exported(src);
        final dst = await openTestDb();
        await insertSms(dst, sender: 'KEEP', ts: 1);

        for (final bad in <Object?>[
          'nope',
          [
            {'key': 'k'},
          ],
          [1],
          [
            {
              'key': 'k',
              'sender': 'B',
              'content': content,
              'message_date': 1 << 62,
              'created_at': 5,
            },
          ],
        ]) {
          (root['database'] as Map)[AppDatabase.categoryBlocksTable] = bad;
          await expectLater(
            restore(dst, root),
            throwsA(isA<BackupFormatException>()),
          );
        }
        expect(await dst.query(AppDatabase.smsTable), hasLength(1));
        await src.close();
        await dst.close();
      },
    );
  });
}
