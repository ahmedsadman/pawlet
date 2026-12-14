import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/data/delivery_health_store.dart';
import 'package:pawlet/data/xiaomi_setup_store.dart';
import 'package:pawlet/services/battery_prompt_policy.dart';
import 'package:pawlet/services/missed_sms_detector.dart';
import 'package:pawlet/services/power_status.dart';
import 'package:pawlet/services/xiaomi_setup.dart';
import 'package:pawlet/state/auth_providers.dart';
import 'package:pawlet/state/providers.dart';
import 'package:pawlet/theme/catppuccin_theme.dart';
import 'package:pawlet/ui/xiaomi_setup_flow.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/finance_overrides.dart' show FakeAuth;
import 'support/xiaomi_fakes.dart';

final _now = DateTime(2026, 12, 15, 12).millisecondsSinceEpoch;
const _day = 24 * 60 * 60 * 1000;

const _normalTitle = 'Finish setup on your Xiaomi phone';
const _missedTitle = 'Pawlet missed some bank SMS';
const _missedLead =
    'HyperOS is likely still pausing Pawlet in the background. Check that '
    'Battery saver is set to No restrictions.';

class _FakePower implements PowerStatus {
  bool exempt = true;
  @override
  Future<bool> isBatteryExempt() async => exempt;
  @override
  Future<bool> isBackgroundRestricted() async => false;
  @override
  Future<bool> requestExemption() async => true;
  @override
  Future<bool> openSettings() async => true;
}

class _FakeDetector implements MissedSmsDetector {
  int scans = 0;
  @override
  Future<void> scanIfDue() async => scans++;
}

class _Harness {
  late BuildContext context;
  late WidgetRef ref;
  late XiaomiSetupStore store;
  late DeliveryHealthStore health;
  final xiaomi = FakeXiaomiSetup(
    checks: const XiaomiChecks(
      notificationSms: XiaomiItemState.off,
      autostart: XiaomiItemState.on,
    ),
  );
  final power = _FakePower();
  final detector = _FakeDetector();
  final auth = FakeAuth(AuthStatus.unlocked);

  Future<bool> run({bool canPrompt = true, bool hasSms = true}) =>
      runXiaomiSetupCheck(
        context,
        ref,
        canPrompt: () => canPrompt,
        hasSms: () async => hasSms,
        clock: () => _now,
      );
}

Future<_Harness> _pump(WidgetTester tester) async {
  SharedPreferences.setMockInitialValues({});
  final prefs = await SharedPreferences.getInstance();
  final h = _Harness()
    ..store = XiaomiSetupStore(prefs)
    ..health = DeliveryHealthStore(prefs);
  await tester.pumpWidget(
    ProviderScope(
      overrides: [
        xiaomiSetupProvider.overrideWithValue(h.xiaomi),
        xiaomiSetupStoreProvider.overrideWithValue(h.store),
        deliveryHealthStoreProvider.overrideWithValue(h.health),
        powerStatusProvider.overrideWithValue(h.power),
        missedSmsDetectorProvider.overrideWithValue(h.detector),
        authControllerProvider.overrideWith(() => h.auth),
      ],
      child: MaterialApp(
        theme: AppTheme.theme,
        home: Consumer(
          builder: (context, ref, _) {
            h
              ..context = context
              ..ref = ref;
            return const Scaffold(body: SizedBox.expand());
          },
        ),
      ),
    ),
  );
  return h;
}

void main() {
  testWidgets('shows the normal sheet with off rows and pauses first', (
    tester,
  ) async {
    final h = await _pump(tester);
    final shown = h.run();
    await tester.pumpAndSettle();

    expect(find.text(_normalTitle), findsOneWidget);
    expect(find.text('Off'), findsOneWidget);
    expect(find.text('On'), findsOneWidget);
    expect(find.text("Can't check"), findsOneWidget);
    expect(h.detector.scans, 1);
    expect(
      h.store.snoozedUntil,
      _now + BatteryPromptPolicy.snooze.inMilliseconds,
    );
    // Autostart is on, so its row is collapsed to one line.
    expect(
      find.text("Lets Pawlet wake up when an SMS arrives while it's closed."),
      findsNothing,
    );
    expect(
      find.text('Other permissions → Notification SMS → Allow'),
      findsOneWidget,
    );

    await tester.ensureVisible(find.text('Remind me later'));
    await tester.tap(find.text('Remind me later'));
    await tester.pumpAndSettle();
    expect(await shown, isTrue);
  });

  testWidgets('Done records confirmation', (tester) async {
    final h = await _pump(tester);
    final shown = h.run();
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Done'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();

    expect(find.text(_normalTitle), findsNothing);
    expect(h.store.confirmedAt, _now);
    expect(await shown, isTrue);
  });

  testWidgets('Remind me later leaves it unconfirmed', (tester) async {
    final h = await _pump(tester);
    final shown = h.run();
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('Remind me later'));
    await tester.tap(find.text('Remind me later'));
    await tester.pumpAndSettle();

    expect(h.store.confirmedAt, isNull);
    expect(h.store.snoozedUntil, isNotNull);
    expect(await shown, isTrue);
  });

  testWidgets('missed SMS swaps the title and lead', (tester) async {
    final h = await _pump(tester);
    final confirmed = _now - 3 * _day;
    await h.store.setConfirmedAt(confirmed);
    await h.health.setMissedAt([confirmed + 1, confirmed + 2]);
    h.xiaomi.current = const XiaomiChecks(
      notificationSms: XiaomiItemState.on,
      autostart: XiaomiItemState.on,
    );

    final shown = h.run();
    await tester.pumpAndSettle();

    expect(find.text(_missedTitle), findsOneWidget);
    expect(find.text(_missedLead), findsOneWidget);
    expect(find.text(_normalTitle), findsNothing);

    await tester.ensureVisible(find.text('Done'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(await shown, isTrue);
  });

  testWidgets('Open sends the row', (tester) async {
    final h = await _pump(tester);
    final shown = h.run();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Open').first);
    await tester.pumpAndSettle();
    expect(h.xiaomi.opened, [XiaomiRow.notificationSms]);

    await tester.ensureVisible(find.text('Done'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await shown;
  });

  testWidgets('statuses refresh on resume', (tester) async {
    final h = await _pump(tester);
    final shown = h.run();
    await tester.pumpAndSettle();
    expect(find.text('Allowed'), findsNothing);

    h.xiaomi.current = const XiaomiChecks(
      notificationSms: XiaomiItemState.on,
      autostart: XiaomiItemState.on,
    );
    tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
    await tester.pumpAndSettle();

    expect(find.text('Allowed'), findsOneWidget);
    expect(find.text('Off'), findsNothing);

    await tester.ensureVisible(find.text('Done'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await shown;
  });

  testWidgets('closes itself when the app locks', (tester) async {
    final h = await _pump(tester);
    final shown = h.run();
    await tester.pumpAndSettle();
    expect(find.text(_normalTitle), findsOneWidget);

    h.auth.set(AuthStatus.locked);
    await tester.pumpAndSettle();

    expect(find.text(_normalTitle), findsNothing);
    expect(h.store.confirmedAt, isNull);
    expect(await shown, isTrue);
  });

  testWidgets('a sheet first built while locked closes at once', (
    tester,
  ) async {
    final h = await _pump(tester);
    // The status flipped before the sheet's first build (screen off mid-check).
    h.ref.read(authControllerProvider);
    h.auth.set(AuthStatus.locked);
    await tester.pump();

    final shown = h.run();
    await tester.pumpAndSettle();

    expect(find.text(_normalTitle), findsNothing);
    expect(await shown, isTrue);
  });

  testWidgets('a busy check counts as shown and stacks nothing', (
    tester,
  ) async {
    final h = await _pump(tester);
    final first = h.run();
    await tester.pumpAndSettle();

    expect(await h.run(), isTrue);
    await tester.pumpAndSettle();
    expect(find.text(_normalTitle), findsOneWidget);

    await tester.ensureVisible(find.text('Done'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    expect(await first, isTrue);
  });

  testWidgets('nothing due shows nothing', (tester) async {
    final h = await _pump(tester);
    h.xiaomi.xiaomi = false;

    final shown = h.run();
    await tester.pumpAndSettle();

    expect(await shown, isFalse);
    expect(find.text(_normalTitle), findsNothing);
    expect(h.store.snoozedUntil, isNull);
  });

  testWidgets('a blocked prompt shows nothing and keeps no pause', (
    tester,
  ) async {
    final h = await _pump(tester);

    final shown = h.run(canPrompt: false);
    await tester.pumpAndSettle();

    expect(await shown, isFalse);
    expect(h.store.snoozedUntil, isNull);
  });

  testWidgets('Settings entry ignores the pause and uses normal copy', (
    tester,
  ) async {
    final h = await _pump(tester);
    final confirmed = _now - 3 * _day;
    await h.store.setConfirmedAt(confirmed);
    await h.store.setSnoozedUntil(_now + _day);
    await h.health.setMissedAt([confirmed + 1, confirmed + 2]);

    final done = showXiaomiSetup(h.context, h.ref, clock: () => _now);
    await tester.pumpAndSettle();

    expect(find.text(_normalTitle), findsOneWidget);
    expect(find.text(_missedTitle), findsNothing);

    await tester.ensureVisible(find.text('Done'));
    await tester.tap(find.text('Done'));
    await tester.pumpAndSettle();
    await done;
    expect(h.store.confirmedAt, _now);
    expect(h.store.snoozedUntil, _now + _day);
  });
}
