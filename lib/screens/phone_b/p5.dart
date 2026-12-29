// P5 · Session menu
// Owner: W2-C (session screen). Reference: design/reference/13-P5.png
// State of P4 (menu); not a route.
//
// The whole session screen lives in session_view.dart; this class picks
// the transcript and the state the mockup shows.
// Background transcript as in the mockup picture.

import 'package:material_ui/material_ui.dart';

import '../../data/mock/fixtures.dart';
import 'session_view.dart';

class P5Screen extends StatelessWidget {
  const P5Screen({super.key, this.sessionId = 'wave-2-build'});

  final String sessionId;

  @override
  Widget build(BuildContext context) =>
      SessionView(sessionId: sessionId, items: Mock.chatP5, initial: SessionState.menu);
}
