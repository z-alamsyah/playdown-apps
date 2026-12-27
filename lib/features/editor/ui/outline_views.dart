// The Outline (FILE-5) in its two drawn places:
//  - P8 sheet (440 px, 18 px title "Outline", symbol tree with line numbers
//    and nesting; the current symbol selected), copied from P8's
//    OutlineSheet so the golden look is kept;
//  - the tablet Outline panel ("OUTLINE · LIST.TS", T3b), copied from
//    side_panels.dart OutlinePanel.
// A tap reveals the symbol's line in the editor; the selection follows the
// line at the top of the editor ([EditorSession.topLine]).
//
// Owner: W4-C (editor).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../data/mock/fixtures.dart';
import '../../../screens/tablet_b/mock_extra.dart' show WsMock;
import '../../../ui/chrome/chrome.dart';
import '../data/doc_store.dart';
import '../data/editor_session.dart';
import '../data/editor_texts.dart';
import '../data/file_kind.dart';
import '../data/outline.dart';

/// The outline of an open file and the selected symbol, for both views.
class OutlineData {
  const OutlineData(this.entries, this.selected);
  final List<OutlineEntry> entries;
  final int selected;
}

/// The outline of [key] now. Goldens override it with the fixture's
/// symbols: `editorOutlineProvider.overrideWithBuild((ref, n) => data)`.
final editorOutlineProvider = NotifierProvider.autoDispose.family<EditorOutline, OutlineData, DocKey>(EditorOutline.new);

class EditorOutline extends Notifier<OutlineData> {
  EditorOutline(this.key);
  final DocKey key;
  final _cache = OutlineCache();

  OutlineData _compute(EditorDocs docs, EditorSession session) {
    final d = docs[key.path];
    final text = d?.ready == true ? d!.content : '';
    final list = _cache.of(text, languageOf(key.path));
    final hl = session.highlightLine;
    final line = hl != null && hl >= session.topLine ? hl : session.topLine;
    return OutlineData(list, currentSymbol(list, line));
  }

  @override
  OutlineData build() {
    final docs = ref.watch(editorDocsProvider(key.computer));
    final session = ref.watch(editorSessionProvider(key));
    void update() {
      final next = _compute(docs, session);
      if (!identical(next.entries, state.entries) || next.selected != state.selected) state = next;
    }

    docs.addListener(update);
    session.addListener(update);
    ref.onDispose(() {
      docs.removeListener(update);
      session.removeListener(update);
    });
    return _compute(docs, session);
  }
}

/// Asks the file on screen (P8) to show its Outline: the phone's quick bar.
final outlineAskProvider = NotifierProvider<OutlineAsk, int>(OutlineAsk.new);

class OutlineAsk extends Notifier<int> {
  @override
  int build() => 0;

  void ask() => state++;
}

/// P8: the Outline sheet (440 px, 18 px title, symbol tree with line numbers).
class LiveOutlineSheet extends StatelessWidget {
  const LiveOutlineSheet({super.key, required this.data, this.onSelect});

  final OutlineData data;
  final ValueChanged<OutlineEntry>? onSelect;

  @override
  Widget build(BuildContext context) {
    final list = data.entries;
    return PdSheet(
      height: 440,
      title: Mock.outlineTitle,
      titleStyle: PdText.sheetTitle.copyWith(fontSize: PdFontSize.s18),
      children: [
        const SizedBox(height: 6),
        if (list.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: PdSpace.s24, vertical: PdSpace.s8),
            child: Text(EditorTexts.outlineEmptyFile, style: PdText.small),
          )
        else
          Expanded(
            child: SingleChildScrollView(
              child: PdTree(
                children: [
                  for (var i = 0; i < list.length; i++)
                    _Tap(
                      onTap: onSelect == null ? null : () => onSelect!(list[i]),
                      child: PdTreeRow(
                        label: list[i].name,
                        depth: list[i].depth,
                        icon: PdIcons.list,
                        trailingText: list[i].line.toString(),
                        selected: i == data.selected,
                      ),
                    ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _Tap extends StatelessWidget {
  const _Tap({required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    if (onTap == null) return child;
    return InkWell(onTap: onTap, borderRadius: BorderRadius.circular(PdSize.treeRow / 2), child: child);
  }
}

/// Tablet: the Outline side panel of the active file tab ([docKey] null =
/// no file tab active: "Open a file to see its outline.").
class LiveOutlinePanel extends ConsumerWidget {
  const LiveOutlinePanel({super.key, required this.docKey});

  final DocKey? docKey;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final key = docKey;
    if (key == null) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const PdPanelHeader(WsMock.outlineHeader),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Text(WsMock.outlineEmpty, style: PdText.small),
          ),
        ],
      );
    }
    final data = ref.watch(editorOutlineProvider(key));
    final name = fileBaseName(key.path);
    final header = '${WsMock.outlineHeader} · ${name.toUpperCase()}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PdPanelHeader(header),
        if (data.entries.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Text(EditorTexts.outlineEmptyFile, style: PdText.small),
          )
        else
          Expanded(
            child: SingleChildScrollView(
              child: PdTree(children: [
                for (var i = 0; i < data.entries.length; i++)
                  PdTreeRow(
                    label: data.entries[i].name,
                    depth: data.entries[i].depth,
                    // The mockup's outline glyph is a bulleted list.
                    icon: Icons.format_list_bulleted,
                    selected: i == data.selected,
                    onTap: () => ref.read(editorSessionProvider(key)).reveal(data.entries[i].line),
                  ),
              ]),
            ),
          ),
      ],
    );
  }
}
