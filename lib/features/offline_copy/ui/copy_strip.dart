// "Syncing · 340 of 1,200 files" under the header of a project's files, with
// a thin bar while it syncs. A tap opens the settings of the copy. Nothing
// for a project that is not kept.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../files/ui/files_providers.dart';
import '../data/offline_copies.dart';
import 'copy_dialog.dart';
import 'copy_texts.dart';

/// The state in words, kept up to date ("5 min ago").
class CopyStateText extends ConsumerStatefulWidget {
  const CopyStateText(this.project, {super.key, this.style});

  final FilesRoot project;
  final TextStyle? style;

  @override
  ConsumerState<CopyStateText> createState() => _CopyStateTextState();
}

class _CopyStateTextState extends ConsumerState<CopyStateText> {
  late final Timer _tick = Timer.periodic(const Duration(minutes: 1), (_) => setState(() {}));

  @override
  void initState() {
    super.initState();
    _tick;
  }

  @override
  void dispose() {
    _tick.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.project;
    final copy = ref.watch(offlineCopyProvider(p));
    if (copy == null) return const SizedBox.shrink();
    final bad = copy.phase == CopyPhase.failed || copy.phase == CopyPhase.noSpace;
    final style = widget.style ?? PdText.small;
    return Text(
      CopyTexts.state(
        copy,
        online: ref.watch(filesLinkStateProvider(p.computer)).online,
        computer: ref.watch(filesComputerNameProvider(p.computer)),
        now: DateTime.now(),
      ),
      style: bad ? style.copyWith(color: PdColors.danger) : style,
    );
  }
}

class CopyProgress extends StatelessWidget {
  const CopyProgress(this.copy, {super.key, this.height = 3});

  final OfflineCopy copy;
  final double height;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(height / 2),
    child: LinearProgressIndicator(
      value: (copy.progress ?? 0).clamp(0.0, 1.0),
      minHeight: height,
      color: PdColors.primary,
      backgroundColor: PdColors.outline,
    ),
  );
}

class CopyStrip extends ConsumerWidget {
  const CopyStrip(this.project, {super.key});

  final FilesRoot project;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final copy = ref.watch(offlineCopyProvider(project));
    if (copy == null) return const SizedBox.shrink();
    return GestureDetector(
      key: const ValueKey('copy-strip'),
      behavior: HitTestBehavior.opaque,
      onTap: () => showCopyDialog(context, project),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(PdSpace.s14, PdSpace.s6, PdSpace.s14, PdSpace.s6),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(
                  copy.phase == CopyPhase.synced ? PdIcons.offlineDone : PdIcons.offlineCopy,
                  size: 15,
                  color: PdColors.muted,
                ),
                const SizedBox(width: PdSpace.s8),
                Expanded(child: CopyStateText(project)),
              ],
            ),
            if (copy.phase == CopyPhase.syncing) ...[const SizedBox(height: PdSpace.s6), CopyProgress(copy)],
          ],
        ),
      ),
    );
  }
}
