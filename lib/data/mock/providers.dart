// Riverpod providers over the mock fixtures. Phase 3 swaps these for live
// providers with the same types, so screens should read data through here
// (ref.watch) rather than importing Mock directly where practical.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models.dart';
import '../../features/sessions/data/providers.dart' show sessionsLiveProvider;
import 'fixtures.dart';

final computersProvider = Provider<List<Computer>>((ref) => Mock.computers);

final computerProvider = Provider.family<Computer?, String>((ref, id) {
  for (final c in ref.watch(computersProvider)) {
    if (c.id == id) return c;
  }
  return null;
});

final foldersProvider = Provider<List<Folder>>((ref) => Mock.folders);

final folderProvider = Provider.family<Folder?, String>((ref, id) {
  for (final f in ref.watch(foldersProvider)) {
    if (f.id == id) return f;
  }
  return null;
});

final sessionsProvider = Provider<List<Session>>((ref) => Mock.sessions);

final sessionProvider = Provider.family<Session?, String>((ref, id) {
  for (final s in ref.watch(sessionsProvider)) {
    if (s.id == id) return s;
  }
  return null;
});

/// Chat transcript per session id (only Wave 2 build has one in the mockup).
final chatProvider = Provider.family<List<ChatItem>, String>((ref, sessionId) {
  return switch (sessionId) {
    'wave-2-build' => Mock.chatP4,
    _ => const <ChatItem>[],
  };
});

final sessionMetersProvider = Provider<SessionMeters>((ref) => Mock.sessionMeters);
final claudeLimitsProvider = Provider<ClaudeLimits>((ref) => Mock.claudeLimits);
final processesProvider = Provider<List<ProcessUsage>>((ref) => Mock.processes);

/// Composer state shared by the phone session screen and tablet panes.
class ComposerState {
  const ComposerState({
    this.modeId = Mock.selectedMode,
    this.model = Mock.selectedModel,
    this.effort = Mock.effortSelected,
    this.recording = false,
  });
  final String modeId;
  final String model;
  final int effort;
  final bool recording;

  ComposerState copyWith({String? modeId, String? model, int? effort, bool? recording}) =>
      ComposerState(
        modeId: modeId ?? this.modeId,
        model: model ?? this.model,
        effort: effort ?? this.effort,
        recording: recording ?? this.recording,
      );
}

class ComposerController extends Notifier<ComposerState> {
  @override
  ComposerState build() => const ComposerState();

  void setMode(String id) => state = state.copyWith(modeId: id);
  void setModel(String label) => state = state.copyWith(model: label);
  void setEffort(int level) => state = state.copyWith(effort: level);
  void setRecording(bool on) => state = state.copyWith(recording: on);
}

final composerProvider = NotifierProvider<ComposerController, ComposerState>(ComposerController.new);

/// Tablet workspace toggles (rail Split / Hide bar and the selected left panel).
enum TabletPanel { none, files, search, meters, outline }

class TabletLayoutState {
  const TabletLayoutState({
    this.panel = TabletPanel.files,
    this.split = false,
    this.hideFolderBar = false,
  });
  final TabletPanel panel;
  final bool split;
  final bool hideFolderBar;

  TabletLayoutState copyWith({TabletPanel? panel, bool? split, bool? hideFolderBar}) =>
      TabletLayoutState(
        panel: panel ?? this.panel,
        split: split ?? this.split,
        hideFolderBar: hideFolderBar ?? this.hideFolderBar,
      );
}

class TabletLayoutController extends Notifier<TabletLayoutState> {
  // Live folders open with no side panel: the Files / Search / Outline
  // panels hold real data from wave 4 on (until then a placeholder). The
  // design's T3 (mock data, goldens) opens with Files.
  @override
  TabletLayoutState build() =>
      ref.read(sessionsLiveProvider) ? const TabletLayoutState(panel: TabletPanel.none) : const TabletLayoutState();

  /// Tapping the active panel icon closes the panel (mockup T3 note 2).
  void togglePanel(TabletPanel p) =>
      state = state.copyWith(panel: state.panel == p ? TabletPanel.none : p);
  void setPanel(TabletPanel p) => state = state.copyWith(panel: p);
  void toggleSplit() => state = state.copyWith(split: !state.split);
  void toggleFolderBar() => state = state.copyWith(hideFolderBar: !state.hideFolderBar);
}

final tabletLayoutProvider =
    NotifierProvider<TabletLayoutController, TabletLayoutState>(TabletLayoutController.new);
