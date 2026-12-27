// P8 · Editor + Outline
// Owner: phone_c screen builder. Reference: design/reference/19-P8.png
// Route screen (see lib/app/router.dart).
//
// Mockup: <!-- P8 editor outline --> (.appbar.back .tt, .ib.on, .ftabs,
// .code, .scrim top 30, .sheet height 440, .tree). File tabs on top, the
// Outline opens as a sheet (☰ button), ✎ switches to edit mode and Save.
// The reference shows the Outline open: the route opens with it closed.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import '../../data/mock/fixtures.dart';
import '../../data/mock/providers.dart';
import '../../data/models.dart';
import '../../ui/chrome/chrome.dart';
import 'mock_extra.dart';
import 'widgets/code_lines.dart';
import 'widgets/common.dart';

class P8Screen extends ConsumerStatefulWidget {
  const P8Screen({
    super.key,
    this.folderId = 'web-app',
    this.path = 'src/chats/list.ts',
  });

  final String folderId;
  final String path;

  @override
  ConsumerState<P8Screen> createState() => _P8ScreenState();
}

class _P8ScreenState extends ConsumerState<P8Screen> {
  late int _tab;
  bool _outline = false;
  bool _editing = false;
  int _selectedSymbol = Mock.outlineP8.indexWhere((s) => s.selected);

  List<String> get _dirParts {
    final parts = widget.path.split('/').where((p) => p.isNotEmpty).toList();
    return parts.isEmpty ? parts : parts.sublist(0, parts.length - 1);
  }

  String get _fileName {
    final parts = widget.path.split('/');
    return parts.isEmpty ? Mock.editorFile : parts.last;
  }

  @override
  void initState() {
    super.initState();
    final i = Mock.editorTabs.indexOf(_fileName);
    _tab = i < 0 ? Mock.editorActiveTab : i;
  }

  List<CodeLine> get _code => switch (Mock.editorTabs[_tab]) {
    'list.ts' => Mock.codeListTs,
    'README.md' => PcMock.codeReadme,
    _ => PcMock.codeApi,
  };

  @override
  Widget build(BuildContext context) {
    final folder = ref.watch(folderProvider(widget.folderId)) ?? Mock.webApp;
    final pad = MediaQuery.paddingOf(context);
    final pathLine = _dirParts.isEmpty
        ? folder.name
        : [folder.name, ..._dirParts].join(' › ');
    return PcPage(
      content: [
        PdAppBar(
          onBack: () => pcBack(context, PcRoutes.files(widget.folderId)),
          title: Mock.editorTabs[_tab],
          subtitle: [PdIcons.folder, pathLine],
          actions: [
            PdIconButton(
              PdIcons.list,
              key: const ValueKey('p8-outline'),
              tooltip: Mock.outlineTitle,
              on: _outline,
              onPressed: () => setState(() => _outline = !_outline),
            ),
            if (_editing)
              PdButton.text(
                PcMock.save,
                onPressed: () => setState(() => _editing = false),
              )
            else
              PdIconButton(
                PdIcons.edit,
                tooltip: 'Edit',
                onPressed: () => setState(() => _editing = true),
              ),
          ],
        ),
        PdFileTabs(
          labels: Mock.editorTabs,
          selected: _tab,
          onSelect: (i) => setState(() => _tab = i),
        ),
        Expanded(
          child: Opacity(
            // The mockup dims the code under the open Outline sheet.
            opacity: _outline ? .45 : 1,
            child: SingleChildScrollView(
              child: PcCodeView(lines: _code),
            ),
          ),
        ),
      ],
      overlays: [
        if (_outline) ...[
          Positioned.fill(
            top: pad.top,
            child: PdScrim(onTap: () => setState(() => _outline = false)),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 0,
            child: OutlineSheet(
              symbols: Mock.outlineP8,
              selected: _selectedSymbol,
              onSelect: (i) => setState(() {
                _selectedSymbol = i;
                _outline = false;
              }),
            ),
          ),
        ],
      ],
    );
  }
}

/// The Outline sheet: 440px tall, 18px title, symbol tree with line numbers.
class OutlineSheet extends StatelessWidget {
  const OutlineSheet({
    super.key,
    required this.symbols,
    this.selected = -1,
    this.onSelect,
  });

  final List<OutlineSymbol> symbols;
  final int selected;
  final ValueChanged<int>? onSelect;

  @override
  Widget build(BuildContext context) {
    return PdSheet(
      height: 440,
      title: Mock.outlineTitle,
      titleStyle: PdText.sheetTitle.copyWith(fontSize: PdFontSize.s18),
      children: [
        const SizedBox(height: 6),
        PdTree(
          children: [
            for (var i = 0; i < symbols.length; i++)
              PcTap(
                onTap: onSelect == null ? null : () => onSelect!(i),
                radius: PdSize.treeRow / 2,
                child: PdTreeRow(
                  label: symbols[i].name,
                  depth: symbols[i].depth,
                  icon: PdIcons.list,
                  trailingText: symbols[i].line?.toString(),
                  selected: i == selected,
                ),
              ),
          ],
        ),
      ],
    );
  }
}
