// T6 / T6b · Settings on the tablet, live (SET-1…4). Drop-in for
// lib/screens/tablet_a/widgets/settings_page.dart `TabletSettingsPage` (same
// 290 px category list and sections, same mockup strings) and for the
// T6Screen / T6bScreen route screens. The contents are the phone's (P9),
// as the design says ("isinya sama dengan HP").
//
// In mock mode (goldens) it draws the reference states of T6 and T6b.
//
// Owner: W5-B (settings + theme).

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di/di.dart';
import '../../../app/di/scope.dart';
import '../../../app/icons.dart';
import '../../../app/router.dart' show Routes;
import '../../../app/shell/tablet_shell.dart' show RailItem;
import '../../../app/theme/tokens.dart';
import '../../../data/mock/fixtures.dart';
import '../../../screens/tablet_a/widgets/tablet_scaffold.dart';
import '../../../screens/tablet_a/widgets/tap.dart';
import '../../../ui/chrome/chrome.dart';
import '../../housekeeping/cubits.dart';
import '../../housekeeping/ui/storage_page.dart';
import '../../prefs/prefs_store.dart';
import '../../terminal/terminal_prefs.dart' show TerminalLayout;
import '../../usage/data/usage_recorder.dart' show UsageRecorder;
import '../../usage/ui/usage_page.dart';
import '../data/settings_actions.dart';
import '../data/settings_cubits.dart';
import '../data/settings_prefs.dart';
import '../theme/appearance.dart';
import 'muted_projects_page.dart';
import 'settings_widgets.dart';
import 'terminal_editor_sections.dart';

/// The categories, in the order of the list (`Mock.settingsNav`); Storage
/// and Resource usage, which are not in the design, go above About.
enum SettingsPane { notifications, stayingConnected, appearance, terminal, muted, about, storage, usage }

/// T6 (`/t/settings`): drop-in for `T6Screen`.
class T6LiveScreen extends StatelessWidget {
  const T6LiveScreen({super.key});

  @override
  Widget build(BuildContext context) => const TabletSettingsLivePage(section: SettingsPane.appearance);
}

/// T6b (`/t/settings?section=terminal`): drop-in for `T6bScreen`.
class T6bLiveScreen extends StatelessWidget {
  const T6bLiveScreen({super.key});

  @override
  Widget build(BuildContext context) => const TabletSettingsLivePage(section: SettingsPane.terminal);
}

class TabletSettingsLivePage extends StatefulWidget {
  const TabletSettingsLivePage({super.key, required this.section});

  final SettingsPane section;

  @override
  State<TabletSettingsLivePage> createState() => _TabletSettingsLivePageState();
}

class _TabletSettingsLivePageState extends State<TabletSettingsLivePage> {
  late SettingsPane _section = widget.section;
  late final AppLifecycleListener _life;
  late final TapGestureRecognizer _battery = TapGestureRecognizer()
    ..onTap = () => context.read<SettingsActions>().openBatterySettings();

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onResume: () => context.read<SettingsActions>().recheck());
  }

  @override
  void dispose() {
    _life.dispose();
    _battery.dispose();
    super.dispose();
  }

  @override
  void didUpdateWidget(TabletSettingsLivePage old) {
    super.didUpdateWidget(old);
    if (old.section != widget.section) _section = widget.section;
  }

  void _open(SettingsPane s) {
    final route = switch (s) {
      SettingsPane.appearance => Routes.tSettings,
      SettingsPane.terminal => Routes.tSettingsTerminal,
      _ => null,
    };
    setState(() => _section = s);
    if (route != null) tabletGo(context, route);
  }

  /// The muted value at the right of each category (`.navitem small`).
  String? _navValue(SettingsPane s) => switch (s) {
    SettingsPane.notifications => context.watch<NotificationsSummaryCubit>().state,
    SettingsPane.stayingConnected => _orNull(context.watch<ConnectedShortCubit>().state),
    SettingsPane.appearance => null,
    SettingsPane.terminal => null,
    SettingsPane.muted => _mutedNav(),
    SettingsPane.about => context.watch<VersionShortCubit>().state,
    SettingsPane.storage || SettingsPane.usage => null,
  };

  String? _mutedNav() {
    final n = context.watch<MutedCountCubit>().state;
    return n == 0 ? null : '$n';
  }

  static String? _orNull(String s) => s.isEmpty ? null : s;

  @override
  Widget build(BuildContext context) {
    return TabletScaffold(
      selected: RailItem.settings,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            width: 290,
            decoration: const BoxDecoration(
              border: Border(right: BorderSide(color: PdColors.border)),
            ),
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(PdSpace.s24, PdSpace.s16, PdSpace.s24, PdSpace.s12),
                  child: Text(Mock.settingsTitle, style: PdText.pageTitle),
                ),
                for (var i = 0; i < Mock.settingsNav.length; i++) ...[
                  if (SettingsPane.values[i] == SettingsPane.about && context.read<AppHousekeeper>().it != null)
                    TaTap(
                      onTap: () => _open(SettingsPane.storage),
                      child: PdNavRow(
                        icon: PdIcons.storage,
                        label: StorageTexts.title,
                        selected: _section == SettingsPane.storage,
                      ),
                    ),
                  if (SettingsPane.values[i] == SettingsPane.about && context.maybeRead<UsageRecorder>() != null)
                    TaTap(
                      onTap: () => _open(SettingsPane.usage),
                      child: PdNavRow(
                        icon: PdIcons.speed,
                        label: UsageTexts.title,
                        selected: _section == SettingsPane.usage,
                      ),
                    ),
                  TaTap(
                    onTap: () => _open(SettingsPane.values[i]),
                    child: PdNavRow(
                      icon: PdIcons.byId[Mock.settingsNav[i].$2]!,
                      label: Mock.settingsNav[i].$1,
                      trailing: _navValue(SettingsPane.values[i]),
                      selected: _section == SettingsPane.values[i],
                    ),
                  ),
                ],
              ],
            ),
          ),
          Expanded(child: _content()),
        ],
      ),
    );
  }

  Widget _content() => switch (_section) {
    SettingsPane.appearance => _appearance(),
    SettingsPane.terminal => _terminalEditor(),
    SettingsPane.notifications => _notifications(),
    SettingsPane.stayingConnected => _stayingConnected(),
    SettingsPane.muted => _muted(),
    SettingsPane.about => _about(),
    SettingsPane.storage => _page(children: const [StorageSection(tablet: true)]),
    SettingsPane.usage => _page(children: const [UsageSection(tablet: true)]),
  };

  // ---------------------------------------------------------------- helpers

  static const _headerPadding = EdgeInsets.fromLTRB(0, PdSpace.s16, PdSpace.s16, PdSpace.s6);
  static const _rowPadding = EdgeInsets.fromLTRB(0, PdSpace.s10, PdSpace.s16, PdSpace.s10);

  Widget _row(String title, {String? subtitle, IconData? icon, Widget? trailing, bool dimmed = false, VoidCallback? onTap}) =>
      PdSettingsRow(
        title: title,
        subtitle: subtitle,
        icon: icon,
        trailing: trailing,
        padding: _rowPadding,
        dimmed: dimmed,
        onTap: onTap,
      );

  Widget _switch(
    String title,
    bool value,
    ValueChanged<bool>? onChanged, {
    String? subtitle,
    IconData? icon,
    bool dimmed = false,
  }) => MergeSemantics(
    // A tap anywhere on the row toggles (unless dimmed); one toggle node
    // with its state for accessibility.
    child: Semantics(
      toggled: value,
      enabled: onChanged != null,
      child: _row(
        title,
        subtitle: subtitle,
        icon: icon,
        dimmed: dimmed,
        trailing: PdSwitch(value: value, onChanged: onChanged),
        onTap: onChanged == null ? null : () => onChanged(!value),
      ),
    ),
  );

  Widget _page({required List<Widget> children, double top = PdSpace.s8}) => ListView(
    padding: EdgeInsets.fromLTRB(PdSpace.s28, top, PdSpace.s28, top),
    children: [
      Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
        ),
      ),
    ],
  );

  // ------------------------------------------------------------- appearance

  Widget _appearance() {
    final act = context.read<SettingsActions>();
    final tiles = settingsThemeTiles(context.watch<ThemeChoiceCubit>().state, act.setTheme);
    return _page(
      children: [
        const PdSettingsHeader(Mock.themeHeader, padding: _headerPadding),
        Align(
          alignment: Alignment.topLeft,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 520),
            // `.themes` (padding 4px 16px 8px 0, gap 10, equal tiles).
            child: Padding(
              padding: const EdgeInsets.fromLTRB(0, PdSpace.s4, PdSpace.s16, PdSpace.s8),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (var i = 0; i < tiles.length; i++) ...[
                    if (i > 0) const SizedBox(width: PdSpace.s10),
                    Expanded(child: tiles[i]),
                  ],
                ],
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.only(bottom: PdSpace.s6),
          child: Transform.translate(
            offset: const Offset(0, -2), // margin: -2px 0 8px (bottom 6 + shift = net -2)
            child: Text(Mock.themeAutoNote, style: PdText.small),
          ),
        ),
        if (context.watch<WallpaperRowVisibleCubit>().state)
          _switch(
            Mock.wallpaperTitle,
            context.watch<WallpaperColoursOnCubit>().state,
            act.setWallpaperColours,
            subtitle: Mock.wallpaperSubTablet,
            icon: PdIcons.palette,
          ),
      ],
    );
  }

  // ------------------------------------------------------ terminal & editor

  Widget _terminalEditor() => const SingleChildScrollView(
    padding: EdgeInsets.symmetric(horizontal: PdSpace.s28, vertical: PdSpace.s4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(child: TerminalPrefsSection(layout: TerminalLayout.tablet)),
        SizedBox(width: 36),
        Expanded(child: EditorPrefsSection()),
      ],
    ),
  );

  // --------------------------------------------------------- other sections

  Widget _notifications() {
    final act = context.read<SettingsActions>();
    final off = context.watch<SettingsNotifyCubit>().state == false;
    final inAppOnly = context.read<InAppAlertsOnly>().it;
    final rows = [
      (Mock.notificationRows[0], SettingsPrefs.notifyNeedsYou),
      (Mock.notificationRows[1], SettingsPrefs.notifyFinished),
      if (!inAppOnly) (Mock.notificationRows[2], SettingsPrefs.lockScreenDetails),
    ];
    final muted = Mock.notificationRows[3];
    return _page(
      children: [
        const PdSettingsHeader(Mock.notificationsHeader, padding: _headerPadding),
        if (off)
          PdOffCard(
            key: const ValueKey('t6-notify-off'),
            margin: const EdgeInsets.fromLTRB(0, PdSpace.s4, PdSpace.s16, PdSpace.s6),
            icon: PdIcons.bell,
            title: Mock.notificationsOffTitle,
            body: Mock.notificationsOffBody,
            action: PdButton.fill(Mock.turnOn, size: PdButtonSize.small, onPressed: act.turnOnNotifications),
          ),
        for (final (r, key) in rows)
          _switch(
            r.$1,
            context.watchPref(key),
            off ? null : (v) => act.set(key, v),
            subtitle: r.$2,
            icon: PdIcons.byId[r.$3],
            dimmed: off,
          ),
        TaTap(
          onTap: () => _open(SettingsPane.muted),
          child: _row(muted.$1, subtitle: context.watch<MutedSummaryCubit>().state, icon: PdIcons.byId[muted.$3], trailing: const PdChevron()),
        ),
        Text(
          inAppOnly ? inAppOnlyNotificationsHelp : Mock.notificationsHelp,
          style: PdText.small.copyWith(height: PdLineHeight.settingsHelp),
        ),
      ],
    );
  }

  Widget _stayingConnected() {
    final act = context.read<SettingsActions>();
    return _page(
      children: [
        const PdSettingsHeader(Mock.stayingConnectedHeader, padding: _headerPadding),
        if (context.read<InAppAlertsOnly>().it)
          Text(
            inAppOnlyStayingConnected('iPad'),
            key: const ValueKey('t6-in-app-only'),
            style: PdText.small.copyWith(height: PdLineHeight.settingsHelp),
          )
        else
        _switch(
          Mock.keepConnectedTitle,
          context.watchPref(SettingsPrefs.keepConnected),
          act.setKeepConnected,
          subtitle: context.watch<KeepConnectedSummaryCubit>().state,
          icon: PdIcons.link,
        ),
        if (!context.read<InAppAlertsOnly>().it && context.watch<BatteryNoteVisibleCubit>().state)
          PdNoteCard(
            key: const ValueKey('t6-battery'),
            margin: const EdgeInsets.fromLTRB(0, PdSpace.s4, PdSpace.s16, PdSpace.s6),
            spans: [
              const TextSpan(text: Mock.batteryNote),
              TextSpan(
                text: Mock.batteryLink,
                style: const TextStyle(color: PdColors.primary, fontWeight: FontWeight.w500),
                recognizer: _battery,
              ),
            ],
          ),
      ],
    );
  }

  Widget _muted() => _page(
    children: [
      PdSettingsHeader(Mock.settingsNav[4].$1, padding: _headerPadding),
      const MutedProjectsList(tablet: true),
    ],
  );

  Widget _about() {
    final (title, sub) = context.watch<AboutLineCubit>().state;
    return _page(
      children: [
        const PdSettingsHeader(Mock.aboutHeader, padding: _headerPadding),
        _row(title, subtitle: sub, icon: PdIcons.info),
        TaTap(
          onTap: () => showLicensePage(
            context: context,
            applicationName: 'Playdown',
            applicationVersion: context.read<VersionShortCubit>().state,
          ),
          child: _row(Mock.licences, icon: PdIcons.file, trailing: const PdChevron()),
        ),
      ],
    );
  }
}
