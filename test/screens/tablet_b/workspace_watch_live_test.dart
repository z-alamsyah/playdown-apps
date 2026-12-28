// W4-DEV-7: a live tablet workspace watches its folder AND the computer's
// other folder tabs (S-D7 `fs_watch {keep:true}`), the folder on screen
// newest; switching folder tabs does not unwatch the shared folders; folders
// that leave the bar are unwatched; other computers' folders are not
// watched by this computer; at most 8 per device.

import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/app/router.dart';
import 'package:playdown_mobile/data/link/link.dart' show LinkState;
import 'package:playdown_mobile/features/files/data/cubits.dart';
import 'package:playdown_mobile/features/files/data/files_repo.dart';
import 'package:playdown_mobile/features/sessions/data/sessions.dart';
import 'package:playdown_mobile/screens/tablet_b/workspace.dart' show FolderWorkspace;

import '../../features/files/data/fakes.dart';
import 'w2d_support.dart';

void main() {
  late Map<String, FakeFilesLink> links;

  List<Setup> overrides(SessionsSnapshot s) => [
        ...liveOverrides(s),
        put(FilesLinkOf((cid) => links.putIfAbsent(cid, FakeFilesLink.new))),
      ];

  setUp(() => links = {});

  testWidgets('every folder tab of the computer is watched; the one on screen newest', (t) async {
    await pumpTabletApp(t, Routes.tFolderOf('office', officeRoot), overrides(twoComputers()));
    final repo = containerOf(t).read<FilesRepo>('office');
    expect(repo.watched, [apiRoot, officeRoot]);
    await t.pump();
    expect(links['office']!.watching.toSet(), {officeRoot, apiRoot});
    expect(links['office']!.args('fs_watch').every((a) => a['keep'] == true), isTrue);
    // Studio's folder is on the bar too, but not this computer's.
    expect(links['studio']?.ops('fs_watch') ?? const [], isEmpty);
  });

  testWidgets('switching folder tabs keeps both watched (no fs_unwatch)', (t) async {
    await pumpTabletApp(t, Routes.tFolderOf('office', officeRoot), overrides(twoComputers()));
    final ctx = t.element(find.byType(FolderWorkspace).first);
    GoRouter.of(ctx).go(Routes.tFolderOf('office', apiRoot));
    await t.pumpAndSettle();
    final repo = containerOf(t).read<FilesRepo>('office');
    expect(repo.watched, [officeRoot, apiRoot]);
    expect(links['office']!.ops('fs_unwatch'), isEmpty);
    expect(links['office']!.watching.toSet(), {officeRoot, apiRoot});
    // And back.
    GoRouter.of(t.element(find.byType(FolderWorkspace).first)).go(Routes.tFolderOf('office', officeRoot));
    await t.pumpAndSettle();
    expect(repo.watched.last, officeRoot);
    expect(links['office']!.ops('fs_unwatch'), isEmpty);
  });

  testWidgets('folders joining / leaving the bar are watched / unwatched', (t) async {
    await pumpTabletApp(t, Routes.tFolderOf('office', officeRoot), overrides(twoComputers()));
    final repo = containerOf(t).read<FilesRepo>('office');
    const docsRoot = '/Users/me/work/docs';
    SessionsSnapshot withFolders(List<LiveFolder> folders) => SessionsSnapshot(
          computers: [
            ComputerSessions(
              id: 'office',
              name: 'Office Mac',
              state: LinkState.up,
              kind: 'lan',
              playdown: true,
              sessions: [session('t1', 'Terminal 1')],
              folders: folders,
            ),
          ],
        );
    await setSnapshot(t, withFolders([folder(officeRoot), folder(apiRoot, ws: 'win-2'), folder(docsRoot, ws: 'win-3')]));
    // The new folder is watched, and the one on screen stays the newest.
    expect(repo.watched, [apiRoot, docsRoot, officeRoot]);
    await setSnapshot(t, withFolders([folder(officeRoot), folder(docsRoot, ws: 'win-3')]));
    expect(repo.watched, [docsRoot, officeRoot]);
    await t.pump();
    expect(links['office']!.ops('fs_unwatch'), [apiRoot]);
    expect(links['office']!.watching.toSet(), {officeRoot, docsRoot});
  });

  testWidgets('at most 8 watches per device, the folder on screen always one of them', (t) async {
    final roots = [for (var i = 0; i < 10; i++) '/Users/me/work/p$i'];
    final s = SessionsSnapshot(
      computers: [
        ComputerSessions(
          id: 'office',
          name: 'Office Mac',
          state: LinkState.up,
          kind: 'lan',
          playdown: true,
          sessions: [session('t1', 'Terminal 1', root: roots[9])],
          folders: [for (var i = 0; i < 10; i++) folder(roots[i], ws: 'win-$i')],
        ),
      ],
    );
    await pumpTabletApp(t, Routes.tFolderOf('office', roots[9]), overrides(s));
    final repo = containerOf(t).read<FilesRepo>('office');
    expect(repo.watched.length, 8);
    expect(repo.watched.last, roots[9]);
  });
}
