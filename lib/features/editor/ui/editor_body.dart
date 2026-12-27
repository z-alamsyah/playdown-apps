// The editor area of one open file, shared by the phone (P8) and the tablet
// (T3b file tab): find / go-to-line bars, then the code (read view or edit
// field), the Markdown preview, the Changes diff, "Compare first", or the
// picture; the Annotate send bar and the short messages float over it.
//
// Which view shows the code:
//  - preview: a Markdown file with Preview on (opens so when "Open Markdown
//    as preview" is on);
//  - Changes on: the diff against git HEAD; after "Compare first": the
//    computer's text against the edits;
//  - the edit field (re_editor): phone ✎ mode, tablet Edit with Annotate
//    off (never on a view-only device);
//  - otherwise the read view (EditorCodeView, the mockup's code look): a tap
//    adds a note in Annotate mode, else highlights the line.
//
// Owner: W4-C (editor).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/theme/tokens.dart';
import '../../../data/models.dart' show CodeToken;
import '../../../ui/chat/chat.dart' show MarkdownView, MdStyle;
import '../../../ui/chrome/chrome.dart';
import '../../computers/ui/providers.dart' show arrivingComputerProvider, computerActionsProvider, offlineComputerProvider;
import '../data/doc_store.dart';
import '../data/editor_link.dart';
import '../data/editor_prefs.dart';
import '../data/editor_session.dart';
import '../data/editor_texts.dart';
import '../data/file_kind.dart';
import '../data/find.dart';
import '../data/highlight.dart';
import '../data/line_diff.dart';
import '../data/notes.dart';
import '../data/open_files.dart';
import 'code_view.dart';
import 'diff_view.dart';
import 'dialogs.dart';
import 'edit_field.dart';
import 'editor_actions.dart';
import 'find_bar.dart';
import 'image_view.dart';
import 'send_bar.dart';

enum EditorLayout { phone, tablet }

class EditorBody extends ConsumerStatefulWidget {
  const EditorBody({
    super.key,
    required this.computer,
    required this.root,
    required this.path,
    required this.layout,
    this.initialLine,
  });

  final String computer;

  /// The folder the file belongs to (relative paths, git HEAD, sessions).
  final String root;
  final String path;
  final EditorLayout layout;


  /// Line (from 1) shown and marked once the file is open (search results,
  /// `&line=` on the edit route).
  final int? initialLine;

  @override
  ConsumerState<EditorBody> createState() => _EditorBodyState();
}

class _EditorBodyState extends ConsumerState<EditorBody> {
  final _codeKey = GlobalKey<EditorCodeViewState>();
  final _fieldKey = GlobalKey<EditorTextFieldState>();
  late EditorDocs _docs;
  StreamSubscription<(String?, String)>? _msgs;
  StreamSubscription<int>? _reveals;
  bool _askingConflict = false;
  int? _pendingReveal;

  // Caches: recomputed only when their inputs change.
  String? _tokText;
  List<List<CodeToken>> _tokens = const [];
  String? _mText;
  String? _mQuery;
  List<FindMatch> _matches = const [];
  String? _gHead;
  String? _gText;
  Map<int, GutterMark> _gutter = const {};
  Timer? _gTimer;

  DocKey get _key => DocKey(widget.computer, widget.path);
  bool get _image => isImageFile(widget.path);
  bool get _phone => widget.layout == EditorLayout.phone;

  @override
  void initState() {
    super.initState();
    _attach();
  }

  @override
  void didUpdateWidget(EditorBody old) {
    super.didUpdateWidget(old);
    if (old.computer != widget.computer || old.path != widget.path || old.root != widget.root) {
      _detach(old.path);
      _tokText = _mText = _gText = _gHead = null;
      _attach();
    }
  }

  void _attach() {
    _docs = ref.read(editorDocsProvider(widget.computer));
    if (!_image) {
      _docs.open(widget.path, root: widget.root);
      _docs.retain(widget.path);
    }
    _msgs = _docs.messages.listen((m) {
      if (m.$1 == null || m.$1 == widget.path) _flash(m.$2);
    });
    final session = ref.read(editorSessionProvider(_key));
    _reveals = session.reveals.listen(_reveal);
    final line = widget.initialLine;
    if (line != null && line > 0) {
      // Providers may not change while the tree builds.
      scheduleMicrotask(() {
        if (mounted) session.reveal(line);
      });
    }
  }

  void _detach(String path) {
    unawaited(_msgs?.cancel());
    unawaited(_reveals?.cancel());
    if (!_image) _docs.release(path);
  }

  @override
  void dispose() {
    _gTimer?.cancel();
    _detach(widget.path);
    super.dispose();
  }

  void _flash(String m) {
    if (mounted) ref.read(editorFlashProvider(_key).notifier).show(m);
  }

  EditorActions get _actions => EditorActions(ref, _key, root: widget.root);

  // -------------------------------------------------------------- reveal

  void _reveal(int line) {
    final session = ref.read(editorSessionProvider(_key));
    final settings = ref.read(editorSettingsProvider);
    if (session.preview(byDefault: settings.markdownPreview)) {
      // The rendered Markdown has no lines: show the source there.
      session.setPreview(false);
    }
    if (session.changes) session.toggleChanges();
    _pendingReveal = line;
    WidgetsBinding.instance.addPostFrameCallback((_) => _applyReveal());
  }

  void _applyReveal() {
    final line = _pendingReveal;
    if (line == null || !mounted) return;
    final code = _codeKey.currentState;
    final field = _fieldKey.currentState;
    if (code != null) {
      code.revealIndex(line - 1);
    } else if (field != null) {
      field.goToLine(line);
    } else {
      return; // not built yet (loading): tried again after the next build
    }
    _pendingReveal = null;
  }

  // -------------------------------------------------------------- caches

  List<List<CodeToken>> _tokensOf(String text) {
    if (!identical(text, _tokText)) {
      _tokText = text;
      _tokens = highlightLines(text, languageOf(widget.path));
    }
    return _tokens;
  }

  List<FindMatch> _matchesOf(String text, String query) {
    if (!identical(text, _mText) || query != _mQuery) {
      _mText = text;
      _mQuery = query;
      _matches = findMatches(text, query);
    }
    return _matches;
  }

  /// Git marks; while typing they follow 300 ms after the text (like the
  /// desktop's gutter).
  Map<int, GutterMark> _gutterOf(String? head, String text) {
    if (head == null) return const {};
    if (_gText == null || head != _gHead) {
      _gHead = head;
      _gText = text;
      _gutter = gutterMarks(head, text);
    } else if (!identical(text, _gText)) {
      _gTimer?.cancel();
      _gTimer = Timer(const Duration(milliseconds: 300), () {
        if (!mounted) return;
        final d = _docs[widget.path];
        if (d == null) return;
        setState(() {
          _gText = d.content;
          _gutter = gutterMarks(head, d.content);
        });
      });
    }
    return _gutter;
  }

  // --------------------------------------------------------------- notes

  Future<void> _addNote(EditorDocument d, int index) async {
    final lines = d.content.split('\n');
    final quote = index < lines.length ? lines[index] : '';
    final r = await showNoteDialog(context, label: EditorTexts.noteLabel(index + 1), quote: quote);
    if (r is NoteText) {
      await ref.read(notesStoreProvider).add(widget.computer, widget.path, line: index, quote: quote, text: r.text);
    }
  }

  Future<void> _editNote(EditorNote n) async {
    final r = await showNoteDialog(context, label: n.label, quote: n.quote, initial: n.text);
    final store = ref.read(notesStoreProvider);
    switch (r) {
      case NoteText(:final text):
        await store.update(widget.computer, widget.path, n.id, text);
      case NoteDeleted():
        await store.remove(widget.computer, widget.path, n.id);
      case null:
        break;
    }
  }

  // ---------------------------------------------------------------- find

  void _step(EditorSession s, List<FindMatch> ms, int by) {
    if (ms.isEmpty) return;
    final i = (s.matchIndex + by) % ms.length;
    s.setMatch(i < 0 ? i + ms.length : i);
    _codeKey.currentState?.revealIndex(ms[s.matchIndex].line);
  }

  void _replace(EditorSession s, EditorDocument d, List<FindMatch> ms) {
    if (ms.isEmpty) return;
    final i = s.matchIndex.clamp(0, ms.length - 1);
    _docs.replaceContent(widget.path, replaceMatch(d.content, ms[i], s.replacement));
  }

  void _replaceAll(EditorSession s, EditorDocument d) {
    final (text, n) = replaceAllMatches(d.content, s.query, s.replacement);
    if (n == 0) return;
    _docs.replaceContent(widget.path, text);
    s.setMatch(0);
  }

  // --------------------------------------------------------------- build

  @override
  Widget build(BuildContext context) {
    final docs = ref.watch(editorDocsProvider(widget.computer));
    final session = ref.watch(editorSessionProvider(_key));
    final settings = ref.watch(editorSettingsProvider);
    final notes = ref.watch(notesStoreProvider);
    // Offline: to look at (edits not saved yet stay, and go on once it is back).
    final viewOnly = ref.watch(editorReadOnlyProvider(widget.computer));
    final offline = ref.watch(offlineComputerProvider(widget.computer));
    final arriving = ref.watch(arrivingComputerProvider(widget.computer));
    final flash = ref.watch(editorFlashProvider(_key));
    return ListenableBuilder(
      listenable: Listenable.merge([docs, session, notes]),
      builder: (context, _) => Stack(
        children: [
          Positioned.fill(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (offline != null)
                  PdOfflineBar(
                    offline.line(shown: 'Last updated', at: docs[widget.path]?.keptAt),
                    onReconnect: () => ref.read(computerActionsProvider).retry(widget.computer),
                    busy: arriving,
                  ),
                Expanded(
                  child: PdFetchLine(
                    offline == null && arriving && docs[widget.path] != null,
                    child: _content(context, docs, session, settings, notes, viewOnly),
                  ),
                ),
              ],
            ),
          ),
          if (flash != null)
            Positioned(
              left: 24,
              right: 24,
              bottom: 24 + (session.annotate && notes.count(widget.computer) > 0 ? editorSendBarHeight + 14 : 0),
              child: Center(child: _FlashPill(text: flash)),
            ),
        ],
      ),
    );
  }

  Widget _content(BuildContext context, EditorDocs docs, EditorSession session, EditorSettings settings, NotesStore notes,
      bool viewOnly) {
    if (_image) return EditorImageView(docKey: _key);
    final d = docs[widget.path];
    if (d == null || d.state == DocState.loading) {
      return Center(child: Text(EditorTexts.loading, style: PdText.small));
    }
    if (d.state == DocState.failed) {
      return EditorMessage(
        text: d.error ?? '',
        action: EditorTexts.tryAgain,
        onAction: () => docs.retry(widget.path),
        // Too large, or not text: it can still be had.
        onDownload: d.error == EditorTexts.gone ? null : _actions.download,
      );
    }
    if (d.conflictPending && !_askingConflict) {
      _askingConflict = true;
      WidgetsBinding.instance.addPostFrameCallback((_) async {
        if (mounted) await _actions.resolveConflict(context);
        _askingConflict = false;
      });
    }
    if (_pendingReveal != null) WidgetsBinding.instance.addPostFrameCallback((_) => _applyReveal());

    final previewOn = session.preview(byDefault: settings.markdownPreview);
    final annotating = session.annotate && !viewOnly;
    final fileNotes = annotating ? notes.listFor(widget.computer, widget.path) : const <EditorNote>[];
    final showSendBar = annotating && notes.count(widget.computer) > 0;
    final bottom = showSendBar ? 80.0 : 0.0;
    final ms = session.find && !previewOn ? _matchesOf(d.content, session.query) : const <FindMatch>[];
    final cur = ms.isEmpty ? -1 : session.matchIndex.clamp(0, ms.length - 1);

    Widget main;
    if (d.theirs != null) {
      main = EditorDiffView(
        oldText: d.theirs!,
        newText: d.content,
        emptyText: EditorTexts.noChanges,
        fontSize: settings.textSize,
        bottomPadding: bottom,
        header: _StripHeader(
          text: '${EditorTexts.onComputer} → ${EditorTexts.yours}',
          onClose: () => docs.endCompare(widget.path),
        ),
      );
    } else if (session.changes) {
      main = !d.headLoaded
          ? Center(child: Text(EditorTexts.loading, style: PdText.small))
          : d.head == null
          ? EditorMessage(text: EditorTexts.notInGit)
          : EditorDiffView(
              oldText: d.head!,
              newText: d.content,
              emptyText: EditorTexts.noChanges,
              fontSize: settings.textSize,
              bottomPadding: bottom,
            );
    } else if (previewOn) {
      main = SingleChildScrollView(
        padding: EdgeInsets.only(bottom: bottom),
        child: Align(
          alignment: Alignment.topLeft,
          child: MarkdownView(d.content, style: MdStyle.preview, padding: MarkdownView.previewPadding),
        ),
      );
    } else {
      final gutter = _gutterOf(d.head, d.content);
      final useField = !viewOnly && (_phone ? session.editing : !session.annotate);
      if (useField) {
        main = EditorTextField(
          key: _fieldKey,
          docs: docs,
          doc: d,
          settings: settings,
          language: languageOf(widget.path),
          gutter: gutter,
          match: cur < 0 ? null : ms[cur],
          onTopLine: session.setTopLine,
          // Edit ⇄ Annotate swaps the field and the read view: the new one
          // opens at the line the old one had at the top (W4-DEV-5). A
          // pending reveal places the view itself.
          initialTopLine: _pendingReveal == null ? session.topLine : 1,
          bottomPadding: bottom,
        );
      } else {
        final lines = buildEdLines(
          tokens: _tokensOf(d.content),
          gutter: gutter,
          matches: ms,
          currentMatch: cur,
          notes: fileNotes,
          highlightLine: session.highlightLine,
        );
        main = EditorCodeView(
          key: _codeKey,
          lines: lines,
          fontSize: settings.textSize,
          lineNumbers: settings.lineNumbers,
          wrap: settings.wrap,
          snapRows: _phone,
          bottomPadding: bottom,
          onTopLine: session.setTopLine,
          initialTopLine: _pendingReveal == null ? session.topLine : 1,
          onLineTap: (i) {
            if (annotating) {
              unawaited(_addNote(d, i));
            } else {
              session.reveal(i + 1);
            }
          },
          onNoteTap: (i) {
            final n = lines[i].notes;
            if (n.isNotEmpty) unawaited(_editNote(n.first));
          },
        );
      }
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (session.find && !previewOn)
          // Fixed 220 px fields: a narrow panel scrolls the bar sideways.
          LayoutBuilder(
            builder: (context, c) => SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: ConstrainedBox(
                constraints: BoxConstraints(minWidth: c.maxWidth),
                child: EditorFindBar(
                  query: session.query,
                  replacement: session.replacement,
                  matchLabel: EditorTexts.matchLabel(cur < 0 ? 0 : cur, ms.length),
                  onQuery: (q) {
                    session.setQuery(q);
                    final found = _matchesOf(d.content, q);
                    if (found.isNotEmpty) {
                      final first = firstMatchFrom(found, session.topLine - 1);
                      session.setMatch(first);
                      _codeKey.currentState?.revealIndex(found[first].line);
                    }
                  },
                  onReplacement: session.setReplacement,
                  onPrev: () => _step(session, ms, -1),
                  onNext: () => _step(session, ms, 1),
                  onReplace: () => _replace(session, d, ms),
                  onReplaceAll: () => _replaceAll(session, d),
                  canReplace: !viewOnly,
                ),
              ),
            ),
          ),
        if (session.goToLine && !previewOn)
          EditorGoToLineBar(
            lineCount: '\n'.allMatches(d.content).length + 1,
            onGo: (n) => session.reveal(n),
          ),
        Expanded(
          child: Stack(
            children: [
              Positioned.fill(child: main),
              if (showSendBar)
                Positioned(
                  left: 14,
                  right: 14,
                  bottom: 14,
                  child: EditorSendBar(folder: EditorFolder(widget.computer, widget.root), onMessage: _flash),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

/// A strip above Compare first: what is compared, and ✕.
class _StripHeader extends StatelessWidget {
  const _StripHeader({required this.text, required this.onClose});
  final String text;
  final VoidCallback onClose;

  @override
  Widget build(BuildContext context) => Container(
    height: 40,
    padding: const EdgeInsets.only(left: PdSpace.s12),
    decoration: const BoxDecoration(color: PdColors.low, border: Border(bottom: BorderSide(color: PdColors.border))),
    child: Row(
      children: [
        Expanded(child: Text(text, style: PdText.crumbs, maxLines: 1, overflow: TextOverflow.ellipsis)),
        PdIconButton(Icons.close, tooltip: EditorTexts.close, onPressed: onClose),
      ],
    ),
  );
}

class _FlashPill extends StatelessWidget {
  const _FlashPill({required this.text});
  final String text;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: PdSpace.s16, vertical: PdSpace.s10),
    decoration: BoxDecoration(
      color: PdColors.high,
      borderRadius: BorderRadius.circular(PdRadius.r16),
      border: Border.all(color: PdColors.border),
    ),
    child: Text(text, textAlign: TextAlign.center, style: PdText.body.copyWith(fontSize: PdFontSize.s13_5)),
  );
}
