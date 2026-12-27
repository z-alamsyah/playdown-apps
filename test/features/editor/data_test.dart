// Pure data of the editor: file kinds, highlight, outline, JSON, diff, find,
// notes prompt. Owner: W4-C (editor).

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/models.dart';
import 'package:playdown_mobile/features/editor/data/editor_texts.dart';
import 'package:playdown_mobile/features/editor/data/file_kind.dart';
import 'package:playdown_mobile/features/editor/data/find.dart';
import 'package:playdown_mobile/features/editor/data/highlight.dart';
import 'package:playdown_mobile/features/editor/data/json_tools.dart';
import 'package:playdown_mobile/features/editor/data/line_diff.dart';
import 'package:playdown_mobile/features/editor/data/notes.dart';
import 'package:playdown_mobile/features/editor/data/outline.dart';
import 'package:playdown_mobile/features/editor/ui/code_view.dart';

import 'fixtures.dart';

void main() {
  group('file kind', () {
    test('kinds and languages', () {
      expect(fileKindOf('/a/README.md'), FileKind.markdown);
      expect(fileKindOf('/a/package.json'), FileKind.json);
      expect(fileKindOf('/a/logo.PNG'), FileKind.image);
      expect(fileKindOf('/a/src/list.ts'), FileKind.code);
      expect(fileKindOf('/a/Dockerfile'), FileKind.code);
      expect(fileKindOf('/a/notes.txt'), FileKind.text);
      expect(hasPreview('/a/x.md'), isTrue);
      expect(hasPreview('/a/x.html'), isFalse); // D-9
      expect(languageOf('/a/list.ts'), 'typescript');
      expect(languageOf('/a/main.dart'), 'dart');
      expect(languageOf('/a/x.txt'), isNull);
    });

    test('paths', () {
      expect(relativePath('/w/web-app', '/w/web-app/src/chats/list.ts'), 'src/chats/list.ts');
      expect(relativePath('/w/web-app', '/other/x.ts'), '/other/x.ts');
      expect(dirPartsOf('/w/web-app', '/w/web-app/src/chats/list.ts'), ['src', 'chats']);
      expect(dirPartsOf('/w/web-app', '/w/web-app/README.md'), isEmpty);
      expect(fileBaseName('/w/web-app/src/list.ts'), 'list.ts');
      expect(formatSize(4198), '4.1 KB');
      expect(formatSize(3 * 1024 * 1024), '3.0 MB');
    });
  });

  group('highlight', () {
    test('typescript gets the mockup colours', () {
      final lines = highlightLines(listTs, 'typescript');
      expect(lines.length, listTs.split('\n').length);
      // line 1: import { db } from "../db";
      final l1 = lines[0];
      expect(l1.first.text, 'import');
      expect(l1.first.kind, CodeTokenKind.keyword);
      expect(l1.any((t) => t.kind == CodeTokenKind.string && t.text.contains('../db')), isTrue);
      // line 3 is a comment
      expect(lines[2].single.kind, CodeTokenKind.comment);
      // line 4 declares listChats
      expect(lines[3].any((t) => t.text == 'listChats' && t.kind == CodeTokenKind.function), isTrue);
      // the text is kept
      for (var i = 0; i < lines.length; i++) {
        expect(lines[i].map((t) => t.text).join(), listTs.split('\n')[i]);
      }
    });

    test('plain text and unknown language', () {
      final l = highlightLines('a\n\nb', null);
      expect(l.length, 3);
      expect(l[1], isEmpty);
      expect(l[2].single.text, 'b');
    });
  });

  group('outline', () {
    test('typescript symbols with nesting', () {
      final o = outlineOf(listTs, 'typescript');
      expect(o.map((e) => e.name), ['listChats', 'canRead', 'exportCompany', 'filterPrivate', 'searchMessages', 'Exporter', 'run']);
      expect(o.first.line, 4);
      expect(o.firstWhere((e) => e.name == 'run').depth, 1);
      expect(currentSymbol(o, 1), -1);
      expect(currentSymbol(o, 5), 0);
      expect(currentSymbol(o, 13), 1);
      expect(currentSymbol(o, 23), 3);
    });

    test('markdown headings (desktop rules)', () {
      const md = '---\ntitle: x\n---\n# web-app\n\ntext\n\n```\n# not a heading\n```\n## Run it\n### Deep\n## Chats ##\n';
      final o = outlineOf(md, 'markdown');
      expect(o, const [
        OutlineEntry('web-app', 4),
        OutlineEntry('Run it', 11, depth: 1),
        OutlineEntry('Deep', 12, depth: 2),
        OutlineEntry('Chats', 13, depth: 1),
      ]);
    });

    test('dart, go, rust, python', () {
      const dart = 'class Foo {\n  void bar() {\n    if (x) {\n      call(1);\n    }\n  }\n  int get baz => 1;\n}\n\nFuture<void> main() async {\n  return run();\n}\n';
      expect(outlineOf(dart, 'dart').map((e) => '${e.name}/${e.depth}'), ['Foo/0', 'bar/1', 'main/0']);
      const go = 'package x\n\ntype Server struct {\n}\n\nfunc (s *Server) Run() error {\n}\n\nfunc main() {\n}\n';
      expect(outlineOf(go, 'go').map((e) => e.name), ['Server', 'Server.Run', 'main']);
      const rs = 'pub struct A;\nimpl A {\n    pub fn new() -> Self { A }\n}\nfn main() {}\n';
      expect(outlineOf(rs, 'rust').map((e) => '${e.name}/${e.depth}'), ['A/0', 'impl A/0', 'new/1', 'main/0']);
      const py = 'class A:\n    def f(self):\n        pass\n\nasync def g():\n    pass\n';
      expect(outlineOf(py, 'python').map((e) => '${e.name}/${e.depth}'), ['A/0', 'f/1', 'g/0']);
    });
  });

  group('json', () {
    test('format, minify, already formatted', () {
      final f = formatJson('{"a":1,"b":[true,null]}');
      expect(f.text, '{\n  "a": 1,\n  "b": [\n    true,\n    null\n  ]\n}');
      expect(f.message, EditorTexts.jsonFormatted);
      expect(formatJson(f.text!).message, EditorTexts.alreadyFormatted);
      expect(minifyJson(f.text!).text, '{"a":1,"b":[true,null]}');
      expect(formatJson('{"a":1}\n').text, '{\n  "a": 1\n}\n');
    });

    test('invalid JSON names the line', () {
      final r = formatJson('{\n  "a": 1,\n  "b": \n}');
      expect(r.ok, isFalse);
      expect(r.message, startsWith('Invalid JSON (line 4)'));
      expect(r.errorLine, 4);
    });
  });

  group('diff', () {
    test('gutter: added, modified, deleted', () {
      const head = 'a\nb\nc\nd\ne';
      expect(gutterMarks(head, head), isEmpty);
      expect(gutterMarks(head, 'a\nb\nX\nc\nd\ne'), {3: GutterMark.added});
      expect(gutterMarks(head, 'a\nB\nc\nd\ne'), {2: GutterMark.modified});
      expect(gutterMarks(head, 'a\nb\nd\ne'), {3: GutterMark.deleted});
    });

    test('rows with context and gaps', () {
      final a = List.generate(20, (i) => 'l$i').join('\n');
      final b = a.replaceFirst('l10', 'L10');
      final rows = diffRows(a, b, context: 2);
      expect(rows.first.kind, DiffRowKind.gap);
      expect(rows.first.skipped, 8);
      expect(rows.where((r) => r.kind == DiffRowKind.removed).single.text, 'l10');
      expect(rows.where((r) => r.kind == DiffRowKind.added).single.text, 'L10');
      expect(rows.last.kind, DiffRowKind.gap);
      expect(diffRows(a, a), isEmpty);
    });

    test('Myers finds the shortest script', () {
      final ops = diffLines('a b c a b b a'.split(' '), 'c b a b a c'.split(' '));
      final edits = ops.where((o) => o.kind != DiffKind.equal).length;
      expect(edits, 5); // the classic example: D = 5
    });
  });

  group('find', () {
    test('matches, replace one, replace all', () {
      const t = 'canRead(x)\nfoo CANREAD canRead';
      final ms = findMatches(t, 'canread');
      expect(ms, const [FindMatch(0, 0, 7), FindMatch(1, 4, 11), FindMatch(1, 12, 19)]);
      expect(replaceMatch(t, ms[1], 'ok'), 'canRead(x)\nfoo ok canRead');
      final (all, n) = replaceAllMatches(t, 'canRead', 'mayRead');
      expect(n, 3);
      expect(all, 'mayRead(x)\nfoo mayRead mayRead');
      expect(findMatches(t, ''), isEmpty);
      expect(firstMatchFrom(ms, 1), 1);
    });

    test('find marks split tokens', () {
      final toks = applyFindMarks(const [CodeToken('export function', CodeTokenKind.keyword), CodeToken(' canRead(')], [(16, 23, true)]);
      expect(toks.map((t) => t.text), ['export function', ' ', 'canRead', '(']);
      expect(toks[2].find, FindMark.current);
      expect(toks[2].kind, CodeTokenKind.plain);
    });
  });

  group('notes prompt', () {
    test('same text as the desktop formatPrompt', () {
      final p = formatNotesPrompt({
        '/w/web-app/src/chats/list.ts': const [
          EditorNote(id: 'b', line: 59, quote: '  return  rows.filter(x);', text: 'Also\nthis', created: 2),
          EditorNote(id: 'a', line: 58, quote: 'export function filterPrivate(user, rows) {', text: 'Drop left chats.', created: 1),
        ],
      }, (p) => relativePath('/w/web-app', p));
      expect(
        p,
        'Apply the following review feedback. For each item, locate the quoted text near the given line and revise it according to the comment.\n'
        '\n## src/chats/list.ts\n'
        '1. Line 59 — "export function filterPrivate(user, rows) {"\n   Drop left chats.\n'
        '2. Line 60 — "return rows.filter(x);"\n   Also\n   this',
      );
      expect(formatNotesPrompt(const {}, (p) => p), '');
    });
  });

  test('absolutePath joins relative route paths', () {
    expect(absolutePath('/w/web-app', 'src/a.ts'), '/w/web-app/src/a.ts');
    expect(absolutePath('/w/web-app/', 'a.ts'), '/w/web-app/a.ts');
    expect(absolutePath('/w/web-app', '/etc/x'), '/etc/x');
    expect(absolutePath(r'C:\code\app', 'src/a.ts'), r'C:\code\app\src\a.ts');
    expect(absolutePath(r'C:\code\app', r'D:\x.txt'), r'D:\x.txt');
  });
}
