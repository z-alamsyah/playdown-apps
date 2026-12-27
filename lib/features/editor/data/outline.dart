// Outline of a file (FILE-5): symbols with their line and nesting, for the
// P8 sheet and the tablet Outline panel. Per-language patterns for TS / JS,
// Dart, Go, Rust and Python; Markdown headings are the desktop's
// (`PD/src/lib/markdown/render.ts` outline: ATX headings, skipping a leading
// YAML block and fenced code). Nesting comes from indentation for code and
// from the heading level for Markdown.
//
// Owner: W4-C (editor).

import 'package:flutter/foundation.dart';

/// One symbol: [line] from 1, [depth] from 0.
@immutable
class OutlineEntry {
  const OutlineEntry(this.name, this.line, {this.depth = 0});
  final String name;
  final int line;
  final int depth;

  @override
  bool operator ==(Object other) => other is OutlineEntry && other.name == name && other.line == line && other.depth == depth;

  @override
  int get hashCode => Object.hash(name, line, depth);

  @override
  String toString() => '$name:$line/$depth';
}

/// The outline of [text] in [language] (a highlighter language key).
List<OutlineEntry> outlineOf(String text, String? language) => switch (language) {
  'markdown' => markdownOutline(text),
  'typescript' || 'javascript' => _code(text, _tsLine),
  'dart' => _code(text, _dartLine),
  'go' => _code(text, _goLine),
  'rust' => _code(text, _rustLine),
  'python' => _code(text, _pyLine),
  _ => const [],
};

/// The symbol the line [line] (from 1) is in: the last one starting at or
/// before it; -1 when none.
int currentSymbol(List<OutlineEntry> symbols, int line) {
  var at = -1;
  for (var i = 0; i < symbols.length; i++) {
    if (symbols[i].line <= line) {
      at = i;
    } else {
      break;
    }
  }
  return at;
}

// ------------------------------------------------------------- markdown

final _fence = RegExp(r'^\s*(```|~~~)');
final _heading = RegExp(r'^(#{1,6})\s+(.+?)\s*#*\s*$');

List<OutlineEntry> markdownOutline(String source) {
  final lines = source.split('\n');
  final found = <(int level, String text, int line)>[];
  var inFence = false;
  var marker = '';
  var start = 0;
  if (lines.isNotEmpty && lines[0].trim() == '---') {
    for (var i = 1; i < lines.length; i++) {
      if (lines[i].trim() == '---') {
        start = i + 1;
        break;
      }
    }
  }
  for (var i = start; i < lines.length; i++) {
    final line = lines[i].replaceAll('\r', '');
    final f = _fence.firstMatch(line);
    if (f != null) {
      if (!inFence) {
        inFence = true;
        marker = f.group(1)!;
      } else if (line.trim().startsWith(marker)) {
        inFence = false;
      }
      continue;
    }
    if (inFence) continue;
    final m = _heading.firstMatch(line);
    if (m != null) found.add((m.group(1)!.length, m.group(2)!.trim(), i + 1));
  }
  if (found.isEmpty) return const [];
  // Depth by level, relative to the shallowest heading, stacked like the
  // levels nest (an h3 straight under an h1 is one deeper, not two).
  final stack = <int>[];
  return [
    for (final (level, text, line) in found) _depthByLevel(stack, level, text, line),
  ];
}

OutlineEntry _depthByLevel(List<int> stack, int level, String text, int line) {
  while (stack.isNotEmpty && stack.last >= level) {
    stack.removeLast();
  }
  final depth = stack.length;
  stack.add(level);
  return OutlineEntry(text, line, depth: depth);
}

// ------------------------------------------------------------------ code

typedef _LineMatcher = String? Function(String line);

List<OutlineEntry> _code(String text, _LineMatcher match) {
  final out = <OutlineEntry>[];
  final indents = <int>[];
  final lines = text.split('\n');
  var inBlockComment = false;
  for (var i = 0; i < lines.length; i++) {
    final raw = lines[i].replaceAll('\r', '');
    final trimmed = raw.trimLeft();
    if (inBlockComment) {
      if (trimmed.contains('*/')) inBlockComment = false;
      continue;
    }
    if (trimmed.startsWith('/*') && !trimmed.contains('*/')) {
      inBlockComment = true;
      continue;
    }
    // Comments and attributes never declare a symbol.
    if (trimmed.isEmpty || trimmed.startsWith('//') || trimmed.startsWith('#') || trimmed.startsWith('*')) continue;
    final name = match(raw);
    if (name == null) continue;
    final indent = _indentOf(raw);
    while (indents.isNotEmpty && indents.last >= indent) {
      indents.removeLast();
    }
    out.add(OutlineEntry(name, i + 1, depth: indents.length));
    indents.add(indent);
  }
  return out;
}

int _indentOf(String s) {
  var n = 0;
  for (final c in s.codeUnits) {
    if (c == 0x20) {
      n++;
    } else if (c == 0x09) {
      n += 4;
    } else {
      break;
    }
  }
  return n;
}

const _notNames = {
  'if', 'for', 'while', 'switch', 'catch', 'return', 'function', 'else', 'do', 'try', 'with', 'new', 'await',
  'throw', 'typeof', 'case', 'yield', 'super', 'this', 'assert', 'print', 'sizeof', 'loop', 'match', 'in', 'of',
  'constructor', 'delete',
};

final _tsFunction = RegExp(r'^\s*(?:export\s+)?(?:default\s+)?(?:declare\s+)?(?:async\s+)?function\s*\*?\s*([A-Za-z_$][\w$]*)');
final _tsClass = RegExp(r'^\s*(?:export\s+)?(?:default\s+)?(?:declare\s+)?(?:abstract\s+)?class\s+([A-Za-z_$][\w$]*)');
final _tsType = RegExp(r'^\s*(?:export\s+)?(?:declare\s+)?(?:interface|type|enum|namespace)\s+([A-Za-z_$][\w$]*)');
final _tsArrow = RegExp(
  r'^\s*(?:export\s+)?(?:const|let|var)\s+([A-Za-z_$][\w$]*)\s*(?::[^=]+)?=\s*(?:async\s+)?(?:function\b|(?:<[^>]*>)?\([^)]*\)\s*(?::[^=]+)?=>|[A-Za-z_$][\w$]*\s*=>)',
);
final _tsMethod = RegExp(
  r'^\s+(?:(?:public|private|protected|static|async|readonly|override|abstract|get|set)\s+)*\*?([A-Za-z_$][\w$]*)\s*(?:<[^>]*>)?\s*\([^)]*\)?\s*(?::\s*[^={;]+)?\s*\{\s*$',
);

String? _tsLine(String line) {
  for (final re in [_tsFunction, _tsClass, _tsType, _tsArrow]) {
    final m = re.firstMatch(line);
    if (m != null) return m.group(1);
  }
  final m = _tsMethod.firstMatch(line);
  if (m != null && !_notNames.contains(m.group(1))) return m.group(1);
  return null;
}

final _dartType = RegExp(
  r'^\s*(?:(?:abstract|sealed|final|base|interface|mixin)\s+)*(?:class|mixin|enum|extension(?:\s+type)?)\s+([A-Za-z_]\w*)',
);
final _dartExtUnnamed = RegExp(r'^\s*extension\s+on\s+');
final _dartFunction = RegExp(
  r'^\s*(?:(?:static|external|factory|const|late|final|@override)\s+)*(?:[A-Za-z_][\w<>?,.\[\] ]*?\s+)?([A-Za-z_]\w*(?:\.[A-Za-z_]\w*)?)\s*(?:<[^<>()]*>)?\s*\(',
);

String? _dartLine(String line) {
  if (_dartExtUnnamed.hasMatch(line)) return null;
  final t = _dartType.firstMatch(line);
  if (t != null) return t.group(1);
  final trimmed = line.trim();
  if (trimmed.endsWith(';') || trimmed.startsWith('return') || trimmed.startsWith('@')) return null;
  if (!(trimmed.endsWith('{') || trimmed.contains('=>') || trimmed.endsWith('(') || trimmed.endsWith(',') ||
      trimmed.endsWith('async {') || trimmed.endsWith(') async'))) {
    return null;
  }
  final first = RegExp(r'^[A-Za-z_]\w*').firstMatch(trimmed)?.group(0);
  if (first != null && _notNames.contains(first)) return null;
  if (trimmed.contains(' = ') && !trimmed.contains('=>')) return null;
  final m = _dartFunction.firstMatch(line);
  if (m == null) return null;
  final name = m.group(1)!;
  if (_notNames.contains(name)) return null;
  // A call inside an expression (`foo(bar) {` never starts a member; only
  // declarations have a type or start the line at member indentation).
  if (trimmed.startsWith('$name(') && _indentOf(line) > 4 && !name.contains('.')) return null;
  return name;
}

final _goFunc = RegExp(r'^func\s+(?:\(([^)]*)\)\s*)?([A-Za-z_]\w*)');
final _goType = RegExp(r'^type\s+([A-Za-z_]\w*)\s+(?:struct|interface)');

String? _goLine(String line) {
  final f = _goFunc.firstMatch(line);
  if (f != null) {
    final recv = f.group(1);
    if (recv == null) return f.group(2);
    final t = RegExp(r'\*?\s*([A-Za-z_]\w*)\s*(?:\[[^\]]*\])?\s*$').firstMatch(recv.trim())?.group(1);
    return t == null ? f.group(2) : '$t.${f.group(2)}';
  }
  return _goType.firstMatch(line)?.group(1);
}

final _rustFn = RegExp(r'^\s*(?:pub(?:\([^)]*\))?\s+)?(?:const\s+)?(?:async\s+)?(?:unsafe\s+)?(?:extern\s+"[^"]*"\s+)?fn\s+([A-Za-z_]\w*)');
final _rustType = RegExp(r'^\s*(?:pub(?:\([^)]*\))?\s+)?(?:struct|enum|trait|mod|union)\s+([A-Za-z_]\w*)');
final _rustImpl = RegExp(r'^\s*impl(?:<[^>]*>)?\s+(.+?)\s*(?:\{|where|$)');

String? _rustLine(String line) {
  final f = _rustFn.firstMatch(line);
  if (f != null) return f.group(1);
  final t = _rustType.firstMatch(line);
  if (t != null) return t.group(1);
  final i = _rustImpl.firstMatch(line);
  if (i != null) return 'impl ${i.group(1)!.trim()}';
  return null;
}

final _pyDef = RegExp(r'^\s*(?:async\s+)?def\s+([A-Za-z_]\w*)');
final _pyClass = RegExp(r'^\s*class\s+([A-Za-z_]\w*)');

String? _pyLine(String line) => _pyDef.firstMatch(line)?.group(1) ?? _pyClass.firstMatch(line)?.group(1);
