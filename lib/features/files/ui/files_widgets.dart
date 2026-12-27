// Pieces shared by P7c and the tablet Files panel: the flash line, the name
// prompt (Rename / New file / New folder), the delete confirm, the move
// folder picker and the upload flow. The design draws none of them (D-3):
// they use the v5 dialog / sheet components with the Tauri texts.
//
// Owner: W4-B (file browser).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';
import '../../downloads/data/downloads.dart' show downloadsProvider;
import '../../downloads/ui/download_texts.dart';
import 'files_format.dart';
import 'files_providers.dart';
import 'files_texts.dart';

// ------------------------------------------------------------------ flash

/// A short message shown over the screen for 3.5 s (Tauri `ui.flash`).
class FilesFlash extends ValueNotifier<String?> {
  FilesFlash() : super(null);

  static const shown = Duration(milliseconds: 3500);
  Timer? _timer;

  void show(String? message, {Duration duration = shown}) {
    if (message == null || message.isEmpty) return;
    _timer?.cancel();
    value = message;
    _timer = Timer(duration, () => value = null);
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }
}

/// The flash as a pill (`.toast-more` look), centred; nothing when empty.
class FilesFlashView extends StatelessWidget {
  const FilesFlashView({super.key, required this.flash});

  final FilesFlash flash;

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<String?>(
    valueListenable: flash,
    builder: (context, message, _) {
      if (message == null) return const SizedBox.shrink();
      return Center(
        child: Container(
          key: const ValueKey('files-flash'),
          constraints: const BoxConstraints(minHeight: 36),
          padding: const EdgeInsets.symmetric(horizontal: PdSpace.s16, vertical: PdSpace.s8),
          decoration: BoxDecoration(
            color: PdColors.high,
            border: Border.all(color: PdColors.border),
            borderRadius: BorderRadius.circular(18),
            boxShadow: const [BoxShadow(color: PdColors.shadow50, blurRadius: PdShadowBlur.css16, offset: Offset(0, 6))],
          ),
          child: Text(
            message,
            style: PdText.where.copyWith(color: PdColors.text, height: PdLineHeight.preview),
            textAlign: TextAlign.center,
          ),
        ),
      );
    },
  );
}

double _dialogWidth(BuildContext context) =>
    (MediaQuery.sizeOf(context).width - 2 * PdSpace.s24).clamp(0, PdSize.dialogWidth).toDouble();

// ------------------------------------------------------------ name prompt

/// `ui.showPrompt` of the Tauri app: a one-line name. Returns the typed
/// text (null = cancelled). [nested] allows `a/b.ts`.
Future<String?> showFilesNamePrompt(
  BuildContext context, {
  required String title,
  String initial = '',
  String? hint,
  required String confirm,
  bool nested = false,
}) => showPdDialog<String>(
  context,
  (ctx) => _NameDialog(title: title, initial: initial, hint: hint, confirm: confirm, nested: nested, width: _dialogWidth(ctx)),
);

class _NameDialog extends StatefulWidget {
  const _NameDialog({
    required this.title,
    required this.initial,
    required this.hint,
    required this.confirm,
    required this.nested,
    required this.width,
  });

  final String title;
  final String initial;
  final String? hint;
  final String confirm;
  final bool nested;
  final double width;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _ctl = TextEditingController(text: widget.initial)
    ..selection = TextSelection(baseOffset: 0, extentOffset: _stem(widget.initial));

  /// Select the name without its extension (like a desktop file manager).
  static int _stem(String name) {
    final dot = name.lastIndexOf('.');
    return dot > 0 ? dot : name.length;
  }

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  String? get _problem => nameProblem(_ctl.text, nested: widget.nested);

  void _submit() {
    if (_problem != null) return;
    Navigator.of(context).pop(_ctl.text.trim());
  }

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    final style = PdText.body;
    return PdDialog(
      title: widget.title,
      width: widget.width,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: PdSpace.s24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                key: const ValueKey('files-name-field'),
                controller: _ctl,
                autofocus: true,
                autocorrect: false,
                enableSuggestions: false,
                style: style,
                cursorColor: PdColors.primary,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _submit(),
                decoration: InputDecoration(
                  isDense: true,
                  hintText: widget.hint,
                  hintStyle: style.copyWith(color: PdColors.faint),
                  enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: PdColors.outline)),
                  focusedBorder: const UnderlineInputBorder(borderSide: BorderSide(color: PdColors.primary)),
                ),
              ),
              if (problem != null && problem.isNotEmpty) ...[
                const SizedBox(height: PdSpace.s8),
                Text(problem, style: PdText.where.copyWith(color: PdColors.danger)),
              ],
            ],
          ),
        ),
        PdFullButtons(
          row: true,
          children: [
            PdButton(
              BrowserTexts.cancel,
              size: PdButtonSize.large,
              expand: true,
              onPressed: () => Navigator.of(context).pop(),
            ),
            Opacity(
              opacity: problem == null ? 1 : .38,
              child: PdButton.fill(
                widget.confirm,
                size: PdButtonSize.large,
                expand: true,
                onPressed: problem == null ? _submit : null,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------- delete

/// `deleteEntries` confirm: 'Move "x" to Trash?'. True = delete.
Future<bool> confirmFilesDelete(BuildContext context, List<String> paths) async {
  final names = topLevel(paths).map(baseName).toList();
  if (names.isEmpty) return false;
  final ok = await showPdConfirm<bool>(
    context,
    title: BrowserTexts.deleteTitle,
    message: BrowserTexts.deleteQuestion(names),
    width: _dialogWidth(context),
    actions: const [
      PdDialogAction(BrowserTexts.cancel, false),
      PdDialogAction(BrowserTexts.delete, true, danger: true),
    ],
  );
  return ok == true;
}

// ------------------------------------------------------------ move picker

/// "Move x to folder": a folder picker inside the project (touch screens
/// have no drag, `promptMove`). Starts in the folder holding the first
/// path. Returns the chosen folder (absolute), null when cancelled.
Future<String?> showFilesMovePicker(BuildContext context, {required FilesRoot project, required List<String> paths}) {
  return showPdSheet<String>(context, (ctx) => FilesMovePicker(project: project, paths: paths));
}

class FilesMovePicker extends ConsumerStatefulWidget {
  const FilesMovePicker({super.key, required this.project, required this.paths});

  final FilesRoot project;
  final List<String> paths;

  @override
  ConsumerState<FilesMovePicker> createState() => _FilesMovePickerState();
}

class _FilesMovePickerState extends ConsumerState<FilesMovePicker> {
  late String _dir = _start();

  String _start() {
    final first = widget.paths.isEmpty ? widget.project.root : parentDir(widget.paths.first);
    return isUnder(first, widget.project.root) ? first : widget.project.root;
  }

  List<String> get _crumbs => [baseName(widget.project.root), ...relParts(relativeTo(widget.project.root, _dir))];

  void _up(int i) {
    final parts = relParts(relativeTo(widget.project.root, _dir)).take(i).join('/');
    setState(() => _dir = parts.isEmpty ? widget.project.root : joinPath(widget.project.root, parts));
  }

  @override
  Widget build(BuildContext context) {
    final at = FilesDir(widget.project.computer, widget.project.root, _dir);
    final view = ref.watch(filesFolderProvider(at));
    final moving = widget.paths.map(trimSep).toSet();
    final folders = [
      for (final e in view.entries)
        if (e.isDir && !moving.contains(trimSep(e.path))) e,
    ];
    final can = FilesOps.canMoveInto(widget.paths, _dir);
    final names = topLevel(widget.paths).map(baseName).toList();
    final height = MediaQuery.sizeOf(context).height * .72;
    final pad = MediaQuery.paddingOf(context);
    Widget body;
    if (view.error != null) {
      body = _Message(view.error!);
    } else if (!view.loaded) {
      body = const _Message(BrowserTexts.loading);
    } else if (folders.isEmpty) {
      body = const _Message(BrowserTexts.noFolders);
    } else {
      body = ListView(
        padding: EdgeInsets.zero,
        children: [
          for (final f in folders)
            PdFileRow(
              key: ValueKey('move-${f.path}'),
              name: f.name,
              isDir: true,
              onTap: () => setState(() => _dir = f.path),
            ),
        ],
      );
    }
    return PcSheetSurface(
      child: PdSheet(
          height: height,
          title: BrowserTexts.moveTitle(names),
          bottomPadding: PdSpace.s16 + pad.bottom,
          children: [
            const SizedBox(height: PdSpace.s8),
            PdBreadcrumb(parts: _crumbs, onTap: _up),
            Expanded(child: body),
            PdFullButtons(
              row: true,
              padding: const EdgeInsets.fromLTRB(PdSpace.s24, PdSpace.s10, PdSpace.s24, 0),
              children: [
                PdButton(
                  BrowserTexts.cancel,
                  size: PdButtonSize.large,
                  expand: true,
                  onPressed: () => Navigator.of(context).pop(),
                ),
                Opacity(
                  opacity: can ? 1 : .38,
                  child: PdButton.fill(
                    BrowserTexts.move,
                    key: const ValueKey('files-move-here'),
                    size: PdButtonSize.large,
                    expand: true,
                    onPressed: can ? () => Navigator.of(context).pop(_dir) : null,
                  ),
                ),
              ],
            ),
          ],
        ),
    );
  }
}

class _Message extends StatelessWidget {
  const _Message(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(PdSpace.s24),
    child: Text(text, style: PdText.where, textAlign: TextAlign.center),
  );
}

/// A Material host for sheets (ink + text fields) with no line-height leak.
class PcSheetSurface extends StatelessWidget {
  const PcSheetSurface({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) => Material(
    type: MaterialType.transparency,
    child: DefaultTextStyle(style: PdText.body, child: child),
  );
}

// ------------------------------------------------------------- the flows

/// The shared action flows: each asks what it needs, runs the op and
/// flashes the result. [project] + [ref] give the ops; [flash] shows text.
class FilesFlows {
  FilesFlows(this.ref, this.project, this.flash);

  final WidgetRef ref;
  final FilesRoot project;
  final FilesFlash flash;

  FilesOps get _ops => ref.read(filesOpsProvider(project));

  /// Copies files to this device; the downloads show how far they are.
  void download(List<String> paths) {
    final all = ref.read(downloadsProvider.notifier);
    for (final p in paths) {
      all.start(project.computer, p);
    }
  }

  /// New file / folder in [dir] via the name prompt; the new path.
  Future<String?> newEntry(BuildContext context, String dir, {required bool isDir}) async {
    final name = await showFilesNamePrompt(
      context,
      title: isDir ? BrowserTexts.newFolderTitle : BrowserTexts.newFileTitle,
      hint: isDir ? BrowserTexts.newFolderHint : BrowserTexts.newFileHint,
      confirm: BrowserTexts.create,
      nested: true,
    );
    if (name == null) return null;
    return create(dir, name, isDir: isDir);
  }

  /// Creates [name] in [dir] (no prompt: the tablet's inline row).
  Future<String?> create(String dir, String name, {required bool isDir}) async {
    final r = await _ops.create(dir, name, isDir: isDir);
    flash.show(r.message);
    return r.paths.isEmpty ? null : r.paths.first;
  }

  /// Rename via the prompt; the new path.
  Future<String?> rename(BuildContext context, String path) async {
    final current = baseName(path);
    final name = await showFilesNamePrompt(
      context,
      title: BrowserTexts.renameTitle,
      initial: current,
      hint: current,
      confirm: BrowserTexts.rename,
    );
    if (name == null) return null;
    return renameTo(path, name);
  }

  /// Renames [path] to [name] (no prompt: the tablet's inline row).
  Future<String?> renameTo(String path, String name) async {
    final r = await _ops.rename(path, name);
    flash.show(r.message);
    return r.paths.isEmpty ? null : r.paths.first;
  }

  /// Move via the folder picker. True when something moved.
  Future<bool> move(BuildContext context, List<String> paths) async {
    final dest = await showFilesMovePicker(context, project: project, paths: paths);
    if (dest == null) return false;
    final r = await _ops.move(paths, dest);
    flash.show(r.message);
    return r.paths.isNotEmpty;
  }

  /// Delete after the confirm. True when it ran.
  Future<bool> delete(BuildContext context, List<String> paths) async {
    if (!await confirmFilesDelete(context, paths)) return false;
    final r = await _ops.delete(paths);
    flash.show(r.message);
    return true;
  }

  /// Copies [paths] (one per line) and says so.
  Future<void> copyPaths(List<String> paths, {bool relative = false}) async {
    final shown = relative ? paths.map((p) => relativeTo(project.root, p)).toList() : paths;
    await ref.read(filesClipboardProvider)(shown.join('\n'));
    flash.show(
      paths.length > 1
          ? BrowserTexts.pathsCopied(paths.length)
          : (relative ? BrowserTexts.relativePathCopied : BrowserTexts.pathCopied),
      duration: const Duration(milliseconds: 1500),
    );
  }

  /// Picks files on the device and copies them into [dir].
  Future<void> upload(String dir) async {
    final List<PickedFile> files;
    try {
      files = await ref.read(filesPickerProvider)();
    } catch (e) {
      flash.show('$e');
      return;
    }
    if (files.isEmpty) return;
    final r = await _ops.upload(dir, files, flash: flash.show);
    flash.show(r.message);
  }
}

/// The P7c long-press sheet rows (MK caption order, plus Select, D-3).
/// [viewOnly] leaves only Copy path.
List<Widget> filesEntrySheetRows({
  required bool viewOnly,
  VoidCallback? onBrowser,
  VoidCallback? onDownload,
  int? size,
  required VoidCallback onRename,
  required VoidCallback onMove,
  required VoidCallback onCopyPath,
  required VoidCallback onSelect,
  required VoidCallback onDelete,
}) => [
  if (onBrowser != null) PdRow(title: BrowserTexts.openInBrowser, icon: PdIcons.globe, onTap: onBrowser),
  // Files only (a look-only device too: it can read them already).
  if (onDownload != null) PdRow(title: DownloadTexts.downloadOf(size), icon: PdIcons.download, onTap: onDownload),
  if (!viewOnly) PdRow(title: BrowserTexts.rename, icon: PdIcons.edit, onTap: onRename),
  if (!viewOnly) PdRow(title: BrowserTexts.move, icon: PdIcons.folder, onTap: onMove),
  PdRow(title: BrowserTexts.copyPath, icon: PdIcons.link, onTap: onCopyPath),
  PdRow(title: BrowserTexts.select, icon: PdIcons.check, onTap: onSelect),
  if (!viewOnly) PdRow(title: BrowserTexts.delete, icon: PdIcons.close, danger: true, onTap: onDelete),
];
