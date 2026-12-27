// Location of the phone search page, for the integrator's router (the
// router is integrator-owned; these only build and read the location).
//
//   /files/<cid>/search?root=<abs root>[&mode=all][&q=<text>]
//
// `mode=all` = P7c 🔍 (names + contents); absent = P7 Search (contents).
// Sibling of W4-B's `/files/:cid?root&path` and `/files/:cid/edit`.
//
// Owner: W4-D (search).

import 'ui/search_view.dart';

abstract final class SearchRoutes {
  /// GoRoute path.
  static const path = '/files/:cid/search';

  static String page(String computer, String root, {SearchMode mode = SearchMode.contents, String? query}) {
    final b = StringBuffer('/files/${Uri.encodeComponent(computer)}/search?root=${Uri.encodeQueryComponent(root)}');
    if (mode == SearchMode.all) b.write('&mode=all');
    if (mode == SearchMode.names) b.write('&mode=names');
    if (query != null && query.isNotEmpty) b.write('&q=${Uri.encodeQueryComponent(query)}');
    return b.toString();
  }

  /// The mode of a `mode` query value.
  static SearchMode modeOf(String? value) => switch (value) {
    'all' => SearchMode.all,
    'names' => SearchMode.names,
    _ => SearchMode.contents,
  };
}
