// Which computer or folder a page of the quick bar is about, asked in a sheet
// when the page it is opened from does not say (a list, the settings).

import 'package:material_ui/material_ui.dart';

import '../../features/browser/ui/open_browser.dart';
import '../../features/computers/ui/computer_avatar.dart';
import '../../features/computers/ui/cubits.dart';
import '../../features/sessions/ui/phone/home_models.dart' show HomeFolder;
import '../../features/sessions/ui/phone/home_port.dart';
import '../../ui/chrome/chrome.dart';
import '../di/di.dart';
import '../icons.dart';
import '../theme/tokens.dart';

/// The computer to show; asks when there are more than one. Null: none
/// saved, or the sheet was closed. [tabs]: for the browser, which a Member of a
/// group does not have.
Future<String?> askComputer(BuildContext context, {required String title, bool tabs = false}) async {
  final all = [for (final c in context.read<ComputerViewsCubit>().state) if (!tabs || c.via == null) c];
  if (all.length < 2) return all.firstOrNull?.id;
  final order = [...all.where((c) => c.online), ...all.where((c) => !c.online)];
  return showPdSheet<String>(
    context,
    (context) => PdSheet(
      title: title,
      children: [
        for (final c in order)
          PdRow(
            key: ValueKey('quick-computer-${c.id}'),
            leading: ComputerAvatar(c),
            title: c.name,
            subtitles: [
              [
                c.shortStatus,
                if (tabs) ?switch (browserTabCount(context, c.id)) {
                  0 => null,
                  1 => '1 tab open',
                  final n => '$n tabs open',
                },
              ].join(' · '),
            ],
            onTap: () => Navigator.of(context).pop(c.id),
          ),
      ],
    ),
  );
}

/// The folder to show, of [computer] or (null) of all. `none`: there is no
/// folder to pick; a null folder otherwise means the sheet was closed.
Future<({HomeFolder? folder, bool none})> askFolder(
  BuildContext context, {
  required String title,
  String? computer,
}) async {
  final folders = [
    for (final f in context.read<PhoneHomeFoldersCubit>().state)
      if (computer == null || f.computerId == computer) f,
  ];
  if (folders.isEmpty) return (folder: null, none: true);
  final names = {for (final c in context.read<ComputerViewsCubit>().state) c.id: c.name};
  final ids = {for (final f in folders) f.computerId};
  final picked = await showPdSheet<HomeFolder>(
    context,
    (context) => PdSheet(
      title: title,
      subtitle: ids.length == 1 ? names[ids.single] : null,
      children: [
        for (final id in ids) ...[
          if (ids.length > 1)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12),
              child: PdSectionHeader(names[id] ?? id),
            ),
          for (final f in folders)
            if (f.computerId == id)
              PdRow(
                key: ValueKey('quick-folder-$id-${f.root}'),
                icon: PdIcons.folder,
                title: f.name,
                subtitles: [f.displayPath ?? f.root],
                monoSubtitle: true,
                onTap: () => Navigator.of(context).pop(f),
              ),
        ],
      ],
    ),
  );
  return (folder: picked, none: false);
}
