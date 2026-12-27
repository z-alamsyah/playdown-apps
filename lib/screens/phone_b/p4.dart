// P4 · In a session
// Owner: W2-C (session screen). Reference: design/reference/07-P4.png
// Route screen (/session/:cid/:sid; the old /session/:sid has no computer).
//
// A session of a paired computer (live app) → the live screen
// (live_session.dart: live chat, terminal placeholder, switcher, menu).
// [chat] (the /dev connect screen) → the same live screen for that chat.
// Otherwise (goldens, the gallery, mock ids) → the mock transcript the
// mockup shows (session_view.dart).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/sync/chat_sync.dart' show ChatRef;
import '../../features/session/data/providers.dart' show sessionLiveProvider;
import 'live_session.dart';
import 'session_view.dart';

class P4Screen extends ConsumerWidget {
  const P4Screen({
    super.key,
    this.sessionId = 'wave-2-build',
    this.computerId,
    this.chat,
    this.title,
    this.computerName,
  });

  final String sessionId;

  /// The computer the session runs on (route identity, wave 2: a session is
  /// computer id + session id). Null on the old one-id route and in goldens.
  final String? computerId;

  /// A live chat from the /dev connect screen; null = by route identity.
  final ChatRef? chat;
  final String? title;
  final String? computerName;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = chat;
    if (c != null) {
      return LiveSessionScreen(
        key: ValueKey('${c.computer}/${c.rowId}'),
        computer: c.computer,
        id: c.rowId,
        title: title,
        computerName: computerName,
      );
    }
    final cid = computerId;
    if (cid != null && ref.watch(sessionLiveProvider(cid))) {
      return LiveSessionScreen(key: ValueKey('$cid/$sessionId'), computer: cid, id: sessionId, title: title);
    }
    return SessionView(key: ValueKey('mock/$sessionId'), sessionId: sessionId);
  }
}
