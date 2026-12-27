// Muted projects (SET-1, NOTIF-1): projects you do not want alerts from,
// kept as (computer, root) so the same folder name on two computers is two
// projects, and a project stays muted while its window is closed.
//
// Stored in `settings.mutedProjects` as `{computerId: ["/abs/root", …]}`.
// The alert decision (W6-A) asks [MutedProjects.isMuted] for a session's
// (computer, folder root). The list on the Muted projects page is built from
// the folders each computer lists or listed before (cached `workspaces`,
// recent folders) plus every muted root (Tauri Settings.svelte "Projects").
//
// Owner: W5-B (settings + theme).

import '../../prefs/prefs_store.dart';
import '../../sessions/data/format.dart' show normalizeRoot, sameRoot;
import 'settings_prefs.dart';

/// One muted project.
class MutedProject {
  const MutedProject(this.computer, this.root);

  final String computer;
  final String root;

  @override
  bool operator ==(Object other) => other is MutedProject && other.computer == computer && sameRoot(other.root, root);

  @override
  int get hashCode => Object.hash(computer, normalizeRoot(root));

  @override
  String toString() => 'MutedProject($computer, $root)';
}

/// Typed access to the muted projects.
class MutedProjects {
  MutedProjects(this.prefs);

  final PrefsStore prefs;

  Map<String, Object?> get _map => prefs.get(SettingsPrefs.mutedProjects);

  static List<String> _roots(Object? v) => v is List ? [for (final x in v) if (x is String && x.isNotEmpty) x] : const [];

  /// Muted roots of computer [cid].
  List<String> of(String cid) => _roots(_map[cid]);

  /// Every muted project.
  List<MutedProject> get all => [
    for (final e in _map.entries)
      for (final r in _roots(e.value)) MutedProject(e.key, r),
  ];

  /// How many projects are muted.
  int get count => all.length;

  bool isMuted(String cid, String root) => of(cid).any((r) => sameRoot(r, root));

  Future<void> setMuted(String cid, String root, bool muted) {
    final roots = of(cid);
    if (roots.any((r) => sameRoot(r, root)) == muted) return Future.value();
    final next = muted ? [...roots, normalizeRoot(root)] : [for (final r in roots) if (!sameRoot(r, root)) r];
    final m = Map<String, Object?>.of(_map);
    if (next.isEmpty) {
      m.remove(cid);
    } else {
      m[cid] = next;
    }
    return prefs.set(SettingsPrefs.mutedProjects, m);
  }

  /// Drops the mutes of a forgotten computer.
  Future<void> forgetComputer(String cid) {
    if (!_map.containsKey(cid)) return Future.value();
    return prefs.set(SettingsPrefs.mutedProjects, Map<String, Object?>.of(_map)..remove(cid));
  }

  /// Keeps only the computers in [known] (the saved ones).
  Future<void> retain(Set<String> known) async {
    for (final cid in _map.keys.toList()) {
      if (!known.contains(cid)) await forgetComputer(cid);
    }
  }
}
