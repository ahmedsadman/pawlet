import 'package:pawlet/services/missed_sms_detector.dart';
import 'package:pawlet/services/power_status.dart';

/// A scriptable [PowerStatus] that counts the ways out it was asked for.
class FakePower implements PowerStatus {
  bool exempt = false;
  bool restricted = false;
  bool grant = true;
  int requestCalls = 0;
  int settingsCalls = 0;

  @override
  Future<bool> isBatteryExempt() async => exempt;
  @override
  Future<bool> isBackgroundRestricted() async => restricted;
  @override
  Future<bool> requestExemption() async {
    requestCalls++;
    return grant;
  }

  @override
  Future<bool> openSettings() async {
    settingsCalls++;
    return true;
  }
}

/// Counts inbox scans; [onScan] lets a test record misses mid-scan.
class FakeDetector implements MissedSmsDetector {
  int scans = 0;
  void Function()? onScan;
  @override
  Future<void> scanIfDue() async {
    scans++;
    onScan?.call();
  }
}
