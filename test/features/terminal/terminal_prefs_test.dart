// TerminalPrefs (TERM-2): defaults as drawn on T6b, values survive a reopen
// of the store, the key list per layout.
//
// Owner: W3-C (terminal).

import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/terminal/terminal_prefs.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  test('defaults: 13 px, keys row on, Block, vibrate on, copy off', () {
    final p = MemoryPrefsStore();
    expect(p.get(TerminalPrefs.textSize), 13);
    expect(p.get(TerminalPrefs.extraKeys), isTrue);
    expect(p.get(TerminalPrefs.keys), isNull);
    expect(p.get(TerminalPrefs.cursor), TerminalCursor.block);
    expect(p.get(TerminalPrefs.vibrateOnBell), isTrue);
    expect(p.get(TerminalPrefs.copyOnSelect), isFalse);
  });

  test('default keys: phone = T6b list, tablet = T4 row', () {
    const s = TerminalSettings();
    expect(s.keysFor(TerminalLayout.phone), ['esc', 'tab', 'ctrl', 'alt', '↑', '↓', '←', '→', '^C']);
    expect(s.keysFor(TerminalLayout.tablet), ['ctrl', 'esc', 'tab', '↑', '↓', '^C']);
    const edited = TerminalSettings(keys: ['^C', 'bogus', '↵']);
    expect(edited.keysFor(TerminalLayout.tablet), ['^C', '↵']);
  });

  test('cursor labels and mapping', () {
    expect(TerminalCursor.values.map((c) => c.label), ['Block', 'Bar', 'Line']);
    expect(TerminalCursor.parse('bar'), TerminalCursor.bar);
    expect(TerminalCursor.parse(42), TerminalCursor.block);
  });

  test('text size clamps to 8–20', () {
    expect(TerminalPrefs.clampSize(3), 8);
    expect(TerminalPrefs.clampSize(30), 20);
    expect(TerminalPrefs.clampSize(14), 14);
  });

  test('every pref survives a restart (sqflite store)', () async {
    sqfliteFfiInit();
    final dir = Directory.systemTemp.createTempSync('pd_term_prefs_');
    addTearDown(() => dir.deleteSync(recursive: true));
    final factory = databaseFactoryFfiNoIsolate;
    final file = '${dir.path}/prefs.db';
    final a = await SqflitePrefsStore.open(factory: factory, path: file);
    await a.set(TerminalPrefs.textSize, 16);
    await a.set(TerminalPrefs.extraKeys, false);
    await a.set(TerminalPrefs.keys, ['esc', '^C']);
    await a.set(TerminalPrefs.cursor, TerminalCursor.line);
    await a.set(TerminalPrefs.vibrateOnBell, false);
    await a.set(TerminalPrefs.copyOnSelect, true);
    await a.close();
    final b = await SqflitePrefsStore.open(factory: factory, path: file);
    expect(b.get(TerminalPrefs.textSize), 16);
    expect(b.get(TerminalPrefs.extraKeys), isFalse);
    expect(b.get(TerminalPrefs.keys), ['esc', '^C']);
    expect(b.get(TerminalPrefs.cursor), TerminalCursor.line);
    expect(b.get(TerminalPrefs.vibrateOnBell), isFalse);
    expect(b.get(TerminalPrefs.copyOnSelect), isTrue);
    await b.close();
  });
}
