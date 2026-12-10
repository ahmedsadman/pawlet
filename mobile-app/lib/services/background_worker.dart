import 'dart:ui';

import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;
import 'package:flutter/widgets.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:workmanager/workmanager.dart';

import '../config/build_config.dart';
import '../data/database.dart';
import 'app_services.dart';

const String _processTask = 'pawlet.process';
const String _catchUpName = 'pawlet.process.catchup';
const String _heartbeatTask = 'pawlet.heartbeat';
const String _heartbeatName = 'pawlet.heartbeat.daily';

/// WorkManager entry point. Best-effort catch-up when the app is killed (a
/// backlog queued while offline, or a message in retry backoff). Must be
/// top-level. The pass itself reschedules the next catch-up (or cancels it when
/// the queue is empty) via AppServices' reschedule hook.
@pragma('vm:entry-point')
void callbackDispatcher() {
  Workmanager().executeTask((task, _) async {
    WidgetsFlutterBinding.ensureInitialized();
    DartPluginRegistrant.ensureInitialized();
    if (task == _heartbeatTask) return runHeartbeatTask();
    AppServices? services;
    try {
      services = await AppServices.bootstrap();
      await services.processingService.process();
      return true;
    } catch (_) {
      return false; // let WorkManager reschedule
    } finally {
      await services?.disposeStandalone();
    }
  });
}

/// Adaptive background scheduling: instead of an always-on periodic task, a
/// single one-off catch-up is (re)scheduled only when there is pending work, so
/// an idle app never wakes for processing. The one exception is the daily
/// heartbeat ([scheduleHeartbeat]): one short wake a day is what tells the
/// server the app is still installed.
class BackgroundWorker {
  const BackgroundWorker._();

  static Future<void> initialize() =>
      Workmanager().initialize(callbackDispatcher);

  /// A catch-up is never scheduled sooner than this. Foreground work and incoming
  /// SMS are handled inline (and by the background-SMS isolate) already, so the
  /// WorkManager catch-up only backstops retry backoff and stale reclaim — none
  /// of which needs sub-second latency. This floor is defense-in-depth: it caps
  /// how fast a self-rescheduling catch-up can re-run, so a future scheduling bug
  /// can't turn it into a back-to-back WorkManager livelock.
  static const Duration _minCatchUp = Duration(seconds: 5);

  /// Schedules a catch-up pass after [delay] (floored to [_minCatchUp]), gated on
  /// connectivity so it fires when the network is available.
  ///
  /// Uses [ExistingWorkPolicy.keep] — NOT replace — so a catch-up already running
  /// (mid-LLM-call, holding the single in-flight slot) is never cancelled. Replace
  /// would stop that worker before it released its claimed row, orphaning it as
  /// `sending` until stale reclaim; a burst of reschedules then thrashed workers
  /// on/off. Keep lets the running pass finish and reschedule the next wake itself.
  static Future<void> scheduleCatchUp(Duration delay) =>
      Workmanager().registerOneOffTask(
        _catchUpName,
        _processTask,
        initialDelay: delay < _minCatchUp ? _minCatchUp : delay,
        constraints: Constraints(networkType: NetworkType.connected),
        existingWorkPolicy: ExistingWorkPolicy.keep,
      );

  /// Cancels the pending catch-up (nothing left to process).
  static Future<void> cancelCatchUp() =>
      Workmanager().cancelByUniqueName(_catchUpName);

  /// Registers the daily heartbeat: marks the day alive locally (the reporter
  /// defers the upload when offline), with no processing pass.
  /// [ExistingPeriodicWorkPolicy.update], so re-registering on every launch
  /// keeps its schedule but picks up changed settings.
  static Future<void> scheduleHeartbeat() => Workmanager().registerPeriodicTask(
    _heartbeatName,
    _heartbeatTask,
    frequency: const Duration(hours: 24),
    existingWorkPolicy: ExistingPeriodicWorkPolicy.update,
  );

  /// Cancels the daily heartbeat (a build without a server).
  static Future<void> cancelHeartbeat() =>
      Workmanager().cancelByUniqueName(_heartbeatName);
}

/// Keeps the daily heartbeat task in step with the build: scheduled whenever
/// the build has a server, cancelled otherwise. Never deletes the log (every
/// mode, including no-LLM, marks days once a server is configured again).
/// Run by the UI isolate whenever the mode resolves. Never throws.
///
/// [apiBaseConfigured] defaults to [BuildConfig.apiBaseConfigured]; tests
/// pass it explicitly.
Future<void> syncHeartbeat({
  bool? apiBaseConfigured,
  Future<void> Function() schedule = BackgroundWorker.scheduleHeartbeat,
  Future<void> Function() cancel = BackgroundWorker.cancelHeartbeat,
}) async {
  final configured = apiBaseConfigured ?? BuildConfig.apiBaseConfigured;
  try {
    if (configured) {
      await schedule();
    } else {
      await cancel();
    }
  } catch (e) {
    if (kDebugMode) debugPrint('heartbeat: sync failed: $e');
  }
}

/// The daily WorkManager heartbeat: marks today alive and uploads, without a
/// processing pass. Always reports success, so WorkManager never retries it;
/// a failed upload is retried by the reporter's own backoff on the next mark.
Future<bool> runHeartbeatTask() async {
  try {
    final database = await AppDatabase.open();
    final prefs = await SharedPreferences.getInstance();
    final heartbeat = await AppServices.standaloneHeartbeat(
      database: database,
      prefs: prefs,
    );
    if (heartbeat == null) return true;
    try {
      await heartbeat.markAlive();
    } finally {
      heartbeat.close();
    }
  } catch (e) {
    if (kDebugMode) debugPrint('heartbeat: task failed: $e');
  }
  return true;
}
