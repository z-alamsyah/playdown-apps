// The recognizer behind voice input: one recording over the many short
// listens Android makes of it, in the picked language.

import 'dart:ui' show Locale;

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/composer/voice.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

class _Stt implements SpeechToText {
  SpeechErrorListener? error;
  SpeechStatusListener? status;
  SpeechResultListener? result;
  final langs = <String?>[];
  int cancels = 0, stops = 0;
  bool starts = true;

  @override
  bool isListening = false;

  @override
  Future<bool> initialize({onError, onStatus, debugLogging = false, finalTimeout = Duration.zero, options}) async {
    error = onError;
    status = onStatus;
    return true;
  }

  @override
  Future<void> listen({
    onResult,
    listenFor,
    pauseFor,
    localeId,
    onSoundLevelChange,
    cancelOnError = false,
    partialResults = true,
    onDevice = false,
    listenMode = ListenMode.confirmation,
    sampleRate = 0,
    listenOptions,
  }) async {
    result = onResult;
    langs.add(listenOptions?.localeId);
    isListening = starts;
  }

  @override
  Future<void> cancel() async {
    cancels++;
    isListening = false;
  }

  @override
  Future<void> stop() async {
    stops++;
    isListening = false;
  }

  void say(String words, {bool last = false}) => result!(
    SpeechRecognitionResult(
      [SpeechRecognitionWords(words, null, .9)],
      last ? ResultType.finalResult.value : ResultType.partial.value,
    ),
  );
  void fail(String e) => error!(SpeechRecognitionError(e, true));

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

void main() {
  late _Stt stt;
  late DateTime now;
  late SpeechToTextEngine engine;
  late List<(String, bool)> heard;
  late List<String> errors;
  late int done;

  setUp(() async {
    stt = _Stt();
    now = DateTime(2026);
    engine = SpeechToTextEngine(stt: stt, gap: Duration.zero, now: () => now);
    heard = [];
    errors = [];
    done = 0;
    final ok = await engine.start(
      language: 'id-ID',
      onWords: (w, f) => heard.add((w, f)),
      onLevel: (_) {},
      onError: (e, _) => errors.add(e),
      onDone: () => done++,
    );
    expect(ok, isTrue);
  });

  Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 10));

  test('a pause does not end it: the next listen starts, the words are joined', () async {
    stt.say('tolong perbaiki');
    stt.say('tolong perbaiki halaman login', last: true);
    await settle();
    expect(stt.langs, ['id-ID', 'id-ID']);
    stt.say('lalu jalankan');
    stt.say(''); // an empty result takes nothing away
    stt.say('lalu jalankan tes', last: true);
    expect(heard.last, ('tolong perbaiki halaman login lalu jalankan tes', true));
    expect(heard[2], ('tolong perbaiki halaman login lalu jalankan', false));
    expect((errors.join(), done), ('', 0));
  });

  void after(int ms) => now = now.add(Duration(milliseconds: ms));
  String text() => heard.last.$1;

  test('the recognizer starts its text again after a pause in one listen: the words before stay', () async {
    stt.say('tolong perbaiki');
    after(300);
    stt.say('tolong perbaiki halaman login');
    after(2500);
    stt.say('lalu');
    expect(text(), 'tolong perbaiki halaman login lalu');
    after(300);
    stt.say('lalu jalankan tes');
    after(3000);
    stt.say('tolong'); // begins like the first part
    after(300);
    stt.say('tolong kirim');
    expect(text(), 'tolong perbaiki halaman login lalu jalankan tes tolong kirim');
    stt.say('tolong kirim.', last: true);
    await settle();
    stt.say('sudah');
    expect(text(), 'tolong perbaiki halaman login lalu jalankan tes tolong kirim. sudah');
    expect((stt.langs.length, done, errors.join()), (2, 0, ''));
  });

  test('short parts between pauses are all kept', () {
    stt.say('halo');
    after(2000);
    stt.say('cek');
    after(2000);
    stt.say('satu dua');
    expect(text(), 'halo cek satu dua');
  });

  test('a correction replaces, it is not added', () {
    stt.say('to long');
    after(200);
    stt.say('tolong');
    after(200);
    stt.say('tolong perbaiki halaman log in');
    after(200);
    stt.say('tolong perbaiki halaman login');
    after(2000);
    stt.say('Tolong, perbaiki halaman login.');
    expect(text(), 'Tolong, perbaiki halaman login.');
    after(2000);
    stt.say('Tolong, perbaiki halaman login. Lalu');
    expect(text(), 'Tolong, perbaiki halaman login. Lalu');
  });

  test('a last result with everything in it does not double the words', () async {
    stt.say('buka file utama');
    after(2000);
    stt.say('lalu simpan');
    expect(text(), 'buka file utama lalu simpan');
    stt.say('Buka file utama, lalu simpan.', last: true);
    expect(text(), 'Buka file utama, lalu simpan.');
    await settle();
  });

  test('a listen without words goes on, until nothing was said for a while', () async {
    stt.say('cek');
    stt.fail('error_no_match');
    await settle();
    expect(stt.langs.length, 2);
    stt.status!(SpeechToText.doneStatus);
    await settle();
    expect(stt.langs.length, 3);
    now = now.add(SpeechToTextEngine.idle);
    stt.fail('error_speech_timeout');
    await settle();
    expect((stt.langs.length, done, errors.join()), (3, 1, ''));
    expect(heard.last.$1, 'cek');
  });

  test('an error that will not go away ends it, also when "done" came first', () async {
    stt.status!(SpeechToText.doneStatus);
    stt.fail('error_network');
    await settle();
    expect((stt.langs.length, errors.join(), done), (1, 'error_network', 0));
  });

  test('a recognizer that stays busy or does not start again ends it', () async {
    for (var i = 0; i < 3; i++) {
      stt.fail('error_busy');
      await settle();
    }
    expect((errors.join(), stt.langs.length), ('error_busy', 3));

    expect(
      await engine.start(language: 'id-ID', onWords: (_, _) {}, onLevel: (_) {}, onError: (e, _) => errors.add(e), onDone: () {}),
      isTrue,
    );
    stt.starts = false;
    stt.say('halo', last: true);
    await settle();
    expect(errors, ['error_busy', 'error_busy']);
  });

  test('another language: goes on in it, the words stay; stop ends every restart', () async {
    stt.say('buka file');
    await engine.setLanguage('en-US');
    stt.say('and run the tests');
    expect(heard.last.$1, 'buka file and run the tests');
    expect(stt.langs, ['id-ID', 'en-US']);
    stt.say('and run the tests now', last: true);
    await engine.stop();
    await settle();
    expect((stt.langs.length, stt.stops), (2, 1));
  });

  test('the first language: Indonesian where the phone is used in Indonesia', () {
    expect(voiceLanguageGuess(const [Locale('en', 'US'), Locale('id', 'ID')], 'UTC'), VoiceLanguage.indonesian);
    expect(voiceLanguageGuess(const [Locale('en', 'US')], 'WIB'), VoiceLanguage.indonesian);
    expect(voiceLanguageGuess(const [Locale('en', 'US')], 'CET'), VoiceLanguage.english);
  });
}
