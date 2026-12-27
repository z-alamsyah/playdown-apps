// ⋮ Format JSON / Minify JSON (port of `transformActiveJson`,
// `PD/src/lib/stores/groups.svelte.ts`): parse, re-print with two spaces or
// none, and say what happened ("Already formatted", "JSON formatted ✓",
// "Invalid JSON (line N): …").
//
// Owner: W4-C (editor).

import 'dart:convert';

import 'editor_texts.dart';

/// The result of a JSON transform: [text] (null when the source is not
/// JSON), the message to show, and [errorOffset] (where parsing stopped).
class JsonResult {
  const JsonResult({this.text, required this.message, this.errorOffset, this.errorLine, this.changed = false});
  final String? text;
  final String message;
  final int? errorOffset;
  final int? errorLine;
  final bool changed;
  bool get ok => text != null;
}

JsonResult formatJson(String source) => _transform(source, const JsonEncoder.withIndent('  '));

JsonResult minifyJson(String source) => _transform(source, const JsonEncoder());

JsonResult _transform(String source, JsonEncoder encoder) {
  Object? parsed;
  try {
    parsed = jsonDecode(source);
  } on FormatException catch (e) {
    final off = e.offset;
    int? line;
    if (off != null) {
      final pos = off.clamp(0, source.length);
      line = '\n'.allMatches(source.substring(0, pos)).length + 1;
    }
    return JsonResult(
      message: EditorTexts.invalidJson(line, e.message),
      errorOffset: off,
      errorLine: line,
    );
  }
  // A final newline stays (files usually end with one; git diffs stay small).
  final out = encoder.convert(parsed) + (source.endsWith('\n') ? '\n' : '');
  final same = out == source;
  return JsonResult(text: out, message: same ? EditorTexts.alreadyFormatted : EditorTexts.jsonFormatted, changed: !same);
}
