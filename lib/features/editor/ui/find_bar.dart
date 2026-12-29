// The live find bar (T3b `.findbar`: "canRead | 2 of 4 | ↑ ↓ | Replace
// with… | Replace | All") with typed fields, and the Go to line bar in the
// same look. Same boxes as PdFindBar (lib/ui/chrome/code_view.dart); the
// replace half is left out where the file cannot be changed (view-only,
// preview).
//
// Owner: W4-C (editor).

import 'package:material_ui/material_ui.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../data/mock/fixtures.dart';
import '../../../ui/chrome/chrome.dart';
import '../data/editor_texts.dart';

class EditorFindBar extends StatefulWidget {
  const EditorFindBar({
    super.key,
    required this.query,
    required this.matchLabel,
    required this.onQuery,
    this.replacement = '',
    this.onReplacement,
    this.onPrev,
    this.onNext,
    this.onReplace,
    this.onReplaceAll,
    this.canReplace = true,
    this.autofocus = true,
  });

  final String query;
  final String matchLabel;
  final ValueChanged<String> onQuery;
  final String replacement;
  final ValueChanged<String>? onReplacement;
  final VoidCallback? onPrev;
  final VoidCallback? onNext;
  final VoidCallback? onReplace;
  final VoidCallback? onReplaceAll;
  final bool canReplace;
  final bool autofocus;

  @override
  State<EditorFindBar> createState() => _EditorFindBarState();
}

class _EditorFindBarState extends State<EditorFindBar> {
  late final _find = TextEditingController(text: widget.query);
  late final _replace = TextEditingController(text: widget.replacement);

  @override
  void didUpdateWidget(EditorFindBar old) {
    super.didUpdateWidget(old);
    if (widget.query != _find.text) _find.text = widget.query;
  }

  @override
  void dispose() {
    _find.dispose();
    _replace.dispose();
    super.dispose();
  }

  Widget _field(TextEditingController c, {required String hint, required bool active, required ValueChanged<String> onChanged, Key? key, VoidCallback? onSubmit}) {
    final style = active ? PdText.code.copyWith(height: null, color: PdColors.text) : PdText.crumbs.copyWith(color: PdColors.text);
    return Container(
      width: 220,
      height: 32,
      padding: const EdgeInsets.symmetric(horizontal: PdSpace.s10),
      alignment: Alignment.centerLeft,
      decoration: BoxDecoration(
        border: Border.all(color: active ? PdColors.primary : PdColors.outline, width: active ? 1.5 : 1),
        borderRadius: BorderRadius.circular(PdRadius.r8),
      ),
      child: TextField(
        key: key,
        controller: c,
        autofocus: active && widget.autofocus && c.text.isEmpty,
        style: style,
        cursorColor: PdColors.primary,
        autocorrect: false,
        enableSuggestions: false,
        textInputAction: TextInputAction.search,
        onChanged: onChanged,
        onSubmitted: (_) => onSubmit?.call(),
        decoration: InputDecoration.collapsed(hintText: hint, hintStyle: PdText.crumbs.copyWith(color: PdColors.faint)),
      ),
    );
  }

  Widget _arrow(IconData icon, VoidCallback? onTap, String tip) => Tooltip(
    message: tip,
    child: GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(height: PdSize.toolbarButton, width: 6 + 9 + 6, child: Icon(icon, size: 13, color: PdColors.muted)),
    ),
  );

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(width: PdSpace.s8);
    return Container(
      height: PdSize.findBar,
      padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12),
      decoration: const BoxDecoration(color: PdColors.low, border: Border(bottom: BorderSide(color: PdColors.border))),
      child: Row(
        children: [
          _field(
            _find,
            key: const ValueKey('editor-find-field'),
            hint: EditorTexts.findHint,
            active: true,
            onChanged: widget.onQuery,
            onSubmit: widget.onNext,
          ),
          gap,
          Text(widget.matchLabel, style: PdText.crumbs),
          gap,
          _arrow(PdIcons.up, widget.onPrev, 'Previous'),
          gap,
          _arrow(PdIcons.arrowDown, widget.onNext, 'Next'),
          if (widget.canReplace) ...[
            gap,
            _field(
              _replace,
              key: const ValueKey('editor-replace-field'),
              hint: Mock.replacePlaceholder,
              active: false,
              onChanged: (v) => widget.onReplacement?.call(v),
              onSubmit: widget.onReplace,
            ),
            gap,
            PdToolbarButton(label: Mock.replace, onPressed: widget.onReplace),
            gap,
            PdToolbarButton(label: Mock.replaceAll, onPressed: widget.onReplaceAll),
          ],
        ],
      ),
    );
  }
}

/// "Go to line" bar (same look as the find bar).
class EditorGoToLineBar extends StatefulWidget {
  const EditorGoToLineBar({super.key, required this.lineCount, required this.onGo});

  final int lineCount;
  final ValueChanged<int> onGo;

  @override
  State<EditorGoToLineBar> createState() => _EditorGoToLineBarState();
}

class _EditorGoToLineBarState extends State<EditorGoToLineBar> {
  final _ctl = TextEditingController();
  bool _bad = false;

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  void _go() {
    final n = int.tryParse(_ctl.text.trim());
    if (n == null || n < 1 || n > widget.lineCount) {
      setState(() => _bad = true);
      return;
    }
    widget.onGo(n);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: PdSize.findBar,
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: const BoxDecoration(color: PdColors.low, border: Border(bottom: BorderSide(color: PdColors.border))),
      child: Row(children: [
        Container(
          width: 120,
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          alignment: Alignment.centerLeft,
          decoration: BoxDecoration(
            border: Border.all(color: _bad ? PdColors.danger : PdColors.primary, width: 1.5),
            borderRadius: BorderRadius.circular(PdRadius.r8),
          ),
          child: TextField(
            key: const ValueKey('editor-goto-field'),
            controller: _ctl,
            autofocus: true,
            keyboardType: TextInputType.number,
            style: PdText.code.copyWith(height: null),
            cursorColor: PdColors.primary,
            decoration: InputDecoration.collapsed(
              hintText: EditorTexts.goToLineHint,
              hintStyle: PdText.crumbs.copyWith(color: PdColors.faint),
            ),
            onChanged: (_) => _bad ? setState(() => _bad = false) : null,
            onSubmitted: (_) => _go(),
          ),
        ),
        const SizedBox(width: PdSpace.s8),
        Text(EditorTexts.noSuchLine(widget.lineCount), style: PdText.crumbs.copyWith(color: _bad ? PdColors.danger : PdColors.muted)),
      ]),
    );
  }
}
