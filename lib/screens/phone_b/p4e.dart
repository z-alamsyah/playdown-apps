// P4e · Voice on
// Owner: phone_b screen builder. Reference: design/reference/12-P4e.png
// State of P4 (composer state); not a route.
//
// The whole session screen lives in session_view.dart; this class picks
// the transcript and the state the mockup shows.
// Background transcript as in the mockup picture.

import 'package:material_ui/material_ui.dart';

import '../../data/mock/fixtures.dart';
import 'session_view.dart';

class P4eScreen extends StatelessWidget {
  const P4eScreen({super.key, this.sessionId = 'wave-2-build'});

  final String sessionId;

  @override
  Widget build(BuildContext context) =>
      SessionView(sessionId: sessionId, items: Mock.chatShortNoTool, initial: SessionState.voice);
}
