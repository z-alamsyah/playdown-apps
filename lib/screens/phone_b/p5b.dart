// P5b · Session meters
// Owner: phone_b screen builder. Reference: design/reference/14-P5b.png
// Route screen (/session/:cid/:sid/meters), opened from the P5 menu "Meters".
// The live page (session meters from `meta`, the computer card, Claude
// limits) is W5-A's P5bLiveScreen; in mock mode it draws the mockup exactly
// (golden unchanged).

import 'package:flutter/widgets.dart';

import '../../features/meters/meters.dart' show P5bLiveScreen;

class P5bScreen extends StatelessWidget {
  const P5bScreen({super.key, this.sessionId = 'wave-2-build', this.computerId});

  final String sessionId;

  /// The computer the session runs on (route identity, wave 2). Null in
  /// goldens.
  final String? computerId;

  @override
  Widget build(BuildContext context) => P5bLiveScreen(sessionId: sessionId, computerId: computerId);
}
