// P3b · Where picker
// Owner: W2-B (phone home + new session). Reference: design/reference/05-P3b.png
// State of P1 (sheet); not a route.
//
// [WherePicker] is the "Where" page of the New session sheet: computer chips
// on top (an offline or view-only computer is dimmed and cannot be picked),
// the folders open on that computer with their session counts, the folders
// used or seen before (Recent), and "Another folder…" (typed path or folder
// browser). "Use <folder>" returns to New session with that folder; its
// Resume list follows. [P3bScreen] is the mockup picture: New session →
// Change → Mac mini.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import '../../data/mock/fixtures.dart';
import '../../data/models.dart';
import '../../features/sessions/ui/phone/home_models.dart';
import '../../features/sessions/ui/phone/home_port.dart';
import '../../ui/chrome/chrome.dart';
import 'mock_extra.dart';
import 'p3.dart';
import 'widgets/common.dart';

class P3bScreen extends StatelessWidget {
  const P3bScreen({super.key});

  @override
  Widget build(BuildContext context) => PhoneASheetBackdrop(
    sheet: NewSessionSheet(
      inRoute: false,
      initialPage: NewSessionPage.where,
      initialPickerComputerId: Mock.macMini.id,
    ),
  );
}

/// Body of the Where page. Stateless: the New session sheet owns the
/// picked computer and folder.
class WherePicker extends ConsumerWidget {
  const WherePicker({
    super.key,
    required this.computerId,
    required this.folder,
    required this.onComputer,
    required this.onFolder,
    required this.onUse,
    this.extra = const [],
    this.onAnotherFolder,
  });

  /// Picked computer (null when there is none).
  final String? computerId;

  /// Picked folder, or null when the computer has none picked yet.
  final FolderRef? folder;
  final ValueChanged<String> onComputer;
  final ValueChanged<FolderRef> onFolder;
  final VoidCallback onUse;

  /// Folders typed or browsed to in this sheet (shown under Recent).
  final List<HomeFolder> extra;
  final VoidCallback? onAnotherFolder;

  /// First folder offered for [computerId]: its first open folder, else its
  /// first recent one.
  static FolderRef? defaultFolder(List<HomeFolder> folders, String computerId) {
    for (final f in folders) {
      if (f.computerId == computerId && f.open) return f.ref;
    }
    for (final f in folders) {
      if (f.computerId == computerId) return f.ref;
    }
    return null;
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final computers = ref.watch(phoneHomeComputersProvider);
    final all = [
      ...ref.watch(phoneHomeFoldersProvider),
      for (final t in extra)
        if (!ref.watch(phoneHomeFoldersProvider).any((f) => f.ref == t.ref)) t,
    ];
    final computer = computers.where((c) => c.id == computerId).firstOrNull;
    final open = [
      for (final f in all)
        if (f.computerId == computer?.id && f.open) f,
    ];
    final recent = [
      for (final f in all)
        if (f.computerId == computer?.id && !f.open) f,
    ];
    final picked = all.where((f) => f.ref == folder).firstOrNull;

    Widget folderRow(HomeFolder f, {bool showCount = true}) => PdRow(
      title: f.name,
      subtitles: [f.path],
      monoSubtitle: true,
      selected: f.ref == folder,
      leading: PdRadio(selected: f.ref == folder),
      trailing: showCount && f.sessions > 0 ? Text(PhoneAMock.sessionCount(f.sessions), style: PdText.small) : null,
      onTap: () => onFolder(f.ref),
    );

    return PdSheet(
      title: Mock.wherePickerTitle,
      bottomPadding: phoneASheetBottom(context),
      children: [
        const PdSheetLabel(Mock.computerLabel),
        // `.chips` clips at its padding box: chips that do not fit run on
        // into the right padding up to the sheet edge (Linux box).
        PdChipRow(
          padding: const EdgeInsets.fromLTRB(PdSpace.s24, 0, PdSpace.s24, PdSpace.s4),
          children: [
            for (final c in computers)
              PdChip(
                c.name,
                dot: c.online ? Dot.ok : Dot.off,
                selected: c.id == computer?.id,
                dimmed: !c.canStart,
                onTap: c.canStart ? () => onComputer(c.id) : null,
              ),
          ],
        ),
        Flexible(
          child: SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (computer != null) PdSheetLabel(PhoneAMock.openOn(computer.name)),
                for (final f in open) folderRow(f),
                if (recent.isNotEmpty) ...[
                  const PdSheetLabel(Mock.recentLabel),
                  for (final f in recent) folderRow(f, showCount: false),
                ],
                PdRow(
                  title: Mock.anotherFolder,
                  titleColor: PdColors.primary,
                  leading: const SizedBox(
                    width: 20,
                    height: 20,
                    child: Icon(PdIcons.folder, size: 20, color: PdColors.primary),
                  ),
                  onTap: computer != null && computer.canStart ? onAnotherFolder : null,
                ),
              ],
            ),
          ),
        ),
        PdFullButtons.primary(
          PhoneAMock.useFolder(picked?.name ?? ''),
          onPressed: picked == null ? null : onUse,
        ),
      ],
    );
  }
}
