// The P1 filter (edited in P2, chips under the search field remove parts of
// it), the client-side search and the P1 sections. The filter is kept in
// the prefs (`sessions.phone.filter`), so it survives a restart.
//
// Matching: nothing picked = every session. Otherwise a session is shown
// when its computer is picked, or its folder (computer + root) is picked.
// The status chips decide which sections are listed: Needs you and Working
// are hidden when unticked; Idle is always counted and opens when ticked
// (the mockup shows "Idle 1 · Show" with Idle unticked).
//
// Owner: W2-B (phone home + new session).

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../../data/mock/fixtures.dart';
import '../../../../data/models.dart' show SessionStatus;
import '../../../prefs/prefs_store.dart';
import 'home_models.dart';
import 'home_port.dart';

const _statusNames = {
  SessionStatus.needsYou: 'needsYou',
  SessionStatus.working: 'working',
  SessionStatus.idle: 'idle',
};

@immutable
class HomeFilter {
  const HomeFilter({
    this.statuses = const {SessionStatus.needsYou, SessionStatus.working},
    this.computers = const {},
    this.folders = const {},
  });

  /// First state with live data: Needs you + Working, nothing picked.
  static const live = HomeFilter();

  /// First state with the mock fixtures (the mockup: MacBook Kerja + web-app).
  static final mock = HomeFilter(
    computers: {Mock.macbook.id},
    folders: {FolderRef(Mock.webApp.computerId, Mock.webApp.path)},
  );

  /// After Reset: every status, nothing picked.
  static const reset = HomeFilter(
    statuses: {SessionStatus.needsYou, SessionStatus.working, SessionStatus.idle},
  );

  /// From the prefs JSON; null when it does not fit.
  static HomeFilter? fromJson(Object? j) {
    if (j is! Map) return null;
    final st = j['statuses'], cs = j['computers'], fs = j['folders'];
    if (st is! List || cs is! List || fs is! List) return null;
    return HomeFilter(
      statuses: {
        for (final e in _statusNames.entries)
          if (st.contains(e.value)) e.key,
      },
      computers: {
        for (final c in cs)
          if (c is String) c,
      },
      folders: {
        for (final f in fs) ?FolderRef.fromJson(f),
      },
    );
  }

  final Set<SessionStatus> statuses;
  final Set<String> computers;
  final Set<FolderRef> folders;

  Map<String, Object?> toJson() => {
    'statuses': [
      for (final s in statuses) ?_statusNames[s],
    ],
    'computers': computers.toList(),
    'folders': [for (final f in folders) f.toJson()],
  };

  /// Number on the Filter button: computers + folders picked.
  int get count => computers.length + folders.length;

  bool get picksAny => computers.isNotEmpty || folders.isNotEmpty;

  bool matches(HomeSession s) {
    if (!picksAny) return true;
    if (computers.contains(s.computerId)) return true;
    final f = s.folder;
    return f != null && folders.contains(f);
  }

  /// Shown by "Show N sessions": matches and its status is ticked.
  bool counts(HomeSession s) => !s.cached && matches(s) && statuses.contains(s.status);

  HomeFilter copyWith({Set<SessionStatus>? statuses, Set<String>? computers, Set<FolderRef>? folders}) =>
      HomeFilter(
        statuses: statuses ?? this.statuses,
        computers: computers ?? this.computers,
        folders: folders ?? this.folders,
      );

  HomeFilter toggleStatus(SessionStatus s) => copyWith(statuses: _toggle(statuses, s));
  HomeFilter toggleComputer(String id) => copyWith(computers: _toggle(computers, id));
  HomeFilter toggleFolder(FolderRef f) => copyWith(folders: _toggle(folders, f));

  static Set<T> _toggle<T>(Set<T> set, T v) {
    final next = {...set};
    if (!next.remove(v)) next.add(v);
    return next;
  }

  @override
  bool operator ==(Object other) =>
      other is HomeFilter &&
      setEquals(other.statuses, statuses) &&
      setEquals(other.computers, computers) &&
      setEquals(other.folders, folders);

  @override
  int get hashCode => Object.hash(
    Object.hashAllUnordered(statuses),
    Object.hashAllUnordered(computers),
    Object.hashAllUnordered(folders),
  );
}

/// The saved filter (unset = the first state of the data source).
final homeFilterKey = PrefKey<HomeFilter?>.custom('sessions.phone.filter', null, HomeFilter.fromJson);

/// The P1 filter, saved in the prefs on every change.
final homeFilterProvider = NotifierProvider<HomeFilterNotifier, HomeFilter>(HomeFilterNotifier.new);

class HomeFilterNotifier extends Notifier<HomeFilter> {
  @override
  HomeFilter build() {
    final saved = ref.watch(prefsStoreProvider).get(homeFilterKey);
    if (saved != null) return saved;
    return ref.watch(phoneSessionsPortProvider).live ? HomeFilter.live : HomeFilter.mock;
  }

  void set(HomeFilter f) {
    if (f == state) return;
    state = f;
    ref.read(prefsStoreProvider).set<HomeFilter?>(homeFilterKey, f);
  }
}

/// The search field matches name, folder and computer (case-insensitive).
bool searchMatches(HomeSession s, String query, {required String computerName, required String folderName}) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  return s.title.toLowerCase().contains(q) ||
      folderName.toLowerCase().contains(q) ||
      computerName.toLowerCase().contains(q);
}

/// What P1 lists.
@immutable
class HomeSections {
  const HomeSections({required this.needsYou, required this.working, required this.idle, this.offline = const []});

  /// Empty when Needs you is unticked.
  final List<HomeSession> needsYou;

  /// Empty when Working is unticked.
  final List<HomeSession> working;

  /// Always counted (opened by the Idle chip or Show).
  final List<HomeSession> idle;

  /// Kept from computers that are offline, listed under their computer.
  final List<HomeSession> offline;

  bool get isEmpty => needsYou.isEmpty && working.isEmpty && idle.isEmpty && offline.isEmpty;
}

/// Sections for [sessions] under [filter] and [query]; [hidden] (answered
/// requests waiting for the computer to confirm) are left out of Needs you.
HomeSections homeSections(
  List<HomeSession> sessions, {
  required HomeFilter filter,
  String query = '',
  String Function(HomeSession s)? computerName,
  String Function(HomeSession s)? folderName,
  bool Function(HomeSession s)? hidden,
}) {
  final shown = [
    for (final s in sessions)
      if (filter.matches(s) &&
          searchMatches(s, query, computerName: computerName?.call(s) ?? '', folderName: folderName?.call(s) ?? ''))
        s,
  ];
  return HomeSections(
    needsYou: filter.statuses.contains(SessionStatus.needsYou)
        ? [
            for (final s in shown)
              if (s.status == SessionStatus.needsYou && !(hidden?.call(s) ?? false)) s,
          ]
        : const [],
    working: filter.statuses.contains(SessionStatus.working)
        ? [
            for (final s in shown)
              if (s.status == SessionStatus.working) s,
          ]
        : const [],
    offline: [
      for (final s in shown)
        if (s.cached) s,
    ],
    idle: [
      for (final s in shown)
        if (!s.cached && (s.status == SessionStatus.idle || s.status == SessionStatus.finished)) s,
    ],
  );
}
