// T3b / T3c live: the content of a tablet file tab. Drop-in for the mock
// EditorPane (lib/screens/tablet_b/widgets/panes.dart), started from a copy
// so the look stays: `.etb` toolbar (Edit | Preview segment, Annotate,
// Find, Go to line, Changes, Save, ⋮) above the editor area (EditorBody).
// ⋮: Format JSON / Minify JSON (JSON files), Zoom in / out, Copy path,
// Copy relative path Open in Browser (a page).
// View-only: no Save, no Annotate, read view only.
//
// Owner: W4-C (editor).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../data/mock/fixtures.dart';
import '../../../screens/tablet_b/widgets/glyphs.dart' show Sprite, WsToolButton;
import '../../../ui/chrome/chrome.dart';
import '../data/doc_store.dart';
import '../data/editor_link.dart';
import '../data/editor_prefs.dart';
import '../data/editor_session.dart';
import '../data/editor_texts.dart';
import '../data/file_kind.dart';
import '../../browser/data/file_site.dart' show opensInBrowser;
import '../../browser/ui/open_browser.dart' show openFilePage;
import '../../downloads/ui/download_texts.dart';
import 'editor_actions.dart';
import 'editor_body.dart';

class LiveEditorPane extends ConsumerWidget {
  const LiveEditorPane({super.key, required this.computer, required this.root, required this.path, this.line});

  final String computer;

  /// The workspace folder (absolute path on the computer).
  final String root;

  /// The file (absolute path on the computer).
  final String path;

  /// Line (from 1) to show and mark when the tab opens (search results).
  final int? line;

  /// Below this pane width the tools show icons only (as the mock pane).
  static const double compactBelow = 720;

  DocKey get docKey => DocKey(computer, path);

  void _menu(BuildContext context, WidgetRef ref, EditorActions a) {
    final box = context.findRenderObject() as RenderBox?;
    final screen = MediaQuery.sizeOf(context);
    final origin = box?.localToGlobal(Offset.zero) ?? Offset.zero;
    showPdMenu(
      context,
      right: screen.width - origin.dx - (box?.size.width ?? 0) + 4,
      top: origin.dy + (box?.size.height ?? 0),
      entries: [
        if (a.isJson && !a.viewOnly) ...[
          PdMenuEntry.item(icon: PdIcons.list, label: EditorTexts.formatJson, onTap: () => a.json(format: true)),
          PdMenuEntry.item(icon: PdIcons.list, label: EditorTexts.minifyJson, onTap: () => a.json(format: false)),
        ],
        PdMenuEntry.item(icon: PdIcons.max, label: EditorTexts.zoomIn, onTap: () => a.zoom(1)),
        PdMenuEntry.item(icon: PdIcons.min, label: EditorTexts.zoomOut, onTap: () => a.zoom(-1)),
        if (opensInBrowser(path))
          PdMenuEntry.item(
            icon: PdIcons.globe,
            label: EditorTexts.openInBrowser,
            onTap: () => openFilePage(context, ref, computer, path, root: root),
          ),
        PdMenuEntry.item(icon: PdIcons.download, label: DownloadTexts.download, onTap: a.download),
        PdMenuEntry.item(icon: PdIcons.link, label: EditorTexts.copyPath, onTap: () => a.copyPath()),
        PdMenuEntry.item(icon: PdIcons.link, label: EditorTexts.copyRelativePath, onTap: () => a.copyPath(relative: true)),
      ],
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) => LayoutBuilder(
    builder: (context, c) => _build(context, ref, compact: c.maxWidth < compactBelow),
  );

  Widget _build(BuildContext context, WidgetRef ref, {required bool compact}) {
    final docs = ref.watch(editorDocsProvider(computer));
    final session = ref.watch(editorSessionProvider(docKey));
    final settings = ref.watch(editorSettingsProvider);
    final viewOnly = ref.watch(editorReadOnlyProvider(computer));
    final actions = EditorActions(ref, docKey, root: root);
    final image = isImageFile(path);
    return ListenableBuilder(
      listenable: Listenable.merge([docs, session]),
      builder: (context, _) {
        final d = docs[path];
        final ready = d?.ready ?? false;
        final hasPreview = hasPreviewFor(path);
        final previewOn = session.preview(byDefault: settings.markdownPreview);
        final small = compact && !previewOn;
        final left = <Widget>[
          PdSegmented(
            small: true,
            width: 170,
            selected: previewOn ? 1 : 0,
            segments: [for (final m in Mock.editorModes) PdSegment(m)],
            onChanged: (i) => hasPreview ? session.setPreview(i == 1) : null,
          ),
          if (!viewOnly)
            WsToolButton(
              label: Mock.editorTools[0].$1,
              compact: small,
              sprite: Sprite.comment,
              on: session.annotate,
              onPressed: ready
                  ? () {
                      if (previewOn) session.setPreview(false);
                      session.toggleAnnotate();
                    }
                  : null,
            ),
          WsToolButton(
            label: Mock.editorTools[1].$1,
            compact: small,
            sprite: Sprite.search,
            on: session.find,
            onPressed: ready
                ? () {
                    if (previewOn) session.setPreview(false);
                    session.toggleFind();
                  }
                : null,
          ),
          if (!previewOn) ...[
            WsToolButton(
              label: Mock.editorTools[2].$1,
              compact: small,
              sprite: Sprite.hash,
              on: session.goToLine,
              onPressed: ready ? session.toggleGoToLine : null,
            ),
            WsToolButton(
              label: Mock.editorTools[3].$1,
              compact: small,
              sprite: Sprite.diff,
              on: session.changes,
              onPressed: ready ? session.toggleChanges : null,
            ),
          ],
        ];
        final tools = <Widget>[
          Expanded(
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (var i = 0; i < left.length; i++) ...[
                  if (i > 0) const SizedBox(width: PdSpace.s4),
                  left[i],
                ],
              ]),
            ),
          ),
          if (!previewOn && !image) ...[
            if (!viewOnly)
              PdButton.fill(
                Mock.save,
                key: const ValueKey('editor-save'),
                size: PdButtonSize.small,
                onPressed: (d?.dirty ?? false) && !(d?.saving ?? false) ? () => actions.save(context) : null,
              ),
            Builder(builder: (context) => PdIconButton(PdIcons.more, tooltip: EditorTexts.more, onPressed: () => _menu(context, ref, actions))),
          ],
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!image) PdEditorToolbar(children: tools),
            Expanded(
              child: EditorBody(computer: computer, root: root, path: path, layout: EditorLayout.tablet, initialLine: line),
            ),
          ],
        );
      },
    );
  }
}

bool hasPreviewFor(String path) => hasPreview(path);
