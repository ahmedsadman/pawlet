import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:sqflite/sqflite.dart';

import '../config/build_config.dart';
import '../data/banks_repository.dart';
import '../data/categories_repository.dart';
import '../data/delivery_health_store.dart';
import '../data/finance_repository.dart';
import '../data/secure_store.dart';
import '../data/settings_repository.dart';
import '../data/sms_repository.dart';
import '../data/xiaomi_setup_store.dart';
import '../services/app_services.dart';
import '../services/app_update_service.dart';
import '../services/background_worker.dart';
import '../services/backup_service.dart';
import '../services/llm/key_validator.dart';
import '../services/llm/llm_mode.dart';
import '../services/missed_sms_detector.dart';
import '../services/power_status.dart';
import '../services/xiaomi_setup.dart';
import '../services/processing_service.dart';
import '../services/sms_listener.dart';

/// Overridden in `main()` (and in tests) once async initialization completes.
final sharedPreferencesProvider = Provider<SharedPreferences>(
  (ref) =>
      throw UnimplementedError('sharedPreferencesProvider must be overridden'),
);
final databaseProvider = Provider<Database>(
  (ref) => throw UnimplementedError('databaseProvider must be overridden'),
);

final settingsRepositoryProvider = Provider<SettingsRepository>(
  (ref) => SettingsRepository(ref.watch(sharedPreferencesProvider)),
);

/// Play in-app updates. UI isolate only (see [AppUpdateService]).
final appUpdateServiceProvider = Provider<AppUpdateService>(
  (ref) => AppUpdateService(
    api: const InAppUpdatePlayApi(),
    settings: ref.watch(settingsRepositoryProvider),
  ),
);

final banksRepositoryProvider = Provider<BanksRepository>(
  (ref) => BanksRepository(ref.watch(databaseProvider)),
);

final categoriesRepositoryProvider = Provider<CategoriesRepository>(
  (ref) => CategoriesRepository(ref.watch(databaseProvider)),
);

final financeRepositoryProvider = Provider<FinanceRepository>(
  (ref) => FinanceRepository(ref.watch(databaseProvider)),
);

final secureStoreProvider = Provider<SecureStore>((ref) => SecureStore());

final backupServiceProvider = Provider<BackupService>(
  (ref) => BackupService(
    db: ref.watch(databaseProvider),
    settings: ref.watch(settingsRepositoryProvider),
  ),
);

/// The stored OpenRouter key read from encrypted storage at startup, injected
/// in `main()`. Empty until the user saves one in Settings.
final bootstrapApiKeyProvider = Provider<String>(
  (ref) =>
      throw UnimplementedError('bootstrapApiKeyProvider must be overridden'),
);

/// The current OpenRouter API key, seeded from encrypted storage at startup
/// and written only by the bring-your-own-key input in Settings. Changing it
/// rebuilds [appServicesProvider] and [llmModeProvider], so a saved key takes
/// effect on the next message with no restart.
class ApiKey extends Notifier<String> {
  @override
  String build() => ref.read(bootstrapApiKeyProvider);

  Future<void> save(String value) async {
    final trimmed = value.trim();
    await ref.read(secureStoreProvider).writeApiKey(trimmed);
    state = trimmed;
  }

  Future<void> clear() async {
    await ref.read(secureStoreProvider).deleteApiKey();
    state = '';
  }
}

final apiKeyProvider = NotifierProvider<ApiKey, String>(ApiKey.new);

/// Whether Pawlet's server has rejected this install's Play Integrity verdict.
///
/// A notifier rather than a direct SharedPreferences read because flipping it
/// has to move [llmModeProvider] immediately: the whole point of the flag is to
/// reveal the bring-your-own-key input the moment the proxy turns out to be
/// unusable, and a user stuck in a broken proxy mode has no other way out.
/// The attestation service records a rejection straight to prefs; [sync] pulls
/// that in.
class AttestationIneligible extends Notifier<bool> {
  @override
  bool build() => ref.watch(settingsRepositoryProvider).attestationIneligible;

  Future<void> set(bool value) async {
    await ref.read(settingsRepositoryProvider).setAttestationIneligible(value);
    state = value;
  }

  /// Re-reads the flag after another code path wrote it to prefs — the
  /// attestation service, possibly from inside a processing pass.
  ///
  /// Reloads first: SharedPreferences caches per isolate, so a write from a
  /// background isolate is invisible here until then.
  ///
  /// [skipIf] is checked after the reload, right before the state moves, so a
  /// caller can veto the update without a gap across the await.
  Future<void> sync({bool Function()? skipIf}) async {
    await ref.read(sharedPreferencesProvider).reload();
    if (skipIf?.call() ?? false) return;
    state = ref.read(settingsRepositoryProvider).attestationIneligible;
  }
}

final attestationIneligibleProvider =
    NotifierProvider<AttestationIneligible, bool>(AttestationIneligible.new);

/// The user's LLM switch (see [SettingsRepository.llmEnabled]). A notifier so
/// flipping it moves [llmModeProvider] at once.
class LlmEnabled extends Notifier<bool> {
  @override
  bool build() => ref.watch(settingsRepositoryProvider).llmEnabled;

  /// Writes prefs before moving the state. The state change rebuilds
  /// AppServices, possibly under a pass still running on the old
  /// ProcessingService; that pass re-reads prefs before each LLM call, so it
  /// must already see the new value.
  Future<void> set(bool value) async {
    await ref.read(settingsRepositoryProvider).setLlmEnabled(value);
    state = value;
  }
}

final llmEnabledProvider = NotifierProvider<LlmEnabled, bool>(LlmEnabled.new);

/// How this install reaches an LLM. Watched by the pipeline and by Settings,
/// so both always agree about which world the user is in.
final llmModeProvider = Provider<LlmMode>(
  (ref) => resolveLlmMode(
    // Read directly, not through a notifier: this is written once in `main()`
    // before `runApp`, so it cannot change while providers are alive.
    fromPlay: ref.watch(settingsRepositoryProvider).installedFromPlay,
    proxyConfigured: BuildConfig.proxyConfigured,
    hasKey: ref.watch(apiKeyProvider).isNotEmpty,
    attestationIneligible: ref.watch(attestationIneligibleProvider),
    llmEnabled: ref.watch(llmEnabledProvider),
  ),
);

final keyValidatorProvider = Provider<OpenRouterKeyValidator>((ref) {
  final validator = OpenRouterKeyValidator();
  ref.onDispose(validator.close);
  return validator;
});

/// Bundles the SMS capture + processing pipeline for the UI isolate. Rebuilds
/// when the API key changes so the change takes effect without a restart.
final appServicesProvider = Provider<AppServices>((ref) {
  final database = ref.watch(databaseProvider);
  final mode = ref.watch(llmModeProvider);
  final services = AppServices.from(
    database: database,
    prefs: ref.watch(sharedPreferencesProvider),
    apiKey: ref.watch(apiKeyProvider),
    mode: mode,
  );
  // Rebuilt on every mode change, so the daily task follows the build (see
  // syncHeartbeat).
  unawaited(syncHeartbeat());
  // Today's heartbeat row may still carry the old mode's LLM group, and the
  // next pass could be hours away; a repeat mark is a no-op otherwise.
  final heartbeat = services.heartbeat;
  if (heartbeat != null) unawaited(heartbeat.markAlive());
  // A pass may still be running on this bundle when the mode moves, so the
  // close waits for it.
  ref.onDispose(() => unawaited(services.disposeWhenIdle()));
  return services;
});

final smsRepositoryProvider = Provider<SmsRepository>(
  (ref) => ref.watch(appServicesProvider).smsRepository,
);

final processingServiceProvider = Provider<ProcessingService>(
  (ref) => ref.watch(appServicesProvider).processingService,
);

final smsListenerProvider = Provider<SmsListener>(
  (ref) => SmsListener(ref.watch(appServicesProvider)),
);

/// Missed-SMS bookkeeping and the battery prompt's snooze.
final deliveryHealthStoreProvider = Provider<DeliveryHealthStore>(
  (ref) => DeliveryHealthStore(ref.watch(sharedPreferencesProvider)),
);

final powerStatusProvider = Provider<PowerStatus>((ref) => PowerStatus());

/// MIUI/HyperOS settings that can block SMS capture. UI isolate only.
final xiaomiSetupProvider = Provider<XiaomiSetup>((ref) => XiaomiSetup());

final xiaomiSetupStoreProvider = Provider<XiaomiSetupStore>(
  (ref) => XiaomiSetupStore(ref.watch(sharedPreferencesProvider)),
);

/// Compares the phone inbox with captured SMS. UI isolate only.
final missedSmsDetectorProvider = Provider<MissedSmsDetector>(
  (ref) => MissedSmsDetector(
    inbox: TelephonyRecentInboxReader(),
    smsRepository: ref.watch(smsRepositoryProvider),
    banksRepository: ref.watch(banksRepositoryProvider),
    store: ref.watch(deliveryHealthStoreProvider),
  ),
);

/// Bottom-navigation indices (tabs: Home, Stats, Messages, Settings).
const int kHomeTabIndex = 0;
const int kStatsTabIndex = 1;
const int kMessagesTabIndex = 2;

/// The selected bottom-nav tab, held in a provider so any page can switch tabs.
class SelectedTab extends Notifier<int> {
  @override
  int build() => 0;

  void select(int index) => state = index;
}

final selectedTabProvider = NotifierProvider<SelectedTab, int>(SelectedTab.new);

/// A monotonically increasing counter bumped whenever local data changes
/// (a processing pass committed writes, or the app resumed). Read-once finance
/// and history providers watch it, so a bump makes them re-read the DB — a
/// push-based alternative to polling. Lives in the UI isolate; background
/// isolates cannot (and need not) touch it.
class DataRevision extends Notifier<int> {
  @override
  int build() => 0;

  void bump() => state = state + 1;
}

final dataRevisionProvider = NotifierProvider<DataRevision, int>(
  DataRevision.new,
);

/// Foreground bridge for cross-isolate data changes. A processing pass in ANY
/// isolate (main, WorkManager catch-up, background-SMS) bumps a cheap DB token
/// ([SmsRepository.dataRevision]); this polls that token on a timer and, when it
/// moves, bumps [dataRevisionProvider] so History/Finance re-read. It's how the
/// UI hears about writes made by background isolates it can't be signalled from.
///
/// The timer only does work while the app is foreground: when backgrounded the
/// main isolate is frozen, so it doesn't fire (no idle battery cost). The token
/// read is a single primary-key lookup on `app_meta` — sub-millisecond — and the
/// expensive History/Finance reads run only on an actual change.
class DataRevisionSync {
  DataRevisionSync(
    this._readToken,
    this._bump, {
    this._interval = const Duration(seconds: 2),
  }) {
    _start();
  }

  final Future<int> Function() _readToken;
  final void Function() _bump;
  final Duration _interval;

  Timer? _timer;
  int _last = -1; // -1 => not yet observed; first read always refreshes once
  bool _busy = false;

  /// Whether the poll timer is currently running.
  bool get isPolling => _timer != null;

  void _start() => _timer ??= Timer.periodic(_interval, (_) => syncOnce());

  /// Stops polling — call when the app is backgrounded. We don't rely on the OS
  /// freezing the isolate to halt the timer; we stop it explicitly so there's no
  /// wake while the user is away.
  void pause() {
    _timer?.cancel();
    _timer = null;
  }

  /// Resumes polling — call when the app returns to the foreground.
  void resume() => _start();

  /// Reads the token; bumps the revision on the first observation (to catch a
  /// write that landed before polling started) and on every subsequent change.
  /// Re-entrancy-guarded so a slow read can't overlap the next tick.
  Future<void> syncOnce() async {
    if (_busy) return;
    _busy = true;
    try {
      final token = await _readToken();
      if (token != _last) {
        _last = token;
        _bump();
      }
    } finally {
      _busy = false;
    }
  }

  void dispose() => pause();
}

/// Owns the [DataRevisionSync] for the app's lifetime (kept alive by RootShell).
final dataRevisionSyncProvider = Provider<DataRevisionSync>((ref) {
  final repo = ref.watch(smsRepositoryProvider);
  final sync = DataRevisionSync(
    repo.dataRevision,
    () => ref.read(dataRevisionProvider.notifier).bump(),
  );
  ref.onDispose(sync.dispose);
  return sync;
});

/// Whether the Total Balance and Trends amounts are masked. Session-only:
/// starts hidden on every launch and snaps back to hidden whenever the app
/// leaves the foreground, so the first screen never shows totals on open.
class BalanceHidden extends Notifier<bool> {
  @override
  bool build() {
    // onHide fires on the way to the background (home, app switch, screen
    // off) but not for transient overlays such as the notification shade.
    final lifecycle = AppLifecycleListener(onHide: () => state = true);
    ref.onDispose(lifecycle.dispose);
    return true;
  }

  void toggle() => state = !state;
}

final balanceHiddenProvider = NotifierProvider<BalanceHidden, bool>(
  BalanceHidden.new,
);
