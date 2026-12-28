// Everything the app is made of, by feature. main.dart puts in what it opened
// (stores, folders); a test puts in its fakes, and without any the app runs
// on the design's mock data.

import 'package:flutter/widgets.dart';

import '../../data/cubits.dart' show registerData;
import '../../data/mock/cubits.dart' show registerDataMock;
import '../../data/offline/offline_store.dart' show registerDataOfflineStore;
import '../../features/alerts/data/alerts_cubits.dart' show registerAlertsDataAlerts;
import '../../features/alerts/platform/alerts_platform_cubits.dart' show registerAlertsPlatform;
import '../../features/background/background_cubits.dart' show registerBackground;
import '../../features/browser/data/browser_controller.dart' show registerBrowserDataBrowserController;
import '../../features/browser/data/browser_platform.dart' show registerBrowserDataBrowserPlatform;
import '../../features/browser/data/file_site.dart' show registerBrowserDataFileSite;
import '../../features/browser/data/page.dart' show registerBrowserDataPage;
import '../../features/composer/attachments.dart' show registerComposerAttachments;
import '../../features/composer/composer_cubits.dart' show registerComposer;
import '../../features/composer/drafts.dart' show registerComposerDrafts;
import '../../features/composer/project_files.dart' show registerComposerProjectFiles;
import '../../features/composer/unsent_files.dart' show registerComposerUnsentFiles;
import '../../features/composer/voice.dart' show registerComposerVoice;
import '../../features/computers/data/cubits.dart' show registerComputersData;
import '../../features/computers/ui/cubits.dart' show registerComputers;
import '../../features/computers/ui/wiring.dart' show registerComputersWiring;
import '../../features/downloads/data/download_source.dart' show registerDownloadsDataDownloadSource;
import '../../features/downloads/data/downloads.dart' show registerDownloadsDataDownloads;
import '../../features/downloads/data/file_saver.dart' show registerDownloadsDataFileSaver;
import '../../features/editor/data/doc_store.dart' show registerEditorDataDocStore;
import '../../features/editor/data/editor_link.dart' show registerEditorDataEditorLink;
import '../../features/editor/data/editor_prefs.dart' show registerEditorDataEditorPrefs;
import '../../features/editor/data/editor_session.dart' show registerEditorDataEditorSession;
import '../../features/editor/data/notes.dart' show registerEditorDataNotes;
import '../../features/editor/data/open_files.dart' show registerEditorDataOpenFiles;
import '../../features/editor/ui/editor_actions.dart' show registerEditorActions;
import '../../features/editor/ui/image_view.dart' show registerEditorImageView;
import '../../features/editor/ui/outline_views.dart' show registerEditorOutlineViews;
import '../../features/editor/ui/send_bar.dart' show registerEditorSendBar;
import '../../features/files/data/cubits.dart' show registerFilesData;
import '../../features/files/ui/files_cubits.dart' show registerFiles;
import '../../features/housekeeping/cubits.dart' show registerHousekeeping;
import '../../features/housekeeping/limits.dart' show registerHousekeepingLimits;
import '../../features/housekeeping/ui/storage_page.dart' show registerHousekeepingStoragePage;
import '../../features/meters/data/meter_actions.dart' show registerMetersDataMeterActions;
import '../../features/meters/data/meter_cubits.dart' show registerMetersDataMeter;
import '../../features/meters/ui/meter_processes.dart' show registerMetersMeterProcesses;
import '../../features/migration/cubits.dart' show registerMigration;
import '../../features/offline_copy/data/copy_source.dart' show registerOfflineCopyDataCopySource;
import '../../features/offline_copy/data/copy_store.dart' show registerOfflineCopyDataCopyStore;
import '../../features/offline_copy/data/offline_copies.dart' show registerOfflineCopyDataOfflineCopies;
import '../../features/offline_copy/ui/copy_dialog.dart' show registerOfflineCopyDialog;
import '../../features/pairing/data/cubits.dart' show registerPairingData;
import '../../features/pairing/data/first_load.dart' show registerPairingDataFirstLoad;
import '../../features/pairing/ui/pair_flow.dart' show registerPairingPairFlow;
import '../../features/pairing/ui/qr_camera.dart' show registerPairingQrCamera;
import '../../features/prefs/prefs_store.dart' show registerPrefsStore;
import '../../features/search/data/search_source.dart' show registerSearchDataSearchSource;
import '../../features/session/data/cubits.dart' show registerSessionData;
import '../../features/session/data/session_actions.dart' show registerSessionDataSessionActions;
import '../../features/sessions/data/cubits.dart' show registerSessionsData;
import '../../features/sessions/ui/phone/home_filter.dart' show registerSessionsHomeFilter;
import '../../features/sessions/ui/phone/home_port.dart' show registerSessionsHomePort;
import '../../features/sessions/ui/tablet/desk.dart' show registerSessionsDesk;
import '../../features/sessions/ui/tablet/tablet_filter.dart' show registerSessionsTabletFilter;
import '../../features/sessions/ui/tablet/tablet_sessions.dart' show registerSessionsTabletSessions;
import '../../features/settings/data/app_info.dart' show registerSettingsDataAppInfo;
import '../../features/settings/data/settings_actions.dart' show registerSettingsDataSettingsActions;
import '../../features/settings/data/settings_cubits.dart' show registerSettingsDataSettings;
import '../../features/settings/data/settings_platform.dart' show registerSettingsDataSettingsPlatform;
import '../../features/settings/theme/appearance.dart' show registerSettingsAppearance;
import '../../features/settings/theme/wallpaper.dart' show registerSettingsWallpaper;
import '../../features/terminal/term_link.dart' show registerTerminalTermLink;
import '../../features/terminal/terminal_prefs.dart' show registerTerminalPrefs;
import '../../features/terminal/ui/live_terminal.dart' show registerTerminalLiveTerminal;
import '../../features/terminal/ui/terminal_sheets.dart' show registerTerminalSheets;
import '../../platform/device_name.dart' show registerDeviceName;
import '../../platform/notify.dart' show registerNotify;
import '../../platform/platform.dart' show registerApp;
import '../../screens/tablet_b/workspace.dart' show registerScreensTabletBWorkspace;
import '../../ui/chat/chat_cubits.dart' show registerChat;
import '../../ui/chat/composer_slot.dart' show registerChatComposerSlot;
import '../live.dart' show registerLive;
import '../shell/tablet_shell.dart' show registerShellTabletShell;
import 'deps.dart';
import 'scope.dart';

Deps appDeps([List<Setup> setups = const []]) {
  final deps = Deps();
  registerLive(deps);
  registerShellTabletShell(deps);
  registerDataMock(deps);
  registerDataOfflineStore(deps);
  registerData(deps);
  registerAlertsDataAlerts(deps);
  registerAlertsPlatform(deps);
  registerBackground(deps);
  registerBrowserDataBrowserController(deps);
  registerBrowserDataBrowserPlatform(deps);
  registerBrowserDataFileSite(deps);
  registerBrowserDataPage(deps);
  registerComposerAttachments(deps);
  registerComposer(deps);
  registerComposerDrafts(deps);
  registerComposerProjectFiles(deps);
  registerComposerUnsentFiles(deps);
  registerComposerVoice(deps);
  registerComputersData(deps);
  registerComputers(deps);
  registerComputersWiring(deps);
  registerDownloadsDataDownloadSource(deps);
  registerDownloadsDataDownloads(deps);
  registerDownloadsDataFileSaver(deps);
  registerEditorDataDocStore(deps);
  registerEditorDataEditorLink(deps);
  registerEditorDataEditorPrefs(deps);
  registerEditorDataEditorSession(deps);
  registerEditorDataNotes(deps);
  registerEditorDataOpenFiles(deps);
  registerEditorActions(deps);
  registerEditorImageView(deps);
  registerEditorOutlineViews(deps);
  registerEditorSendBar(deps);
  registerFilesData(deps);
  registerFiles(deps);
  registerHousekeepingLimits(deps);
  registerHousekeeping(deps);
  registerHousekeepingStoragePage(deps);
  registerMetersDataMeterActions(deps);
  registerMetersDataMeter(deps);
  registerMetersMeterProcesses(deps);
  registerMigration(deps);
  registerOfflineCopyDataCopySource(deps);
  registerOfflineCopyDataCopyStore(deps);
  registerOfflineCopyDataOfflineCopies(deps);
  registerOfflineCopyDialog(deps);
  registerPairingDataFirstLoad(deps);
  registerPairingData(deps);
  registerPairingPairFlow(deps);
  registerPairingQrCamera(deps);
  registerPrefsStore(deps);
  registerSearchDataSearchSource(deps);
  registerSessionData(deps);
  registerSessionDataSessionActions(deps);
  registerSessionsData(deps);
  registerSessionsHomeFilter(deps);
  registerSessionsHomePort(deps);
  registerSessionsDesk(deps);
  registerSessionsTabletFilter(deps);
  registerSessionsTabletSessions(deps);
  registerSettingsDataAppInfo(deps);
  registerSettingsDataSettingsActions(deps);
  registerSettingsDataSettingsPlatform(deps);
  registerSettingsDataSettings(deps);
  registerSettingsAppearance(deps);
  registerSettingsWallpaper(deps);
  registerTerminalTermLink(deps);
  registerTerminalPrefs(deps);
  registerTerminalLiveTerminal(deps);
  registerTerminalSheets(deps);
  registerDeviceName(deps);
  registerNotify(deps);
  registerApp(deps);
  registerScreensTabletBWorkspace(deps);
  registerChat(deps);
  registerChatComposerSlot(deps);
  for (final s in setups) {
    s(deps);
  }
  return deps;
}

/// An app of its own around [child], closed with it.
class AppScope extends StatefulWidget {
  const AppScope({super.key, this.setups = const [], required this.child});

  final List<Setup> setups;
  final Widget child;

  @override
  State<AppScope> createState() => _AppScopeState();
}

class _AppScopeState extends State<AppScope> {
  late final Deps _deps = appDeps(widget.setups);

  @override
  void dispose() {
    _deps.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => DepsScope(deps: _deps, child: widget.child);
}
