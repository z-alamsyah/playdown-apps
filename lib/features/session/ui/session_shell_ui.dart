// Shared pieces of the phone session screen (P4) used by both the mock view
// (goldens, gallery: lib/screens/phone_b/session_view.dart) and the live one
// (lib/screens/phone_b/live_session.dart):
//   OpenSessionsPanel   P4a "Open sessions · N" chips under the header
//   SessionSwipe        swipe left / right on the chat → next / previous
//   sessionMenuEntries  P5 ⋮ menu (Rename, Meters, Mute alerts, Stop, Close
//                       session), write items hidden when view-only
//   showRenameSession   the rename dialog (Tauri texts)
//   confirmCloseSession `Close "<name>"? The process will be killed.`
//
// Owner: W2-C (session screen).

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../data/mock/fixtures.dart';
import '../../../data/models.dart' show Dot;
import '../../../ui/chrome/chrome.dart';
import '../../sessions/data/format.dart' show cleanSessionName, maxSessionName;
import 'session_texts.dart';

// ------------------------------------------------------------------- P4a

/// One chip of [OpenSessionsPanel].
class OpenSessionChip {
  const OpenSessionChip({required this.label, required this.dot, required this.selected, this.onTap});

  final String label;
  final Dot dot;
  final bool selected;
  final VoidCallback? onTap;
}

/// P4a: "OPEN SESSIONS · 6" + wrapped chips on --low under the header.
class OpenSessionsPanel extends StatelessWidget {
  const OpenSessionsPanel({super.key, required this.label, required this.chips});

  final String label;
  final List<OpenSessionChip> chips;

  @override
  Widget build(BuildContext context) => Container(
    decoration: const BoxDecoration(
      color: PdColors.low,
      border: Border(bottom: BorderSide(color: PdColors.border)),
    ),
    padding: const EdgeInsets.only(top: PdSpace.s10, bottom: PdSpace.s4),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(PdSpace.s16, 0, PdSpace.s16, PdSpace.s8),
          child: Text(label.toUpperCase(), style: PdText.label),
        ),
        PdChipRow(
          wrap: true,
          padding: const EdgeInsets.fromLTRB(PdSpace.s16, 0, PdSpace.s16, PdSpace.s8),
          children: [
            for (final c in chips) PdChip(c.label, dot: c.dot, selected: c.selected, onTap: c.onTap),
          ],
        ),
      ],
    ),
  );
}

// ------------------------------------------------------------------ swipe

/// Swipe left / right over [child] (the transcript) to go to the next /
/// previous open session (mockup P4: "Swipe kiri/kanan di chat tetap bisa
/// untuk pindah sesi"). A side with no session does nothing. Horizontal
/// scrollers inside (wide tables, code) keep their own drags.
class SessionSwipe extends StatefulWidget {
  const SessionSwipe({super.key, required this.child, this.onPrevious, this.onNext});

  final Widget child;

  /// Finger moves to the right.
  final VoidCallback? onPrevious;

  /// Finger moves to the left.
  final VoidCallback? onNext;

  /// A swipe: this far, or this fast.
  static const minDistance = 64.0;
  static const minVelocity = 600.0;

  @override
  State<SessionSwipe> createState() => _SessionSwipeState();
}

class _SessionSwipeState extends State<SessionSwipe> {
  double _dx = 0;

  void _end(DragEndDetails d) {
    final v = d.primaryVelocity ?? 0;
    final left = _dx <= -SessionSwipe.minDistance || v <= -SessionSwipe.minVelocity;
    final right = _dx >= SessionSwipe.minDistance || v >= SessionSwipe.minVelocity;
    _dx = 0;
    if (left && !right) {
      widget.onNext?.call();
    } else if (right && !left) {
      widget.onPrevious?.call();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (widget.onPrevious == null && widget.onNext == null) return widget.child;
    return GestureDetector(
      behavior: HitTestBehavior.translucent,
      onHorizontalDragStart: (_) => _dx = 0,
      onHorizontalDragUpdate: (d) => _dx += d.primaryDelta ?? 0,
      onHorizontalDragEnd: _end,
      onHorizontalDragCancel: () => _dx = 0,
      child: widget.child,
    );
  }
}

// -------------------------------------------------------------------- P5

/// What the P5 menu does.
enum SessionMenuAction { rename, meters, mute, stop, close }

SessionMenuAction? _actionOf(String sprite) => switch (sprite) {
  'edit' => SessionMenuAction.rename,
  'speed' => SessionMenuAction.meters,
  'mute' => SessionMenuAction.mute,
  'stop' => SessionMenuAction.stop,
  'close' => SessionMenuAction.close,
  _ => null,
};

/// Rename, Stop and Close change the session on the computer: a view-only
/// device does not get them (the companion would drop them).
bool sessionMenuWrites(SessionMenuAction a) =>
    a == SessionMenuAction.rename || a == SessionMenuAction.stop || a == SessionMenuAction.close;

/// The P5 menu items (texts and order of the mockup). [muted] turns "Mute
/// alerts" into "Unmute alerts". [viewOnly] leaves out the write items (and
/// the divider when nothing is left after it).
List<PdMenuEntry> sessionMenuEntries({
  required bool viewOnly,
  required bool muted,
  required ValueChanged<SessionMenuAction> onSelect,
}) {
  final out = <PdMenuEntry>[];
  var divider = false;
  for (final e in Mock.sessionMenu) {
    if (e == null) {
      divider = true;
      continue;
    }
    final a = _actionOf(e.$2);
    if (a == null || (viewOnly && sessionMenuWrites(a))) continue;
    if (divider && out.isNotEmpty) out.add(const PdMenuEntry.divider());
    divider = false;
    out.add(
      PdMenuEntry.item(
        icon: PdIcons.byId[e.$2],
        label: a == SessionMenuAction.mute && muted ? SessionTexts.unmuteAlerts : e.$1,
        danger: e.$3,
        onTap: () => onSelect(a),
      ),
    );
  }
  return out;
}

double _dialogWidth(BuildContext context) =>
    (MediaQuery.sizeOf(context).width - 2 * PdSpace.s24).clamp(0, PdSize.dialogWidth).toDouble();

/// Asks for a new name (prefilled with [current]). The cleaned name, '' for
/// "back to the automatic name", or null when cancelled.
Future<String?> showRenameSession(BuildContext context, {required String current}) async {
  final name = await showPdDialog<String>(context, (ctx) => _RenameDialog(current: current, width: _dialogWidth(ctx)));
  return name == null ? null : cleanSessionName(name);
}

class _RenameDialog extends StatefulWidget {
  const _RenameDialog({required this.current, required this.width});

  final String current;
  final double width;

  @override
  State<_RenameDialog> createState() => _RenameDialogState();
}

class _RenameDialogState extends State<_RenameDialog> {
  late final _ctl = TextEditingController(text: widget.current)
    ..selection = TextSelection(baseOffset: 0, extentOffset: widget.current.length);

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PdDialog(
    title: SessionTexts.renameTitle,
    width: widget.width,
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: PdSpace.s24),
        child: TextField(
          controller: _ctl,
          autofocus: true,
          style: PdText.body,
          cursorColor: PdColors.primary,
          inputFormatters: [
            LengthLimitingTextInputFormatter(maxSessionName),
            FilteringTextInputFormatter.singleLineFormatter,
          ],
          decoration: InputDecoration(
            isDense: true,
            hintText: SessionTexts.renameHint,
            hintStyle: PdText.body.copyWith(color: PdColors.faint),
            enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: PdColors.outline)),
            focusedBorder: const UnderlineInputBorder(borderSide: BorderSide(color: PdColors.primary)),
          ),
          onSubmitted: (v) => Navigator.of(context).pop(v),
        ),
      ),
      PdFullButtons(
        row: true,
        children: [
          PdButton(
            SessionTexts.cancel,
            size: PdButtonSize.large,
            expand: true,
            onPressed: () => Navigator.of(context).pop(),
          ),
          PdButton.fill(
            SessionTexts.renameConfirm,
            size: PdButtonSize.large,
            expand: true,
            onPressed: () => Navigator.of(context).pop(_ctl.text),
          ),
        ],
      ),
    ],
  );
}

/// `Close "<name>"? The process will be killed.` True = close it.
Future<bool> confirmCloseSession(BuildContext context, {required String name}) async {
  final ok = await showPdConfirm<bool>(
    context,
    title: SessionTexts.closeTitle(name),
    message: SessionTexts.closeMessage,
    width: _dialogWidth(context),
    actions: const [
      PdDialogAction(SessionTexts.cancel, false),
      PdDialogAction(SessionTexts.closeConfirm, true, danger: true),
    ],
  );
  return ok == true;
}
