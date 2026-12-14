import 'package:another_telephony/telephony.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pawlet/services/bulk_import/inbox_reader.dart';
import 'package:platform/platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const channel = MethodChannel('test/inbox_reader');
  final messenger =
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  TelephonyInboxReader reader() => TelephonyInboxReader(
    telephony: Telephony.private(
      channel,
      // Telephony.private still takes the legacy `Platform` type, which the
      // newer TestNativePlatform does not implement.
      // ignore: deprecated_member_use
      FakePlatform(operatingSystem: Platform.android),
    ),
  );

  tearDown(() => messenger.setMockMethodCallHandler(channel, null));

  test('a failed inbox query throws instead of reading as empty', () async {
    // An empty list would pass for a finished scan of zero messages and move
    // the last scan time forward over a whole inbox that was never read.
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'provider'),
    );

    await expectLater(reader().read(), throwsA(isA<PlatformException>()));
  });

  test(
    'since is sent to the content provider as an inclusive filter',
    () async {
      MethodCall? call;
      messenger.setMockMethodCallHandler(channel, (c) async {
        call = c;
        return [
          {'address': 'EBL', 'body': 'hi', 'date': '2000'},
        ];
      });

      final messages = await reader().read(since: 2000);

      final args = call!.arguments as Map;
      expect(args['selection'], contains('date >= ?'));
      expect(args['selection_args'], ['2000']);
      expect(messages.single.timestamp, 2000);
    },
  );
}
