// A live terminal tab of the tablet folder workspace (T4 right pane: the
// screen on `#010409` / `#c9d1d9`, the key row `ctrl esc tab ↑ ↓ ^C` in
// `.btn.sm` keys with `gap:6px; padding:8px 10px`). The workspace keeps its
// own tab strip above it; this replaces the wave 2 TabletTerminalSoon.
//
// Owner: W3-C (terminal).

import 'package:material_ui/material_ui.dart';

import '../terminal_prefs.dart';
import 'live_terminal.dart';

class TabletTerminalPane extends StatelessWidget {
  const TabletTerminalPane({super.key, required this.computerId, required this.sessionId});

  final String computerId;

  /// The terminal session id (`t1`).
  final String sessionId;

  @override
  Widget build(BuildContext context) => LiveTerminal(
    key: ValueKey('tablet-terminal-$computerId-$sessionId'),
    computerId: computerId,
    sessionId: sessionId,
    layout: TerminalLayout.tablet,
  );
}
