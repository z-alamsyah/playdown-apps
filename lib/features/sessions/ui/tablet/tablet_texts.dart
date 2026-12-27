// Tablet UI texts the design does not draw (D-3: Tauri behaviour and texts,
// in the v5 components). Strings drawn in the mockup come from Mock.
//
// Owner: W2-D (tablet home + workspace frame).

abstract final class TabletTexts {
  // ------------------------------------------------ close a session tab (T0)
  /// Tauri `Dock.svelte` closeSession: `Close "<name>"?`.
  static String closeTitle(String name) => 'Close "$name"?';

  /// T0 caption: Keep running = the session stays and can be opened again
  /// from Home; Stop session = the process is killed (Tauri's wording).
  static const closeBody = 'Keep running hides the tab; the session stays on Home. Stop session kills the process.';

  /// View-only devices cannot stop a session: only hiding the tab is offered.
  static const closeBodyViewOnly = 'The session stays on Home. This device can only look at it.';
  static const keepRunning = 'Keep running';
  static const stopSession = 'Stop session';
  static const cancel = 'Cancel';

  // ------------------------------------------------------ workspace (T3)
  /// Tauri Dock empty state.
  static const noSessions = 'No sessions in this project';
  static const connecting = 'Connecting…';

  /// Tauri Workspace: the computer is not connected.
  static const waitingForComputer = 'Waiting for the computer…';
  static const newSession = 'New session';

  /// The terminal view comes in wave 3; until then a terminal tab says so.
  static const terminalSoon = 'The terminal opens here in the next update. It keeps running on the computer.';

  /// Files, Search, Outline (wave 4) and Meters (wave 5) of a live folder.
  static const panelSoon = 'Coming in a later update.';

  // ------------------------------------------------------ New session (T2)
  static const loading = 'Loading…';

  /// Tauri resume picker: no past chats.
  static const noHistory = 'No past chats in this folder.';
  static const starting = 'Starting…';

  /// Nothing new within the wait (the phone says the same, HomeTexts).
  static String notStarted(String computer) => 'No new session showed up on $computer.';
  static const noFolders = 'No Playdown window is open on this computer.';

  /// D-5: view-only devices start nothing.
  static const viewOnlyNote = 'View only · Change it on the computer: Settings ▸ Devices';
  static const offline = 'offline';
  static const connectingShort = 'Connecting…';
  static const open = 'open';
  static const startTerminal = 'Start terminal';

  /// S-C4: connected, but Playdown is not running on the computer.
  static String playdownClosed(String computer) => 'Playdown is closed on $computer.';
  static String offlineLine(String computer) => '$computer is offline.';
}
