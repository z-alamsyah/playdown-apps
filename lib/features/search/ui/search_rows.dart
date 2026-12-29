// Shared pieces of the search UI (FILE-4): the search field, result rows
// (file group header, match line with the hit highlighted, quick-open file
// row) and status notes. Two densities: phone (`compact: false`, `.search`
// field and `.flist .fr` sized rows) and the 230px tablet panel
// (`compact: true`, the panel's 36px field and `.tree` sized rows).
//
// The design draws no search screen (D-3): built from the v5 components and
// tokens — `.search`, `.flist .fr`, `.tree div`, `.code .fm` (the find-match
// colour marks the hit), `.small` notes.
//
// Owner: W4-D (search).

import 'package:material_ui/material_ui.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';
import '../data/search_models.dart';
import '../search_texts.dart';

TextStyle _mono(double size, {Color color = PdColors.text}) => PdText.code.copyWith(
  fontSize: size,
  color: color,
  height: pdMonoLineHeight,
);

/// Search field. Phone: the `.search` pill (48px, --high, 15px). Compact:
/// the tablet panel field (36px, --highest, 13.5px). A ✕ clears the text.
class SearchBox extends StatefulWidget {
  const SearchBox({
    super.key,
    required this.controller,
    required this.placeholder,
    this.focusNode,
    this.autofocus = false,
    this.compact = false,
    this.onSubmitted,
    this.margin,
  });

  final TextEditingController controller;
  final String placeholder;
  final FocusNode? focusNode;
  final bool autofocus;
  final bool compact;
  final ValueChanged<String>? onSubmitted;
  final EdgeInsetsGeometry? margin;

  @override
  State<SearchBox> createState() => _SearchBoxState();
}

class _SearchBoxState extends State<SearchBox> {
  @override
  void initState() {
    super.initState();
    widget.controller.addListener(_changed);
  }

  @override
  void didUpdateWidget(SearchBox old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      old.controller.removeListener(_changed);
      widget.controller.addListener(_changed);
    }
  }

  @override
  void dispose() {
    widget.controller.removeListener(_changed);
    super.dispose();
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final compact = widget.compact;
    final size = compact ? PdFontSize.s13_5 : PdFontSize.s15;
    final height = compact ? 36.0 : PdSize.search;
    final hasText = widget.controller.text.isNotEmpty;
    return Container(
      margin: widget.margin ??
          (compact
              ? const EdgeInsets.symmetric(horizontal: PdSpace.s10)
              : const EdgeInsets.fromLTRB(PdSpace.s16, PdSpace.s2, PdSpace.s16, PdSpace.s10)),
      height: height,
      padding: EdgeInsets.only(left: compact ? PdSpace.s12 : PdSpace.s16, right: PdSpace.s6),
      decoration: BoxDecoration(
        color: compact ? PdColors.highest : PdColors.high,
        borderRadius: BorderRadius.circular(height / 2),
      ),
      child: Row(
        children: [
          Icon(PdIcons.search, size: compact ? 17 : 20, color: PdColors.muted),
          SizedBox(width: compact ? PdSpace.s8 : PdSpace.s12),
          Expanded(
            child: TextField(
              key: const ValueKey('search-field'),
              controller: widget.controller,
              focusNode: widget.focusNode,
              autofocus: widget.autofocus,
              autocorrect: false,
              enableSuggestions: false,
              textInputAction: TextInputAction.search,
              onSubmitted: widget.onSubmitted,
              style: PdText.body.copyWith(fontSize: size, color: PdColors.text),
              cursorColor: PdColors.primary,
              decoration: InputDecoration.collapsed(
                hintText: widget.placeholder,
                hintStyle: PdText.body.copyWith(fontSize: size, color: compact ? PdColors.faint : PdColors.muted),
              ),
            ),
          ),
          if (hasText)
            Semantics(
              button: true,
              label: SearchTexts.clear,
              child: GestureDetector(
                key: const ValueKey('search-clear'),
                behavior: HitTestBehavior.opaque,
                onTap: () {
                  widget.controller.clear();
                  widget.focusNode?.requestFocus();
                },
                child: SizedBox(
                  width: compact ? 28 : 36,
                  height: height,
                  child: Center(child: PdCloseGlyph(size: compact ? 14 : 16, color: PdColors.muted)),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

/// [text] with the first case-insensitive [query] marked (`.code .fm`).
class SearchHighlight extends StatelessWidget {
  const SearchHighlight(this.text, {super.key, required this.query, required this.style, this.maxLines = 1});

  final String text;
  final String query;
  final TextStyle style;
  final int maxLines;

  @override
  Widget build(BuildContext context) {
    final (pre, hit, post) = highlightParts(text, query);
    return Text.rich(
      TextSpan(
        style: style,
        children: [
          TextSpan(text: pre),
          if (hit.isNotEmpty)
            TextSpan(
              text: hit,
              style: TextStyle(backgroundColor: PdColors.findMatchBg, color: PdColors.text),
            ),
          TextSpan(text: post),
        ],
      ),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      softWrap: maxLines > 1,
    );
  }
}

/// A file with matches: icon, name, folder (muted) and the match count.
class SearchGroupHeader extends StatelessWidget {
  const SearchGroupHeader({super.key, required this.group, this.compact = false, this.onTap});

  final SearchGroup group;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final count = Text(
      SearchTexts.count(group.hits.length),
      style: (compact ? PdText.small.copyWith(fontSize: PdFontSize.s11_5) : PdText.small).copyWith(
        fontWeight: FontWeight.w600,
      ),
    );
    if (compact) {
      return PdTap(
        onTap: onTap,
        radius: 15,
        child: Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: PdSpace.s8),
          child: Row(
            children: [
              const Icon(PdIcons.file, size: 16, color: PdColors.muted),
              const SizedBox(width: PdSpace.s8),
              Flexible(
                child: Text(
                  group.name,
                  style: PdText.tree.copyWith(fontSize: PdFontSize.s13, fontWeight: FontWeight.w500),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (group.dir.isNotEmpty) ...[
                const SizedBox(width: PdSpace.s6),
                Expanded(
                  child: Text(
                    group.dir,
                    style: PdText.small.copyWith(fontSize: PdFontSize.s11_5, color: PdColors.faint),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ] else
                const Spacer(),
              const SizedBox(width: PdSpace.s6),
              count,
            ],
          ),
        ),
      );
    }
    return PdTap(
      onTap: onTap,
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: PdSpace.s16),
        child: Row(
          children: [
            const Icon(PdIcons.file, size: 22, color: PdColors.muted),
            const SizedBox(width: PdSpace.s14),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    group.name,
                    style: PdText.row.copyWith(fontWeight: FontWeight.w500),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                  if (group.dir.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: PdSpace.s1),
                      child: Text(group.dir, style: PdText.small, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                ],
              ),
            ),
            const SizedBox(width: PdSpace.s14),
            count,
          ],
        ),
      ),
    );
  }
}

/// One matching line: the 1-based line number (mono, faint) and the line
/// with the hit marked.
class SearchHitRow extends StatelessWidget {
  const SearchHitRow({super.key, required this.hit, required this.query, this.compact = false, this.onTap});

  final SearchHit hit;
  final String query;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final size = compact ? PdFontSize.s12 : PdFontSize.s12_5;
    return PdTap(
      onTap: onTap,
      radius: compact ? 14 : 0,
      child: Padding(
        padding: compact
            ? const EdgeInsets.fromLTRB(PdSpace.s8, PdSpace.s5, PdSpace.s8, PdSpace.s5)
            : const EdgeInsets.fromLTRB(PdSpace.s16, PdSpace.s8, PdSpace.s16, PdSpace.s8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              // Phone: 16 + 30 + 6 = 52, so the line text starts where the
              // file name above starts (16 + 22 icon + 14). 30px holds four
              // digits of 12.5px mono.
              width: compact ? 32 : 30,
              child: Text(
                '${hit.displayLine}',
                textAlign: TextAlign.right,
                style: _mono(size, color: PdColors.faint),
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.visible,
              ),
            ),
            SizedBox(width: compact ? PdSpace.s8 : PdSpace.s6),
            Expanded(
              child: SearchHighlight(
                hit.text,
                query: query,
                style: _mono(size, color: PdColors.muted),
                maxLines: compact ? 1 : 2,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A file found by name: icon, name (query marked) and its folder.
class QuickOpenRow extends StatelessWidget {
  const QuickOpenRow({super.key, required this.file, this.query = '', this.compact = false, this.onTap});

  final IndexedFile file;
  final String query;
  final bool compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (compact) {
      return PdTap(
        onTap: onTap,
        radius: 19,
        child: Container(
          height: 38,
          padding: const EdgeInsets.symmetric(horizontal: PdSpace.s8),
          child: Row(
            children: [
              const Icon(PdIcons.file, size: 18, color: PdColors.muted),
              const SizedBox(width: PdSpace.s8),
              Expanded(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    SearchHighlight(file.name, query: query, style: PdText.tree.copyWith(fontSize: PdFontSize.s13_5)),
                    if (file.dir.isNotEmpty)
                      Text(
                        file.dir,
                        style: PdText.small.copyWith(fontSize: PdFontSize.s11, color: PdColors.faint),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      );
    }
    return PdTap(
      onTap: onTap,
      child: Container(
        height: PdSize.fileRow,
        padding: const EdgeInsets.symmetric(horizontal: PdSpace.s16),
        child: Row(
          children: [
            const Icon(PdIcons.file, size: 22, color: PdColors.muted),
            const SizedBox(width: PdSpace.s14),
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SearchHighlight(file.name, query: query, style: PdText.row),
                  if (file.dir.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: PdSpace.s1),
                      child: Text(file.dir, style: PdText.small, maxLines: 1, overflow: TextOverflow.ellipsis),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// A muted status line ("Searching…", "No results", "Showing first 500…"),
/// red for an error, with an optional --primary action ("Try again").
class SearchNote extends StatelessWidget {
  const SearchNote(this.text, {super.key, this.danger = false, this.action, this.onAction, this.compact = false});

  final String text;
  final bool danger;
  final String? action;
  final VoidCallback? onAction;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final style = PdText.small.copyWith(
      color: danger ? PdColors.danger : PdColors.muted,
      fontSize: compact ? PdFontSize.s11_5 : PdFontSize.s12,
    );
    return Padding(
      padding: compact
          ? const EdgeInsets.fromLTRB(PdSpace.s14, PdSpace.s6, PdSpace.s14, PdSpace.s6)
          : const EdgeInsets.fromLTRB(18, PdSpace.s10, 18, PdSpace.s8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(child: Text(text, style: style)),
          if (action != null) ...[
            const SizedBox(width: PdSpace.s12),
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: onAction,
              child: Text(action!, style: style.copyWith(color: PdColors.primary, fontWeight: FontWeight.w500)),
            ),
          ],
        ],
      ),
    );
  }
}
