import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'services/connectivity_service.dart';
import 'services/llm/llm_network_refresh.dart';
import 'services/permissions.dart';
import 'state/auth_providers.dart';
import 'state/finance_providers.dart';
import 'state/providers.dart';
import 'theme/catppuccin_theme.dart';
import 'ui/app_update_flow.dart';
import 'ui/battery_prompt_flow.dart';
import 'ui/bulk_import_flow.dart';
import 'ui/feature_popup.dart';
import 'ui/finance_page.dart';
import 'ui/messages_page.dart';
import 'ui/pairing_prompt_listener.dart';
import 'ui/privacy/sms_access_flow.dart';
import 'ui/security/lock_screen.dart';
import 'ui/security/setup_pin_screen.dart';
import 'ui/settings_page.dart';
import 'ui/stats_page.dart';
import 'ui/xiaomi_setup_flow.dart';

class PawletApp extends StatelessWidget {
  const PawletApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Pawlet',
      debugShowCheckedModeBanner: false,
      theme: AppTheme.theme,
      home: const AuthGate(child: RootShell()),
    );
  }
}

/// Gates the app behind PIN/biometric. Keeps [child] mounted underneath so the
/// SMS listener + processing keep running, and covers it with an opaque overlay
/// whenever the app isn't unlocked. Re-locks on device lock.
class AuthGate extends ConsumerStatefulWidget {
  const AuthGate({required this.child, super.key});

  final Widget child;

  @override
  ConsumerState<AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends ConsumerState<AuthGate>
    with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(authControllerProvider.notifier).onResume();
    }
  }

  @override
  Widget build(BuildContext context) {
    final status = ref.watch(authControllerProvider.select((s) => s.status));
    return Stack(
      children: [
        widget.child,
        if (status != AuthStatus.unlocked)
          Positioned.fill(
            child: switch (status) {
              AuthStatus.needsSetup => const SetupPinScreen(),
              AuthStatus.locked => const LockScreen(),
              _ => const _AuthSplash(),
            },
          ),
      ],
    );
  }
}

/// Neutral splash while the lock state is read from secure storage.
class _AuthSplash extends StatelessWidget {
  const _AuthSplash();

  @override
  Widget build(BuildContext context) {
    return const Scaffold(body: Center(child: CircularProgressIndicator()));
  }
}

/// Persistent bottom-nav shell. Tabs are ordered Home, Stats, Messages, Settings.
/// Requests permissions, starts the SMS listener, and runs the processing queue
/// when the app returns to the foreground.
///
/// [pages] is only for tests: when provided, the shell renders those widgets
/// instead of the real tabs and skips the plugin-backed bootstrap.
class RootShell extends ConsumerStatefulWidget {
  const RootShell({super.key}) : pages = null;

  @visibleForTesting
  const RootShell.withPages(this.pages, {super.key});

  final List<Widget>? pages;

  @override
  ConsumerState<RootShell> createState() => _RootShellState();
}

class _RootShellState extends ConsumerState<RootShell>
    with WidgetsBindingObserver {
  static const _defaultPages = [
    FinancePage(),
    StatsPage(),
    MessagesPage(),
    SettingsPage(),
  ];

  /// How long the first-run offer waits at the lock screen before giving up.
  /// Settings → Data still has the action, so nothing is lost by bailing.
  static const _unlockWait = Duration(minutes: 5);

  StreamSubscription<bool>? _reconnects;

  /// Set once the first-launch flow finishes, so a resume during it (closing
  /// the SMS permission dialog fires one) can't slide the update sheet over it.
  bool _bootstrapped = false;

  /// Tabs shown at least once. Stats stays unbuilt until then: an
  /// [IndexedStack] keeps every child alive, and a hidden Stats page would
  /// re-run its spending query on every data change.
  final _visitedTabs = <int>{};

  List<Widget> get _pages => widget.pages ?? _defaultPages;

  @override
  void initState() {
    super.initState();
    if (widget.pages != null) return; // test mode: no plugin bootstrap
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _bootstrap());
  }

  Future<void> _bootstrap() async {
    if (kDebugMode) _installDebugInjector();
    // The app came to the screen. Not awaited: analytics never hold up launch.
    final heartbeat = ref.read(appServicesProvider).heartbeat;
    if (heartbeat != null) unawaited(heartbeat.markOpened());
    // Not awaited: it can take a Play Integrity round trip, and nothing below
    // should wait on it. The first classify shares the same in-flight mint.
    unawaited(_refreshLlmNetwork());
    _reconnects = ConnectivityService().onConnected.listen(
      (_) => unawaited(_refreshLlmNetwork()),
    );
    // Notifications need no disclosure; asking here keeps them available even
    // if the user declines SMS.
    await AppPermissions.requestNotifications();
    // Whether this launch already put a sheet up. The battery offer, last in
    // line, stays out of the way if so.
    var prompted = false;
    // Already-granted installs skip straight past the unlock wait.
    var granted = await AppPermissions.hasSms();
    // Deferred until unlocked so the disclosure isn't buried under the PIN
    // screen. A user who never unlocks isn't asked this launch.
    if (!granted) {
      // Messages received while capture couldn't run must not count as misses.
      await ref
          .read(deliveryHealthStoreProvider)
          .advanceWatermark(DateTime.now().millisecondsSinceEpoch);
      if (await _awaitUnlocked() && mounted) {
        prompted = true;
        granted = await ensureSmsAccess(context);
      }
    }
    // Gated deliberately: starting the listener invokes the plugin's
    // startBackgroundService, which raises the system SMS prompt by itself
    // when the permission is missing. Calling it ungated would hand the
    // dialog to users who just declined the disclosure.
    if (granted) {
      // The first start marks where missed-message detection begins: nothing
      // received before the listener existed can count as missed.
      await ref
          .read(deliveryHealthStoreProvider)
          .ensureWatermark(DateTime.now().millisecondsSinceEpoch);
      ref.read(smsListenerProvider).start();
    }
    await ref.read(processingServiceProvider).process();
    // Again after the pass: the early call skips the ineligible sync if it
    // found the pass running.
    if (mounted) await _refreshLlmNetwork();
    // Right after the SMS step: on Xiaomi phones, capture can't work until
    // these settings are fixed, so they go ahead of everything optional.
    if (granted && await _offerXiaomiSetup()) prompted = true;
    if (await _offerInboxImport()) prompted = true;
    _bootstrapped = true;
    if (await _showFeaturePopup()) prompted = true;
    // Last, so it never competes with the disclosure or the import offer.
    if (await _checkForAppUpdate()) prompted = true;
    // Lowest priority: at most one sheet per launch.
    if (!prompted) await _offerBatteryExemption();
  }

  /// Session warm-up (proxy) or prompt-bundle refresh (byok), plus picking up
  /// an attestation rejection recorded during a pass.
  ///
  /// The sync is skipped while a pass is running, or processing is paused for
  /// the bulk import: it can move the mode, which rebuilds AppServices and
  /// disposes the services they are using. A skipped sync is picked up on the
  /// next resume or reconnect.
  Future<void> _refreshLlmNetwork() {
    // Captured before any await, so they belong to the same AppServices.
    final services = ref.read(appServicesProvider);
    final processing = services.processingService;
    final notifier = ref.read(attestationIneligibleProvider.notifier);
    return refreshLlmNetworkState(
      mode: ref.read(llmModeProvider),
      attestation: services.attestation,
      promptBundles: services.promptBundles,
      // Checked after the reload, so a pass that starts during it still wins.
      syncIneligible: () => notifier.sync(
        skipIf: () => processing.isRunning || processing.isPaused,
      ),
    );
  }

  /// One-time offer, on the first unlocked launch, to seed Pawlet from the SMS
  /// inbox — the app only ever sees messages that arrive after install, so a
  /// fresh device starts empty however long the user has banked by SMS.
  ///
  /// Deferred until the app is actually unlocked so the sheet isn't buried
  /// under the PIN screen, and skipped without consuming the one shot when SMS
  /// permission was denied (there'd be nothing to read).
  ///
  /// Resolves true when the offer sheet went up.
  Future<bool> _offerInboxImport() async {
    final settings = ref.read(settingsRepositoryProvider);
    if (settings.bulkImportOffered) return false;
    if (!await AppPermissions.hasSms()) return false;
    if (!await _awaitUnlocked()) return false;

    // Marked before showing: a user who dismisses the sheet by swiping must not
    // be asked again on every launch. Settings → Data keeps it reachable.
    await settings.setBulkImportOffered(true);
    if (!mounted) return false;

    // No last scan passed: the first-launch offer never shows the
    // "new messages only" switch.
    final choice = await confirmBulkImport(context);
    if (choice == BulkImportChoice.cancel || !mounted) return true;
    await runBulkImport(context, ref);
    return true;
  }

  /// The one-time "what's new" dialog for upgrading users. Waits for unlock so
  /// it isn't buried under the PIN screen. Once it closes, asks Home to rerun
  /// its visit check, which skipped while the popup was pending. Resolves true
  /// when it was shown.
  Future<bool> _showFeaturePopup() async {
    if (!await _awaitUnlocked() || !mounted) return false;
    final shown = await showFeaturePopupIfPending(
      context,
      ref.read(databaseProvider),
    );
    if (shown && mounted) ref.read(homeVisitRequestProvider.notifier).request();
    return shown;
  }

  /// Offers a Play update once the app is unlocked. The lock screen is an
  /// overlay inside the home route, and a modal sheet is pushed above it, so a
  /// sheet shown while locked would cover the lock screen.
  ///
  /// Resolves true when it put something on screen.
  Future<bool> _checkForAppUpdate() async {
    // On a resume after the screen went off, the status still reads unlocked
    // until the platform answers whether to re-lock. Without waiting, a known
    // download's restart bar would show at once and end up over the lock
    // screen.
    await ref.read(authControllerProvider.notifier).resumeSettled;
    if (!mounted || !await _awaitUnlocked() || !mounted) return false;
    return runAppUpdateCheck(
      context,
      ref,
      // Read again later, possibly after this state is gone (the download can
      // finish long after). The app can re-lock in the meantime; and while the
      // inbox import runs, its progress dialog must stay the top route because
      // it closes itself with pop().
      canPrompt: () =>
          mounted &&
          ref.read(authControllerProvider).status == AuthStatus.unlocked &&
          !ref.read(processingServiceProvider).isPaused,
    );
  }

  /// Offers to lift battery optimization when the OS is shown to be stopping
  /// Pawlet (see [runBatteryPromptCheck]). Same gating as the update offer: a
  /// sheet shown while locked would cover the lock screen, and the import's
  /// progress dialog must stay the top route. Skips when anything is pushed
  /// above home (page, sheet, dialog), and the next resume tries again.
  Future<void> _offerBatteryExemption() async {
    await ref.read(authControllerProvider.notifier).resumeSettled;
    if (!mounted || !await _awaitUnlocked() || !mounted) return;
    await runBatteryPromptCheck(context, ref, canPrompt: _canPromptOverHome);
  }

  /// Offers the Xiaomi setup checklist when it's due (see
  /// [runXiaomiSetupCheck]); a no-op on other phones. Same gating as the
  /// battery offer. Resolves true when it showed, or when a checklist is
  /// already up, so callers don't stack another sheet.
  Future<bool> _offerXiaomiSetup() async {
    // Asked first (and cached), so other phones skip the unlock wait and their
    // launch and resume chains run exactly as before.
    if (!await ref.read(xiaomiSetupProvider).isXiaomi()) return false;
    await ref.read(authControllerProvider.notifier).resumeSettled;
    if (!mounted || !await _awaitUnlocked() || !mounted) return false;
    return runXiaomiSetupCheck(context, ref, canPrompt: _canPromptOverHome);
  }

  /// Whether a prompt sheet may go up over home now: unlocked, no inbox import
  /// running (its progress dialog must stay on top), and nothing pushed above
  /// home (page, sheet, dialog).
  bool _canPromptOverHome() =>
      mounted &&
      ref.read(authControllerProvider).status == AuthStatus.unlocked &&
      !ref.read(processingServiceProvider).isPaused &&
      !Navigator.of(context).canPop();

  /// Completes true once the app is unlocked, false if it stays locked for
  /// [_unlockWait] (so a lock screen left open doesn't keep a future alive).
  Future<bool> _awaitUnlocked() async {
    if (ref.read(authControllerProvider).status == AuthStatus.unlocked) {
      return true;
    }
    final completer = Completer<bool>();
    final sub = ref.listenManual<AuthState>(authControllerProvider, (_, next) {
      if (next.status == AuthStatus.unlocked && !completer.isCompleted) {
        completer.complete(true);
      }
    });
    final unlocked = await completer.future.timeout(
      _unlockWait,
      onTimeout: () => false,
    );
    sub.close();
    return unlocked;
  }

  /// Debug-only: lets `adb` inject a fake SMS (see MainActivity's
  /// com.pastabyte.pawlet.INJECT_SMS receiver) so the pipeline can be exercised
  /// without a real message. Never installed in release builds.
  void _installDebugInjector() {
    const MethodChannel('pawlet/debug').setMethodCallHandler((call) async {
      if (call.method == 'injectSms') {
        final args = (call.arguments as Map).cast<String, dynamic>();
        await ref
            .read(appServicesProvider)
            .handleIncomingRaw(
              sender: args['sender'] as String? ?? '',
              content: args['content'] as String? ?? '',
            );
      }
      return null;
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    switch (state) {
      case AppLifecycleState.resumed:
        // Restart the change-token poller and refresh immediately: reflect
        // anything written while we were away (possibly by a background
        // isolate), then drain the queue. process() bumps the DB token once its
        // pass commits, which the poller then picks up.
        ref.read(dataRevisionSyncProvider).resume();
        ref.read(dataRevisionProvider.notifier).bump();
        final heartbeat = ref.read(appServicesProvider).heartbeat;
        if (heartbeat != null) unawaited(heartbeat.markOpened());
        // The pass below flushes model stats when it ends, but a skipped pass
        // (one already running, or paused for the inbox import) would not.
        // The reporter's single-flight guard and throttle absorb the repeat.
        final reporter = ref.read(appServicesProvider).modelStatsReporter;
        if (reporter != null) unawaited(reporter.maybeFlush());
        // Fire-and-forget: process() swallows its own pass-level errors. The
        // refresh runs after the pass so its ineligible sync isn't skipped.
        unawaited(() async {
          await ref.read(processingServiceProvider).process();
          if (mounted) await _refreshLlmNetwork();
        }());
        // Play is asked at most once an hour, and not at all while a finished
        // download is known. The snooze and the busy guard keep it from
        // nagging.
        //
        // The Xiaomi checklist goes first (it also refreshes after a trip to
        // Xiaomi's settings), and the battery offer goes after the update
        // check, each only when nothing before it showed: at most one sheet
        // per resume.
        if (_bootstrapped) {
          unawaited(() async {
            if (await _offerXiaomiSetup()) return;
            if (!await _checkForAppUpdate()) await _offerBatteryExemption();
          }());
        }
      case AppLifecycleState.paused:
        // Stop polling while backgrounded — no wake while the user is away.
        ref.read(dataRevisionSyncProvider).pause();
      default:
        break;
    }
  }

  @override
  void dispose() {
    if (widget.pages == null) WidgetsBinding.instance.removeObserver(this);
    _reconnects?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // Start the foreground data-change poller (real app only; test mode injects
    // its own widgets and skips the plugin-backed providers).
    if (widget.pages == null) ref.watch(dataRevisionSyncProvider);
    final index = ref.watch(selectedTabProvider);
    _visitedTabs.add(index);
    final pages = IndexedStack(
      index: index,
      children: [
        for (var i = 0; i < _pages.length; i++)
          i == kStatsTabIndex && !_visitedTabs.contains(i)
              ? const SizedBox.shrink()
              : _pages[i],
      ],
    );
    return Scaffold(
      // Real app only: test mode injects its own widgets and has no database.
      body: widget.pages == null ? PairingPromptListener(child: pages) : pages,
      bottomNavigationBar: NavigationBar(
        selectedIndex: index,
        onDestinationSelected: (i) =>
            ref.read(selectedTabProvider.notifier).select(i),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Home',
          ),
          NavigationDestination(
            icon: Icon(Icons.donut_large_outlined),
            selectedIcon: Icon(Icons.donut_large),
            label: 'Stats',
          ),
          NavigationDestination(
            icon: Icon(Icons.sms_outlined),
            selectedIcon: Icon(Icons.sms),
            label: 'Messages',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Settings',
          ),
        ],
      ),
    );
  }
}
