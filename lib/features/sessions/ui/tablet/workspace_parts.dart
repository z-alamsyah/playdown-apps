// Small pieces of the live folder workspace (T3) the design does not draw
// (D-3, Tauri Dock / Workspace texts): the empty folder, the terminal tab
// before the terminal view exists (wave 3), and side panels whose content
// comes in later waves.
//
// Owner: W2-D (tablet home + workspace frame).

import 'package:material_ui/material_ui.dart';

import '../../../../app/icons.dart';
import '../../../../app/theme/tokens.dart';
import '../../../../ui/chrome/chrome.dart';
import 'tablet_texts.dart';

/// No session tab open in this folder (Tauri Dock `t-empty`).
class TabletEmptyFolder extends StatelessWidget {
  const TabletEmptyFolder({
    super.key,
    required this.online,
    this.playdownClosed = false,
    this.computerName = '',
    this.onNewSession,
  });

  final bool online;

  /// Connected, but Playdown is not running there (S-C4).
  final bool playdownClosed;
  final String computerName;

  /// Null hides the button (view-only device, or offline).
  final VoidCallback? onNewSession;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 48,
            height: 48,
            decoration: const BoxDecoration(color: PdColors.highest, shape: BoxShape.circle),
            child: const Icon(PdIcons.term, size: 22, color: PdColors.muted),
          ),
          const SizedBox(height: PdSpace.s12),
          Text(
            playdownClosed
                ? TabletTexts.playdownClosed(computerName)
                : (online ? TabletTexts.noSessions : TabletTexts.waitingForComputer),
            style: PdText.body,
          ),
          if (online && !playdownClosed && onNewSession != null) ...[
            const SizedBox(height: PdSpace.s16),
            PdButton.tonal(TabletTexts.newSession, icon: PdIcons.plus, onPressed: onNewSession),
          ],
        ],
      ),
    );
  }
}

/// A terminal tab until the terminal view lands (wave 3).
class TabletTerminalSoon extends StatelessWidget {
  const TabletTerminalSoon({super.key, required this.name});

  final String name;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: PdColors.terminalBg,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(PdSpace.s24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(PdIcons.term, size: 28, color: PdColors.muted),
              const SizedBox(height: PdSpace.s10),
              Text(name, style: PdText.body.copyWith(fontWeight: FontWeight.w600)),
              const SizedBox(height: PdSpace.s4),
              Text(TabletTexts.terminalSoon, style: PdText.small, textAlign: TextAlign.center),
            ],
          ),
        ),
      ),
    );
  }
}

/// A side panel of a live folder whose content is not wired yet.
class TabletPanelSoon extends StatelessWidget {
  const TabletPanelSoon({super.key, required this.header});

  final String header;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PdPanelHeader(header.toUpperCase()),
        Padding(
          padding: const EdgeInsets.fromLTRB(14, PdSpace.s4, 10, 0),
          child: Text(TabletTexts.panelSoon, style: PdText.small),
        ),
      ],
    );
  }
}
