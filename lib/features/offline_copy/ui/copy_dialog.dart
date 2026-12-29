// "Keep offline copy" of one project: the switch, how far it is, and what it
// takes. Turning it on first asks the computer how big the project is, and
// the person whether to go on.

import 'package:material_ui/material_ui.dart';

import '../../../app/di/di.dart';
import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';
import '../../files/ui/files_cubits.dart';
import '../../files/ui/files_format.dart' show baseName, formatSize;
import '../data/copy_store.dart';
import '../data/offline_copies.dart';
import 'copy_strip.dart';
import 'copy_texts.dart';

/// Whether this build can keep copies.
class CopiesOffered extends Held<bool> {
  const CopiesOffered(super.it);
}

double _width(BuildContext context) =>
    (MediaQuery.sizeOf(context).width - 2 * PdSpace.s24).clamp(0, PdSize.dialogWidth).toDouble();

Future<void> showCopyDialog(BuildContext context, FilesRoot project) =>
    showPdDialog<void>(context, (_) => CopyDialog(project: project));

class CopyDialog extends StatefulWidget {
  const CopyDialog({super.key, required this.project});

  final FilesRoot project;

  @override
  State<CopyDialog> createState() => _CopyDialogState();
}

class _CopyDialogState extends State<CopyDialog> {
  bool _measuring = false;
  String? _error;

  FilesRoot get _project => widget.project;
  OfflineCopiesCubit get _copies => context.read<OfflineCopiesCubit>();

  Future<void> _on() async {
    if (_measuring) return;
    final name = baseName(_project.root);
    if (!context.read<FilesLinkStateCubit>(_project.computer).state.online) {
      return setState(() => _error = CopyTexts.unreachable);
    }
    setState(() {
      _measuring = true;
      _error = null;
    });
    CopyPlan? plan;
    try {
      plan = await _copies.measure(_project);
    } on CopyError catch (e) {
      if (!mounted) return;
      _error = e.problem == CopyProblem.other
          ? CopyTexts.unreachable
          : '${CopyTexts.problem(e.problem, context.read<FilesComputerNameCubit>(_project.computer).state)}.';
    }
    if (!mounted) return;
    setState(() => _measuring = false);
    if (plan == null) return;
    if (!plan.fits) {
      await showPdConfirm<bool>(
        context,
        title: CopyTexts.tooBigTitle,
        message: CopyTexts.tooBig(name, plan),
        width: _width(context),
        actions: const [PdDialogAction(CopyTexts.close, false)],
      );
      return;
    }
    final ok = await showPdConfirm<bool>(
      context,
      title: CopyTexts.confirmTitle,
      message: CopyTexts.confirm(name, plan),
      width: _width(context),
      actions: const [
        PdDialogAction(CopyTexts.cancel, false),
        PdDialogAction(CopyTexts.keep, true, style: PdButtonStyle.fill),
      ],
    );
    if (ok == true) await _copies.keep(_project);
  }

  Future<void> _off() async {
    final ok = await showPdConfirm<bool>(
      context,
      title: CopyTexts.removeTitle,
      message: CopyTexts.removeText,
      width: _width(context),
      actions: const [
        PdDialogAction(CopyTexts.cancel, false),
        PdDialogAction(CopyTexts.remove, true, danger: true),
      ],
    );
    if (ok == true) await _copies.remove(_project);
  }

  @override
  Widget build(BuildContext context) {
    final copy = context.watch<OfflineCopyCubit>(_project).state;
    final online = context.watch<FilesLinkStateCubit>(_project.computer).state.online;
    final help = PdText.small.copyWith(height: PdLineHeight.preview);
    const side = EdgeInsets.symmetric(horizontal: PdSpace.s24);
    final idle = copy != null && copy.phase != CopyPhase.syncing && copy.phase != CopyPhase.checking;
    final broken = copy?.phase == CopyPhase.failed || copy?.phase == CopyPhase.noSpace;
    return PdDialog(
      title: baseName(_project.root),
      width: _width(context),
      children: [
        PdSettingsRow(
          key: const ValueKey('copy-switch'),
          title: CopyTexts.title,
          subtitle: _measuring ? CopyTexts.measuring : CopyTexts.sub,
          padding: const EdgeInsets.symmetric(horizontal: PdSpace.s24, vertical: PdSpace.s10),
          onTap: _measuring ? null : (copy == null ? _on : _off),
          trailing: _measuring
              ? const SizedBox.square(
                  dimension: 22,
                  child: CircularProgressIndicator(strokeWidth: 2, color: PdColors.primary),
                )
              : PdSwitch(value: copy != null, onChanged: (v) => v ? _on() : _off()),
        ),
        if (_error != null)
          Padding(
            padding: side,
            child: Text(_error!, style: help.copyWith(color: PdColors.danger)),
          ),
        if (copy != null)
          Padding(
            padding: side,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                CopyStateText(_project, style: PdText.body),
                if (copy.phase == CopyPhase.syncing) ...[
                  const SizedBox(height: PdSpace.s8),
                  CopyProgress(copy, height: 6),
                  const SizedBox(height: PdSpace.s6),
                  Text('${formatSize(copy.doneBytes)} of ${formatSize(copy.totalBytes)}', style: help),
                ] else if (copy.files > 0) ...[
                  const SizedBox(height: PdSpace.s4),
                  Text('${CopyTexts.files(copy.files)} · ${formatSize(copy.bytes)} on this device', style: help),
                ],
              ],
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(PdSpace.s24, PdSpace.s10, PdSpace.s24, 0),
          child: Text(CopyTexts.more, style: help),
        ),
        PdFullButtons(
          row: true,
          children: [
            if (idle && online)
              PdButton(
                broken ? CopyTexts.retry : CopyTexts.syncNow,
                key: const ValueKey('copy-now'),
                size: PdButtonSize.large,
                expand: true,
                onPressed: () => _copies.syncNow(_project),
              ),
            PdButton(
              CopyTexts.close,
              size: PdButtonSize.large,
              expand: true,
              onPressed: () => Navigator.of(context).pop(),
            ),
          ],
        ),
      ],
    );
  }
}

void registerOfflineCopyDialog(Deps deps) {
  deps.lazy<CopiesOffered>((deps) => CopiesOffered(deps.read<AppCopyStore>().it != null));
}
