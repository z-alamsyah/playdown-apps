// Quick open (FILE-4): tablet tab strip "+" → "Open file", port of Tauri
// `QuickOpen.svelte` in the v5 `.dialog` (D-3): title "Open file", the
// `.search` field, the first 100 files (fuzzy as you type), Enter or a tap
// returns the file. Also usable on the phone (the dialog narrows to the
// screen).
//
// Owner: W4-D (search).

import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';
import '../data/search_models.dart';
import '../search_texts.dart';
import 'search_view.dart';

/// The dialog body (also for goldens: put it over a scrim).
class QuickOpenDialog extends StatelessWidget {
  const QuickOpenDialog({super.key, required this.computerId, required this.root, required this.onOpen, this.width});

  final String computerId;
  final String root;
  final SearchOpen onOpen;
  final double? width;

  @override
  Widget build(BuildContext context) {
    final size = MediaQuery.sizeOf(context);
    final w = width ?? math.min(520.0, size.width - 32);
    final h = math.max(200.0, math.min(420.0, size.height - MediaQuery.viewInsetsOf(context).bottom - 200));
    return PdDialog(
      title: SearchTexts.openFile,
      width: w,
      children: [
        const SizedBox(height: PdSpace.s10),
        SizedBox(
          height: h,
          child: SearchView(
            computerId: computerId,
            root: root,
            mode: SearchMode.names,
            onOpen: onOpen,
          ),
        ),
      ],
    );
  }
}

/// Shows [QuickOpenDialog]; the chosen file, or null when dismissed.
Future<SearchTarget?> showQuickOpen(BuildContext context, {required String computerId, required String root}) {
  return showPdDialog<SearchTarget>(
    context,
    (ctx) => QuickOpenDialog(
      computerId: computerId,
      root: root,
      onOpen: (t) => Navigator.of(ctx).pop(t),
    ),
  );
}
