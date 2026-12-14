import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/data/settings_repository.dart';
import 'package:pawlet/data/xiaomi_setup_store.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late SharedPreferences prefs;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  test('both values default to null and persist', () async {
    final store = XiaomiSetupStore(prefs);
    expect(store.confirmedAt, isNull);
    expect(store.snoozedUntil, isNull);

    await store.setConfirmedAt(100);
    await store.setSnoozedUntil(200);

    expect(XiaomiSetupStore(prefs).confirmedAt, 100);
    expect(XiaomiSetupStore(prefs).snoozedUntil, 200);
  });

  test('is install-local, not part of a backup', () async {
    final store = XiaomiSetupStore(prefs);
    await store.setConfirmedAt(100);
    await store.setSnoozedUntil(200);

    final exported = SettingsRepository(prefs).exportAll();
    expect(exported.containsKey('xiaomi_setup_confirmed_at'), isFalse);
    expect(exported.containsKey('xiaomi_setup_snoozed_until'), isFalse);
  });
}
