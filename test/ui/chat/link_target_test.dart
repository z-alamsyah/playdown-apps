// What a link, a code span and plain text in a message point at.

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/ui/chat/link_target.dart';

String? _of(String s) => switch (linkTarget(s)) {
  WebTarget(:final url) => 'web $url',
  FileTarget(:final path) => 'file $path',
  null => null,
};

void main() {
  test('links and code spans', () {
    for (final (text, want) in const [
      ('https://a.com/x?y=1#z', 'web https://a.com/x?y=1#z'),
      ('localhost:5173', 'web http://localhost:5173'),
      ('localhost:3000/login', 'web http://localhost:3000/login'),
      ('192.168.1.4:8080/', 'web http://192.168.1.4:8080/'),
      ('mac.local:7499', 'web http://mac.local:7499'),
      ('github.com/a/b', 'web https://github.com/a/b'),
      ('/Users/me/web/src/a.ts', 'file /Users/me/web/src/a.ts'),
      ('/Users/me/My Docs/a.ts:12:3', 'file /Users/me/My Docs/a.ts'),
      ('file:///Users/me/My%20Docs/a.ts', 'file /Users/me/My Docs/a.ts'),
      ('src/a.ts:12', 'file src/a.ts'),
      ('docs/a.md#L5', 'file docs/a.md'),
      ('src/a.ts:12-40', 'file src/a.ts'),
      ('docs/my%20plan.html', 'file docs/my plan.html'),
      ('/Users/me/My%20Docs/plan.html', 'file /Users/me/My Docs/plan.html'),
      ('docs/plan.html#costs', 'file docs/plan.html'),
      ('docs/50%.md', 'file docs/50%.md'),
      ('./run.sh', 'file ./run.sh'),
      ('~/notes', 'file ~/notes'),
      ('README.md', 'file README.md'),
      ('lib/app', 'file lib/app'),
      (r'C:\web\a.ts', r'file C:\web\a.ts'),
      ('/compact', null),
      ('pnpm test', null),
      ('git add src/a.ts', null),
      ('src/**/*.ts', null),
      ('a = b/c', null),
      ('1.2.3', null),
      ('localhost', null),
      ('// comment', null),
      ('mailto:a@b.co', null),
      ('', null),
    ]) {
      expect(_of(text), want, reason: text);
    }
  });

  test('plain text: clear shapes only; the text stays whole', () {
    List<String> links(String s) {
      final parts = linksIn(s).toList();
      expect(parts.map((p) => p.$1).join(), s);
      return [for (final (t, link) in parts) if (link) t];
    }

    expect(links('See src/app/main.ts:12, then open localhost:3000/login.'), ['src/app/main.ts:12', 'localhost:3000/login']);
    expect(links('(/Users/me/web/README.md)'), ['/Users/me/web/README.md']);
    expect(links('Saved in /Volumes/Projects/app/build and ~/Documents/x.pdf'), ['/Volumes/Projects/app/build', '~/Documents/x.pdf']);
    expect(links('file di docs/panduan.md.'), ['docs/panduan.md']);
    expect(links('read/write and/or 24/7, 1.5/2.5, at 10:30'), isEmpty);
    expect(links('GET /api/users returns 200'), isEmpty);
    expect(links('nothing here'), isEmpty);
    expect(links(''), isEmpty);
  });
}
