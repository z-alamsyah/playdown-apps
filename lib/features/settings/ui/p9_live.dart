// P9 · Settings, live (SET-1…4). Drop-in for lib/screens/phone_c/p9.dart
// `P9Screen` (same layout, same mockup strings), reading the settings
// cubits. In mock mode (goldens) it draws the reference state: the
// permission is off (card shown, three toggles dimmed), 2 muted,
// "2 of 3 computers connected now", Auto, "Playdown 1.0.0 · Build 1000001".
//
// Live:
//   - Turn on asks again; when Android no longer asks, opens the app's
//     notification settings. The permission is read again on resume, so the
//     card goes away when you come back with it on.
//   - Toggles are preferences (settings.*), read by the alerts (wave 6).
//   - Muted projects › and Terminal & editor › open their pages.
//   - Keep connected: global switch + live count; battery note with the
//     link to the battery settings (Android, while Android may stop it).
//   - Theme tiles and Wallpaper colours change the app's palette at once.
//   - About: the installed version and build.
//
// Owner: W5-B (settings + theme).

import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/di/di.dart';
import '../../../app/di/scope.dart';
import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../data/mock/fixtures.dart';
import '../../../screens/phone_c/widgets/common.dart';
import '../../../ui/chrome/chrome.dart';
import '../../housekeeping/cubits.dart';
import '../../housekeeping/ui/storage_page.dart';
import '../../prefs/prefs_store.dart';
import '../../usage/data/usage_recorder.dart' show UsageRecorder;
import '../../usage/ui/usage_page.dart';
import '../data/settings_actions.dart';
import '../data/settings_cubits.dart';
import '../data/settings_prefs.dart';
import '../theme/appearance.dart';
import 'muted_projects_page.dart';
import 'phone_terminal_editor_page.dart';
import 'settings_widgets.dart';

class P9LiveScreen extends StatefulWidget {
  const P9LiveScreen({super.key});

  @override
  State<P9LiveScreen> createState() => _P9LiveScreenState();
}

class _P9LiveScreenState extends State<P9LiveScreen> {
  late final AppLifecycleListener _life;
  late final TapGestureRecognizer _battery = TapGestureRecognizer()
    ..onTap = () => context.read<SettingsActions>().openBatterySettings();

  @override
  void initState() {
    super.initState();
    // Back from the system settings: the permission / battery may differ.
    _life = AppLifecycleListener(onResume: () => context.read<SettingsActions>().recheck());
  }

  @override
  void dispose() {
    _life.dispose();
    _battery.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final act = context.read<SettingsActions>();
    final small = PdText.small.copyWith(height: PdLineHeight.settingsHelp);
    final notify = context.watch<SettingsNotifyCubit>().state;
    final off = notify == false;
    final inAppOnly = context.read<InAppAlertsOnly>().it;
    final notifRows = [
      (Mock.notificationRows[0], SettingsPrefs.notifyNeedsYou),
      (Mock.notificationRows[1], SettingsPrefs.notifyFinished),
      if (!inAppOnly) (Mock.notificationRows[2], SettingsPrefs.lockScreenDetails),
    ];
    final muted = Mock.notificationRows[3];
    final (aboutTitle, aboutSub) = context.watch<AboutLineCubit>().state;
    return PcPage(
      content: [
        PdAppBar(
          onBack: () => pcBack(context, PcRoutes.sessions),
          title: Mock.settingsTitle,
        ),
        Expanded(
          child: ListView(
            key: const ValueKey('p9-list'),
            padding: const EdgeInsets.only(bottom: 10),
            children: [
              const _Header(Mock.notificationsHeader),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                // Measured: with the same 16.8px line boxes, the reference
                // draws these glyphs 2px higher than Roboto does (paint
                // offset only; the block keeps its CSS height).
                child: Transform.translate(
                  offset: const Offset(0, -2),
                  child: Text(inAppOnly ? inAppOnlyNotificationsHelp : Mock.notificationsHelp, style: small),
                ),
              ),
              if (off)
                PdOffCard(
                  key: const ValueKey('p9-notify-off'),
                  icon: PdIcons.bell,
                  title: Mock.notificationsOffTitle,
                  body: Mock.notificationsOffBody,
                  action: PdButton.fill(
                    Mock.turnOn,
                    size: PdButtonSize.small,
                    onPressed: act.turnOnNotifications,
                  ),
                ),
              for (final (r, key) in notifRows)
                _switchRow(
                  title: r.$1,
                  subtitle: r.$2,
                  icon: PdIcons.byId[r.$3]!,
                  dimmed: off,
                  value: context.watchPref(key),
                  onChanged: off ? null : (v) => act.set(key, v),
                ),
              _row(
                title: muted.$1,
                subtitle: context.watch<MutedSummaryCubit>().state,
                icon: PdIcons.byId[muted.$3]!,
                trailing: const PdChevron(),
                onTap: () => pushSettingsPage(context, const MutedProjectsPage()),
              ),
              const _Header(Mock.stayingConnectedHeader),
              if (inAppOnly)
                Padding(
                  key: const ValueKey('p9-in-app-only'),
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(inAppOnlyStayingConnected('iPhone'), style: small),
                )
              else
              _switchRow(
                title: Mock.keepConnectedTitle,
                subtitle: context.watch<KeepConnectedSummaryCubit>().state,
                icon: PdIcons.link,
                // i-link is a diagonal chain; Icons.link is horizontal.
                iconAngle: -math.pi / 4,
                value: context.watchPref(SettingsPrefs.keepConnected),
                onChanged: act.setKeepConnected,
              ),
              if (!inAppOnly && context.watch<BatteryNoteVisibleCubit>().state)
                PdNoteCard(
                  key: const ValueKey('p9-battery'),
                  spans: [
                    const TextSpan(text: Mock.batteryNote),
                    TextSpan(
                      text: Mock.batteryLink,
                      style: const TextStyle(color: PdColors.primary),
                      recognizer: _battery,
                    ),
                  ],
                ),
              const _Header(Mock.appearanceHeader),
              PdThemePicker(tiles: settingsThemeTiles(context.watch<ThemeChoiceCubit>().state, act.setTheme)),
              if (context.watch<WallpaperRowVisibleCubit>().state)
                _switchRow(
                  title: Mock.wallpaperTitle,
                  subtitle: Mock.wallpaperSub,
                  icon: PdIcons.palette,
                  value: context.watch<WallpaperColoursOnCubit>().state,
                  onChanged: act.setWallpaperColours,
                ),
              _row(
                title: Mock.terminalEditorTitle,
                subtitle: Mock.terminalEditorSub,
                icon: PdIcons.kbd,
                trailing: const PdChevron(),
                onTap: () => pushSettingsPage(context, const PhoneTerminalEditorPage()),
              ),
              if (context.read<AppHousekeeper>().it != null)
                _row(
                  title: StorageTexts.title,
                  subtitle: StorageTexts.sub,
                  icon: PdIcons.storage,
                  trailing: const PdChevron(),
                  onTap: () => pushSettingsPage(context, const StoragePage()),
                ),
              if (context.maybeRead<UsageRecorder>() != null)
                _row(
                  title: UsageTexts.title,
                  subtitle: UsageTexts.sub,
                  icon: PdIcons.speed,
                  trailing: const PdChevron(),
                  onTap: () => pushSettingsPage(context, const UsagePage()),
                ),
              const _Header(Mock.aboutHeader),
              _row(
                title: aboutTitle,
                subtitle: aboutSub,
                icon: PdIcons.info,
              ),
              _row(
                title: Mock.licences,
                icon: PdIcons.file,
                trailing: const PdChevron(),
                onTap: () => showLicensePage(
                  context: context,
                  applicationName: 'Playdown',
                  applicationVersion: context.read<VersionShortCubit>().state,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  /// A switch row: a tap anywhere on it toggles (unless dimmed / no
  /// handler), and it reads to accessibility as one toggle with its state.
  Widget _switchRow({
    required String title,
    String? subtitle,
    required IconData icon,
    required bool value,
    required ValueChanged<bool>? onChanged,
    bool dimmed = false,
    double iconAngle = 0,
  }) => MergeSemantics(
    child: Semantics(
      toggled: value,
      enabled: onChanged != null,
      child: _row(
        title: title,
        subtitle: subtitle,
        icon: icon,
        dimmed: dimmed,
        iconAngle: iconAngle,
        trailing: PdSwitch(value: value, onChanged: onChanged),
        onTap: onChanged == null ? null : () => onChanged(!value),
      ),
    ),
  );

  Widget _row({
    required String title,
    String? subtitle,
    required IconData icon,
    Widget? trailing,
    bool dimmed = false,
    double iconAngle = 0,
    VoidCallback? onTap,
  }) {
    if (iconAngle == 0) {
      return PcTap(
        onTap: onTap,
        child: PdSettingsRow(
          title: title,
          subtitle: subtitle,
          icon: icon,
          trailing: trailing,
          dimmed: dimmed,
        ),
      );
    }
    // PdSettingsRow takes IconData only: leave its icon slot empty (same
    // 22 + 14px indent) and draw the rotated icon over it.
    return PcTap(
      onTap: onTap,
      child: Opacity(
        opacity: dimmed ? .45 : 1,
        child: Stack(
          children: [
            PdSettingsRow(
              title: title,
              subtitle: subtitle,
              trailing: trailing,
              padding: const EdgeInsets.fromLTRB(16 + 22 + 14, 10, 16, 10),
            ),
            Positioned(
              left: 16,
              top: 0,
              bottom: 0,
              width: 22,
              child: Center(
                child: Transform.rotate(
                  angle: iconAngle,
                  child: Icon(icon, size: 22, color: PdColors.muted),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// `.set h5`: 13.5px / 600 --primary, padding 16 16 6.
class _Header extends StatelessWidget {
  const _Header(this.label);

  final String label;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 6),
    child: Text(label, style: pcCss(PdText.settingsHeader)),
  );
}
