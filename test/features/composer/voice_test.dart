// Voice (CHAT-4, P4e): tentative words, timer, waveform, ■ keeps the text,
// ✕ drops it, Send takes it, the keyboard-mic fallback and errors.

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/composer/voice.dart';

import '../../data/support.dart' show FakeClock;
import 'support.dart';

void main() {
  test('splitTentative: shared words from the start settle, the rest stay grey', () {
    expect(splitTentative('', 'cek', isFinal: false), (settled: '', tentative: 'cek'));
    expect(splitTentative('cek', 'cek lagi', isFinal: false), (settled: 'cek', tentative: 'lagi'));
    expect(
      splitTentative('cek lagi test', 'cek lagi test chats', isFinal: false),
      (settled: 'cek lagi test', tentative: 'chats'),
    );
    // The recognizer changed its mind about an earlier word.
    expect(splitTentative('cek lagi test', 'cek lagi tes chats', isFinal: false), (settled: 'cek lagi', tentative: 'tes chats'));
    // The same result again: the last word is still not settled.
    expect(splitTentative('cek lagi', 'cek lagi', isFinal: false), (settled: 'cek', tentative: 'lagi'));
    expect(splitTentative('cek lagi', 'cek lagi hasilnya', isFinal: true), (settled: 'cek lagi hasilnya', tentative: ''));
  });

  test('voiceTimer', () {
    expect(voiceTimer(const Duration(seconds: 7)), '● 0:07');
    expect(voiceTimer(const Duration(minutes: 1, seconds: 5)), '● 1:05');
  });

  test('a session shows the timer, waveform and the words as they come', () async {
    final clock = FakeClock();
    final engine = FakeVoiceEngine();
    final s = VoiceSession(engine: engine, clock: clock);
    addTearDown(s.dispose);
    expect(await s.start(), isTrue);
    expect(s.active, isTrue);
    expect(s.view.timer, '● 0:00');
    expect(s.view.live, isTrue);
    expect(s.view.listeningLabel, 'Listening…');

    engine.level(-2);
    clock.advance(const Duration(milliseconds: 100));
    engine.level(10);
    clock.advance(const Duration(milliseconds: 100));
    expect(s.wave.length, 2);
    expect(s.wave.first, 4, reason: 'the quietest level seen');
    expect(s.wave.last, 26, reason: 'the loudest level seen');

    engine.say('cek lagi test');
    engine.say('cek lagi test chats terus kasih tau hasilnya');
    expect(s.view.transcript, 'cek lagi test ');
    expect(s.view.tentative, 'chats terus kasih tau hasilnya');
    expect(s.text, 'cek lagi test chats terus kasih tau hasilnya');

    clock.advance(const Duration(seconds: 7));
    expect(s.view.timer, '● 0:07');
    expect(s.wave.length, VoiceSession.maxBars, reason: 'only the newest bars are kept');
  });

  test('■ stops and keeps the text after what was typed', () async {
    final engine = FakeVoiceEngine();
    final s = VoiceSession(engine: engine, before: 'please ', clock: FakeClock());
    addTearDown(s.dispose);
    await s.start();
    engine.say('run the');
    engine.say('run the tests');
    expect(s.view.transcript, 'please run the ');
    expect(s.view.tentative, 'tests');
    expect(s.stop(), 'please run the tests');
    expect(s.active, isFalse);
    expect(engine.stops, 1);
    // Late results are ignored.
    engine.say('something else');
    expect(s.text, 'please run the tests');
  });

  test('✕ drops what was heard; Send while recording returns everything', () async {
    final engine = FakeVoiceEngine();
    final s = VoiceSession(engine: engine, clock: FakeClock());
    addTearDown(s.dispose);
    await s.start();
    engine.say('hello there');
    s.cancel();
    expect(s.active, isFalse);
    expect(engine.cancels, 1);

    final engine2 = FakeVoiceEngine();
    final s2 = VoiceSession(engine: engine2, before: 'a', clock: FakeClock());
    addTearDown(s2.dispose);
    await s2.start();
    engine2.say('b c');
    expect(s2.finish(), 'a b c');
    expect(engine2.cancels, 1);
  });

  test('no recognizer or no permission: start says no (keyboard-mic hint)', () async {
    final s = VoiceSession(engine: FakeVoiceEngine(available: false), clock: FakeClock());
    addTearDown(s.dispose);
    expect(await s.start(), isFalse);
    expect(s.active, isFalse);
  });

  test('the recognizer ending by itself keeps the text; an error says why', () async {
    final ends = <VoiceEnd>[];
    final engine = FakeVoiceEngine();
    final s = VoiceSession(engine: engine, clock: FakeClock(), onEnded: ends.add);
    addTearDown(s.dispose);
    await s.start();
    engine.say('done talking', isFinal: true);
    engine.done();
    expect(ends.single.text, 'done talking');
    expect(ends.single.error, isNull);
    expect(s.active, isFalse);

    final ends2 = <VoiceEnd>[];
    final engine2 = FakeVoiceEngine();
    final s2 = VoiceSession(engine: engine2, clock: FakeClock(), onEnded: ends2.add);
    addTearDown(s2.dispose);
    await s2.start();
    engine2.say('half');
    engine2.fail('error_network');
    engine2.done(); // a second end is ignored
    expect(ends2.single.error, 'Voice stopped (network).');
    expect(ends2.single.text, 'half');

    final ends3 = <VoiceEnd>[];
    final engine3 = FakeVoiceEngine();
    final s3 = VoiceSession(engine: engine3, clock: FakeClock(), onEnded: ends3.add);
    addTearDown(s3.dispose);
    await s3.start();
    engine3.fail('error_permission');
    expect(ends3.single.error, 'Use the microphone on your keyboard to dictate.');
  });
}
