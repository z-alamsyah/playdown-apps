// SESS-4: the P1 search and the P2 filter as data.
//
// Place filter (P2 "Computers and folders"), as the design draws it: a
// computer is checked as a whole; checking one of its folders narrows that
// computer to the checked folders. P1 shows a chip per checked computer and
// per checked folder ("MacBook Kerja ✕", "web-app ✕" = "Filter · 2").
//
//  - nothing checked: every computer;
//  - computer C checked, no folder of C checked: all of C;
//  - folders of C checked: only those folders of C.
//
// Status chips: Needs you / Working / Idle (all on by default). Search is
// client-side over the session name, its folder and its computer.
//
// Owner: W2-A (sessions data).

import 'package:flutter/foundation.dart';

import 'models.dart';

/// The three status chips (Finished counts as Idle).
const allStatusChips = {SessionStatus.needsYou, SessionStatus.working, SessionStatus.idle};

/// A computer's check box in P2.
enum FilterCheck { off, on }

/// One removable chip under the P1 search bar.
@immutable
class FilterChipItem {
  const FilterChipItem.computer(this.computer, this.label) : root = null;
  const FilterChipItem.folder(this.computer, String this.root, this.label);

  final String computer;

  /// Null for a computer chip.
  final String? root;
  final String label;

  bool get isFolder => root != null;

  @override
  bool operator ==(Object other) =>
      other is FilterChipItem && other.computer == computer && other.root == root && other.label == label;

  @override
  int get hashCode => Object.hash(computer, root, label);

  @override
  String toString() => 'Chip($label)';
}

@immutable
class SessionFilter {
  const SessionFilter({
    this.statuses = allStatusChips,
    this.computers = const {},
    this.folders = const {},
    this.query = '',
  });

  /// Status chips that are on.
  final Set<SessionStatus> statuses;

  /// Checked computers (a computer with checked folders is always here).
  final Set<String> computers;

  /// Checked folders.
  final Set<FolderKey> folders;

  /// The search text (P1 search bar, not persisted).
  final String query;

  static const none = SessionFilter();

  bool get placeActive => computers.isNotEmpty || folders.isNotEmpty;

  bool get statusActive => !setEquals(statuses, allStatusChips);

  /// "Filter · N": one per chip.
  int get count => computers.length + folders.length;

  bool get isDefault => !placeActive && !statusActive && query.trim().isEmpty;

  FilterCheck computerCheck(String cid) => computers.contains(cid) ? FilterCheck.on : FilterCheck.off;

  bool folderChecked(FolderKey f) => folders.contains(f);

  bool statusOn(SessionStatus s) => statuses.contains(s == SessionStatus.finished ? SessionStatus.idle : s);

  /// The session passes the place filter.
  bool placeMatches(LiveSession s) {
    if (!placeActive) return true;
    if (!computers.contains(s.computer)) return false;
    final mine = folders.where((f) => f.computer == s.computer);
    if (mine.isEmpty) return true;
    final k = s.folderKey;
    return k != null && folders.contains(k);
  }

  /// The session's name, folder or computer contains the search text.
  bool queryMatches(LiveSession s) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return true;
    return [s.name, s.label, s.folderName, s.computerName].any((t) => t.toLowerCase().contains(q));
  }

  bool matches(LiveSession s) => statusOn(s.status) && placeMatches(s) && queryMatches(s);

  /// The sessions that pass every part of the filter (P1; P2's "Show N
  /// sessions" with the sheet's edited copy).
  List<LiveSession> apply(Iterable<LiveSession> all) => [for (final s in all) if (matches(s)) s];

  // ------------------------------------------------------------- changes

  SessionFilter copyWith({Set<SessionStatus>? statuses, Set<String>? computers, Set<FolderKey>? folders, String? query}) =>
      SessionFilter(
        statuses: statuses ?? this.statuses,
        computers: computers ?? this.computers,
        folders: folders ?? this.folders,
        query: query ?? this.query,
      );

  SessionFilter toggleStatus(SessionStatus s) {
    final next = Set.of(statuses);
    next.contains(s) ? next.remove(s) : next.add(s);
    return copyWith(statuses: next);
  }

  /// Checks or unchecks a whole computer (unchecking clears its folders).
  SessionFilter toggleComputer(String cid) {
    if (computers.contains(cid)) {
      return copyWith(
        computers: {...computers}..remove(cid),
        folders: {for (final f in folders) if (f.computer != cid) f},
      );
    }
    return copyWith(computers: {...computers, cid});
  }

  /// Checks or unchecks a folder (checking it checks its computer; the last
  /// folder unchecked leaves the whole computer checked).
  SessionFilter toggleFolder(FolderKey f) {
    if (folders.contains(f)) return copyWith(folders: {...folders}..remove(f));
    return copyWith(folders: {...folders, f}, computers: {...computers, f.computer});
  }

  /// Removes one P1 chip.
  SessionFilter removeChip(FilterChipItem c) =>
      c.isFolder ? copyWith(folders: {...folders}..remove(FolderKey(c.computer, c.root!))) : toggleComputer(c.computer);

  /// P2 Reset: every status, every computer (the search stays).
  SessionFilter reset() => SessionFilter(query: query);

  /// Drops computers and folders that no longer exist (a forgotten computer).
  SessionFilter retain(Set<String> computerIds) => copyWith(
    computers: {for (final c in computers) if (computerIds.contains(c)) c},
    folders: {for (final f in folders) if (computerIds.contains(f.computer)) f},
  );

  /// The P1 chips: each checked computer, then its checked folders.
  List<FilterChipItem> chips(SessionsSnapshot snap) {
    final out = <FilterChipItem>[];
    final order = [for (final c in snap.computers) c.id, ...computers.where((c) => snap.computer(c) == null)];
    for (final cid in order) {
      if (!computers.contains(cid)) continue;
      final c = snap.computer(cid);
      out.add(FilterChipItem.computer(cid, c?.name ?? cid));
      for (final f in folders.where((f) => f.computer == cid)) {
        out.add(FilterChipItem.folder(cid, f.root, snap.folder(f)?.name ?? _lastSegment(f.root)));
      }
    }
    return out;
  }

  static String _lastSegment(String root) {
    final parts = root.split(RegExp(r'[/\\]')).where((p) => p.isNotEmpty);
    return parts.isEmpty ? root : parts.last;
  }

  /// Persisted form (the search text is not kept).
  Map<String, Object?> toJson() => {
    'statuses': [for (final s in statuses) s.name],
    'computers': computers.toList()..sort(),
    'folders': [
      for (final f in folders) [f.computer, f.root],
    ],
  };

  static SessionFilter fromJson(Map<String, Object?> j) {
    if (j.isEmpty) return none;
    final st = j['statuses'];
    final names = {for (final s in SessionStatus.values) s.name: s};
    final statuses = st is List ? {for (final x in st) if (x is String && names[x] != null && names[x] != SessionStatus.finished) names[x]!} : allStatusChips;
    final cs = j['computers'];
    final computers = cs is List ? {for (final x in cs) if (x is String) x} : <String>{};
    final fs = j['folders'];
    final folders = <FolderKey>{
      if (fs is List)
        for (final x in fs)
          if (x is List && x.length == 2 && x[0] is String && x[1] is String) FolderKey(x[0] as String, x[1] as String),
    };
    return SessionFilter(statuses: statuses, computers: {...computers, for (final f in folders) f.computer}, folders: folders);
  }

  @override
  bool operator ==(Object other) =>
      other is SessionFilter &&
      setEquals(other.statuses, statuses) &&
      setEquals(other.computers, computers) &&
      setEquals(other.folders, folders) &&
      other.query == query;

  @override
  int get hashCode => Object.hash(Object.hashAllUnordered(statuses), Object.hashAllUnordered(computers), Object.hashAllUnordered(folders), query);
}

/// The P1 sections of a (filtered) list.
@immutable
class SessionSections {
  const SessionSections({this.needsYou = const [], this.working = const [], this.idle = const []});

  factory SessionSections.of(Iterable<LiveSession> list) {
    final n = <LiveSession>[], w = <LiveSession>[], i = <LiveSession>[];
    for (final s in list) {
      switch (s.status) {
        case SessionStatus.needsYou:
          n.add(s);
        case SessionStatus.working:
          w.add(s);
        case SessionStatus.idle || SessionStatus.finished:
          i.add(s);
      }
    }
    return SessionSections(needsYou: List.unmodifiable(n), working: List.unmodifiable(w), idle: List.unmodifiable(i));
  }

  final List<LiveSession> needsYou;
  final List<LiveSession> working;
  final List<LiveSession> idle;

  int get total => needsYou.length + working.length + idle.length;

  bool get isEmpty => total == 0;

  List<LiveSession> get all => [...needsYou, ...working, ...idle];
}
