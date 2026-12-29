// Root widget. Owner: foundation.

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../features/alerts/platform/open_from_notification.dart';
import '../features/alerts/ui/alerts_overlay.dart' show AlertsOverlay;
import '../features/computers/ui/dialogs.dart' show RemovedComputerListener;
import '../features/downloads/ui/downloads_overlay.dart' show DownloadsOverlay, OpenPopups;
import '../features/sessions/ui/tablet/desk.dart';
import '../features/settings/theme/theme_host.dart';
import 'di/di.dart';
import 'router.dart';
import 'shell/adaptive.dart';
import 'shell/quick_bar.dart';

class PlaydownApp extends StatefulWidget {
  const PlaydownApp({super.key, this.initialLocation = Routes.sessions, this.needsWelcome, this.sessionRoot});

  final String initialLocation;

  /// True while no computer is saved: home opens the welcome screen (P0).
  /// Null (tests, gallery) = never.
  final bool Function()? needsWelcome;

  /// A live session's folder root (phone → tablet mapping). Null = mock only.
  final SessionRootLookup? sessionRoot;

  @override
  State<PlaydownApp> createState() => _PlaydownAppState();
}

class _PlaydownAppState extends State<PlaydownApp> {
  late final GoRouter _router = buildRouter(
    initialLocation: widget.initialLocation,
    needsWelcome: widget.needsWelcome,
    sessionRoot: widget.sessionRoot,
    onDesk: () => context.deps.read<WorkModeCubit>().state == WorkMode.desk,
    observers: [_popups],
  );

  final OpenPopups _popups = OpenPopups();

  AlertOpenHolder? _openHolder;

  @override
  void initState() {
    super.initState();
    // A tapped notification (W6-B) opens its session once the computer's
    // link is up and its sessions are listed: P4 on the phone, the folder
    // with that tab on the tablet. Cold-start taps wait for this consumer.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final holder = context.deps.read<AlertOpenHolder>();
      _openHolder = holder;
      holder.consumer = (t) => openAlertTarget(_router, t, tablet: layoutClass.isTablet);
    });
  }

  @override
  void dispose() {
    _openHolder?.consumer = null;
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return PdThemeHost(
      builder: (context, theme, mode) => MaterialApp.router(
      title: 'Playdown',
      debugShowCheckedModeBanner: false,
      theme: theme,
      darkTheme: theme,
      themeMode: mode,
      routerConfig: _router,
      builder: (context, child) {
        layoutClass.update(isTabletLayout(context));
        // "Removed from {name}" on any screen (PAIR-5), not only on the
        // computer screens: the dialog opens on the router's navigator.
        return PdSystemBars(
          child: RemovedComputerListener(
            dialogContext: () => _router.routerDelegate.navigatorKey.currentContext,
            child: AlertsOverlay(
              router: _router,
              child: DownloadsOverlay(
                popups: _popups,
                child: QuickBarOverlay(router: _router, popups: _popups, child: child ?? const SizedBox.shrink()),
              ),
            ),
          ),
        );
      },
      ),
    );
  }
}
