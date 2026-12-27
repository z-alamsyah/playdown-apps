// Syntax colours for the code view: re_highlight (highlight.js port) turns
// the text into scopes, folded onto the mockup's four code colours
// (`.kw` keyword, `.str` string, `.fn` function, `.cm` comment; the rest
// plain). The edit field (re_editor) gets the same colours through
// [editorCodeTheme].
//
// Owner: W4-C (editor).

import 'package:flutter/widgets.dart';
import 'package:re_highlight/re_highlight.dart';

import '../../../app/theme/tokens.dart';
import '../../../data/models.dart' show CodeToken, CodeTokenKind;
import 're_highlight_langs.dart';

/// The kind a highlight.js scope is drawn as; null = the enclosing kind.
CodeTokenKind? kindOfScope(String? scope) {
  if (scope == null) return null;
  final s = scope.split(' ').first;
  final base = s.split('.').first;
  if (s.startsWith('title') || base == 'function' || base == 'attribute' || base == 'type' || base == 'class') {
    return CodeTokenKind.function;
  }
  return switch (base) {
    'comment' || 'doc' || 'quote' => CodeTokenKind.comment,
    'string' || 'regexp' || 'number' || 'symbol' || 'link' || 'attr' || 'char' || 'bullet' => CodeTokenKind.string,
    'keyword' || 'literal' || 'meta' || 'selector-tag' || 'section' || 'name' || 'tag' || 'built_in' => CodeTokenKind.keyword,
    'params' || 'subst' || 'variable' || 'property' || 'operator' || 'punctuation' => CodeTokenKind.plain,
    _ => null,
  };
}

Highlight? _hl;

Highlight get _highlighter {
  final h = _hl;
  if (h != null) return h;
  final n = Highlight()..registerLanguages(editorLanguages);
  _hl = n;
  return n;
}

/// Bigger texts are shown without colours (the phone would stall).
const maxHighlightChars = 400 * 1024;

/// [text] split into lines of coloured tokens. [language] is a key of
/// [editorLanguages]; null or unknown = plain.
List<List<CodeToken>> highlightLines(String text, String? language) {
  final lines = text.split('\n');
  if (language == null || !editorLanguages.containsKey(language) || text.length > maxHighlightChars) {
    return [for (final l in lines) l.isEmpty ? const <CodeToken>[] : [CodeToken(_untab(l))]];
  }
  try {
    final r = _highlighter.highlight(code: text, language: language);
    final out = _LineRenderer();
    r.render(out);
    final got = out.finish();
    // The renderer and the split must agree on the line count.
    while (got.length < lines.length) {
      got.add(const []);
    }
    return got.length > lines.length ? got.sublist(0, lines.length) : got;
  } catch (_) {
    return [for (final l in lines) l.isEmpty ? const <CodeToken>[] : [CodeToken(_untab(l))]];
  }
}

String _untab(String s) => s.replaceAll('\r', '');

class _LineRenderer implements HighlightRenderer {
  final List<List<CodeToken>> _lines = [[]];
  final List<CodeTokenKind> _stack = [CodeTokenKind.plain];

  @override
  void addText(String text) {
    final kind = _stack.last;
    final parts = text.split('\n');
    for (var i = 0; i < parts.length; i++) {
      if (i > 0) _lines.add([]);
      final p = _untab(parts[i]);
      if (p.isEmpty) continue;
      final line = _lines.last;
      if (line.isNotEmpty && line.last.kind == kind) {
        line[line.length - 1] = CodeToken(line.last.text + p, kind);
      } else {
        line.add(CodeToken(p, kind));
      }
    }
  }

  @override
  void openNode(DataNode node) => _stack.add(kindOfScope(node.scope) ?? _stack.last);

  @override
  void closeNode(DataNode node) {
    if (_stack.length > 1) _stack.removeLast();
  }

  List<List<CodeToken>> finish() => _lines;
}

/// The same colours for re_editor's [CodeHighlightTheme] (scope → style).
Map<String, TextStyle> editorScopeStyles() {
  const kw = TextStyle(color: PdColors.codeKeyword);
  const str = TextStyle(color: PdColors.codeString);
  const fn = TextStyle(color: PdColors.codeFunction);
  const cm = TextStyle(color: PdColors.codeComment);
  return const {
    'keyword': kw,
    'literal': kw,
    'meta': kw,
    'selector-tag': kw,
    'section': kw,
    'name': kw,
    'tag': kw,
    'built_in': kw,
    'string': str,
    'regexp': str,
    'number': str,
    'symbol': str,
    'link': str,
    'attr': str,
    'bullet': str,
    'title': fn,
    'title.function': fn,
    'title.class': fn,
    'function': fn,
    'attribute': fn,
    'type': fn,
    'comment': cm,
    'doc': cm,
    'quote': cm,
  };
}
