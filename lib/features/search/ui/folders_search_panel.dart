// The Search panel over several folders (Desk: "On desk" and "All"): the
// panel's header, switch and field, then what was found, under each folder.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';
import '../data/content_search.dart' show SearchTimer;
import '../data/folders_search.dart';
import '../data/search_models.dart';
import '../data/search_source.dart';
import '../search_texts.dart';
import 'search_panel.dart' show SearchPanelMode;
import 'search_rows.dart';

/// A folder to search, as its results are headed.
@immutable
class SearchFolder {
  const SearchFolder({
    required this.computer,
    required this.root,
    required this.name,
    required this.computerName,
    required this.color,
  });

  final String computer;
  final String root;
  final String name;
  final String computerName;

  /// Its computer's.
  final Color color;

  SearchScope get scope => (computer: computer, root: root);
}

class FoldersSearchPanel extends ConsumerStatefulWidget {
  const FoldersSearchPanel({
    super.key,
    required this.folders,
    required this.onOpen,
    required this.text,
    required this.mode,
    required this.onMode,
    this.noFolders = '',
    this.timer,
  });

  final List<SearchFolder> folders;
  final void Function(SearchFolder folder, SearchTarget target) onOpen;

  /// The field's text and the switch, kept by the caller.
  final TextEditingController text;
  final SearchPanelMode mode;
  final ValueChanged<SearchPanelMode> onMode;

  /// Instead of results when there is no folder.
  final String noFolders;
  final SearchTimer? timer;

  @override
  ConsumerState<FoldersSearchPanel> createState() => _FoldersSearchPanelState();
}

class _FoldersSearchPanelState extends ConsumerState<FoldersSearchPanel> {
  /// Rows of a folder before "Show all".
  static const _few = 12;

  late final _search = FoldersSearch(source: ref.read(searchSourceProvider), timer: widget.timer);
  final _all = <SearchScope>{};

  @override
  void initState() {
    super.initState();
    widget.text.addListener(_look);
    _look();
    _search.addListener(_changed);
  }

  @override
  void didUpdateWidget(FoldersSearchPanel old) {
    super.didUpdateWidget(old);
    if (old.text != widget.text) {
      old.text.removeListener(_look);
      widget.text.addListener(_look);
    }
    _search.removeListener(_changed); // a build follows anyway
    _look();
    _search.addListener(_changed);
  }

  @override
  void dispose() {
    widget.text.removeListener(_look);
    _search.dispose();
    super.dispose();
  }

  void _look() => _search.look(
    [for (final f in widget.folders) f.scope],
    widget.text.text,
    byName: widget.mode == SearchPanelMode.files,
  );

  void _changed() {
    if (mounted) setState(() {});
  }

  void _openName(SearchFolder f, IndexedFile x) => widget.onOpen(f, SearchTarget(path: x.path, rel: x.rel));
  void _openHit(SearchFolder f, SearchHit h) =>
      widget.onOpen(f, SearchTarget(path: h.path, rel: searchRelative(f.root, h.path), line: h.displayLine));

  void _submit() {
    for (final f in widget.folders) {
      final r = _search.found[f.scope];
      if (r == null) continue;
      if (r.names.isNotEmpty) return _openName(f, r.names.first);
      if (r.hits.isNotEmpty) return _openHit(f, r.hits.first);
    }
  }

  Widget _head(SearchFolder f, FolderFound r) {
    final n = r.names.length + r.hits.length;
    return Padding(
      key: ValueKey('folder:${f.computer}:${f.root}'),
      padding: const EdgeInsets.fromLTRB(PdSpace.s8, PdSpace.s12, PdSpace.s8, PdSpace.s4),
      child: Row(
        children: [
          Icon(PdIcons.folder, size: 15, color: f.color),
          const SizedBox(width: PdSpace.s6),
          Expanded(
            child: Text.rich(
              TextSpan(
                text: f.name,
                style: PdText.folderTab,
                children: [TextSpan(text: '  ${f.computerName}', style: PdText.folderTabSub.copyWith(color: f.color))],
              ),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          if (n > 0) Text(SearchTexts.count(n), style: PdText.small),
        ],
      ),
    );
  }

  List<Widget> _rows(SearchFolder f, FolderFound r) {
    if (r.error != null) {
      return [
        SearchNote(
          SearchTexts.searchFailed(r.error!),
          danger: true,
          compact: true,
          action: SearchTexts.tryAgain,
          onAction: _search.retry,
        ),
      ];
    }
    final q = _search.query;
    final rows = <Widget>[
      for (final x in r.names)
        QuickOpenRow(
          key: ValueKey('name:${f.computer}:${x.path}'),
          file: x,
          query: q,
          compact: true,
          onTap: () => _openName(f, x),
        ),
      for (final g in groupHits(f.root, r.hits)) ...[
        SearchGroupHeader(
          key: ValueKey('group:${f.computer}:${g.path}'),
          group: g,
          compact: true,
          onTap: () => widget.onOpen(f, SearchTarget(path: g.path, rel: g.rel)),
        ),
        for (final h in g.hits)
          SearchHitRow(
            key: ValueKey('hit:${f.computer}:${h.path}:${h.line}'),
            hit: h,
            query: q,
            compact: true,
            onTap: () => _openHit(f, h),
          ),
      ],
      if (r.hits.length >= maxSearchResults) const SearchNote(SearchTexts.capped, compact: true),
    ];
    final all = _all.contains(f.scope);
    if (rows.length <= _few + 3) return rows;
    return [
      ...all ? rows : rows.take(_few),
      SearchNote(
        '',
        compact: true,
        action: all ? SearchTexts.showLess : SearchTexts.showAll,
        onAction: () => setState(() => all ? _all.remove(f.scope) : _all.add(f.scope)),
      ),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final byName = widget.mode == SearchPanelMode.files;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const PdPanelHeader(SearchTexts.panelHeader),
        PdSegmented(
          key: const ValueKey('search-panel-mode'),
          small: true,
          margin: const EdgeInsets.fromLTRB(PdSpace.s10, 0, PdSpace.s10, PdSpace.s8),
          segments: const [PdSegment(SearchTexts.findFile), PdSegment(SearchTexts.modeInFiles)],
          selected: widget.mode.index,
          onChanged: (i) => widget.onMode(SearchPanelMode.values[i]),
        ),
        SearchBox(
          controller: widget.text,
          autofocus: true,
          compact: true,
          placeholder: byName ? SearchTexts.searchByName : SearchTexts.searchInFiles,
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: PdSpace.s6),
        Expanded(
          child: ListView(
            key: const ValueKey('search-results'),
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            padding: const EdgeInsets.fromLTRB(PdSpace.s6, 0, PdSpace.s6, PdSpace.s8),
            children: [
              if (widget.folders.isEmpty) SearchNote(widget.noFolders, compact: true),
              if (_search.searching)
                SearchNote(SearchTexts.searchingFolders(_search.done, widget.folders.length), compact: true),
              if (_search.empty && widget.folders.isNotEmpty)
                SearchNote(byName ? SearchTexts.noFilesMatch : SearchTexts.noResults, compact: true),
              for (final f in widget.folders)
                if (_search.found[f.scope] case final r? when !r.nothing) ...[_head(f, r), ..._rows(f, r)],
            ],
          ),
        ),
      ],
    );
  }
}
