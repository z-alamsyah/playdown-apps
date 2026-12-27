// The in-app alerts over every screen (NOTIF-2): phone banners (P1b) or
// tablet toasts (T3e), chosen by the layout class. The integrator wraps the
// router's child with it in `lib/app/app.dart` (MaterialApp.router builder):
//
//   AlertsOverlay(router: _router, child: …)
//
// With a [router] it also tells the alert center which session the router
// shows (no banner for it), and opens tapped alerts there (phone: push P4;
// tablet: go to the folder with the session tab active).
//
// Owner: W6-A (alerts + banners).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/shell/adaptive.dart' show isTabletLayout;
import '../data/alerts_providers.dart';
import 'phone_banners.dart';
import 'tablet_toasts.dart';

class AlertsOverlay extends ConsumerStatefulWidget {
  const AlertsOverlay({super.key, required this.child, this.router, this.onOpen, this.tablet});

  final Widget child;

  /// The app's router: location feed + where taps open.
  final GoRouter? router;

  /// Opens a tapped alert's location (default: [router], else the nearest
  /// GoRouter: push on the phone, go on the tablet).
  final void Function(String location, bool tablet)? onOpen;

  /// Forces the layout (tests); null = by screen size.
  final bool? tablet;

  @override
  ConsumerState<AlertsOverlay> createState() => _AlertsOverlayState();
}

class _AlertsOverlayState extends ConsumerState<AlertsOverlay> {
  GoRouter? _listening;

  @override
  void initState() {
    super.initState();
    _listen(widget.router);
  }

  @override
  void didUpdateWidget(AlertsOverlay old) {
    super.didUpdateWidget(old);
    if (old.router != widget.router) _listen(widget.router);
  }

  void _listen(GoRouter? r) {
    _listening?.routerDelegate.removeListener(_onRoute);
    _listening = r;
    r?.routerDelegate.addListener(_onRoute);
    if (r != null) WidgetsBinding.instance.addPostFrameCallback((_) => _onRoute());
  }

  void _onRoute() {
    final r = _listening;
    if (r == null || !mounted) return;
    final String location;
    try {
      // The top route's uri: a pushed P4 (banner, P1 row) keeps the
      // configuration's uri on the screen below it.
      location = r.state.uri.toString();
    } catch (_) {
      return; // no configuration yet
    }
    ref.read(alertCenterProvider).setLocation(location);
  }

  @override
  void dispose() {
    _listening?.routerDelegate.removeListener(_onRoute);
    super.dispose();
  }

  void _open(String location, bool tablet) {
    if (widget.onOpen != null) return widget.onOpen!(location, tablet);
    final r = widget.router ?? GoRouter.maybeOf(context);
    if (r == null) return;
    tablet ? r.go(location) : r.push(location);
  }

  @override
  Widget build(BuildContext context) {
    final tablet = widget.tablet ?? isTabletLayout(context);
    final hasAlerts = ref.watch(inAppAlertsProvider.select((l) => l.isNotEmpty));
    return Stack(
      fit: StackFit.passthrough,
      children: [
        widget.child,
        if (hasAlerts)
          Positioned.fill(
            child: Material(
              type: MaterialType.transparency,
              child: tablet
                  ? LiveTabletToasts(onOpen: (l) => _open(l, true))
                  : LivePhoneBanners(onOpen: (l) => _open(l, false)),
            ),
          ),
      ],
    );
  }
}
