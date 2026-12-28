// The T1 filter (SESS-4 on the tablet): the P2 model ([HomeFilter]: status
// chips, computers, folders) over the tablet's sessions, edited in the P2
// sheet drawn as a tablet dialog (`FilterSheet(tablet: true)`), kept in the
// prefs (`sessions.tablet.filter`) apart from the phone's.
//
// The first state shows everything (nothing picked, Needs you + Working
// ticked, Idle counted and collapsed), as T1 is drawn.

import '../../../../app/di/di.dart';
import '../../../prefs/prefs_store.dart';
import '../../data/sessions.dart';
import '../phone/home_filter.dart';
import '../phone/home_models.dart' show FolderRef;

final tabletFilterKey = PrefKey<HomeFilter?>.custom('sessions.tablet.filter', null, HomeFilter.fromJson);

class TabletFilterCubit extends AppCubit<HomeFilter> {
  TabletFilterCubit(this.deps) : super(deps.read<PrefsStore>().get(tabletFilterKey) ?? HomeFilter.live);

  final Deps deps;

  void set(HomeFilter f) {
    if (f == state) return;
    emit(f);
    deps.read<PrefsStore>().set<HomeFilter?>(tabletFilterKey, f);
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

void registerSessionsTabletFilter(Deps deps) {
  deps.lazy<TabletFilterCubit>(TabletFilterCubit.new);
}
