// The mock fixtures as services. Screens read data through here rather than
// importing Mock directly where practical.

import '../../app/di/di.dart';
import '../../features/sessions/data/cubits.dart';
import '../models.dart';
import 'fixtures.dart';

class MockComputers extends Held<List<Computer>> {
  const MockComputers(super.it);
}

class MockComputer extends Held<Computer?> {
  const MockComputer(super.it);
}

class MockFolders extends Held<List<Folder>> {
  const MockFolders(super.it);
}

class MockFolder extends Held<Folder?> {
  const MockFolder(super.it);
}

class MockSessions extends Held<List<Session>> {
  const MockSessions(super.it);
}

class MockSession extends Held<Session?> {
  const MockSession(super.it);
}

/// Chat transcript per session id (only Wave 2 build has one in the mockup).
class MockChat extends Held<List<ChatItem>> {
  const MockChat(super.it);
}

class MockProcesses extends Held<List<ProcessUsage>> {
  const MockProcesses(super.it);
}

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

class ComposerCubit extends AppCubit<ComposerState> {
  ComposerCubit(Deps deps) : super(const ComposerState());

  void setMode(String id) => emit(state.copyWith(modeId: id));
  void setModel(String label) => emit(state.copyWith(model: label));
  void setEffort(int level) => emit(state.copyWith(effort: level));
  void setRecording(bool on) => emit(state.copyWith(recording: on));
}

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

class TabletLayoutCubit extends AppCubit<TabletLayoutState> {
  // Live folders open with no side panel: the Files / Search / Outline
  // panels hold real data from wave 4 on (until then a placeholder). The
  // design's T3 (mock data, goldens) opens with Files.
  TabletLayoutCubit(Deps deps)
    : super(deps.read<SessionsLive>().it ? const TabletLayoutState(panel: TabletPanel.none) : const TabletLayoutState());

  // Live folders open with no side panel: the Files / Search / Outline
  // panels hold real data from wave 4 on (until then a placeholder). The
  // design's T3 (mock data, goldens) opens with Files.

  /// Tapping the active panel icon closes the panel (mockup T3 note 2).
  void togglePanel(TabletPanel p) =>
      emit(state.copyWith(panel: state.panel == p ? TabletPanel.none : p));
  void setPanel(TabletPanel p) => emit(state.copyWith(panel: p));
  void toggleSplit() => emit(state.copyWith(split: !state.split));
  void toggleFolderBar() => emit(state.copyWith(hideFolderBar: !state.hideFolderBar));
}

void registerDataMock(Deps deps) {
  deps.lazy<MockComputers>((deps) => MockComputers(Mock.computers));
  deps.keyed<MockComputer, String>((deps, id) {
    for (final c in deps.read<MockComputers>().it) {
      if (c.id == id) return MockComputer(c);
    }
    return MockComputer(null);
  });
  deps.lazy<MockFolders>((deps) => MockFolders(Mock.folders));
  deps.keyed<MockFolder, String>((deps, id) {
    for (final f in deps.read<MockFolders>().it) {
      if (f.id == id) return MockFolder(f);
    }
    return MockFolder(null);
  });
  deps.lazy<MockSessions>((deps) => MockSessions(Mock.sessions));
  deps.keyed<MockSession, String>((deps, id) {
    for (final s in deps.read<MockSessions>().it) {
      if (s.id == id) return MockSession(s);
    }
    return MockSession(null);
  });
  deps.keyed<MockChat, String>((deps, sessionId) {
    return MockChat(switch (sessionId) {
      'wave-2-build' => Mock.chatP4,
      _ => const <ChatItem>[],
    });
  });
  deps.lazy<SessionMeters>((deps) => Mock.sessionMeters);
  deps.lazy<ClaudeLimits>((deps) => Mock.claudeLimits);
  deps.lazy<MockProcesses>((deps) => MockProcesses(Mock.processes));
  deps.lazy<ComposerCubit>(ComposerCubit.new);
  deps.lazy<TabletLayoutCubit>(TabletLayoutCubit.new);
}
