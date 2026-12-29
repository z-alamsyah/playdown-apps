// T3e · In-app notifications (tablet) (the drop-in for
// lib/screens/tablet_b/t3e.dart; same class name and constructor).
// Reference: design/reference/28-T3e.png. State of T3 (toasts); not a route.
//
// Toasts stack at the top right, level with the folder bar: "needs you"
// stays until opened or closed, "finished" closes itself after 4 s (green
// timer line). Home badge goes up to 3. Drawn with [TabletToastStack], the
// same stack the live toasts use (ui/tablet_toasts.dart), over the T3
// workspace.
//
// Owner: W6-A (alerts + banners; FEATURE_MAP wave 6 row owns T3e).

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../data/mock/fixtures.dart';
import '../../../data/models.dart';
import '../../../screens/tablet_b/workspace.dart';
import 'countdown.dart';
import 'tablet_toasts.dart';

class T3eScreen extends StatefulWidget {
  const T3eScreen({super.key, this.folderId = 'web-app', this.liveToasts = true});

  final String folderId;

  /// false keeps the "finished" toast at its mockup timer (golden).
  final bool liveToasts;

  @override
  State<T3eScreen> createState() => _T3eScreenState();
}

class _T3eScreenState extends State<T3eScreen> {
  late final List<InAppNotification> _toasts = List.of(Mock.toastsT3e);

  void _close(InAppNotification n) => setState(() => _toasts.remove(n));

  TabletToastItem _item(InAppNotification n) {
    final start = n.timerProgress;
    return TabletToastItem(
      id: n,
      notification: n,
      // `.timer i { width: 60% }` = 60% of the 4 s left.
      countdown: (start != null && widget.liveToasts)
          ? AlertCountdown(start: start, left: Duration(milliseconds: (4000 * start).round()))
          : null,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned.fill(
          child: FolderWorkspace(
            folderId: widget.folderId,
            setup: const WorkspaceSetup(
              panel: SidePanel.files,
              homeBadge: Mock.needsYouBadge + 1,
              creatingFile: true,
            ),
          ),
        ),
        if (_toasts.isNotEmpty)
          PositionedTabletToasts(
            child: TabletToastStack(
              items: [for (final n in _toasts) _item(n)],
              onTap: (item) {
                final n = item.notification;
                GoRouter.maybeOf(context)?.go(Routes.tFolder(n.where.split(' · ').last));
              },
              onClose: (item) => _close(item.id as InAppNotification),
              onTimeUp: (item) => _close(item.id as InAppNotification),
            ),
          ),
      ],
    );
  }
}
