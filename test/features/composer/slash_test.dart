// The "/" list (CHAT-4): companion page.html slashAt / cmdScore / pickCmd.

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/composer/slash.dart';

const _cmds = [
  SlashCommand('compact', 'summarise the conversation'),
  SlashCommand('review', 'review the open changes'),
  SlashCommand('init', 'write CLAUDE.md'),
];

TextEditingValue _at(String text, [int? cursor]) =>
    TextEditingValue(text: text, selection: TextSelection.collapsed(offset: cursor ?? text.length));

void main() {
  test('a "/" that starts a word opens the list; inside a word or path it does not', () {
    expect(slashAt('/', 1), (from: 0, end: 1, q: ''));
    expect(slashAt('please /Rev', 11), (from: 7, end: 11, q: 'rev'));
    expect(slashAt('and/or', 6), isNull);
    expect(slashAt('see src/lib', 11), isNull);
    expect(slashAt('https://x', 9), isNull);
    expect(slashAt('/review now', 11), isNull, reason: 'the cursor is past the word');
    expect(slashAt('/review now', 4), (from: 0, end: 4, q: 'rev'));
    expect(slashAt('line\n/co', 8), (from: 5, end: 8, q: 'co'));
  });

  test('typing "/" lists every command, in the desktop order', () {
    expect(matchCommands(_cmds, '/', 1), _cmds);
    expect(matchCommands(_cmds, 'hello', 5), isEmpty);
    expect(matchCommands(const [], '/', 1), isEmpty);
  });

  test('prefix first, then anywhere in the name, then the letters in order', () {
    expect(cmdScore('', 'x'), 0);
    expect(cmdScore('re', 'review'), 0);
    expect(cmdScore('vi', 'review'), 3);
    expect(cmdScore('rvw', 'review'), 100);
    expect(cmdScore('zz', 'review'), -1);
    final cmds = [const SlashCommand('pr-review', ''), const SlashCommand('review', ''), const SlashCommand('rvw', '')];
    expect(matchCommands(cmds, '/rev', 4).map((c) => c.name), ['review', 'pr-review']);
    expect(matchCommands(cmds, '/rv', 3).map((c) => c.name), ['rvw', 'pr-review', 'review']);
  });

  test('at most 40 shown', () {
    final many = [for (var i = 0; i < 60; i++) SlashCommand('c$i', '')];
    expect(matchCommands(many, '/', 1).length, 40);
  });

  test('picking replaces the whole word and adds one space', () {
    final a = pickCommand(_at('/rev'), 'review');
    expect(a.text, '/review ');
    expect(a.selection.baseOffset, 8);

    // The cursor inside the word: the whole word goes.
    final b = pickCommand(_at('/revxx tail', 4), 'review');
    expect(b.text, '/review tail');
    expect(b.selection.baseOffset, 8);

    // In the middle of the text, a space that follows is used, not doubled.
    final c = pickCommand(_at('please /co then', 10), 'compact');
    expect(c.text, 'please /compact then');

    // Not in a "/" word: unchanged.
    final d = pickCommand(_at('hello'), 'review');
    expect(d.text, 'hello');
  });
}
