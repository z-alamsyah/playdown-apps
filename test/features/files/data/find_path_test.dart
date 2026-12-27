// Finding a file that a chat names, on a fake computer.

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/features/files/data/errors.dart';
import 'package:playdown_mobile/features/files/data/files_repo.dart';
import 'package:playdown_mobile/features/files/data/find_path.dart';

import 'fakes.dart';

void main() {
  const root = '/Users/me/web';
  late FakeFilesLink link;
  late FilesRepo repo;

  setUp(() {
    final fs = FakeFs()
      ..file('$root/README.md', '')
      ..file('$root/src/app/main.ts', '')
      ..file('$root/src/index.ts', '')
      ..file('$root/docs/index.ts', '')
      ..file('/Users/me/notes/a.md', '');
    link = FakeFilesLink(fs: fs);
    repo = FilesRepo(linkOf: () => link);
  });

  Future<String?> find(String raw, {String? cwd}) async {
    final f = await findPath(repo, raw, root: root, cwd: cwd);
    return f == null ? null : (f.several > 0 ? 'several ${f.several}' : '${f.path}${f.isDir ? '/' : ''}');
  }

  test('in full, from the working folder, from the root, from home', () async {
    expect(await find('$root/src/index.ts'), '$root/src/index.ts');
    expect(await find('app/main.ts', cwd: '$root/src'), '$root/src/app/main.ts');
    expect(await find('src/app/main.ts', cwd: '$root/src'), '$root/src/app/main.ts');
    expect(await find('../docs/./index.ts', cwd: '$root/src'), '$root/docs/index.ts');
    expect(await find('src/app/'), '$root/src/app/');
    expect(await find('~/notes/a.md'), '/Users/me/notes/a.md');
    expect(await find(root), '$root/');
  });

  test('a name only: the one file that fits; several or none is said', () async {
    expect(await find('main.ts'), '$root/src/app/main.ts');
    expect(await find('index.ts'), 'several 2');
    expect(await find('src/nope.ts'), isNull);
    expect(await find('/Users/me/web/nope/x.ts'), isNull);
  });

  test('not connected: an error, not "not found"', () async {
    link.down();
    await expectLater(find('README.md'), throwsA(isA<FilesError>().having((e) => e.kind, 'kind', FilesErrorKind.offline)));
  });
}
