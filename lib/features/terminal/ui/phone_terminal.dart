// The phone terminal screen body (TERM-1, D-3: the design draws no phone
// terminal; this ports `PhoneTerminal.svelte` into the v5 components). It
// goes under the session header of P4 for a terminal row (live_session.dart,
// in place of the wave 2 placeholder): full width, the key row at the bottom,
// above the keyboard when it is open.
//
// Owner: W3-C (terminal).

import 'package:material_ui/material_ui.dart';

import '../terminal_prefs.dart';
import 'live_terminal.dart';

class PhoneTerminalView extends StatelessWidget {
  const PhoneTerminalView({super.key, required this.computerId, required this.sessionId});

  final String computerId;

  /// The terminal session id (`t1`).
  final String sessionId;

  @override
  Widget build(BuildContext context) => LiveTerminal(
    key: ValueKey('phone-terminal-$computerId-$sessionId'),
    computerId: computerId,
    sessionId: sessionId,
    layout: TerminalLayout.phone,
  );
}
