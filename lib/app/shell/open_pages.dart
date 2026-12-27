// Going to a page that may still be open under the current one.

import 'package:go_router/go_router.dart';

Uri uriOfMatch(RouteMatchBase m, Uri base) => m is ImperativeRouteMatch ? m.matches.uri : base;

/// Goes back to the newest open page [same] accepts, as it was left. False
/// when there is none.
bool backToPage(GoRouter router, bool Function(Uri uri) same) {
  final list = router.routerDelegate.currentConfiguration;
  final open = [for (final m in list.matches) uriOfMatch(m, list.uri)];
  // Only pushed pages are one match each; the first ones are one location.
  final i = open.lastIndexWhere(same);
  if (i < 0) return false;
  for (var n = open.length - 1; n > i && router.canPop(); n--) {
    router.pop();
  }
  return true;
}
