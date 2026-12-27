// T0: closing a session tab asks what to do with the session.
// - Keep running: only the tab goes; the session keeps running on the
//   computer and stays on Home (a local hide).
// - Stop session: the session is closed on the computer (`close`).
// A view-only device can only hide the tab.
//
// Owner: W2-D (tablet home + workspace frame).

import 'package:flutter/widgets.dart';

import '../../../../ui/chrome/chrome.dart';
import 'tablet_texts.dart';

enum CloseSessionChoice { keepRunning, stop }

/// Asks Keep running / Stop session for session [name]; null = cancelled.
Future<CloseSessionChoice?> showCloseSessionDialog(BuildContext context, String name, {bool canStop = true}) {
  return showPdConfirm<CloseSessionChoice>(
    context,
    title: TabletTexts.closeTitle(name),
    message: canStop ? TabletTexts.closeBody : TabletTexts.closeBodyViewOnly,
    actions: [
      const PdDialogAction(TabletTexts.keepRunning, CloseSessionChoice.keepRunning),
      if (canStop) const PdDialogAction(TabletTexts.stopSession, CloseSessionChoice.stop, danger: true),
    ],
  );
}
