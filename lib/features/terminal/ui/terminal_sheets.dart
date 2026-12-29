// The terminal's bottom sheets, ported from the Tauri phone terminal
// (D-3): Links / Open link (localhost rewritten, with notes), Output as text,
// and Paste (when the clipboard has nothing to give).
//
// Owner: W3-C (terminal).

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/di/di.dart';
import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';
import '../links.dart';
import 'terminal_texts.dart';

/// Opens a link outside the app. Tests override it.
class TerminalUrlOpener extends Held<Future<bool> Function(Uri uri)> {
  const TerminalUrlOpener(super.it);
}

/// A sheet with a title and Done (Tauri `.sh-head`), its body scrolling.
class TerminalSheet extends StatelessWidget {
  const TerminalSheet({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final max = MediaQuery.sizeOf(context).height * .7;
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.only(bottom: inset),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: max),
        child: PdSheet(
          title: title,
          action: TerminalTexts.done,
          onAction: () => Navigator.of(context).maybePop(),
          bottomPadding: PdSpace.s16 + MediaQuery.paddingOf(context).bottom,
          children: [
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.fromLTRB(PdSpace.s24, PdSpace.s8, PdSpace.s24, 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Links" (every URL in the recent output, [all]) or "Open link" (one URL).
Future<void> showTerminalLinks(
  BuildContext context, {
  required List<LinkRow> rows,
  bool all = false,
  VoidCallback? onShowText,
}) {
  return showPdSheet<void>(context, (context) => TerminalLinksSheet(rows: rows, all: all, onShowText: onShowText));
}

class TerminalLinksSheet extends StatelessWidget {
  const TerminalLinksSheet({super.key, required this.rows, this.all = false, this.onShowText});

  final List<LinkRow> rows;
  final bool all;
  final VoidCallback? onShowText;

  @override
  Widget build(BuildContext context) {
    final open = context.read<TerminalUrlOpener>().it;
    return TerminalSheet(
      title: all ? TerminalTexts.linksTitle : TerminalTexts.linkTitle,
      children: [
        for (final r in rows)
          PdTap(
            onTap: () {
              final uri = Uri.tryParse(r.href);
              if (uri != null) open(uri);
            },
            radius: PdRadius.r8,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: PdSpace.s10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(r.href, style: PdText.body.copyWith(color: PdColors.primary)),
                  if (r.note != null) ...[
                    const SizedBox(height: PdSpace.s2),
                    Text(r.note!, style: PdText.small),
                  ],
                ],
              ),
            ),
          ),
        if (all) ...[
          if (rows.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: PdSpace.s10),
              child: Text(TerminalTexts.noLinks, style: PdText.small),
            ),
          const SizedBox(height: PdSpace.s8),
          PdButton(TerminalTexts.showText, expand: true, onPressed: onShowText),
        ],
      ],
    );
  }
}

/// "Output as text": the recent output as plain, selectable text.
Future<void> showTerminalText(BuildContext context, String text) =>
    showPdSheet<void>(context, (context) => TerminalTextSheet(text: text));

class TerminalTextSheet extends StatelessWidget {
  const TerminalTextSheet({super.key, required this.text});

  final String text;

  @override
  Widget build(BuildContext context) => TerminalSheet(
    title: TerminalTexts.textTitle,
    children: [
      Text(TerminalTexts.textNote, style: PdText.small),
      const SizedBox(height: PdSpace.s8),
      SelectableText(text, style: PdText.code.copyWith(color: PdColors.terminalText)),
    ],
  );
}

/// What the Paste sheet gives back: the text, and whether Enter follows.
typedef PastedText = ({String text, bool enter});

/// "Paste": a box to paste into with the phone's own Paste; Insert types
/// it, Send types it and presses Enter.
Future<PastedText?> showTerminalPaste(BuildContext context) =>
    showPdSheet<PastedText>(context, (context) => const TerminalPasteSheet());

class TerminalPasteSheet extends StatefulWidget {
  const TerminalPasteSheet({super.key});

  @override
  State<TerminalPasteSheet> createState() => _TerminalPasteSheetState();
}

class _TerminalPasteSheetState extends State<TerminalPasteSheet> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done(bool enter) => Navigator.of(context).pop<PastedText>((text: _text.text, enter: enter));

  @override
  Widget build(BuildContext context) => TerminalSheet(
    title: TerminalTexts.pasteTitle,
    children: [
      TextField(
        controller: _text,
        autofocus: true,
        minLines: 3,
        maxLines: 6,
        style: PdText.body,
        decoration: InputDecoration(
          hintText: TerminalTexts.pasteHint,
          hintStyle: PdText.body.copyWith(color: PdColors.muted),
          filled: true,
          fillColor: PdColors.high,
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(PdRadius.r8),
            borderSide: const BorderSide(color: PdColors.border),
          ),
        ),
      ),
      const SizedBox(height: PdSpace.s6),
      Text(TerminalTexts.pasteNote, style: PdText.small),
      const SizedBox(height: PdSpace.s12),
      Row(
        children: [
          Expanded(child: PdButton(TerminalTexts.insert, expand: true, onPressed: () => _done(false))),
          const SizedBox(width: PdSpace.s8),
          Expanded(child: PdButton.fill(TerminalTexts.send, expand: true, onPressed: () => _done(true))),
        ],
      ),
    ],
  );
}

void registerTerminalSheets(Deps deps) {
  deps.lazy<TerminalUrlOpener>((deps) => TerminalUrlOpener((uri) => launchUrl(uri, mode: LaunchMode.externalApplication)));
}
