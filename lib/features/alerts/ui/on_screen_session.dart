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

import '../../../app/di/di.dart';
import '../../sessions/data/models.dart' show SessionKey;
import '../data/alert_center.dart' show AlertCenter;
import '../data/alert_center.dart';

class OnScreenSessionsReporter extends StatefulWidget {
  const OnScreenSessionsReporter({super.key, required this.sessions, required this.child});

  final Set<SessionKey> sessions;
  final Widget child;

  @override
  State<OnScreenSessionsReporter> createState() => _OnScreenSessionsReporterState();
}

class _OnScreenSessionsReporterState extends State<OnScreenSessionsReporter> {
  final Object _owner = Object();
  late AlertCenter _center;

  @override
  void initState() {
    super.initState();
    _center = context.read<AlertCenter>();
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
    // After the frame: the center may change the banner list (a cubit).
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
