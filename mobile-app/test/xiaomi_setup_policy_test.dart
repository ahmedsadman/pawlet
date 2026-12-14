import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/services/battery_prompt_policy.dart';
import 'package:pawlet/services/xiaomi_setup.dart';
import 'package:pawlet/services/xiaomi_setup_policy.dart';

final _now = DateTime(2026, 12, 15, 12).millisecondsSinceEpoch;
const _day = 24 * 60 * 60 * 1000;
final _confirmed = _now - 3 * _day;

const _allOn = XiaomiChecks(
  notificationSms: XiaomiItemState.on,
  autostart: XiaomiItemState.on,
);

XiaomiPromptReason _decide({
  bool isXiaomi = true,
  bool hasSms = true,
  XiaomiChecks checks = _allOn,
  int? confirmedAt = -1,
  int? snoozedUntil,
  bool batteryExempt = true,
  List<int> missedAt = const [],
}) => XiaomiSetupPolicy.decide(
  isXiaomi: isXiaomi,
  hasSms: hasSms,
  checks: checks,
  // -1 stands for the default "confirmed 3 days ago", so null stays expressible.
  confirmedAt: confirmedAt == -1 ? _confirmed : confirmedAt,
  snoozedUntil: snoozedUntil,
  batteryExempt: batteryExempt,
  missedAt: missedAt,
  now: _now,
);

void main() {
  const smsOff = XiaomiChecks(
    notificationSms: XiaomiItemState.off,
    autostart: XiaomiItemState.on,
  );

  test('nothing to do when all is on and confirmed', () {
    expect(_decide(), XiaomiPromptReason.none);
  });

  test('not Xiaomi never prompts', () {
    expect(
      _decide(isXiaomi: false, checks: smsOff, confirmedAt: null),
      XiaomiPromptReason.none,
    );
  });

  test('no SMS permission never prompts', () {
    expect(_decide(hasSms: false, checks: smsOff), XiaomiPromptReason.none);
  });

  test('a pause holds every reason', () {
    expect(
      _decide(checks: smsOff, confirmedAt: null, snoozedUntil: _now + 1),
      XiaomiPromptReason.none,
    );
  });

  test('a lapsed pause no longer holds', () {
    expect(
      _decide(checks: smsOff, snoozedUntil: _now),
      XiaomiPromptReason.permissionsOff,
    );
  });

  test('an off permission wins over everything', () {
    expect(
      _decide(
        checks: smsOff,
        confirmedAt: null,
        missedAt: [_now - _day, _now - 2 * _day],
      ),
      XiaomiPromptReason.permissionsOff,
    );
  });

  test('never confirmed prompts once', () {
    expect(
      _decide(checks: XiaomiChecks.unknown, confirmedAt: null),
      XiaomiPromptReason.unconfirmed,
    );
  });

  test('unknown checks after Done never prompt', () {
    expect(_decide(checks: XiaomiChecks.unknown), XiaomiPromptReason.none);
  });

  test('two misses after Done bring it back', () {
    expect(
      _decide(missedAt: [_confirmed + 1, _confirmed + 2]),
      XiaomiPromptReason.missedSms,
    );
  });

  test("misses before Done don't count", () {
    expect(
      _decide(missedAt: [_confirmed - 1, _confirmed + 1]),
      XiaomiPromptReason.none,
    );
  });

  test('misses outside the window do not count', () {
    final old = _now - BatteryPromptPolicy.missWindow.inMilliseconds - 1;
    expect(
      _decide(confirmedAt: old - 10, missedAt: [old - 1, old]),
      XiaomiPromptReason.none,
    );
  });

  test('misses while not exempt stay with the battery prompt', () {
    expect(
      _decide(batteryExempt: false, missedAt: [_confirmed + 1, _confirmed + 2]),
      XiaomiPromptReason.none,
    );
  });
}
