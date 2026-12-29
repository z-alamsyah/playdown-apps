// P4a · Switch session chips
// Owner: W2-C (session screen). Reference: design/reference/08-P4a.png
// State of P4 (title tapped); not a route.
//
// The whole session screen lives in session_view.dart; this class picks
// the transcript and the state the mockup shows.
// Background transcript as in the mockup picture.

import 'package:material_ui/material_ui.dart';

import '../../data/mock/fixtures.dart';
import 'session_view.dart';

class P4aScreen extends StatelessWidget {
  const P4aScreen({super.key, this.sessionId = 'wave-2-build'});

  final String sessionId;

  @override
  Widget build(BuildContext context) =>
      SessionView(sessionId: sessionId, items: Mock.chatP4a, initial: SessionState.chips);
}
