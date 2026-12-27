// P7c · Files
// Owner: phone_c screen builder. Reference: design/reference/18-P7c.png
// Route screen (see lib/app/router.dart).
//
// Mockup: <!-- P7c Files page --> (.appbar.back .tt, .crumbs, .flist .fr,
// .scrim rgba(0,0,0,.35), .fabmenu, .fab.x bottom 28). The reference shows
// the + menu open; the route opens with it closed (tap + to open).
//
// Tap a folder = open it, tap a file = editor (P8), long press = Rename /
// Move / Copy path / Delete, breadcrumb parts go up.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import '../../data/mock/fixtures.dart';
import '../../data/mock/providers.dart';
import '../../data/models.dart';
import '../../ui/chrome/chrome.dart';
import 'mock_extra.dart';
import 'widgets/common.dart';

class P7cScreen extends ConsumerStatefulWidget {
  const P7cScreen({
    super.key,
    this.folderId = 'web-app',
    this.path = 'src/chats',
  });

  final String folderId;
  final String path;

  @override
  ConsumerState<P7cScreen> createState() => _P7cScreenState();
}

class _P7cScreenState extends ConsumerState<P7cScreen> {
  bool _menuOpen = false;

  List<String> get _pathParts =>
      widget.path.split('/').where((p) => p.isNotEmpty).toList();

  /// Only src/chats has content in the mockup.
  List<FileEntry> get _entries =>
      widget.path == 'src/chats' ? Mock.filesInChats : const [];

  void _openCrumb(BuildContext context, int i) {
    if (i == _pathParts.length) return;
    final path = _pathParts.take(i).join('/');
    pcPush(
      context,
      PcRoutes.files(widget.folderId, path: path.isEmpty ? null : path),
    );
  }

  void _openEntry(BuildContext context, FileEntry e) {
    final path = [..._pathParts, e.name].join('/');
    pcPush(
      context,
      e.isDir
          ? PcRoutes.files(widget.folderId, path: path)
          : PcRoutes.edit(widget.folderId, path),
    );
  }

  void _entryActions(BuildContext context, FileEntry e) {
    showPdSheet<void>(
      context,
      (ctx) => PcSurface(
        child: PdSheet(
          title: e.name,
          children: [
            for (final (label, icon) in const [
              ('Rename', PdIcons.edit),
              ('Move', PdIcons.folder),
              ('Copy path', PdIcons.link),
            ])
              PdRow(
                title: label,
                icon: icon,
                onTap: () => Navigator.of(ctx).pop(),
              ),
            PdRow(
              title: 'Delete',
              icon: PdIcons.close,
              danger: true,
              onTap: () => Navigator.of(ctx).pop(),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final folder = ref.watch(folderProvider(widget.folderId)) ?? Mock.webApp;
    final computer =
        ref.watch(computerProvider(folder.computerId)) ?? Mock.macbook;
    final pad = MediaQuery.paddingOf(context);
    final entries = _entries;
    // .fab.x / .fabmenu bottoms are measured from the screen bottom, which
    // includes the 18px gesture bar in the mockup.
    final bottom = pad.bottom - PdSize.gestureBar;
    return PcPage(
      content: [
        PdAppBar(
          onBack: () => pcBack(context, PcRoutes.computer(folder.computerId)),
          title: folder.name,
          subtitle: [
            PdIcons.pc,
            '${computer.name} ·',
            if (folder.branch != null) ...[PdIcons.branch, folder.branch!],
          ],
          actions: [
            PdIconButton(PdIcons.search, tooltip: 'Search', onPressed: () {}),
            PdIconButton(PdIcons.more, tooltip: 'More', onPressed: () {}),
          ],
        ),
        PdBreadcrumb(
          parts: [folder.name, ..._pathParts],
          onTap: (i) => _openCrumb(context, i),
        ),
        Expanded(
          child: entries.isEmpty
              ? Padding(
                  padding: const EdgeInsets.all(24),
                  child: Text(
                    PcMock.emptyFolder,
                    style: PdText.where,
                    textAlign: TextAlign.center,
                  ),
                )
              : ListView(
                  padding: const EdgeInsets.only(bottom: 96),
                  children: [
                    for (final e in entries)
                      PcTap(
                        onTap: () => _openEntry(context, e),
                        onLongPress: () => _entryActions(context, e),
                        child: PdFileRow.entry(e),
                      ),
                  ],
                ),
        ),
      ],
      overlays: [
        if (_menuOpen)
          PdScrim(
            color: PdColors.scrimLight,
            onTap: () => setState(() => _menuOpen = false),
          ),
        if (_menuOpen)
          Positioned(
            right: 16,
            bottom: 96 + bottom,
            child: PdFabMenu(
              items: [
                for (final (label, icon) in Mock.filesFabMenu)
                  PdFabMenuItem(
                    icon: PdIcons.byId[icon]!,
                    label: label,
                    onTap: () => setState(() => _menuOpen = false),
                  ),
              ],
            ),
          ),
        Positioned(
          right: 16,
          bottom: 28 + bottom,
          child: _menuOpen
              ? PdFabIcon(
                  icon: PdIcons.close,
                  onPressed: () => setState(() => _menuOpen = false),
                )
              : PdFabIcon(
                  key: const ValueKey('p7c-fab'),
                  icon: PdIcons.plus,
                  background: PdColors.pc,
                  foreground: PdColors.onPc,
                  onPressed: () => setState(() => _menuOpen = true),
                ),
        ),
      ],
    );
  }
}
