// The `pd/alerts` channel as the Kotlin side (PdAlertsChannel.kt) speaks it.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/alerts/data/alert_models.dart';
import 'package:playdown_mobile/features/alerts/data/poster.dart' show ChannelAlertPoster;
import 'package:playdown_mobile/features/background/background_service.dart' show ChannelBackgroundService;
import 'package:playdown_mobile/features/alerts/platform/alerts_channel.dart';

const _ch = MethodChannel('pd/alerts/test-w6b');
const _codec = StandardMethodCodec();

AlertPost _post({String req = 'p1', AlertKind kind = AlertKind.needsYou}) => AlertPost(
  key: 'A/c1',
  kind: kind,
  title: 'Needs you — api · Home Mac',
  text: 'Bash: rm -rf build',
  publicTitle: 'Playdown',
  publicText: 'A session needs you',
  lockVisible: false,
  computer: 'A',
  ws: 'main',
  session: 'c1',
  root: '/p/api',
  req: req,
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
  late List<MethodCall> calls;
  late Object? Function(MethodCall c) answer;

  setUp(() {
    calls = [];
    answer = (_) => null;
    messenger.setMockMethodCallHandler(_ch, (c) async {
      calls.add(c);
      return answer(c);
    });
  });

  tearDown(() => messenger.setMockMethodCallHandler(_ch, null));

  /// Android calling Dart: the decoded reply (null = not handled).
  Future<Object?> fromAndroid(String method, Object? args) async {
    Object? out = #none;
    await messenger.handlePlatformMessage(_ch.name, _codec.encodeMethodCall(MethodCall(method, args)), (r) {
      out = r == null ? null : _codec.decodeEnvelope(r);
    });
    return out;
  }

  group('Dart → Android', () {
    test('postAlert sends AlertPost.toArgs and reads the outcome', () async {
      final p = ChannelAlertsPlatform(channel: _ch);
      answer = (_) => 'posted';
      expect(await p.postAlert(_post()), PostOutcome.posted);
      expect(calls.single.method, 'postAlert');
      expect(calls.single.arguments, _post().toArgs());
      expect((calls.single.arguments as Map)['kind'], 'needsYou');
      answer = (_) => 'visible';
      expect(await p.postAlert(_post()), PostOutcome.visible);
      answer = (_) => 'off';
      expect(await p.postAlert(_post()), PostOutcome.off);
      answer = (_) => 'bad';
      expect(await p.postAlert(_post()), PostOutcome.unavailable);
    });

    test('AlertPoster.post / cancel (W6-A) go to postAlert / cancelAlert', () async {
      final p = ChannelAlertsPlatform(channel: _ch);
      await p.post(_post(kind: AlertKind.finished, req: ''));
      await p.cancel('A/c1');
      await p.cancel('');
      expect(calls.map((c) => c.method), ['postAlert', 'cancelAlert']);
      expect((calls[0].arguments as Map)['kind'], 'finished');
      expect(calls[1].arguments, {'key': 'A/c1'});
    });

    test('BackgroundService.set (W6-C) goes to service {on, text, count}', () async {
      final p = ChannelAlertsPlatform(channel: _ch);
      answer = (_) => true;
      expect(await p.set(on: true, text: 'Watching 2 computers', count: 2), isTrue);
      expect(calls.single.method, 'service');
      expect(calls.single.arguments, {'on': true, 'text': 'Watching 2 computers', 'count': 2});
      answer = (_) => false;
      expect(await p.set(on: true, text: 'Watching 1 computer', count: 1), isFalse, reason: 'refused from the background');
    });

    test('activeAlerts → ShownAlert (key split at the first slash)', () async {
      final p = ChannelAlertsPlatform(channel: _ch);
      answer = (_) => [
        {'key': 'A/c1', 'kind': 'needsYou'},
        {'key': 'B/t/2', 'kind': 'finished'},
        {'kind': 'needsYou'},
        'junk',
      ];
      final l = await p.active();
      expect(l, [const ShownAlert('A/c1'), const ShownAlert('B/t/2', finished: true)]);
      expect(l[1].computer, 'B');
      expect(l[1].session, 't/2');
    });

    test('takeOpen parses the tap; null when none', () async {
      final p = ChannelAlertsPlatform(channel: _ch);
      answer = (_) => {'id': '9-1', 'computer': 'A', 'session': 't1', 'ws': 'main', 'root': '/p'};
      expect(await p.takeOpen(), const AlertOpenRequest(id: '9-1', computer: 'A', session: 't1', ws: 'main', root: '/p'));
      answer = (_) => null;
      expect(await p.takeOpen(), isNull);
    });

    test('the small queries', () async {
      final p = ChannelAlertsPlatform(channel: _ch);
      answer = (c) => switch (c.method) {
        'canPostAlerts' => true,
        'appVisible' => true,
        'serviceRunning' => true,
        _ => null,
      };
      expect(await p.canPost(), isTrue);
      expect(await p.appVisible(), isTrue);
      expect(await p.serviceRunning(), isTrue);
      await p.cancelAll();
      expect(calls.last.method, 'cancelAllAlerts');
    });

    test('no native side (iOS, tests): answers like a phone without notifications', () async {
      final p = ChannelAlertsPlatform(channel: const MethodChannel('pd/alerts/none-w6b'));
      expect(await p.postAlert(_post()), PostOutcome.unavailable);
      expect(await p.active(), isEmpty);
      expect(await p.set(on: true, text: 'x', count: 1), isFalse);
      expect(await p.takeOpen(), isNull);
      expect(await p.canPost(), isFalse);
      await p.cancel('A/c1');
    });

    test('a platform error is not thrown at the caller', () async {
      final p = ChannelAlertsPlatform(channel: _ch);
      answer = (_) => throw PlatformException(code: 'boom');
      expect(await p.postAlert(_post()), PostOutcome.unavailable);
      expect(await p.set(on: false, text: '', count: 0), isFalse);
    });
  });

  group('Android → Dart', () {
    test('open is handed to the handler and answered true', () async {
      final p = ChannelAlertsPlatform(channel: _ch);
      final got = <AlertOpenRequest>[];
      p.setHandlers(onOpen: got.add, onAction: (_) async => false);
      final r = await fromAndroid('open', {'id': '1', 'computer': 'A', 'session': 't1', 'ws': 'main', 'root': ''});
      expect(r, isTrue);
      expect(got.single.session, 't1');
      p.setHandlers();
    });

    test('open without a handler is not handled (Android keeps it for takeOpen)', () async {
      final p = ChannelAlertsPlatform(channel: _ch);
      p.setHandlers(onAction: (_) async => true);
      expect(await fromAndroid('open', {'id': '1', 'computer': 'A'}), isNull);
      p.setHandlers();
    });

    test('action answers what the handler says', () async {
      final p = ChannelAlertsPlatform(channel: _ch);
      final got = <AlertActionRequest>[];
      p.setHandlers(
        onAction: (r) async {
          got.add(r);
          return r.allow;
        },
      );
      final args = {'key': 'A/c1', 'computer': 'A', 'session': 'c1', 'req': 'p1', 'act': 'allow'};
      expect(await fromAndroid('action', args), isTrue);
      expect(await fromAndroid('action', {...args, 'act': 'deny'}), isFalse);
      expect(got.map((r) => r.act), ['allow', 'deny']);
      expect(await fromAndroid('action', {...args, 'act': 'maybe'}), isFalse, reason: 'unknown act');
      expect(await fromAndroid('action', {...args, 'req': ''}), isFalse, reason: 'no request');
      expect(got, hasLength(2));
      p.setHandlers();
    });

    test('a failing handler answers false', () async {
      final p = ChannelAlertsPlatform(channel: _ch);
      p.setHandlers(onAction: (_) async => throw StateError('x'));
      expect(await fromAndroid('action', {'key': 'A/c1', 'computer': 'A', 'session': 'c1', 'req': 'p1', 'act': 'allow'}), isFalse);
      p.setHandlers();
    });

    test('no handlers at all: nothing listens', () async {
      final p = ChannelAlertsPlatform(channel: _ch);
      p.setHandlers(onOpen: (_) {});
      p.setHandlers();
      expect(await fromAndroid('open', {'id': '1', 'computer': 'A'}), isNull);
    });
  });

  group("the other units' own channel classes, pointed at pd/alerts", () {
    test('W6-A ChannelAlertPoster speaks postAlert / cancelAlert as Kotlin reads them', () async {
      final poster = ChannelAlertPoster(channel: _ch);
      await poster.post(_post());
      await poster.cancel('A/c1');
      expect(calls.map((c) => c.method), ['postAlert', 'cancelAlert']);
      expect(calls[0].arguments, {
        'key': 'A/c1',
        'kind': 'needsYou',
        'title': 'Needs you — api · Home Mac',
        'text': 'Bash: rm -rf build',
        'publicTitle': 'Playdown',
        'publicText': 'A session needs you',
        'lockVisible': false,
        'computer': 'A',
        'ws': 'main',
        'session': 'c1',
        'root': '/p/api',
        'req': 'p1',
      });
      expect(calls[1].arguments, {'key': 'A/c1'});
    });

    test('W6-C ChannelBackgroundService speaks service {on, text, count}', () async {
      final svc = ChannelBackgroundService(channel: _ch);
      answer = (_) => true;
      expect(await svc.set(on: true, text: 'Watching 3 computers', count: 3), isTrue);
      answer = (_) => false;
      expect(await svc.set(on: true, text: 'Watching 3 computers', count: 3), isFalse);
      expect(calls.first.method, 'service');
      expect(calls.first.arguments, {'on': true, 'text': 'Watching 3 computers', 'count': 3});
    });
  });

  test('NoAlertsPlatform (iOS, D-15): nothing shows, the service stays off', () async {
    const p = NoAlertsPlatform();
    expect(await p.postAlert(_post()), PostOutcome.unavailable);
    expect(await p.set(on: true, text: 'x', count: 1), isFalse);
    expect(await p.set(on: false, text: '', count: 0), isTrue);
    expect(await p.active(), isEmpty);
  });
}
