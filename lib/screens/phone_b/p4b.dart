// P4b · Add to message sheet (+)
// Owner: phone_b screen builder. Reference: design/reference/09-P4b.png
// State of P4 (sheet); not a route.
//
// The whole session screen lives in session_view.dart; this class picks
// the transcript and the state the mockup shows.
// Background transcript as in the mockup picture.

import 'package:material_ui/material_ui.dart';

import '../../data/models.dart';
import 'session_view.dart';

class P4bScreen extends StatelessWidget {
  const P4bScreen({super.key, this.sessionId = 'wave-2-build'});

  final String sessionId;

  @override
  Widget build(BuildContext context) =>
      SessionView(sessionId: sessionId, items: const <ChatItem>[], initial: SessionState.add);
}
