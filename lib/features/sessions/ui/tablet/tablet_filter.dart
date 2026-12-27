// The T1 filter (SESS-4 on the tablet): the P2 model ([HomeFilter]: status
// chips, computers, folders) over the tablet's sessions, edited in the P2
// sheet drawn as a tablet dialog (`FilterSheet(tablet: true)`), kept in the
// prefs (`sessions.tablet.filter`) apart from the phone's.
//
// The first state shows everything (nothing picked, Needs you + Working
// ticked, Idle counted and collapsed), as T1 is drawn.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../prefs/prefs_store.dart';
import '../../data/sessions.dart';
import '../phone/home_filter.dart';
import '../phone/home_models.dart' show FolderRef;

final tabletFilterKey = PrefKey<HomeFilter?>.custom('sessions.tablet.filter', null, HomeFilter.fromJson);

final tabletFilterProvider = NotifierProvider<TabletFilterNotifier, HomeFilter>(TabletFilterNotifier.new);

class TabletFilterNotifier extends Notifier<HomeFilter> {
  @override
  HomeFilter build() => ref.watch(prefsStoreProvider).get(tabletFilterKey) ?? HomeFilter.live;

  void set(HomeFilter f) {
    if (f == state) return;
    state = f;
    ref.read(prefsStoreProvider).set<HomeFilter?>(tabletFilterKey, f);
  }
}

/// [s] is picked by [f]: nothing picked, its computer, or its folder.
bool tabletFilterMatches(HomeFilter f, LiveSession s) {
  if (!f.picksAny) return true;
  if (f.computers.contains(s.computer)) return true;
  final r = s.root;
  return r != null && f.folders.contains(FolderRef(s.computer, r));
}

/// Needs you / Working are listed only while ticked (P1 rule).
bool tabletSectionShown(HomeFilter f, SessionStatus status) => f.statuses.contains(status);
