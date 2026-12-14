import 'package:flutter/services.dart';

/// What Pawlet can tell about one MIUI/HyperOS setting.
enum XiaomiItemState { on, off, unknown }

/// The checklist rows. [name] is the id sent over the platform channel.
enum XiaomiRow { notificationSms, autostart, batterySaver }

/// The two settings Pawlet can read on a Xiaomi phone. The battery saver isn't
/// here because apps can't read it.
class XiaomiChecks {
  const XiaomiChecks({required this.notificationSms, required this.autostart});

  final XiaomiItemState notificationSms;
  final XiaomiItemState autostart;

  /// Rows known to be off. Unknown never counts.
  int get offCount => [
    notificationSms,
    autostart,
  ].where((s) => s == XiaomiItemState.off).length;

  bool get anyOff => offCount > 0;

  static const unknown = XiaomiChecks(
    notificationSms: XiaomiItemState.unknown,
    autostart: XiaomiItemState.unknown,
  );
}

/// MIUI/HyperOS-only settings that can keep bank SMS from reaching Pawlet even
/// with SMS permission granted (see `XiaomiSetup.kt`).
///
/// Every failure reads as the harmless answer: not Xiaomi, unknown, not
/// opened. The checks rely on undocumented MIUI AppOps, so a future HyperOS may
/// stop answering, and that must never crash or nag.
class XiaomiSetup {
  XiaomiSetup([MethodChannel? channel])
    : _channel = channel ?? const MethodChannel('pawlet/xiaomi');

  final MethodChannel _channel;
  Future<bool>? _isXiaomi;

  /// Whether this is a Xiaomi phone running MIUI/HyperOS. Asked once per
  /// instance: it can't change while the app runs.
  Future<bool> isXiaomi() => _isXiaomi ??= _read('isXiaomi');

  /// The current Notification SMS and Autostart states. Read fresh each call,
  /// since the user may have just changed them.
  Future<XiaomiChecks> checks() async {
    try {
      final raw = await _channel.invokeMethod<Map<Object?, Object?>>('checks');
      if (raw == null) return XiaomiChecks.unknown;
      return XiaomiChecks(
        notificationSms: _state(raw['notificationSms']),
        autostart: _state(raw['autostart']),
      );
    } on PlatformException {
      return XiaomiChecks.unknown;
    } on MissingPluginException {
      return XiaomiChecks.unknown;
    }
  }

  /// Opens the Xiaomi screen for [row], falling back to App info. Resolves
  /// true when some screen opened.
  Future<bool> open(XiaomiRow row) => _read('open', row.name);

  Future<bool> _read(String method, [Object? args]) async {
    try {
      return await _channel.invokeMethod<bool>(method, args) ?? false;
    } on PlatformException {
      return false;
    } on MissingPluginException {
      return false;
    }
  }

  static XiaomiItemState _state(Object? value) => switch (value) {
    true => XiaomiItemState.on,
    false => XiaomiItemState.off,
    _ => XiaomiItemState.unknown,
  };
}
