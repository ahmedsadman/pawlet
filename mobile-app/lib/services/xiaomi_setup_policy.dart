import 'battery_prompt_policy.dart';
import 'xiaomi_setup.dart';

/// Why the Xiaomi checklist should show, if at all. The order is the
/// precedence: an off permission is the most certain cause, so it wins.
enum XiaomiPromptReason {
  none,

  /// Notification SMS or Autostart reads as off.
  permissionsOff,

  /// The user has never tapped Done. Covers phones where nothing can be read,
  /// including the battery saver, which never can.
  unconfirmed,

  /// Bank SMS were missed since the last Done, with Android battery
  /// optimization already off: the battery saver is the likely cause.
  missedSms,
}

/// When to show the Xiaomi checklist. Pure, so the rules are tested without a
/// device.
abstract final class XiaomiSetupPolicy {
  /// Callers decide only on Xiaomi phones (see [XiaomiSetup.isXiaomi]).
  static XiaomiPromptReason decide({
    required bool hasSms,
    required XiaomiChecks checks,
    required int? confirmedAt,
    required int? snoozedUntil,
    required bool batteryExempt,
    required List<int> missedAt,
    required int now,
  }) {
    if (!hasSms) return XiaomiPromptReason.none;
    if (snoozedUntil != null && now < snoozedUntil) {
      return XiaomiPromptReason.none;
    }
    if (checks.anyOff) return XiaomiPromptReason.permissionsOff;
    if (confirmedAt == null) return XiaomiPromptReason.unconfirmed;
    // With optimization still on, the battery prompt owns these misses: it
    // can fix that setting, and this sheet can't.
    if (!batteryExempt) return XiaomiPromptReason.none;
    final cutoff = now - BatteryPromptPolicy.missWindow.inMilliseconds;
    final recent = missedAt.where((t) => t > confirmedAt && t >= cutoff).length;
    return recent >= BatteryPromptPolicy.missThreshold
        ? XiaomiPromptReason.missedSms
        : XiaomiPromptReason.none;
  }
}
