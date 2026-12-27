// Route glue for the files screens of a live folder (wave 4, integrator):
//
// - [FilesRootWatch] holds a watch on the folder root while a files screen
//   (P7c, P8, the search page, the tablet workspace) is on screen, so the
//   editor reloads a clean file changed on the computer, and the search
//   list follows new files, even when no browser is open. Watches are
//   shared per computer by the files repo (W4-A), so this costs nothing
//   when the browser already watches the same folder.
// - [LiveSearchRoute] is the phone search page (W4-D) whose taps open the
//   editor route (W4-C) at the hit's line. It keeps the typed text in its
//   location (`&q=`), so a phone → tablet switch opens the Search panel
//   with it (W4-DEV-12).
// - [liveFilesOverrides] (main.dart): the browser (W4-B) and search (W4-D)
//   run over the files repo (W4-A), one watcher and parser per computer;
//   P7c's 🔍 opens the search page; own renames / moves / deletes retarget
//   or close the editor's open file tabs and documents ([editorFollowsPath]).
//
// Owner: integrator.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:go_router/go_router.dart';

import '../features/editor/data/doc_store.dart' show editorDocsProvider, movedPath;
import '../features/editor/data/file_kind.dart' show pathInside;
import '../features/editor/data/open_files.dart' show EditorFolder, openFilesProvider;
import '../features/files/data/files_repo.dart' show FsWatch;
import '../features/files/data/providers.dart' show filesRepoProvider;
import '../features/files/ui/files_providers.dart'
    show
        FilesNav,
        FilesRoot,
        FilesRoutes,
        filesComputerNameProvider,
        filesNavProvider,
        filesPathChangedProvider,
        filesPortProvider;
import '../features/files/ui/repo_files_port.dart';
import '../features/offline_copy/data/copy_store.dart' show copyStoreProvider;
import '../features/search/data/files_repo_source.dart';
import '../features/search/search.dart';

/// The app's files wiring (main.dart's container; tests keep the units'
/// own defaults).
List<Override> liveFilesOverrides() => [
  filesPortProvider.overrideWith((ref, cid) => RepoFilesPort(ref.watch(filesRepoProvider(cid)))),
  searchSourceProvider.overrideWith((ref) => FilesRepoSearchSource(
        (c) => ref.read(filesRepoProvider(c)),
        copied: (c, root) async => ref.read(copyStoreProvider)?.pathsUnder(c, root),
        searchCopy: (c, root, q) async {
          final hits = await ref.read(copyStoreProvider)?.search(c, root, q);
          return hits == null ? null : [for (final h in hits) SearchHit(path: h.path, line: h.line, text: h.text)];
        },
      )),
  filesNavProvider.overrideWithValue(FilesNav(
    search: (context, at) =>
        GoRouter.maybeOf(context)?.push(SearchRoutes.page(at.computer, at.root, mode: SearchMode.all)),
  )),
  filesPathChangedProvider.overrideWith((ref) => (project, from, to) => editorFollowsPath(ref, project, from, to)),
];

/// An own rename / move ([to]) or delete ([to] null) of [from] in
/// [project] (P7c, the tablet Files panel): the editor's open file tabs of
/// that folder (`editor.openFiles`, the phone P8 strip) and its open
/// documents follow or close, like the tablet workspace tabs do (W4-DEV-1).
void editorFollowsPath(Ref ref, FilesRoot project, String from, String? to) {
  final folder = EditorFolder(project.computer, project.root);
  final tabs = ref.read(openFilesProvider(folder).notifier);
  for (final p in List.of(ref.read(openFilesProvider(folder)).paths)) {
    if (to == null) {
      if (pathInside(p, from)) tabs.close(p);
    } else {
      final next = movedPath(p, from, to);
      if (next != null && next != p) tabs.rename(p, next);
    }
  }
  final docs = ref.read(editorDocsProvider(project.computer));
  to == null ? docs.closeUnder(from) : docs.renamed(from, to);
}

class FilesRootWatch extends ConsumerStatefulWidget {
  const FilesRootWatch({super.key, required this.computer, required this.root, required this.child});

  final String computer;

  /// The folder root (absolute path on the computer); empty = no watch.
  final String root;
  final Widget child;

  @override
  ConsumerState<FilesRootWatch> createState() => _FilesRootWatchState();
}

class _FilesRootWatchState extends ConsumerState<FilesRootWatch> {
  FsWatch? _watch;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(FilesRootWatch oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.computer != widget.computer || oldWidget.root != widget.root) {
      _watch?.cancel();
      _start();
    }
  }

  void _start() {
    _watch = widget.root.isEmpty ? null : ref.read(filesRepoProvider(widget.computer)).watch(widget.root);
  }

  @override
  void dispose() {
    _watch?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => widget.child;
}

/// The phone search page of folder [root] on computer [computerId]; a hit
/// opens the live editor (at its line for a content match). The typed text
/// is written into the page's location (`&q=`, [queryDelay] after typing
/// stops; same page, state kept), so a layout switch can carry it to the
/// tablet Search panel (W4-DEV-12).
class LiveSearchRoute extends ConsumerStatefulWidget {
  const LiveSearchRoute({
    super.key,
    required this.computerId,
    required this.root,
    this.mode = SearchMode.contents,
    this.query,
    this.queryDelay = const Duration(milliseconds: 300),
  });

  final String computerId;
  final String root;
  final SearchMode mode;
  final String? query;

  /// How long after the last keystroke the location takes the text.
  final Duration queryDelay;

  @override
  ConsumerState<LiveSearchRoute> createState() => _LiveSearchRouteState();
}

class _LiveSearchRouteState extends ConsumerState<LiveSearchRoute> {
  late final _text = TextEditingController(text: widget.query ?? '')..addListener(_onText);
  Timer? _write;

  @override
  void dispose() {
    _write?.cancel();
    _text.dispose();
    super.dispose();
  }

  void _onText() {
    if (_text.text == (widget.query ?? '')) {
      _write?.cancel();
      return;
    }
    _write?.cancel();
    _write = Timer(widget.queryDelay, _writeQuery);
  }

  /// Puts the field's text into this page's location: `replace` keeps the
  /// pushed page (its key and state); a page that is the base location
  /// (deep link) is re-gone to (same matched path, same page).
  void _writeQuery() {
    if (!mounted || !(ModalRoute.of(context)?.isCurrent ?? true)) return;
    final router = GoRouter.maybeOf(context);
    if (router == null) return;
    final text = _text.text;
    if (text == (widget.query ?? '')) return;
    final location = SearchRoutes.page(widget.computerId, widget.root, mode: widget.mode, query: text);
    final current = router.routerDelegate.currentConfiguration;
    if (current.isNotEmpty && current.matches.last is ImperativeRouteMatch) {
      unawaited(router.replace<void>(location));
    } else {
      router.go(location);
    }
  }

  @override
  Widget build(BuildContext context) {
    return PhoneSearchPage(
      computerId: widget.computerId,
      root: widget.root,
      mode: widget.mode,
      initialQuery: widget.query,
      controller: _text,
      computerName: ref.watch(filesComputerNameProvider(widget.computerId)),
      onOpen: (t) {
        final line = t.line;
        GoRouter.maybeOf(context)?.push(
          FilesRoutes.edit(widget.computerId, widget.root, t.rel) + (line == null ? '' : '&line=$line'),
        );
      },
    );
  }
}
