// The "/" command list (CHAT-4): port of the companion page's slash matching
// (PR/src/page.html `slashAt` / `cmdScore` / `drawCmds` / `pickCmd`).
//
// The list opens when a "/" starts a word anywhere in the text, up to the
// cursor; not inside a word or a path ("and/or", "src/lib", "https://").
// Commands come from the desktop (`cmds [[name, hint]]` of the last v2 attach):
// ChatView.commands, parsed by the sync engine (SlashCommand, W3-A).
//
// Owner: W3-B (composer).

import 'package:flutter/services.dart';

import '../../data/sync/models.dart' show SlashCommand;

export '../../data/sync/models.dart' show SlashCommand;

/// The "/word" being typed at the cursor: where the "/" is, where the cursor
/// is, and the typed part (lower case). Null when the cursor is not in one.
({int from, int end, String q})? slashAt(String text, int cursor) {
  final end = cursor < 0 || cursor > text.length ? text.length : cursor;
  final m = RegExp(r'(^|\s)/(\S*)$').firstMatch(text.substring(0, end));
  if (m == null) return null;
  final typed = m.group(2)!;
  return (from: end - typed.length - 1, end: end, q: typed.toLowerCase());
}

/// Prefix first, then anywhere in the name, then the letters in order;
/// -1 = no match.
int cmdScore(String q, String name) {
  if (q.isEmpty) return 0;
  final i = name.indexOf(q);
  if (i >= 0) return i == 0 ? 0 : 1 + i;
  var k = 0;
  for (var j = 0; j < name.length && k < q.length; j++) {
    if (name[j] == q[k]) k++;
  }
  return k == q.length ? 100 : -1;
}

/// The commands to list for [text] with the cursor at [cursor] (at most 40,
/// best first). Empty when no "/" word is being typed.
List<SlashCommand> matchCommands(List<SlashCommand> cmds, String text, int cursor) {
  if (cmds.isEmpty) return const [];
  final at = slashAt(text, cursor);
  if (at == null) return const [];
  final scored = <(SlashCommand, int, int)>[];
  for (var i = 0; i < cmds.length; i++) {
    final s = cmdScore(at.q, cmds[i].name.toLowerCase());
    if (s >= 0) scored.add((cmds[i], s, i));
  }
  // Stable: equal scores keep the desktop's order.
  scored.sort((a, b) => a.$2 != b.$2 ? a.$2.compareTo(b.$2) : a.$3.compareTo(b.$3));
  return [for (final s in scored.take(40)) s.$1];
}

/// [value] with the "/word" at the cursor replaced by `/name ` (page.html
/// `pickCmd`): the whole word goes, also when the cursor is inside it, and a
/// space that already follows is used, not doubled. Unchanged when the cursor
/// is not in a "/" word.
TextEditingValue pickCommand(TextEditingValue value, String name) {
  final text = value.text;
  final cursor = value.selection.isValid ? value.selection.baseOffset : text.length;
  final at = slashAt(text, cursor);
  if (at == null) return value;
  final rest = text.substring(at.end).replaceFirst(RegExp(r'^\S*'), '');
  final out = '${text.substring(0, at.from)}/$name${rest.startsWith(' ') ? '' : ' '}$rest';
  final pos = at.from + name.length + 2;
  return TextEditingValue(text: out, selection: TextSelection.collapsed(offset: pos));
}
