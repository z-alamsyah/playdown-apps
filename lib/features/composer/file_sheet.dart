// P4b "File": a picker over this project's folder that inserts `@path` into
// the message. The design names it but does not draw it (D-3): a v5 sheet
// with a search field and one row per file (name, folder below in mono).
//
// Owner: W3-B (composer).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import '../../ui/chrome/chrome.dart';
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
  ProjectTree? _tree;
  String? _error;
  bool _loading = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final root = widget.root;
    if (root == null || root.isEmpty) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final tree = await ref.read(projectTreeLoaderProvider)(widget.computer, root);
      if (!mounted) return;
      setState(() {
        _tree = tree;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = '$e'.replaceFirst(RegExp(r'^(LinkError|Exception): '), '');
        _loading = false;
      });
    }
  }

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

  @override
  Widget build(BuildContext context) {
    final root = widget.root;
    final screen = MediaQuery.sizeOf(context);
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    final List<Widget> body;
    if (root == null || root.isEmpty) {
      body = [_note(ComposerTexts.filesNoFolder)];
    } else if (_error != null) {
      body = [
        _note(
          ComposerTexts.filesError(_error!),
          action: PdButton.tonal(ComposerTexts.filesRetry, onPressed: _load),
        ),
      ];
    } else if (_loading || _tree == null) {
      body = [_note(ComposerTexts.filesLoading)];
    } else {
      final tree = _tree!;
      body = [
        PdSearchField(
          key: const ValueKey('files-search'),
          placeholder: ComposerTexts.filesSearch,
          controller: _query,
          onChanged: (_) => setState(() {}),
        ),
        Flexible(
          child: ListenableBuilder(
            listenable: _query,
            builder: (context, _) {
              final shown = filterFiles(tree.files, _query.text);
              if (tree.files.isEmpty) return _note(ComposerTexts.filesEmpty);
              if (shown.isEmpty) return _note(ComposerTexts.filesNone);
              return ListView.builder(
                shrinkWrap: true,
                padding: EdgeInsets.zero,
                itemCount: shown.length + (tree.truncated ? 1 : 0),
                itemBuilder: (context, i) {
                  if (i == shown.length) return _note(ComposerTexts.filesTruncated);
                  final f = shown[i];
                  return PdRow(
                    key: ValueKey('file-${f.rel}'),
                    icon: PdIcons.file,
                    title: f.name,
                    subtitles: [if (f.dir.isNotEmpty) f.dir],
                    monoSubtitle: true,
                    padding: const EdgeInsets.symmetric(horizontal: PdSpace.s24, vertical: PdSpace.s6),
                    onTap: () => Navigator.of(context).pop(f.rel),
                  );
                },
              );
            },
          ),
        ),
      ];
    }
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: (screen.height - inset) * .8),
        child: PdSheet(
          title: ComposerTexts.filesTitle,
          subtitle: root == null || root.isEmpty ? null : ComposerTexts.filesFrom(folderName(root)),
          children: body,
        ),
      ),
    );
  }
}
