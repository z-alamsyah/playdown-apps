// The search body every entry point uses (FILE-4): a field and the results
// for one project folder on one computer.
//
// Modes:
// - [SearchMode.names]: quick open — fuzzy over the folder's file list
//   (`list_dir_tree`), the first 100 files while the field is empty (Tauri
//   QuickOpen). Tablet panel "Find file", tablet "+" → Open file.
// - [SearchMode.contents]: search in files — `search_in_files` 200 ms after
//   typing stops, older answers dropped, hits grouped per file, a tap opens
//   the file at the line (Tauri GlobalSearch). P7 Search, tablet panel
//   "Search in files".
// - [SearchMode.all]: both, as two sections "Files" and "In files" (P7c 🔍
//   "mencari nama file dan isinya").
//
// Enter opens the first result. The file list is re-read 150 ms after an
// `fs_change` under the folder ([searchIndexProvider]).
//
// Owner: W4-D (search).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';
import '../data/content_search.dart';
import '../data/fuzzy.dart';
import '../data/search_models.dart';
import '../data/search_source.dart';
import '../search_texts.dart';
import 'search_rows.dart';

enum SearchMode {
  names,
  contents,
  all;

  bool get hasNames => this != SearchMode.contents;
  bool get hasContents => this != SearchMode.names;

  String get placeholder => switch (this) {
    SearchMode.names => SearchTexts.searchByName,
    SearchMode.contents => SearchTexts.searchInFiles,
    SearchMode.all => SearchTexts.searchNamesAndContents,
  };
}

class SearchView extends ConsumerStatefulWidget {
  const SearchView({
    super.key,
    required this.computerId,
    required this.root,
    required this.mode,
    required this.onOpen,
    this.compact = false,
    this.autofocus = true,
    this.controller,
    this.initialQuery,
    this.namesPreview = 5,
    this.debounce = const Duration(milliseconds: 200),
    this.timer,
    this.bottomPadding = 0,
  });

  final String computerId;

  /// The project folder (absolute path on the computer).
  final String root;
  final SearchMode mode;

  /// A result was tapped (or Enter on the first one).
  final SearchOpen onOpen;

  /// Tablet panel density.
  final bool compact;
  final bool autofocus;

  /// Shares the text across mode switches (tablet panel). Owned by the
  /// caller when given.
  final TextEditingController? controller;
  final String? initialQuery;

  /// [SearchMode.all]: name matches shown before "Show all".
  final int namesPreview;

  /// Search-in-files debounce (Tauri: 200 ms).
  final Duration debounce;

  /// Timer for the debounce (tests).
  final SearchTimer? timer;

  /// Extra space under the last result (gesture bar on the phone).
  final double bottomPadding;

  @override
  ConsumerState<SearchView> createState() => _SearchViewState();
}

class _SearchViewState extends ConsumerState<SearchView> {
  late TextEditingController _text;
  bool _ownText = false;
  final _focus = FocusNode();
  late ContentSearchController _content;
  bool _allNames = false;
  bool _quiet = false;

  // Memo of the last ranking (60 000 files are not re-ranked on every build).
  FileIndex? _rankedIndex;
  String? _rankedQuery;
  List<IndexedFile> _ranked = const [];

  SearchScope get _scope => (computer: widget.computerId, root: widget.root);

  @override
  void initState() {
    super.initState();
    _attachText();
    _content = _newContent();
    _quietly(() {
      if (widget.mode.hasContents) _content.setQuery(_text.text);
    });
  }

  /// Runs [fn] without setState from the listeners (initState /
  /// didUpdateWidget: a build follows anyway).
  void _quietly(void Function() fn) {
    _quiet = true;
    try {
      fn();
    } finally {
      _quiet = false;
    }
  }

  void _attachText() {
    final given = widget.controller;
    _ownText = given == null;
    _text = given ?? TextEditingController(text: widget.initialQuery ?? '');
    if (given != null && widget.initialQuery != null && given.text.isEmpty) given.text = widget.initialQuery!;
    _text.addListener(_onText);
  }

  ContentSearchController _newContent() => ContentSearchController(
    source: ref.read(searchSourceProvider),
    computer: widget.computerId,
    root: widget.root,
    debounce: widget.debounce,
    timer: widget.timer,
  )..addListener(_onContent);

  @override
  void didUpdateWidget(SearchView old) {
    super.didUpdateWidget(old);
    if (old.controller != widget.controller) {
      _text.removeListener(_onText);
      if (_ownText) _text.dispose();
      _attachText();
    }
    if (old.computerId != widget.computerId || old.root != widget.root) {
      _content
        ..removeListener(_onContent)
        ..dispose();
      _content = _newContent();
      _rankedIndex = null;
    }
    _quietly(() {
      if (widget.mode.hasContents) _content.setQuery(_text.text);
    });
  }

  @override
  void dispose() {
    _text.removeListener(_onText);
    if (_ownText) _text.dispose();
    _focus.dispose();
    _content
      ..removeListener(_onContent)
      ..dispose();
    super.dispose();
  }

  void _onText() {
    if (widget.mode.hasContents) _content.setQuery(_text.text);
    if (mounted && !_quiet) setState(() {});
  }

  void _onContent() {
    if (mounted && !_quiet) setState(() {});
  }

  List<IndexedFile> _rank(FileIndex index, String q) {
    if (!identical(index, _rankedIndex) || q != _rankedQuery) {
      _rankedIndex = index;
      _rankedQuery = q;
      _ranked = rankFiles(index.files, q);
    }
    return _ranked;
  }

  void _openFile(IndexedFile f) => widget.onOpen(SearchTarget(path: f.path, rel: f.rel));

  void _openHit(SearchHit h) =>
      widget.onOpen(SearchTarget(path: h.path, rel: searchRelative(widget.root, h.path), line: h.displayLine));

  /// Enter: the first result.
  void _submit(List<IndexedFile> names) {
    if (names.isNotEmpty && widget.mode.hasNames) {
      _openFile(names.first);
      return;
    }
    final s = _content.state;
    if (widget.mode.hasContents && s.resultsFor == s.query && s.hits.isNotEmpty) _openHit(s.hits.first);
  }

  EdgeInsets get _sectionPad => widget.compact
      ? const EdgeInsets.fromLTRB(PdSpace.s14, PdSpace.s10, PdSpace.s14, PdSpace.s4)
      : const EdgeInsets.fromLTRB(18, PdSpace.s14, 18, PdSpace.s8);

  @override
  Widget build(BuildContext context) {
    final mode = widget.mode;
    final compact = widget.compact;
    final q = _text.text.trim();
    final rows = <Widget>[];
    var names = const <IndexedFile>[];

    // ---------------------------------------------------------- names
    var namesShown = false;
    var namesPending = false;
    if (mode.hasNames && (mode == SearchMode.names || q.isNotEmpty)) {
      final index = ref.watch(searchIndexProvider(_scope));
      final value = index.value;
      if (value != null) names = _rank(value, q);
      if (index.hasError && value == null) {
        rows.add(SearchNote(
          SearchTexts.cantShowFolder(searchErrorText(index.error!)),
          danger: true,
          compact: compact,
          action: SearchTexts.tryAgain,
          onAction: () => ref.invalidate(searchIndexProvider(_scope)),
        ));
      } else if (value == null) {
        namesPending = true;
        rows.add(SearchNote(SearchTexts.loadingFiles, compact: compact));
      } else if (names.isEmpty) {
        if (mode == SearchMode.names) rows.add(SearchNote(SearchTexts.noFilesMatch, compact: compact));
      } else {
        namesShown = true;
        var shown = names;
        if (mode == SearchMode.all) {
          final more = names.length > widget.namesPreview;
          rows.add(PdSectionHeader(
            SearchTexts.sectionFiles,
            count: names.length,
            padding: _sectionPad,
            trailing: more ? (_allNames ? SearchTexts.showLess : SearchTexts.showAll) : null,
            onTrailingTap: () => setState(() => _allNames = !_allNames),
          ));
          if (!_allNames && more) shown = names.sublist(0, widget.namesPreview);
        }
        for (final f in shown) {
          rows.add(QuickOpenRow(
            key: ValueKey('name:${f.path}'),
            file: f,
            query: q,
            compact: compact,
            onTap: () => _openFile(f),
          ));
        }
      }
      if (value != null && value.truncated && (mode == SearchMode.names || namesShown)) {
        rows.add(SearchNote(SearchTexts.truncated, compact: compact));
      }
    }

    // ------------------------------------------------------- contents
    if (mode.hasContents && q.isNotEmpty) {
      final s = _content.state;
      final current = s.resultsFor == s.query;
      if (s.error != null && current) {
        rows.add(SearchNote(
          SearchTexts.searchFailed(s.error!),
          danger: true,
          compact: compact,
          action: SearchTexts.tryAgain,
          onAction: _content.retry,
        ));
      } else {
        if (s.searching) rows.add(SearchNote(SearchTexts.searching, compact: compact));
        final groups = s.groups(widget.root);
        if (groups.isNotEmpty) {
          if (mode == SearchMode.all) {
            rows.add(PdSectionHeader(SearchTexts.sectionInFiles, count: s.hits.length, padding: _sectionPad));
          }
          for (final g in groups) {
            rows.add(SearchGroupHeader(
              key: ValueKey('group:${g.path}'),
              group: g,
              compact: compact,
              onTap: () => widget.onOpen(SearchTarget(path: g.path, rel: g.rel)),
            ));
            for (final h in g.hits) {
              rows.add(SearchHitRow(
                key: ValueKey('hit:${h.path}:${h.line}'),
                hit: h,
                query: s.resultsFor,
                compact: compact,
                onTap: () => _openHit(h),
              ));
            }
          }
          if (s.capped) rows.add(SearchNote(SearchTexts.capped, compact: compact));
        } else if (s.empty && !namesShown && !namesPending) {
          rows.add(SearchNote(SearchTexts.noResults, compact: compact));
        }
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SearchBox(
          controller: _text,
          focusNode: _focus,
          autofocus: widget.autofocus,
          compact: compact,
          placeholder: mode.placeholder,
          onSubmitted: (_) => _submit(names),
        ),
        if (compact) const SizedBox(height: PdSpace.s6),
        Expanded(
          child: MediaQuery.removePadding(
            context: context,
            removeTop: true,
            removeBottom: true,
            child: ListView(
              key: const ValueKey('search-results'),
              keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
              padding: EdgeInsets.only(
                left: compact ? PdSpace.s6 : 0,
                right: compact ? PdSpace.s6 : 0,
                bottom: widget.bottomPadding + PdSpace.s8,
              ),
              children: rows,
            ),
          ),
        ),
      ],
    );
  }
}
