// Meter texts that are not in the mockup (D-3: ported from the desktop's
// MetersPanel.svelte / meters store and the phone chat). The mockup's own
// strings stay in lib/data/mock/fixtures.dart (Mock.*) and are read from
// there.
//
// Owner: W5-A (meters).

abstract final class MeterTexts {
  /// `top_processes` answered `supported: false` (desktop text).
  static const macOsOnly = 'macOS only for now.';
  static const reading = 'Reading…';
  static const noProcesses = 'No processes to show.';

  /// The switch: sorted by CPU or by memory.
  static const byCpu = 'CPU';
  static const byRam = 'RAM';

  // Stop a process: ✕ asks it to quit, a second ✕ force quits (full access only).
  static String stopTitle(String name) => 'Stop $name?';
  static String forceTitle(String name) => 'Force quit $name?';
  static String stillRunning(String name) => '$name is still running. Tap ✕ again to force quit.';
  static String askedToQuit(String name) => 'Asked $name to quit.';
  static String forcedQuit(String name) => 'Force quit $name.';

  // Plan limits (desktop MetersPanel notes).
  static const limitsWaiting = 'Limits show after the next Claude Code reply in a Playdown terminal.';
  static const limitsNotConnected =
      'No account connected. Connect your agents in Settings to see their plan limits here.';

  /// Codex line: "Codex · not logged in · Log in" (mockup), or the plain
  /// "log in on the computer" while the computer cannot start a login
  /// (no S-D12, or a view-only device).
  static const codex = 'Codex';
  static const notLoggedIn = 'not logged in';
  static const logInOnComputer = 'log in on the computer';
  static const loginStarted = 'A terminal with the Codex login opened on the computer.';

  /// T4 "This session" when the folder has no session in front.
  static const noSession = 'No session in front.';

  /// P5b / T4 when the session is not listed (closed, or offline).
  static const sessionGone = 'This session is not running now.';

  /// P5b while the computer is offline.
  /// Offline, and never read on this device.
  static const nothingKept = 'No reading is saved on this device yet.';
  static const computerOffline = 'Meters show when the computer is online.';

  /// P7b / P5b / T4 while the computer is connected but Playdown is not
  /// running there (W5V-1; same words as the home's S-C4 note).
  static String playdownClosed(String computer) =>
      computer.isEmpty ? 'Playdown is closed on the computer.' : 'Playdown is closed on $computer.';
}
