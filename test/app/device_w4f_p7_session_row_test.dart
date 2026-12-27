// Wave 4 final re-test (device lane): a row of P7's Sessions tab opens that
// computer's live session (`/session/:cid/:sid`), not the old
// `/session/:sid` route, which has no computer and shows the mock screen.

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/screens/phone_c/p7.dart';

import '../features/computers/ui/support.dart';

void main() {
  testWidgets('P7 Sessions tab row → /session/:cid/:sid', (t) async {
    final store = FakeStore([saved()], {'mb': 'tok-mb'});
    final links = FakeLinks()
      ..set(
        'mb',
        up(
          sessions: [
            {'id': 's1', 'label': 'zsh', 'status': 'blocked', 'ws': 'win-1'},
          ],
          workspaces: [ws('win-1', '/Users/me/work/web-app', sessions: 1, blocked: 1)],
        ),
      );
    await pumpRouter(
      t,
      testRouter('/computers/mb', {'/computers/:cid': (s) => P7Screen(computerId: s.pathParameters['cid']!)}),
      overrides: liveOverrides(store, links),
    );
    await t.tap(find.text('Sessions'));
    await t.pumpAndSettle();
    await t.tap(find.text('zsh'));
    await t.pumpAndSettle();
    expect(find.text('at /session/mb/s1'), findsOneWidget);
  });
}
