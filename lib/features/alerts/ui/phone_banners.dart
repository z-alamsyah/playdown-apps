// NOTIF-2 phone: the in-app banner stack (P1b). Top of the screen, left /
// right 8, 6 px under the status bar; no buttons: tap = open that session,
// ✕ or swipe up = close. More than one: the newest is the banner, the rest
// collapse into a "+1 more · …" pill 106 px lower (tap lists them all).
//
// [PhoneBannerStack] draws a given list (P1b golden and live);
// [LivePhoneBanners] feeds it from the alert center.
//
// Owner: W6-A (alerts + banners).

import 'package:material_ui/material_ui.dart';

import '../../../app/di/di.dart';
import '../../../app/theme/tokens.dart';
import '../../../data/models.dart' show InAppNotification;
import '../../../ui/chrome/notifications.dart' show PdBanner, PdMorePill;
import '../data/alert_center.dart';
import '../data/alert_models.dart';
import '../data/alert_texts.dart';
import '../data/alerts_cubits.dart';
import 'countdown.dart';

/// One phone banner of a [PhoneBannerStack].
@immutable
class PhoneBannerItem {
  const PhoneBannerItem({required this.id, required this.notification, this.countdown});

  /// Stable identity (the alert key).
  final Object id;
  final InAppNotification notification;

  /// "Finished": the live countdown of the green line; null = drawn at
  /// [InAppNotification.timerProgress] as is.
  final AlertCountdown? countdown;
}

/// The phone stack over the screen (fills its parent; only the banners take
/// touches).
class PhoneBannerStack extends StatefulWidget {
  const PhoneBannerStack({
    super.key,
    required this.items,
    required this.onTap,
    required this.onClose,
    this.moreLabel,
    this.swipeToClose = true,
  });

  /// Newest first.
  final List<PhoneBannerItem> items;
  final void Function(PhoneBannerItem item) onTap;
  final void Function(PhoneBannerItem item) onClose;

  /// Pill text while every banner is still there and only the first shows
  /// (the mockup's "+1 more · Release notes finished"); built from the next
  /// banner's title when null.
  final String? moreLabel;

  /// Swipe up closes a banner.
  final bool swipeToClose;

  @override
  State<PhoneBannerStack> createState() => _PhoneBannerStackState();
}

class _PhoneBannerStackState extends State<PhoneBannerStack> {
  bool _all = false;

  @override
  void didUpdateWidget(PhoneBannerStack old) {
    super.didUpdateWidget(old);
    if (widget.items.length <= 1) _all = false;
  }

  Widget _banner(PhoneBannerItem item) {
    Widget draw(double? progress) => PdBanner.fromNotification(
      progress == null ? item.notification : _withProgress(item.notification, progress),
      wrapTitle: true,
      onTap: () => widget.onTap(item),
      onClose: () => widget.onClose(item),
    );
    final cd = item.countdown;
    // Its own accessibility node, the card's size (W6V-3): without a
    // container a lone banner's tap/label merge up into the full-screen
    // overlay node, so TalkBack would focus the whole screen as the banner.
    final Widget b = Semantics(
      container: true,
      child: cd == null ? draw(null) : AlertCountdownBuilder(countdown: cd, builder: (_, p) => draw(p)),
    );
    if (!widget.swipeToClose) return b;
    return Dismissible(
      key: ValueKey(('phone-banner', item.id)),
      direction: DismissDirection.up,
      onDismissed: (_) => widget.onClose(item),
      child: b,
    );
  }

  @override
  Widget build(BuildContext context) {
    final items = widget.items;
    if (items.isEmpty) return const SizedBox.shrink();
    final pad = MediaQuery.paddingOf(context);
    final shown = _all ? items : [items.first];
    final hidden = items.length - shown.length;
    final String? more = hidden == 0
        ? null
        : (widget.moreLabel ?? AlertTexts.more(hidden, items[1].notification.title));

    return Stack(
      children: [
        Positioned(
          left: PdSpace.s8,
          right: PdSpace.s8,
          top: pad.top + PdSpace.s6,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (var k = 0; k < shown.length; k++) ...[
                if (k > 0) const SizedBox(height: PdSpace.s6),
                KeyedSubtree(key: ValueKey(('phone-banner-slot', shown[k].id)), child: _banner(shown[k])),
              ],
            ],
          ),
        ),
        if (more != null)
          Positioned(
            left: 0,
            right: 0,
            top: pad.top + 112,
            child: Center(
              child: Semantics(container: true, child: PdMorePill(more, onTap: () => setState(() => _all = true))),
            ),
          ),
      ],
    );
  }
}

InAppNotification _withProgress(InAppNotification n, double p) => InAppNotification(
  title: n.title,
  where: n.where,
  status: n.status,
  kind: n.kind,
  preview: n.preview,
  timerProgress: p,
);

/// The live phone banners (P1b) from [InAppAlertsCubit]. [onOpen] gets
/// the location of a tapped banner (P4 of its session).
class LivePhoneBanners extends StatelessWidget {
  const LivePhoneBanners({super.key, required this.onOpen});

  final void Function(String location) onOpen;

  @override
  Widget build(BuildContext context) {
    final alerts = context.watch<InAppAlertsCubit>().state;
    if (alerts.isEmpty) return const SizedBox.shrink();
    final center = context.read<AlertCenter>();
    return PhoneBannerStack(
      items: [for (final a in alerts) phoneItemOf(a, center.clock.now)],
      onTap: (item) {
        final loc = center.open(item.id as String, tablet: false);
        if (loc != null) onOpen(loc);
      },
      onClose: (item) => center.dismiss(item.id as String),
    );
  }
}

/// The banner of one live alert.
PhoneBannerItem phoneItemOf(InAppAlert a, DateTime Function() now) => PhoneBannerItem(
  id: a.key,
  notification: a.toNotification(timerProgress: a.remainingAt(now())),
  countdown: a.expiresAt == null ? null : AlertCountdown.of(a, now),
);
