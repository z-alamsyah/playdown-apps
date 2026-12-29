// The two panels of Space and Desk: side by side with a handle between them,
// and where a dragged tab may be dropped over their content.

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';
import 'resize_handle.dart';

/// Two panels; [fraction] = the first one's share of the width.
class PanePair extends StatelessWidget {
  const PanePair({
    super.key,
    required this.first,
    required this.second,
    required this.fraction,
    required this.onFraction,
  });

  final Widget first;
  final Widget second;
  final double fraction;
  final ValueChanged<double> onFraction;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, c) {
      final avail = c.maxWidth - PdSize.resizer;
      const minW = 200.0;
      final width = (avail * fraction).clamp(minW, (avail - minW).clamp(minW, avail));
      return Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(width: width, child: first),
          WsResizeHandle(onDrag: (dx) => onFraction(((width + dx) / avail).clamp(0.2, 0.8))),
          Expanded(child: second),
        ],
      );
    },
  );
}

/// Over a panel's content while a tab is dragged: all of it when [split],
/// else its right half (which splits it).
class PaneDropZone extends StatelessWidget {
  const PaneDropZone({super.key, required this.pane, required this.split, required this.onDrop});

  final int pane;
  final bool split;
  final VoidCallback onDrop;

  @override
  Widget build(BuildContext context) {
    final zone = DragTarget<PdTabDrag>(
      onAcceptWithDetails: (_) => onDrop(),
      builder: (context, over, _) => Container(
        key: ValueKey('tab-drop-$pane'),
        margin: const EdgeInsets.all(PdSpace.s8),
        alignment: Alignment.center,
        decoration: BoxDecoration(
          color: PdColors.sc.withValues(alpha: over.isEmpty ? .35 : .8),
          border: Border.all(color: PdColors.primary, width: over.isEmpty ? 1 : 2),
          borderRadius: BorderRadius.circular(PdRadius.r16),
        ),
        child: Text(split ? 'Move here' : 'Open on the right', style: PdText.body.copyWith(color: PdColors.onPc)),
      ),
    );
    return Positioned.fill(
      child: split
          ? zone
          : Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [const Spacer(), Expanded(child: zone)],
            ),
    );
  }
}
