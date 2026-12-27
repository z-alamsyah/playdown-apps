// A screen part that shows sessions says so, so no banner is shown for them
// (NOTIF-2). The router location already covers P4 (`/session/:cid/:sid`)
// and a tablet folder opened with `?session=`; the tablet workspace wraps
// its active tab(s) with this after a tab switch, which does not change the
// location:
//
//   OnScreenSessionsReporter(sessions: {SessionKey(cid, activeId)}, child: pane)
//
// Owner: W6-A (alerts + banners).

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../sessions/data/models.dart' show SessionKey;
import '../data/alert_center.dart' show AlertCenter;
import '../data/alerts_providers.dart';

class OnScreenSessionsReporter extends ConsumerStatefulWidget {
  const OnScreenSessionsReporter({super.key, required this.sessions, required this.child});

  final Set<SessionKey> sessions;
  final Widget child;

  @override
  ConsumerState<OnScreenSessionsReporter> createState() => _OnScreenSessionsReporterState();
}

class _OnScreenSessionsReporterState extends ConsumerState<OnScreenSessionsReporter> {
  final Object _owner = Object();
  late AlertCenter _center;

  @override
  void initState() {
    super.initState();
    _center = ref.read(alertCenterProvider);
    _report();
  }

  @override
  void didUpdateWidget(OnScreenSessionsReporter old) {
    super.didUpdateWidget(old);
    final same = old.sessions.length == widget.sessions.length && old.sessions.containsAll(widget.sessions);
    if (!same) _report();
  }

  void _report() {
    final s = Set.of(widget.sessions);
    // After the frame: the center may change the banner list (a provider).
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _center.reportOnScreen(_owner, s);
    });
  }

  @override
  void dispose() {
    final center = _center;
    WidgetsBinding.instance.addPostFrameCallback((_) => center.clearOnScreen(_owner));
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}
