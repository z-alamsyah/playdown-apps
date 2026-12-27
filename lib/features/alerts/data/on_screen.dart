// NOTIF-2: "no banner for the session on screen". Which sessions the user
// is looking at, from two sources:
//
//  - the router location (`/session/:cid/:sid` on the phone,
//    `/t/folder/:cid/:root?session=<sid>` on the tablet), fed by the
//    integrator from the router delegate;
//  - widgets that show a session and say so ([OnScreenSessions.report],
//    e.g. the tablet's active tab(s) after a tab switch, which does not
//    change the location; see `ui/on_screen_session.dart`).
//
// Owner: W6-A (alerts + banners).

import '../../sessions/data/models.dart' show SessionKey;

/// The session a router [location] shows, null for any other screen.
/// Meters (`/session/:cid/:sid/meters`) do not count: the chat is not on
/// screen there.
SessionKey? sessionAtLocation(String location) {
  final Uri uri;
  try {
    uri = Uri.parse(location);
  } on FormatException {
    return null;
  }
  final seg = uri.pathSegments;
  if (seg.length == 3 && seg[0] == 'session' && seg[1].isNotEmpty && seg[2].isNotEmpty) {
    return SessionKey(seg[1], seg[2]);
  }
  if (seg.length == 4 && seg[0] == 't' && seg[1] == 'folder') {
    final sid = uri.queryParameters['session'];
    if (sid != null && sid.isNotEmpty && seg[2].isNotEmpty) return SessionKey(seg[2], sid);
  }
  return null;
}

/// The sessions on screen now (the union of the location and the reports).
class OnScreenSessions {
  SessionKey? _fromLocation;
  final Map<Object, Set<SessionKey>> _reports = {};
  bool _foreground = true;

  /// The app is in the background: nothing is on screen.
  bool get foreground => _foreground;

  Set<SessionKey> get current {
    if (!_foreground) return const {};
    return {?_fromLocation, for (final s in _reports.values) ...s};
  }

  bool contains(SessionKey k) => current.contains(k);

  /// True when the visible set changed.
  bool setLocation(String location) {
    final before = current;
    _fromLocation = sessionAtLocation(location);
    return !_same(before, current);
  }

  /// [owner] shows [sessions] (replaces its previous report).
  bool report(Object owner, Set<SessionKey> sessions) {
    final before = current;
    if (sessions.isEmpty) {
      _reports.remove(owner);
    } else {
      _reports[owner] = Set.of(sessions);
    }
    return !_same(before, current);
  }

  /// [owner] no longer shows anything.
  bool clear(Object owner) => report(owner, const {});

  bool setForeground(bool v) {
    final before = current;
    _foreground = v;
    return !_same(before, current);
  }

  static bool _same(Set<SessionKey> a, Set<SessionKey> b) => a.length == b.length && a.containsAll(b);
}
