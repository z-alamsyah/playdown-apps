// D-12: Allow / Deny pressed on a notification → ui_allow / ui_deny on the link.

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/alerts/platform/alerts_channel.dart';
import 'package:playdown_mobile/features/alerts/platform/notification_actions.dart';

import 'support.dart';

void main() {
  late Map<String, TestLink> links;

  AlertActionAnswerer make({bool Function(AlertActionRequest)? send, Duration wait = const Duration(milliseconds: 200)}) =>
      AlertActionAnswerer(linkOf: (c) => links.putIfAbsent(c, TestLink.new), send: send, wait: wait);

  AlertActionRequest press(String act, {String req = 'p1'}) =>
      AlertActionRequest(key: 'A/c1', computer: 'A', session: 'c1', req: req, act: act);

  setUp(() => links = {});

  test('Allow sends ui_allow {id, req}', () async {
    links['A'] = TestLink(up(sessions: [row('c1', 'blocked', pv: {'r': 'p1', 'n': 'Bash'})]));
    expect(await make().answer(press('allow')), isTrue);
    expect(links['A']!.sent, [
      {'op': 'ui_allow', 'id': 'c1', 'req': 'p1'},
    ]);
  });

  test('Deny sends ui_deny {id, req}', () async {
    links['A'] = TestLink(up(sessions: [row('c1', 'blocked')]));
    expect(await make().answer(press('deny')), isTrue);
    expect(links['A']!.sent, [
      {'op': 'ui_deny', 'id': 'c1', 'req': 'p1'},
    ]);
  });

  test('a view-only device sends nothing', () async {
    links['A'] = TestLink(up(sessions: [row('c1', 'blocked')], viewOnly: true));
    expect(await make().answer(press('allow')), isFalse);
    expect(links['A']!.sent, isEmpty);
  });

  test('a reconnecting link gets a moment, then the answer goes', () async {
    links['A'] = TestLink(connecting);
    final f = make(wait: const Duration(seconds: 5)).answer(press('allow'));
    await Future<void>.delayed(const Duration(milliseconds: 20));
    links['A']!.set(up(sessions: [row('c1', 'blocked')]));
    expect(await f, isTrue);
    expect(links['A']!.sent.single['op'], 'ui_allow');
  });

  test('a link that stays down: false (the notification stays)', () async {
    links['A'] = TestLink(down);
    expect(await make().answer(press('allow')), isFalse);
    expect(links['A']!.sent, isEmpty);
  });

  test('answered on the computer meanwhile: true without sending', () async {
    links['A'] = TestLink(up(sessions: [row('c1', 'working')]));
    expect(await make().answer(press('allow')), isTrue);
    expect(links['A']!.sent, isEmpty);
  });

  test('the session is gone: true without sending', () async {
    links['A'] = TestLink(up(sessions: [row('c2', 'blocked')]));
    expect(await make().answer(press('allow')), isTrue);
    expect(links['A']!.sent, isEmpty);
  });

  test('now waiting on another request: not answered with the old one', () async {
    links['A'] = TestLink(up(sessions: [row('c1', 'blocked', pv: {'r': 'p2', 'n': 'Bash'})]));
    expect(await make().answer(press('allow')), isFalse);
    expect(links['A']!.sent, isEmpty);
  });

  test('no list yet (just connected): sends', () async {
    links['A'] = TestLink(up());
    expect(await make().answer(press('allow')), isTrue);
    expect(links['A']!.sent, hasLength(1));
  });

  test('a custom sender (AlertCenter.answer) is used instead of the link', () async {
    links['A'] = TestLink(up(sessions: [row('c1', 'blocked')]));
    final got = <AlertActionRequest>[];
    final a = make(
      send: (r) {
        got.add(r);
        return true;
      },
    );
    expect(await a.answer(press('deny')), isTrue);
    expect(got.single.act, 'deny');
    expect(links['A']!.sent, isEmpty);
  });
}
