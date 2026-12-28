// Routes for every screen id. Screen builders never edit this file: each route
// already points at its screen class under lib/screens/<group>/.
//
// Phone routes                         Tablet routes
//   /welcome            P0               /t                    T1 Home
//   /                   P1               /t/folder/:cid/:root  T3 workspace
//   /resume?folder=[&cid=] P3c (live: folder = root, cid = computer)                (?session=<sid> = that tab active,
//                                          ?file=<path>[&line=] = that file tab active,
//                                          ?panel=search|find[&q=] = Search panel)
//   /session/:cid/:sid  P4               /t/computers          T5
//   /session/:cid/:sid/meters P5b        /t/settings           T6
//                                        /t/settings?section=terminal  T6b
//   /computers          P6
//   /computers/:cid     P7  (?tab=meters → P7b)      /t/desk               Desk; while it is chosen,
//                                          /t/folder/… goes there (?cid=&root= and its query)
//   /files/:fid?path=   P7c (mock folder id)
//   /files/:fid/edit?path= P8 (mock folder id)
//   /files/:cid?root=&path=[&show=] P7c live (wave 4: computer id + folder root;
//                                     `show` = the file marked there)
//   /files/:cid/edit?root=&path=[&line=]  P8 live (path relative to root)
//   /files/:cid/search?root=[&mode=all|names][&q=]  search page (FILE-4;
//                                     the page keeps its text in `q`, W4-DEV-12)
//   /browser/:cid[?url=] the browser   /t/browser/:cid[?url=]
//   /settings           P9
//   /pair               pairing Add     /t/pair, /t/pair/scan, /t/pair/wait
//   /pair/scan          QR scanner        (the same screens; they adapt)
//   /pair/wait          Connecting → Approve → Done / Couldn't pair
//
// Route identity (wave 2): a session is computer id + session id, a folder is
// computer id + folder root (the absolute path; `ws` labels are not stable).
// Each segment is URI-encoded (Routes.sessionOf / Routes.tFolderOf). The old
// one-id forms (/session/:sid, /session/:sid/meters, /t/folder/:fid) still
// work: a mock id (gallery, device shots) redirects to the new form; any other
// id is served as before (no computer).
//
// Start: /welcome (P0) while no computer is saved, else / (P1). P0 has no
// tablet twin; on a tablet it is shown centred at phone width.
//
// Pairing links (D-10): `playdown://pair?c=…&a=…&n=…` reaches the router as
// `/?c=…&a=…` (any path with `c` and `a`); it is sent to /pair with the
// same query, where the Add screen opens with the address and code filled
// in (the person presses Connect).
//
// States (sheets, menus, overlays) are not routes: P1b P2 P3 P3b P4a–P4e P5
// on phone; T0 T2 T3b–T3e T4 on tablet. Their screens own them.
//
// /gallery and /gallery/:id show any screen id from lib/screens/registry.dart
// (debug aid for device screenshots; debug builds only, so release builds
// tree-shake the gallery away).
//
// /dev is the debug connect screen (companion address + token → live chats);
// debug builds only, same as the gallery.
//
// Adaptive: shortestSide >= 600 → tablet routes, else phone routes. The
// redirect maps a phone location to its tablet twin and back; on a layout
// switch it maps the top-most page (a pushed P7c / P8 / search page), not
// only the base location under it (W4-DEV-3, [topLocationOf]).
//
// Owner: foundation.

import 'package:flutter/foundation.dart' show kDebugMode, mapEquals;
import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../data/mock/fixtures.dart';
import '../data/models.dart' show Folder, Session;
import '../features/browser/data/address.dart' show isWebPage;
import '../features/browser/ui/browser_screen.dart';
import '../features/editor/editor.dart' show LiveP8Screen;
import '../features/files/ui/files_providers.dart' show FilesRoutes;
import '../features/files/ui/p7c_live.dart';
import '../features/pairing/ui/pair_add_screen.dart';
import '../features/pairing/ui/pair_progress_screen.dart';
import '../features/pairing/ui/pair_routes.dart';
import '../features/pairing/ui/pair_scan_screen.dart';
import '../features/search/search.dart' show SearchMode, SearchRoutes;
import '../features/sessions/data/sessions.dart' show FolderKey;
import 'files_routes.dart';
import '../screens/phone_a/p0.dart';
import '../screens/phone_a/p1.dart';
import '../screens/phone_a/p3c.dart';
import '../screens/phone_b/p4.dart';
import '../screens/phone_b/p5b.dart';
import '../screens/phone_c/p6.dart';
import '../screens/phone_c/p7.dart';
import '../screens/phone_c/p7b.dart';
import '../screens/phone_c/p7c.dart';
import '../screens/phone_c/p8.dart';
import '../screens/phone_c/p9.dart';
import '../screens/registry.dart';
import '../screens/tablet_a/t1.dart';
import '../screens/tablet_a/t5.dart';
import '../screens/tablet_a/t6.dart';
import '../screens/tablet_a/t6b.dart';
import '../screens/tablet_b/desk_screen.dart';
import '../screens/tablet_b/t3.dart';
import '../screens/dev/dev_connect.dart';
import '../screens/gallery.dart';
import 'shell/adaptive.dart';
import 'theme/tokens.dart';

/// A test build for real devices (`--dart-define=PD_LIVE=true`): the /dev
/// connect screen is there in release too (pairing is the normal way in).
const kLiveTest = bool.fromEnvironment('PD_LIVE');
const _devTools = kDebugMode || kLiveTest;

abstract final class Routes {
  static const welcome = '/welcome';
  static const sessions = '/';
  static const resume = '/resume';

  /// P4 for session [sid] on computer [cid].
  static String sessionOf(String cid, String sid) => '/session/${_seg(cid)}/${_seg(sid)}';

  /// P5b for session [sid] on computer [cid].
  static String sessionMetersOf(String cid, String sid) => '${sessionOf(cid, sid)}/meters';

  /// Old one-id form (mock ids redirect to [sessionOf]). Use [sessionOf].
  static String session(String id) => '/session/$id';

  /// Old one-id form (mock ids redirect to [sessionMetersOf]). Use [sessionMetersOf].
  static String sessionMeters(String id) => '/session/$id/meters';
  static const computers = '/computers';
  static String computer(String id, {bool meters = false}) =>
      '/computers/$id${meters ? '?tab=meters' : ''}';
  static String files(String folderId, {String? path}) =>
      '/files/$folderId${path == null ? '' : '?path=${Uri.encodeQueryComponent(path)}'}';
  static String edit(String folderId, String path) =>
      '/files/$folderId/edit?path=${Uri.encodeQueryComponent(path)}';
  static const settings = '/settings';

  /// The browser over the network of computer [cid]; [url] in a new tab.
  static String browser(String cid, {String? url}) =>
      '/browser/${_seg(cid)}${url == null ? '' : '?url=${Uri.encodeQueryComponent(url)}'}';

  static const tHome = '/t';

  /// T3 on the folder [root] (absolute path) of computer [cid]; [session]
  /// opens with that session's tab active; [file] (relative to [root] or
  /// absolute) opens with that file's tab active, at [line] (from 1) when
  /// given (the phone P8 turned into a tablet, W4-DEV-11); [panel] opens
  /// with that side panel ([tPanelSearch] / [tPanelFindFile], wave 4), its
  /// field holding [query] (the phone search page's text, W4-DEV-12).
  static String tFolderOf(
    String cid,
    String root, {
    String? session,
    String? file,
    int? line,
    String? panel,
    String? query,
  }) {
    final q = [
      if (session != null) 'session=${Uri.encodeQueryComponent(session)}',
      if (file != null && file.isNotEmpty) 'file=${Uri.encodeQueryComponent(file)}',
      if (file != null && file.isNotEmpty && line != null && line > 0) 'line=$line',
      if (panel != null) 'panel=${Uri.encodeQueryComponent(panel)}',
      if (panel != null && query != null && query.isNotEmpty) 'q=${Uri.encodeQueryComponent(query)}',
    ];
    return '/t/folder/${_seg(cid)}/${_seg(root)}${q.isEmpty ? '' : '?${q.join('&')}'}';
  }

  /// `?panel=` values of [tFolderOf]: the Search panel on "Search in files"
  /// or on "Find file".
  static const tPanelSearch = 'search';
  static const tPanelFindFile = 'find';

  /// Old one-id form (mock ids redirect to [tFolderOf]). Use [tFolderOf].
  static String tFolder(String id) => '/t/folder/$id';
  static const tComputers = '/t/computers';

  /// Tabs from any folder; opens what the query names, as [tFolderOf]'s.
  static const tDesk = '/t/desk';
  static const tSettings = '/t/settings';
  static const tSettingsTerminal = '/t/settings?section=terminal';

  static const gallery = '/gallery';
  static const dev = '/dev';

  static String _seg(String v) => Uri.encodeComponent(v);
}

/// Finds the folder root of a live session (computer id, session id), for
/// the phone → tablet mapping. Null when unknown.
typedef SessionRootLookup = String? Function(String cid, String sid);

Session? _mockSession(String id) {
  for (final s in Mock.sessions) {
    if (s.id == id) return s;
  }
  return null;
}

Folder? _mockFolder(String id) {
  for (final f in Mock.folders) {
    if (f.id == id) return f;
  }
  return null;
}

/// The mock folder at computer [cid] + root [root] (mock roots are the
/// folders' `path`), or null for a live folder.
Folder? mockFolderAt(String cid, String root) {
  for (final f in Mock.folders) {
    if (f.computerId == cid && f.path == root) return f;
  }
  return null;
}

/// T3's location for a mock folder id (old form when it is not a mock id).
String _tFolderOfMock(String folderId, {String? session}) {
  final f = _mockFolder(folderId);
  return f == null ? Routes.tFolder(folderId) : Routes.tFolderOf(f.computerId, f.path, session: session);
}

/// The new-form location for an old one-id location whose id is a mock id
/// (`/session/:sid`, `/session/:sid/meters`, `/t/folder/:fid`); null when
/// [uri] is not such a location.
String? legacyRedirect(Uri uri) {
  final seg = uri.pathSegments;
  if (seg.length == 2 && seg[0] == 'session') {
    final s = _mockSession(seg[1]);
    if (s != null) return _withQuery(Routes.sessionOf(s.computerId, s.id), uri);
  } else if (seg.length == 3 && seg[0] == 'session' && seg[2] == 'meters') {
    final s = _mockSession(seg[1]);
    if (s != null) return _withQuery(Routes.sessionMetersOf(s.computerId, s.id), uri);
  } else if (seg.length == 3 && seg[0] == 't' && seg[1] == 'folder') {
    final f = _mockFolder(seg[2]);
    if (f != null) return _withQuery(Routes.tFolderOf(f.computerId, f.path), uri);
  }
  return null;
}

String _withQuery(String path, Uri uri) => uri.hasQuery ? '$path?${uri.query}' : path;

/// A location carrying a pairing link (`c` + `a` in the query, D-10).
bool isPairLinkLocation(Uri uri) {
  final q = uri.queryParameters;
  return q.containsKey('c') && q.containsKey('a');
}

/// Maps a phone location to the tablet location showing the same thing.
/// A session opens its folder with its tab active; [sessionRoot] finds a
/// live session's folder (mock sessions are known here).
String phoneToTablet(Uri uri, {SessionRootLookup? sessionRoot}) {
  final seg = uri.pathSegments;
  if (seg.isEmpty) return Routes.tHome;
  switch (seg.first) {
    case 'pair':
      return _withQuery('/t${uri.path}', uri);
    case 'welcome':
      return Routes.tHome;
    case 'session':
      if (seg.length >= 3 && !(seg.length == 3 && seg[2] == 'meters' && _mockSession(seg[1]) != null)) {
        final cid = seg[1], sid = seg[2];
        final mock = _mockSession(sid);
        if (mock != null && mock.computerId == cid) return _tFolderOfMock(mock.folderId, session: sid);
        final root = sessionRoot?.call(cid, sid);
        return root == null ? Routes.tHome : Routes.tFolderOf(cid, root, session: sid);
      }
      if (seg.length > 1) {
        final mock = _mockSession(seg[1]);
        return _tFolderOfMock(mock?.folderId ?? Mock.webApp.id, session: mock?.id);
      }
      return Routes.tHome;
    case 'resume':
      // A live folder (`?folder=<root>&cid=<cid>`) opens that folder.
      final cid = uri.queryParameters['cid'];
      final folder = uri.queryParameters['folder'];
      if (cid != null && folder != null && _mockFolder(folder) == null) return Routes.tFolderOf(cid, folder);
      return _tFolderOfMock(folder ?? Mock.webApp.id);
    case 'computers':
      return Routes.tComputers;
    // Without `url`: it is a tab already.
    case 'browser':
      return '/t${uri.path}';
    case 'files':
      // A live folder (`?root=`; browse, edit or search) opens that folder.
      // The search page opens the folder with its Search panel holding the
      // typed text (W4-D, W4-DEV-12); P8 with its file as the active tab
      // (W4-DEV-11).
      final q = uri.queryParameters;
      final root = q['root'];
      if (seg.length > 1 && root != null && root.isNotEmpty) {
        if (seg.length > 2 && seg[2] == 'search') {
          final names = SearchRoutes.modeOf(q['mode']) == SearchMode.names;
          return Routes.tFolderOf(
            seg[1],
            root,
            panel: names ? Routes.tPanelFindFile : Routes.tPanelSearch,
            query: q['q'],
          );
        }
        if (seg.length > 2 && seg[2] == 'edit') {
          return Routes.tFolderOf(seg[1], root, file: q['path'], line: int.tryParse(q['line'] ?? ''));
        }
        return Routes.tFolderOf(seg[1], root);
      }
      return seg.length > 1 ? _tFolderOfMock(seg[1]) : Routes.tHome;
    case 'settings':
      return Routes.tSettings;
  }
  return Routes.tHome;
}

/// Maps a tablet location to the phone location showing the same thing.
String tabletToPhone(Uri uri) {
  final seg = uri.pathSegments;
  if (seg.length < 2) return Routes.sessions;
  switch (seg[1]) {
    case 'pair':
      return _withQuery(uri.path.substring(2), uri);
    case 'folder':
      if (seg.length > 3) {
        final cid = seg[2], root = seg[3];
        final session = uri.queryParameters['session'];
        if (session != null) return Routes.sessionOf(cid, session);
        final mock = mockFolderAt(cid, root);
        return mock != null ? Routes.files(mock.id) : FilesRoutes.browse(cid, root);
      }
      return seg.length > 2 ? Routes.files(seg[2]) : Routes.sessions;
    case 'desk':
      final cid = uri.queryParameters['cid'], session = uri.queryParameters['session'];
      return cid != null && session != null ? Routes.sessionOf(cid, session) : Routes.sessions;
    case 'computers':
      return Routes.computers;
    case 'browser':
      return uri.path.substring(2);
    case 'settings':
      return Routes.settings;
  }
  return Routes.sessions;
}

/// The location on top of the shown stack when [uri] is that stack's base
/// location (a layout switch re-runs the redirect on the base only): the
/// last page opened with `push` (P7c, P8, the search page), else [uri].
/// A new location (go / push / deep link) is left as it is.
Uri topLocationOf(RouteMatchList current, Uri uri) {
  if (current.isEmpty || current.isError || !_sameLocation(current.uri, uri)) return uri;
  final last = current.matches.last;
  return last is ImperativeRouteMatch ? last.matches.uri : uri;
}

bool _sameLocation(Uri a, Uri b) => a.path == b.path && mapEquals(a.queryParameters, b.queryParameters);

/// [needsWelcome]: true while no computer is saved; then the home locations
/// (`/`, `/t`) open the welcome screen instead (null = never, for tests).
/// [sessionRoot]: a live session's folder root, for the phone → tablet
/// mapping (null = mock sessions only).
/// [onDesk]: Desk is chosen, so folder locations open there (null = never).
GoRouter buildRouter({
  String initialLocation = Routes.sessions,
  bool Function()? needsWelcome,
  SessionRootLookup? sessionRoot,
  bool Function()? onDesk,
  List<NavigatorObserver>? observers,
}) {
  GoRouter? router;
  // The last layout switch that mapped a pushed page: the base location the
  // redirect was given, and where it went. The router parses the old route
  // information more than once for one switch (the MediaQuery change, then
  // the refresh); the later times the new stack is already shown.
  (Uri, String)? switched;
  // A layout switch maps the top-most page (the pushed P7c / P8 / search
  // page), not only the base location the redirect is given (W4-DEV-3).
  String mapLayout(Uri uri, String Function(Uri) map) {
    final r = router;
    if (r == null) return map(uri);
    final current = r.routerDelegate.currentConfiguration;
    if (current.isNotEmpty && _sameLocation(current.uri, uri)) {
      final top = topLocationOf(current, uri);
      final to = map(top);
      switched = identical(top, uri) ? null : (uri, to);
      return to;
    }
    final s = switched;
    if (s != null && _sameLocation(s.$1, uri) && _sameLocation(current.uri, Uri.parse(s.$2))) return s.$2;
    return map(uri);
  }

  // One step of the redirect; null = [uri] is where to be.
  String? step(BuildContext context, Uri uri) {
    final path = uri.path;
    if ((kDebugMode && path.startsWith(Routes.gallery)) || (_devTools && path == Routes.dev)) return null;
    final tablet = isTabletLayout(context);
    final onPair = path == PairRoutes.add ||
        path.startsWith('${PairRoutes.add}/') ||
        path == PairRoutes.tAdd ||
        path.startsWith('${PairRoutes.tAdd}/');
    if (!onPair && isPairLinkLocation(uri)) {
      return _withQuery(tablet ? PairRoutes.tAdd : PairRoutes.add, uri);
    }
    final legacy = legacyRedirect(uri);
    if (legacy != null) return legacy;
    if ((path == Routes.sessions || path == Routes.tHome) && (needsWelcome?.call() ?? false)) {
      return Routes.welcome;
    }
    if (path == Routes.welcome) return null; // both layouts
    final onTabletRoute = path == Routes.tHome || path.startsWith('${Routes.tHome}/');
    if (tablet && !onTabletRoute) return mapLayout(uri, (u) => phoneToTablet(u, sessionRoot: sessionRoot));
    if (!tablet && onTabletRoute) return mapLayout(uri, tabletToPhone);
    final seg = uri.pathSegments;
    if (seg.length == 4 && seg[1] == 'folder' && (onDesk?.call() ?? false)) {
      return Uri(
        path: Routes.tDesk,
        queryParameters: {'cid': seg[2], 'root': seg[3], ...uri.queryParameters},
      ).toString();
    }
    return null;
  }

  return router = GoRouter(
    initialLocation: initialLocation,
    observers: observers,
    refreshListenable: layoutClass,
    // Every step here: this go_router asks once per navigation, and a session
    // on a tablet takes two (its folder, then Desk).
    redirect: (context, state) {
      String? to;
      for (var n = 0; n < 5; n++) {
        final next = step(context, to == null ? state.uri : Uri.parse(to));
        if (next == null || next == to) break;
        to = next;
      }
      return to;
    },
    routes: [
      // ---------------------------------------------------------- phone
      GoRoute(path: Routes.welcome, builder: (context, _) => const _Welcome()),
      GoRoute(
        path: PairRoutes.add,
        builder: (_, s) => PairAddScreen(link: pairLinkFromUri(s.uri)),
        routes: [
          GoRoute(path: 'scan', builder: (_, _) => const PairScanScreen()),
          GoRoute(path: 'wait', builder: (_, _) => const PairProgressScreen()),
        ],
      ),
      GoRoute(path: Routes.sessions, builder: (_, _) => const P1Screen()),
      GoRoute(
        path: Routes.resume,
        builder: (_, s) => P3cScreen(
          folderId: s.uri.queryParameters['folder'] ?? Mock.webApp.id,
          computerId: s.uri.queryParameters['cid'],
        ),
      ),
      GoRoute(
        path: '/session/:cid/:sid',
        builder: (_, s) => P4Screen(sessionId: s.pathParameters['sid']!, computerId: s.pathParameters['cid']),
        routes: [
          GoRoute(
            path: 'meters',
            builder: (_, s) => P5bScreen(sessionId: s.pathParameters['sid']!, computerId: s.pathParameters['cid']),
          ),
        ],
      ),
      // Old one-id form for ids that are not mock ids (no computer).
      GoRoute(path: '/session/:sid', builder: (_, s) => P4Screen(sessionId: s.pathParameters['sid']!)),
      GoRoute(path: Routes.computers, builder: (_, _) => const P6Screen()),
      GoRoute(
        path: '/computers/:cid',
        builder: (_, s) {
          final id = s.pathParameters['cid']!;
          return s.uri.queryParameters['tab'] == 'meters'
              ? P7bScreen(computerId: id)
              : P7Screen(computerId: id);
        },
      ),
      // `root` present = a live folder of computer `fid` (wave 4); else the
      // mock folder id (goldens, gallery).
      GoRoute(
        path: '/files/:fid',
        builder: (_, s) {
          final root = s.uri.queryParameters['root'];
          final path = s.uri.queryParameters['path'] ?? '';
          final fid = s.pathParameters['fid']!;
          if (root == null || root.isEmpty) return P7cScreen(folderId: fid, path: path);
          return FilesRootWatch(
            computer: fid,
            root: root,
            child: P7cLiveScreen(computerId: fid, root: root, path: path, show: s.uri.queryParameters['show'] ?? ''),
          );
        },
        routes: [
          GoRoute(
            path: 'edit',
            builder: (_, s) {
              final q = s.uri.queryParameters;
              final root = q['root'];
              final fid = s.pathParameters['fid']!;
              if (root == null || root.isEmpty) return P8Screen(folderId: fid, path: q['path'] ?? '');
              return FilesRootWatch(
                computer: fid,
                root: root,
                child: LiveP8Screen(
                  computerId: fid,
                  root: root,
                  path: q['path'] ?? '',
                  line: int.tryParse(q['line'] ?? ''),
                  filesRoute: FilesRoutes.browse(fid, root),
                ),
              );
            },
          ),
          GoRoute(
            path: 'search',
            builder: (_, s) {
              final q = s.uri.queryParameters;
              final fid = s.pathParameters['fid']!;
              final root = q['root'] ?? '';
              return FilesRootWatch(
                computer: fid,
                root: root,
                child: LiveSearchRoute(
                  computerId: fid,
                  root: root,
                  mode: SearchRoutes.modeOf(q['mode']),
                  query: q['q'],
                ),
              );
            },
          ),
        ],
      ),
      GoRoute(path: Routes.settings, builder: (_, _) => const P9Screen()),
      GoRoute(path: '/browser/:cid', builder: _browser),

      // --------------------------------------------------------- tablet
      GoRoute(path: Routes.tHome, builder: (_, _) => const T1Screen(), routes: [
        GoRoute(
          path: 'folder/:cid/:root',
          builder: (_, s) {
            final cid = s.pathParameters['cid']!;
            final root = s.pathParameters['root']!;
            final q = s.uri.queryParameters;
            return T3Screen(
              folderId: mockFolderAt(cid, root)?.id ?? root,
              computerId: cid,
              root: root,
              sessionId: q['session'],
              file: q['file'],
              line: int.tryParse(q['line'] ?? ''),
              panel: q['panel'],
              query: q['q'],
            );
          },
        ),
        GoRoute(
          path: 'desk',
          builder: (_, s) {
            final q = s.uri.queryParameters;
            final cid = q['cid'], root = q['root'];
            return DeskScreen(
              folder: cid == null || root == null ? null : FolderKey(cid, root),
              sessionId: q['session'],
              file: q['file'],
              line: int.tryParse(q['line'] ?? ''),
              panel: q['panel'],
              query: q['q'],
            );
          },
        ),
        // Old one-id form for ids that are not mock ids (no computer).
        GoRoute(
          path: 'folder/:fid',
          builder: (_, s) => T3Screen(folderId: s.pathParameters['fid']!),
        ),
        GoRoute(path: 'computers', builder: (_, _) => const T5Screen()),
        // No slide: the rail and the folder bar stay where they are.
        GoRoute(
          path: 'browser/:cid',
          pageBuilder: (context, s) => NoTransitionPage(key: s.pageKey, child: _browser(context, s)),
        ),
        GoRoute(
          path: 'pair',
          builder: (_, s) => PairAddScreen(link: pairLinkFromUri(s.uri)),
          routes: [
            GoRoute(path: 'scan', builder: (_, _) => const PairScanScreen()),
            GoRoute(path: 'wait', builder: (_, _) => const PairProgressScreen()),
          ],
        ),
        GoRoute(
          path: 'settings',
          builder: (_, s) => s.uri.queryParameters['section'] == 'terminal'
              ? const T6bScreen()
              : const T6Screen(),
        ),
      ]),

      // ---------------------------------------------------------- debug
      if (_devTools) GoRoute(path: Routes.dev, builder: (_, _) => const DevConnectScreen()),
      if (kDebugMode)
        GoRoute(path: Routes.gallery, builder: (_, _) => const ScreenGallery(), routes: [
          GoRoute(
            path: ':id',
            builder: (context, s) {
              final spec = screenSpec(s.pathParameters['id']!);
              return spec == null ? const ScreenGallery() : spec.builder(context);
            },
          ),
        ]),
    ],
  );
}

Widget _browser(BuildContext _, GoRouterState s) {
  final url = Uri.tryParse(s.uri.queryParameters['url'] ?? '');
  return BrowserScreen(
    computerId: s.pathParameters['cid']!,
    url: url != null && isWebPage(url) ? url : null,
  );
}

/// P0 on either layout: full screen on a phone; on a tablet centred at phone
/// width (the design draws no tablet welcome, D-3).
class _Welcome extends StatelessWidget {
  const _Welcome();

  @override
  Widget build(BuildContext context) {
    if (!isTabletLayout(context)) return const P0Screen();
    return const ColoredBox(
      color: PdColors.bg,
      child: Center(
        child: SizedBox(width: 440, child: P0Screen()),
      ),
    );
  }
}
