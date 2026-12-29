// Tablet rail Search panel, live (FILE-4): drop-in for `SearchPanel` in
// `lib/screens/tablet_b/widgets/side_panels.dart`. Header "SEARCH" (`.side
// h6`), a small segmented switch "Find file" / "Search in files" (quick open
// and search in files, the Tauri tablet's two search buttons), the panel
// field (36px, --highest) and the results in tree-row density. The text
// stays when switching. A tap opens the file tab (at the line for a match)
// through [onOpen].
//
// Owner: W4-D (search).

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';
import '../data/content_search.dart';
import '../data/search_models.dart';
import '../search_texts.dart';
import 'search_view.dart';

enum SearchPanelMode { files, contents }

class LiveSearchPanel extends StatefulWidget {
  const LiveSearchPanel({
    super.key,
    required this.computerId,
    required this.root,
    required this.onOpen,
    this.initialMode = SearchPanelMode.contents,
    this.initialQuery,
    this.controller,
    this.onMode,
    this.autofocus = true,
    this.timer,
  });

  final String computerId;

  /// The folder of the workspace (absolute path on the computer).
  final String root;
  final SearchOpen onOpen;

  /// The Files panel's 🔍 opens this panel on [SearchPanelMode.files].
  final SearchPanelMode initialMode;

  /// The text the field opens with (the phone search page's text after a
  /// phone → tablet switch, W4-DEV-12).
  final String? initialQuery;

  /// The field's text when the caller keeps it (instead of [initialQuery]),
  /// and told when the switch is tapped.
  final TextEditingController? controller;
  final ValueChanged<SearchPanelMode>? onMode;
  final bool autofocus;

  /// Debounce timer (tests).
  final SearchTimer? timer;

  @override
  State<LiveSearchPanel> createState() => _LiveSearchPanelState();
}

class _LiveSearchPanelState extends State<LiveSearchPanel> {
  late SearchPanelMode _mode = widget.initialMode;
  late final _text = TextEditingController(text: widget.initialQuery ?? '');

  @override
  void didUpdateWidget(LiveSearchPanel old) {
    super.didUpdateWidget(old);
    if (old.initialMode != widget.initialMode) _mode = widget.initialMode;
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PdPanelHeader(SearchTexts.panelHeader),
        PdSegmented(
          key: const ValueKey('search-panel-mode'),
          small: true,
          margin: const EdgeInsets.fromLTRB(PdSpace.s10, 0, PdSpace.s10, PdSpace.s8),
          segments: const [PdSegment(SearchTexts.findFile), PdSegment(SearchTexts.modeInFiles)],
          selected: _mode.index,
          onChanged: (i) {
            setState(() => _mode = SearchPanelMode.values[i]);
            widget.onMode?.call(_mode);
          },
        ),
        Expanded(
          child: SearchView(
            // One view per folder: switching folders starts fresh.
            key: ValueKey('search:${widget.computerId}:${widget.root}'),
            computerId: widget.computerId,
            root: widget.root,
            mode: _mode == SearchPanelMode.files ? SearchMode.names : SearchMode.contents,
            onOpen: widget.onOpen,
            compact: true,
            autofocus: widget.autofocus,
            controller: widget.controller ?? _text,
            timer: widget.timer,
          ),
        ),
      ],
    );
  }
}
