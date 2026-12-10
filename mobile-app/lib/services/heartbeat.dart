// Private fields fed by named constructor params are assigned explicitly, as
// elsewhere in the app.
// ignore_for_file: prefer_initializing_formals

import 'package:flutter/foundation.dart' show debugPrint, kDebugMode;

import '../data/heartbeat_repository.dart';
import 'app_version.dart';
import 'heartbeat_reporter.dart';

/// Records that the app ran today, and whether it was opened, with the
/// install's LLM group, then lets the reporter upload. Built in every mode
/// (including no-LLM) whenever the build has a server (see `AppServices`).
///
/// Marks happen on launch and resume (opened), at the end of every
/// processing pass in any isolate, and from the daily WorkManager task
/// (alive). Never throws: analytics must not affect the app.
class Heartbeat {
  Heartbeat({
    required HeartbeatRepository repository,
    required HeartbeatReporter reporter,
    required Future<String?> Function() llmGroup,
    Future<int?> Function() appVersionCode = readAppVersionCode,
    int Function()? clock,
  }) : _repository = repository,
       _reporter = reporter,
       _llmGroup = llmGroup,
       _appVersionCode = appVersionCode,
       _clock = clock ?? (() => DateTime.now().millisecondsSinceEpoch);

  final HeartbeatRepository _repository;
  final HeartbeatReporter _reporter;
  final Future<String?> Function() _llmGroup;
  final Future<int?> Function() _appVersionCode;
  final int Function() _clock;

  /// The app came to the foreground.
  Future<void> markOpened() => _mark(opened: true);

  /// The app's code ran, in any isolate.
  Future<void> markAlive() => _mark(opened: false);

  Future<void> _mark({required bool opened}) async {
    try {
      final version = await _appVersionCode();
      // Filing a day under a wrong version would be worse than missing it.
      if (version == null) return;
      final group = await _llmGroup();
      // No group means the mode is unresolved (null); skip the mark.
      if (group == null) return;
      await _repository.mark(
        opened: opened,
        nowMs: _clock(),
        appVersionCode: version,
        llmGroup: group,
      );
    } catch (e) {
      if (kDebugMode) debugPrint('heartbeat: mark failed: $e');
      return;
    }
    await _reporter.maybeFlush();
  }

  /// Releases the reporter's HTTP client.
  void close() => _reporter.close();
}
