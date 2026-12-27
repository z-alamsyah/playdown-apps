// The words of an alert: the system notification (TR/monitor.rs `compose`,
// NOTIF-3) and where a tap goes (phone: P4 of the session; tablet: its
// folder with the session's tab active).
//
// Private by default: the lock screen only says that something needs you.
// Allow / Deny buttons (D-12) only for a simple tool request on a
// full-access computer.
//
// Owner: W6-A (alerts + banners).

import '../../../app/router.dart' show Routes;
import '../../sessions/data/format.dart' show oneLine;
import '../../sessions/data/models.dart' show PendingRequest;
import 'alert_models.dart';
import 'alert_texts.dart';

/// The longest request detail on a notification (TR/monitor.rs: 120 chars).
const kPostDetailMax = 120;

/// TR/monitor.rs `simple_request`: a permission a button can answer (a plain
/// tool request, not a question with options or a plan to approve).
PendingRequest? simpleRequest(PendingRequest? r) => (r != null && r.simple) ? r : null;

/// The notification for [a] on computer [computerName] (id [a].computer).
///
/// [req]: what the chat waits for (row `pv`, or read with a peek); null when
/// unknown. [canAct]: full access (not view-only). [lockVisible]: Settings ▸
/// Details on the lock screen.
AlertPost composePost({
  required String computerName,
  required Alert a,
  PendingRequest? req,
  required bool lockVisible,
  required bool canAct,
  bool? again,
}) {
  final place = a.project.isEmpty ? computerName : '${a.project} · $computerName';
  final simple = simpleRequest(req);
  final String title;
  final String text;
  switch (a.kind) {
    case AlertKind.needsYou:
      title = AlertTexts.postNeedsYouTitle(place);
      text = _needsYouText(a, req, simple);
    case AlertKind.finished:
      title = AlertTexts.postFinishedTitle(place);
      text = a.name;
  }
  return AlertPost(
    key: a.notificationKey,
    kind: a.kind,
    title: title,
    text: text,
    publicTitle: AlertTexts.publicTitle,
    publicText: a.kind == AlertKind.needsYou ? AlertTexts.publicNeedsYou : AlertTexts.publicFinished,
    lockVisible: lockVisible,
    computer: a.computer,
    ws: a.ws,
    session: a.session,
    root: a.root,
    req: (canAct && a.kind == AlertKind.needsYou && simple != null) ? simple.req : '',
    again: again ?? a.again,
  );
}

String _needsYouText(Alert a, PendingRequest? req, PendingRequest? simple) {
  if (simple != null) {
    // "Bash: rm -rf build" (TR/monitor.rs): name, then cmd || detail || verb.
    final n = simple.name;
    if (n.isEmpty) return a.name;
    final d = [simple.cmd, simple.detail, simple.verb].firstWhere((s) => s != null && s.isNotEmpty, orElse: () => '')!;
    if (d.isEmpty) return n;
    return '$n: ${oneLine(d, max: kPostDetailMax)}';
  }
  // A question or a plan: the card's preview line (`Asks: "…"`); Tauri said
  // the session name here, which the lists already show.
  if (req != null && (req.questions.isNotEmpty || req.plan)) return req.preview;
  return a.name;
}

/// The banner preview: the request preview of a "needs you" chat, null
/// otherwise.
String? bannerPreviewOf(Alert a, PendingRequest? req) =>
    (a.kind == AlertKind.needsYou && req != null) ? req.preview : null;

/// Where a tap on an alert (banner, toast, notification) goes.
///  - phone: P4 of the session (`/session/:cid/:sid`);
///  - tablet: T3 on its folder with the session's tab active, or the phone
///    route when the folder is unknown (the router maps it with
///    `sessionRoot`).
String alertLocation({required String computer, required String session, String root = '', required bool tablet}) {
  if (tablet && root.isNotEmpty) return Routes.tFolderOf(computer, root, session: session);
  return Routes.sessionOf(computer, session);
}
