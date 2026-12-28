import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/data/settings_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  Future<SettingsRepository> repo([Map<String, Object> seed = const {}]) async {
    SharedPreferences.setMockInitialValues(seed);
    return SettingsRepository(await SharedPreferences.getInstance());
  }

  test('txTypeHintSeen defaults false and persists', () async {
    final r = await repo();
    expect(r.txTypeHintSeen, isFalse);
    await r.setTxTypeHintSeen(true);
    expect(r.txTypeHintSeen, isTrue);
  });

  test(
    'historyHintSeen defaults false and persists under the v2 key',
    () async {
      final r = await repo();
      expect(r.historyHintSeen, isFalse);
      await r.setHistoryHintSeen(true);
      expect(r.historyHintSeen, isTrue);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getBool('history_hint_seen_v2'), isTrue);
    },
  );

  test('dismissing the old History hint does not count as seen', () async {
    final r = await repo({'history_hint_seen': true});
    expect(r.historyHintSeen, isFalse);
  });

  test('exportAll includes the v2 History hint flag once set', () async {
    final r = await repo({'history_hint_seen_v2': true});
    expect(r.exportAll()['history_hint_seen_v2'], true);
  });

  test('exportAll captures only set keys', () async {
    final r = await repo({'tx_type_hint_seen': true});
    final snap = r.exportAll();
    expect(snap['tx_type_hint_seen'], true);
    // history_hint_seen_v2 was never written, so it is absent from the snapshot.
    expect(snap.containsKey('history_hint_seen_v2'), isFalse);
  });

  test('importAll restores a snapshot', () async {
    final r = await repo({'tx_type_hint_seen': true, 'tx_sort': 'amount'});
    final snap = r.exportAll();
    await r.setTxTypeHintSeen(false);
    await r.setTxSort('date');
    await r.importAll(snap);
    expect(r.txTypeHintSeen, isTrue);
    expect(r.txSort, 'amount');
  });

  test('the retired hide_balance key is not backed up or restored', () async {
    final r = await repo({'hide_balance': true});
    expect(r.exportAll().containsKey('hide_balance'), isFalse);
    await r.importAll(const {'hide_balance': false});
    // Left untouched: importAll neither clears nor writes unmanaged keys.
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getBool('hide_balance'), isTrue);
  });

  test('importAll clears keys missing from the snapshot (replace)', () async {
    final r = await repo({'history_hint_seen_v2': true});
    await r.importAll(const {}); // empty snapshot
    expect(r.historyHintSeen, isFalse); // reset to its default
  });

  test('bulkImportOffered defaults false and persists', () async {
    final r = await repo();
    expect(r.bulkImportOffered, isFalse);
    await r.setBulkImportOffered(true);
    expect(r.bulkImportOffered, isTrue);
  });

  test('bulkImportOffered is install-local, not part of a backup', () async {
    final r = await repo();
    await r.setBulkImportOffered(true);
    expect(r.exportAll().containsKey('bulk_import_offered'), isFalse);

    // And a restore must not clear it either — it is not a managed key.
    await r.importAll(const {});
    expect(r.bulkImportOffered, isTrue);
  });

  test('lastInboxScanAt defaults null, persists, and clears', () async {
    final r = await repo();
    expect(r.lastInboxScanAt, isNull);
    final at = DateTime.fromMillisecondsSinceEpoch(1765800000000);
    await r.setLastInboxScanAt(at);
    expect(r.lastInboxScanAt, at);
    await r.clearLastInboxScanAt();
    expect(r.lastInboxScanAt, isNull);
  });

  test('lastInboxScanAt is install-local, not part of a backup', () async {
    final r = await repo();
    await r.setLastInboxScanAt(DateTime.fromMillisecondsSinceEpoch(1000));
    expect(r.exportAll().containsKey('last_inbox_scan_at'), isFalse);
  });

  group('llmEnabled', () {
    test('llmEnabled defaults to true', () async {
      final r = await repo();
      expect(r.llmEnabled, isTrue);
    });

    test('llmEnabled round-trips through exportAll/importAll', () async {
      // A user choice, not install state, so a backup carries it.
      final r = await repo();
      await r.setLlmEnabled(false);
      final snap = r.exportAll();
      expect(snap['llm_enabled'], false);

      await r.setLlmEnabled(true);
      await r.importAll(snap);
      expect(r.llmEnabled, isFalse);
    });

    test('importAll without llm_enabled resets it to true', () async {
      final r = await repo({'llm_enabled': false});
      await r.importAll(const {});
      expect(r.llmEnabled, isTrue);
    });
  });

  group('autoCategorizeEnabled', () {
    test('autoCategorizeEnabled defaults to on', () async {
      final r = await repo();
      expect(r.autoCategorizeEnabled, isTrue);
    });

    test('autoCategorizeEnabled round-trips through backup', () async {
      final r = await repo();
      await r.setAutoCategorizeEnabled(false);
      final snap = r.exportAll();
      expect(snap['auto_categorize_enabled'], false);

      await r.setAutoCategorizeEnabled(true);
      await r.importAll(snap);
      expect(r.autoCategorizeEnabled, isFalse);

      await r.importAll(const {});
      expect(r.autoCategorizeEnabled, isTrue);
    });
  });

  group('install-scoped LLM flags', () {
    test('both default to false', () async {
      SharedPreferences.setMockInitialValues({});
      final repo = SettingsRepository(await SharedPreferences.getInstance());
      expect(repo.installedFromPlay, isFalse);
      expect(repo.attestationIneligible, isFalse);
    });

    test('both round-trip', () async {
      SharedPreferences.setMockInitialValues({});
      final repo = SettingsRepository(await SharedPreferences.getInstance());
      await repo.setInstalledFromPlay(true);
      await repo.setAttestationIneligible(true);
      expect(repo.installedFromPlay, isTrue);
      expect(repo.attestationIneligible, isTrue);
    });

    test('neither is carried by a backup', () async {
      // Both describe THIS install's delivery channel and device, so restoring
      // a backup onto another phone must not import them.
      SharedPreferences.setMockInitialValues({});
      final repo = SettingsRepository(await SharedPreferences.getInstance());
      await repo.setInstalledFromPlay(true);
      await repo.setAttestationIneligible(true);
      expect(repo.exportAll().containsKey('installed_from_play'), isFalse);
      expect(repo.exportAll().containsKey('attestation_ineligible'), isFalse);
    });
  });

  group('attestation ineligibility expiry', () {
    final t0 = DateTime(2026, 10, 1, 12);

    Future<SettingsRepository> repo(Map<String, Object> init) async {
      SharedPreferences.setMockInitialValues(init);
      return SettingsRepository(await SharedPreferences.getInstance());
    }

    Map<String, Object> flagged({String? build}) => {
      'attestation_ineligible': true,
      'attestation_ineligible_since': t0.millisecondsSinceEpoch,
      'last_seen_build': ?build,
    };

    test('flagging records when it happened', () async {
      final r = await repo({});
      await r.setAttestationIneligible(true, now: t0);
      expect(r.attestationIneligibleSince, t0);
      await r.setAttestationIneligible(false);
      expect(r.attestationIneligibleSince, isNull);
    });

    test('the first launch records the build and keeps the flag', () async {
      final r = await repo(flagged());
      final cleared = await r.expireAttestationIneligible(
        build: '30',
        now: t0.add(const Duration(days: 1)),
      );
      expect(cleared, isFalse);
      expect(r.attestationIneligible, isTrue);
    });

    test('the same build within a week keeps the flag', () async {
      final r = await repo(flagged(build: '30'));
      final cleared = await r.expireAttestationIneligible(
        build: '30',
        now: t0.add(const Duration(days: 6)),
      );
      expect(cleared, isFalse);
      expect(r.attestationIneligible, isTrue);
    });

    test('an app update clears it', () async {
      final r = await repo(flagged(build: '30'));
      final cleared = await r.expireAttestationIneligible(
        build: '31',
        now: t0.add(const Duration(days: 1)),
      );
      expect(cleared, isTrue);
      expect(r.attestationIneligible, isFalse);
    });

    test('a week clears it', () async {
      final r = await repo(flagged(build: '30'));
      final cleared = await r.expireAttestationIneligible(
        build: '30',
        now: t0.add(const Duration(days: 7)),
      );
      expect(cleared, isTrue);
    });

    test('a flag with no timestamp is treated as expired', () async {
      final r = await repo({
        'attestation_ineligible': true,
        'last_seen_build': '30',
      });
      expect(await r.expireAttestationIneligible(build: '30', now: t0), isTrue);
    });
  });

  test(
    'updatePromptSnoozedUntil defaults null, persists, and stays out of backups',
    () async {
      final r = await repo();
      expect(r.updatePromptSnoozedUntil, isNull);

      final until = DateTime(2026, 10, 12, 9, 30);
      await r.setUpdatePromptSnoozedUntil(until);
      expect(r.updatePromptSnoozedUntil, until);

      // Install-scoped, like installedFromPlay: restoring a backup onto
      // another phone must not carry this phone's snooze across.
      expect(r.exportAll().containsKey('update_prompt_snoozed_until'), isFalse);
    },
  );

  test('billActionsHintSeen defaults false and persists', () async {
    final r = await repo();
    expect(r.billActionsHintSeen, isFalse);
    await r.setBillActionsHintSeen(true);
    expect(r.billActionsHintSeen, isTrue);
  });

  test('exportAll includes the bill hint flag once set', () async {
    final r = await repo({'bill_actions_hint_seen': true});
    expect(r.exportAll()['bill_actions_hint_seen'], true);
  });

  group('stats and manual-entry prefs', () {
    test('statsRange round-trips', () async {
      final r = await repo();
      expect(r.statsRange, isNull);
      await r.setStatsRange('last_30_days');
      expect(r.statsRange, 'last_30_days');
    });

    test('manualTransferDefault defaults false and round-trips', () async {
      final r = await repo();
      expect(r.manualTransferDefault, isFalse);
      await r.setManualTransferDefault(true);
      expect(r.manualTransferDefault, isTrue);
    });

    test('lastHomeVisitAt round-trips as int ms', () async {
      final r = await repo();
      expect(r.lastHomeVisitAt, isNull);
      final at = DateTime.fromMillisecondsSinceEpoch(1234567890);
      await r.setLastHomeVisitAt(at);
      expect(r.lastHomeVisitAt, at);
      final prefs = await SharedPreferences.getInstance();
      expect(prefs.getInt('last_home_visit_at'), 1234567890);
    });

    test('exportAll includes stats_range and manual_transfer_default but not '
        'last_home_visit_at', () async {
      final r = await repo();
      await r.setStatsRange('this_month');
      await r.setManualTransferDefault(true);
      await r.setLastHomeVisitAt(DateTime.now());
      final snap = r.exportAll();
      expect(snap['stats_range'], 'this_month');
      expect(snap['manual_transfer_default'], true);
      expect(snap.containsKey('last_home_visit_at'), isFalse);
    });
  });
}
