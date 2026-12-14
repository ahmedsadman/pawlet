import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/services/xiaomi_setup.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('pawlet/xiaomi');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('maps true/false/null checks to on/off/unknown', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'checks');
      return {'notificationSms': false, 'autostart': null};
    });

    final c = await XiaomiSetup().checks();

    expect(c.notificationSms, XiaomiItemState.off);
    expect(c.autostart, XiaomiItemState.unknown);
    expect(c.offCount, 1);
    expect(c.anyOff, isTrue);
  });

  test('reads an allowed permission as on', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => {'notificationSms': true, 'autostart': true},
    );

    final c = await XiaomiSetup().checks();

    expect(c.notificationSms, XiaomiItemState.on);
    expect(c.autostart, XiaomiItemState.on);
    expect(c.anyOff, isFalse);
  });

  test('a platform error reads as unknown checks', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'boom'),
    );

    final c = await XiaomiSetup().checks();

    expect(c.notificationSms, XiaomiItemState.unknown);
    expect(c.autostart, XiaomiItemState.unknown);
  });

  test('a missing platform side is not Xiaomi', () async {
    final setup = XiaomiSetup();

    expect(await setup.isXiaomi(), isFalse);
    expect((await setup.checks()).offCount, 0);
  });

  test('isXiaomi asks the platform once', () async {
    var calls = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'isXiaomi');
      calls++;
      return true;
    });
    final setup = XiaomiSetup();

    expect(await setup.isXiaomi(), isTrue);
    expect(await setup.isXiaomi(), isTrue);
    expect(calls, 1);
  });

  test('open sends the row id and reports start', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'open');
      expect(call.arguments, 'batterySaver');
      return true;
    });

    expect(await XiaomiSetup().open(XiaomiRow.batterySaver), isTrue);
  });

  test('open failing reports not started', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'boom'),
    );

    expect(await XiaomiSetup().open(XiaomiRow.autostart), isFalse);
  });
}
