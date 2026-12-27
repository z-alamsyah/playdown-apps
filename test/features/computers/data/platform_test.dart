// The Dart side of the `pd/platform` channel (lib/platform/platform.dart),
// against a mocked channel. Native code is checked on devices by the
// integrator.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/platform/platform.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  const ch = MethodChannel('pd/platform');
  final calls = <MethodCall>[];
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;

  void answer(Object? Function(MethodCall c) f) {
    messenger.setMockMethodCallHandler(ch, (c) async {
      calls.add(c);
      return f(c);
    });
  }

  setUp(calls.clear);
  tearDown(() => messenger.setMockMethodCallHandler(ch, null));

  group('seal / unseal', () {
    test('seal adds the sealed: prefix to the native base64', () async {
      answer((c) => 'QUJD');
      expect(await ChannelPdPlatform().seal('tok'), 'sealed:QUJD');
      expect(calls.single.method, 'seal');
      expect(calls.single.arguments, {'v': 'tok'});
    });

    test('seal with no answer or an unusable key store throws unavailable', () async {
      answer((c) => null);
      await expectLater(
        ChannelPdPlatform().seal('tok'),
        throwsA(isA<PlatformException>().having((e) => e.code, 'code', 'unavailable')),
      );
      answer((c) => throw PlatformException(code: 'unavailable'));
      await expectLater(ChannelPdPlatform().seal('tok'), throwsA(isA<PlatformException>()));
    });

    test('unseal strips the prefix before the native call', () async {
      answer((c) => 'tok');
      expect(await ChannelPdPlatform().unseal('sealed:QUJD'), 'tok');
      expect(calls.single.arguments, {'v': 'QUJD'});
    });

    test('unseal: null = gone, error = try later', () async {
      answer((c) => null);
      expect(await ChannelPdPlatform().unseal('sealed:QUJD'), isNull);
      expect(await ChannelPdPlatform().unseal('sealed:'), isNull);
      answer((c) => throw PlatformException(code: 'unavailable'));
      await expectLater(ChannelPdPlatform().unseal('sealed:QUJD'), throwsA(isA<PlatformException>()));
    });

    test('with no native side, sealing is unavailable (never a silent drop)', () async {
      // No handler: MissingPluginException.
      await expectLater(
        ChannelPdPlatform().seal('tok'),
        throwsA(isA<PlatformException>().having((e) => e.code, 'code', 'unavailable')),
      );
      await expectLater(ChannelPdPlatform().unseal('sealed:QUJD'), throwsA(isA<PlatformException>()));
    });
  });

  group('device', () {
    test('deviceName: native answer trimmed and capped at 200', () async {
      answer((c) => '  Pixel 8  ');
      expect(await ChannelPdPlatform().deviceName(), 'Pixel 8');
      answer((c) => 'x' * 300);
      expect((await ChannelPdPlatform().deviceName()).length, 200);
    });

    test('deviceName falls back to a non-empty default', () async {
      answer((c) => '');
      expect(await ChannelPdPlatform().deviceName(), isNotEmpty);
      messenger.setMockMethodCallHandler(ch, null);
      expect(await ChannelPdPlatform().deviceName(), isNotEmpty);
    });

    test('platformName', () async {
      answer((c) => 'Android 14');
      expect(await ChannelPdPlatform().platformName(), 'Android 14');
      messenger.setMockMethodCallHandler(ch, null);
      expect(await ChannelPdPlatform().platformName(), isNotEmpty);
    });
  });

  group('notifications', () {
    test('canNotify', () async {
      answer((c) => true);
      expect(await ChannelPdPlatform().canNotify(), isTrue);
      answer((c) => false);
      expect(await ChannelPdPlatform().canNotify(), isFalse);
      messenger.setMockMethodCallHandler(ch, null);
      expect(await ChannelPdPlatform().canNotify(), isFalse);
    });

    test('requestNotify maps every answer', () async {
      for (final (raw, want) in [
        ('granted', NotifyAsk.granted),
        ('denied', NotifyAsk.denied),
        ('permanentlyDenied', NotifyAsk.permanentlyDenied),
        ('???', NotifyAsk.denied),
      ]) {
        answer((c) => raw);
        expect(await ChannelPdPlatform().requestNotify(), want, reason: raw);
      }
      answer((c) => throw PlatformException(code: 'x'));
      expect(await ChannelPdPlatform().requestNotify(), NotifyAsk.denied);
      messenger.setMockMethodCallHandler(ch, null);
      expect(await ChannelPdPlatform().requestNotify(), NotifyAsk.denied);
    });

    test('openNotificationSettings calls through and never throws', () async {
      answer((c) => null);
      await ChannelPdPlatform().openNotificationSettings();
      expect(calls.single.method, 'openNotificationSettings');
      messenger.setMockMethodCallHandler(ch, null);
      await ChannelPdPlatform().openNotificationSettings();
    });
  });
}
