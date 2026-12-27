// Texts of the session screen that the mockup does not show (D-3: ported
// from the Tauri app where it has them). Texts the mockup shows come from
// Mock (lib/data/mock/fixtures.dart).
//
// Owner: W2-C (session screen).

abstract final class SessionTexts {
  /// P4a label: "Open sessions · 6" (mockup).
  static String openSessions(int n) => 'Open sessions · $n';

  // Rename (Tauri Dock.svelte renameSession).
  static const renameTitle = 'Rename session';
  static const renameHint = 'e.g. verifier';
  static const renameConfirm = 'Rename';
  static const cancel = 'Cancel';

  /// The Mute alerts item once muted.
  static const unmuteAlerts = 'Unmute alerts';

  // Close (Tauri Dock.svelte closeSession: `Close "<name>"? The process will be killed.`).
  static String closeTitle(String name) => 'Close "$name"?';
  static const closeMessage = 'The process will be killed.';
  static const closeConfirm = 'Close session';

  /// Title of a chat / terminal before its computer lists it.
  static const chatTitle = 'Claude';
  static const terminalTitle = 'Terminal';

  static const loading = 'Loading…';

  // A session the computer does not list (closed, or a stale link).
  static String missing(String? computer) =>
      computer == null ? 'This session is no longer open.' : 'This session is no longer open on $computer.';
  static const back = 'Back';
}
