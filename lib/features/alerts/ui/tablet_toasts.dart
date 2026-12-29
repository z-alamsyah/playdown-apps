// NOTIF-2 tablet: in-app toasts (T3e). Top right (right 12, top 38 from the
// screen top: level with the folder bar), 360 wide, newest on top, 6 px
// apart, at most 3 (the rest wait). No buttons: tap = open the folder with
// the session as the active tab; ✕ or swipe right = close. "Finished"
// closes itself after 4 s with a green timer line.
//
// [TabletToastStack] draws a given list (T3e golden and live);
// [LiveTabletToasts] feeds it from the alert center.
//
// Owner: W6-A (alerts + banners).

import 'package:material_ui/material_ui.dart';

import '../../../app/di/di.dart';
import '../../../data/models.dart' show InAppNotification;
import '../../../screens/tablet_b/widgets/toast.dart' show WsToast;
import '../../../ui/chrome/notifications.dart' show PdToastStack;
import '../data/alert_center.dart';
import '../data/alert_models.dart';
import '../data/alerts_cubits.dart';
import 'countdown.dart';

/// T3e geometry.
abstract final class TabletToastLayout {
  static const double right = 12;
  static const double top = 38;
  static const int max = 3;
}

/// One toast of a [TabletToastStack].
@immutable
class TabletToastItem {
  const TabletToastItem({required this.id, required this.notification, this.countdown});

  final Object id;
  final InAppNotification notification;

  /// "Finished": the running green line; null = drawn at
  /// [InAppNotification.timerProgress] as is.
  final AlertCountdown? countdown;
}

/// The toast column (place it with [TabletToastLayout] or use
/// [PositionedTabletToasts]).
class TabletToastStack extends StatelessWidget {
  const TabletToastStack({
    super.key,
    required this.items,
    required this.onTap,
    required this.onClose,
    this.onTimeUp,
    this.swipeToClose = true,
  });

  /// Newest first; only the first [TabletToastLayout.max] show.
  final List<TabletToastItem> items;
  final void Function(TabletToastItem item) onTap;
  final void Function(TabletToastItem item) onClose;

  /// A countdown reached 0 (mock mode closes the toast here; live alerts
  /// close by the alert center's timer).
  final void Function(TabletToastItem item)? onTimeUp;
  final bool swipeToClose;

  Widget _toast(TabletToastItem item) {
    Widget draw(double? progress) => WsToast(
      notification: item.notification,
      timerProgress: progress ?? item.notification.timerProgress,
      onTap: () => onTap(item),
      onClose: () => onClose(item),
    );
    final cd = item.countdown;
    final Widget t = cd == null
        ? draw(null)
        : AlertCountdownBuilder(
            countdown: cd,
            onDone: onTimeUp == null ? null : () => onTimeUp!(item),
            builder: (_, p) => draw(p),
          );
    // Its own accessibility node, the card's size (W6V-3): a lone toast's
    // tap/label would otherwise merge into the full-screen overlay node.
    final keyed = KeyedSubtree(key: ValueKey(('tablet-toast', item.id)), child: Semantics(container: true, child: t));
    if (!swipeToClose) return keyed;
    return Dismissible(
      key: ValueKey(('tablet-toast-swipe', item.id)),
      direction: DismissDirection.startToEnd,
      onDismissed: (_) => onClose(item),
      child: keyed,
    );
  }

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return PdToastStack(max: TabletToastLayout.max, children: [for (final i in items.take(TabletToastLayout.max)) _toast(i)]);
  }
}

/// [TabletToastStack] at its T3e place, for a screen-filling Stack.
class PositionedTabletToasts extends StatelessWidget {
  const PositionedTabletToasts({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) =>
      Positioned(right: TabletToastLayout.right, top: TabletToastLayout.top, child: child);
}

/// The live tablet toasts (T3e) from [InAppAlertsCubit]. [onOpen] gets
/// the location of a tapped toast (its folder, session tab active).
class LiveTabletToasts extends StatelessWidget {
  const LiveTabletToasts({super.key, required this.onOpen});

  final void Function(String location) onOpen;

  @override
  Widget build(BuildContext context) {
    final alerts = context.watch<InAppAlertsCubit>().state;
    if (alerts.isEmpty) return const SizedBox.shrink();
    final center = context.read<AlertCenter>();
    return Stack(
      children: [
        PositionedTabletToasts(
          child: TabletToastStack(
            items: [for (final a in alerts) tabletItemOf(a, center.clock.now)],
            onTap: (item) {
              final loc = center.open(item.id as String, tablet: true);
              if (loc != null) onOpen(loc);
            },
            onClose: (item) => center.dismiss(item.id as String),
          ),
        ),
      ],
    );
  }
}

/// The toast of one live alert.
TabletToastItem tabletItemOf(InAppAlert a, DateTime Function() now) => TabletToastItem(
  id: a.key,
  notification: a.toNotification(timerProgress: a.remainingAt(now())),
  countdown: a.expiresAt == null ? null : AlertCountdown.of(a, now),
);
