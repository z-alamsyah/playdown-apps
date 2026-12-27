// Wave 4 integrator wiring: the phone search page turned into a tablet opens
// the folder with its Search panel (W4-D integration step 2), on "Find file"
// for a names search and on "Search in files" otherwise.

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/router.dart';
import 'package:playdown_mobile/data/mock/providers.dart' show TabletPanel, tabletLayoutProvider;
import 'package:playdown_mobile/features/search/search.dart';

import '../screens/tablet_b/w2d_support.dart';

void main() {
  group('phone search page -> tablet', () {
    test('maps to the folder with the Search panel', () {
      expect(
        phoneToTablet(Uri.parse(SearchRoutes.page('pc-1', '/r'))),
        Routes.tFolderOf('pc-1', '/r', panel: Routes.tPanelSearch),
      );
      expect(
        phoneToTablet(Uri.parse(SearchRoutes.page('pc-1', '/r', mode: SearchMode.all))),
        Routes.tFolderOf('pc-1', '/r', panel: Routes.tPanelSearch),
      );
      expect(
        phoneToTablet(Uri.parse(SearchRoutes.page('pc-1', '/r', mode: SearchMode.names))),
        Routes.tFolderOf('pc-1', '/r', panel: Routes.tPanelFindFile),
      );
      // Browse and edit open the folder as before.
      expect(phoneToTablet(Uri.parse('/files/pc-1?root=%2Fr&path=src')), Routes.tFolderOf('pc-1', '/r'));
    });

    test('tFolderOf joins session and panel', () {
      expect(Routes.tFolderOf('a', '/r', session: 's 1', panel: 'find'), '/t/folder/a/%2Fr?session=s+1&panel=find');
      expect(Routes.tFolderOf('a', '/r'), '/t/folder/a/%2Fr');
    });

    for (final (panel, mode) in [
      (Routes.tPanelFindFile, SearchPanelMode.files),
      (Routes.tPanelSearch, SearchPanelMode.contents),
    ]) {
      testWidgets('?panel=$panel opens the live Search panel on $mode', (t) async {
        final source = MemorySearchSource({'$officeRoot/src/list.ts': 'export const listChats = 1;\n'});
        await pumpTabletApp(t, Routes.tFolderOf('office', officeRoot, panel: panel), [
          ...liveOverrides(twoComputers()),
          searchSourceProvider.overrideWithValue(source),
        ]);
        final p = t.widget<LiveSearchPanel>(find.byType(LiveSearchPanel));
        expect(p.initialMode, mode);
        expect(containerOf(t).read(tabletLayoutProvider).panel, TabletPanel.search);
      });
    }
  });
}
