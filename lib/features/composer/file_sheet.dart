// P4b "File": a picker over this project's folder that inserts `@path` into
// the message. The design names it but does not draw it (D-3): a v5 sheet
// with a search field and one row per file (name, folder below in mono).
//
// It opens on the project's folder (what this device has of it at once) and
// goes down one folder at a time. Typing searches all files of the project;
// their names come in the background, and until they are there the folder on
// screen is searched. So a big project or a slow network never blocks it.
//
// Owner: W3-B (composer).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import '../../ui/chrome/chrome.dart';
import '../files/ui/files_port.dart' show BrowserEntry;
import '../files/ui/files_providers.dart';
import 'composer_texts.dart';
import 'project_files.dart';

/// Opens the file picker for [root] on [computer]. Completes with the picked
/// file's path relative to [root], or null.
Future<String?> showProjectFileSheet(BuildContext context, {required String computer, required String? root}) =>
    showPdSheet<String>(context, (_) => ProjectFileSheet(computer: computer, root: root));

class ProjectFileSheet extends ConsumerStatefulWidget {
  const ProjectFileSheet({super.key, required this.computer, required this.root});

  final String computer;

  /// The session's folder on the computer; null = none known.
  final String? root;

  @override
  ConsumerState<ProjectFileSheet> createState() => _ProjectFileSheetState();
}

class _ProjectFileSheetState extends ConsumerState<ProjectFileSheet> {
  final _query = TextEditingController();

  /// The folder on screen, from the project's on down.
  List<String> _at = const [];

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  String get _root => widget.root!;
  FilesRoot get _project => FilesRoot(widget.computer, _root);
  FilesDir get _dir =>
      FilesDir(widget.computer, _root, _at.isEmpty ? _root : '${_root == '/' ? '' : _root}/${_at.join('/')}');

  void _pick(String path) => Navigator.of(context).pop(relativeTo(_root, path));

  void _go(List<String> to) => setState(() => _at = to);

  static const _pad = EdgeInsets.symmetric(horizontal: PdSpace.s24, vertical: PdSpace.s6);

  Widget _note(String text, {Widget? action}) => Padding(
    padding: const EdgeInsets.fromLTRB(PdSpace.s24, PdSpace.s16, PdSpace.s24, PdSpace.s8),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(text, style: PdText.small.copyWith(fontSize: PdFontSize.s13_5)),
        if (action != null) ...[const SizedBox(height: PdSpace.s12), action],
      ],
    ),
  );

  Widget _file(ProjectFile f, {bool dir = true}) => PdRow(
    key: ValueKey('file-${f.rel}'),
    icon: PdIcons.file,
    title: f.name,
    subtitles: [if (dir && f.dir.isNotEmpty) f.dir],
    monoSubtitle: true,
    padding: _pad,
    onTap: () => _pick(f.path),
  );

  Widget _entry(BrowserEntry e) => e.isDir
      ? PdRow(
          key: ValueKey('folder-${relativeTo(_root, e.path)}'),
          icon: PdIcons.folder,
          title: e.name,
          trailing: const Icon(PdIcons.right, size: 18, color: PdColors.faint),
          padding: _pad,
          onTap: () => _go([..._at, e.name]),
        )
      : _file(ProjectFile(rel: relativeTo(_root, e.path), path: e.path), dir: false);

  Widget _browse() {
    final f = ref.watch(filesFolderProvider(_dir));
    final Widget list;
    if (!f.loaded) {
      list = f.error == null
          ? _note(ComposerTexts.filesLoading)
          : _note(
              ComposerTexts.filesError(f.error!),
              action: PdButton.tonal(
                ComposerTexts.filesRetry,
                onPressed: () => ref.read(filesFolderProvider(_dir).notifier).refresh(),
              ),
            );
    } else if (f.entries.isEmpty) {
      list = _note(ComposerTexts.filesEmpty);
    } else {
      list = ListView.builder(
        key: ValueKey('folder-list-${_dir.dir}'),
        shrinkWrap: true,
        padding: EdgeInsets.zero,
        itemCount: f.entries.length,
        itemBuilder: (_, i) => _entry(f.entries[i]),
      );
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (_at.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(left: PdSpace.s8, top: PdSpace.s4),
            child: PdBreadcrumb(parts: [folderName(_root), ..._at], onTap: (i) => _go(_at.sublist(0, i))),
          ),
        Flexible(child: list),
      ],
    );
  }

  Widget _search(String query) {
    final index = ref.watch(projectIndexProvider(_project));
    final tree = index.tree;
    final List<ProjectFile> shown;
    if (tree != null) {
      shown = filterFiles(tree.files, query);
    } else {
      final here = ref.watch(filesFolderProvider(_dir)).entries;
      shown = filterFiles([
        for (final e in here)
          if (!e.isDir) ProjectFile(rel: relativeTo(_root, e.path), path: e.path),
      ], query);
    }
    final Widget? foot;
    if (tree != null) {
      foot = shown.isEmpty
          ? _note(index.loading ? ComposerTexts.filesPreparing : ComposerTexts.filesNone)
          : tree.truncated
          ? _note(ComposerTexts.filesTruncated)
          : null;
    } else if (index.error case final why?) {
      foot = _note(
        '${ComposerTexts.filesOld(why)} ${ComposerTexts.filesHere}',
        action: PdButton.tonal(
          ComposerTexts.filesRetry,
          onPressed: () => ref.read(projectIndexProvider(_project).notifier).refresh(),
        ),
      );
    } else {
      foot = _note(ComposerTexts.filesPreparing);
    }
    return ListView.builder(
      shrinkWrap: true,
      padding: EdgeInsets.zero,
      itemCount: shown.length + (foot == null ? 0 : 1),
      itemBuilder: (_, i) => i == shown.length ? foot! : _file(shown[i]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final root = widget.root;
    final known = root != null && root.isNotEmpty;
    final screen = MediaQuery.sizeOf(context);
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    // The names come while the folders are looked at.
    if (known) {
      ref.watch(projectIndexProvider(_project).select((x) => x.loading));
      // Still there when a search is cleared.
      ref.watch(filesFolderProvider(_dir).select((x) => x.loaded));
    }
    final query = _query.text.trim();
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: PdSheet(
        // One height, so it does not jump from folder to folder.
        height: known ? (screen.height - inset) * .8 : null,
        title: ComposerTexts.filesTitle,
        subtitle: known ? ComposerTexts.filesFrom(folderName(root)) : null,
        children: [
          if (!known)
            _note(ComposerTexts.filesNoFolder)
          else ...[
            PdSearchField(
              key: const ValueKey('files-search'),
              placeholder: ComposerTexts.filesSearch,
              controller: _query,
              onChanged: (_) => setState(() {}),
            ),
            Expanded(child: query.isEmpty ? _browse() : _search(query)),
          ],
        ],
      ),
    );
  }
}
