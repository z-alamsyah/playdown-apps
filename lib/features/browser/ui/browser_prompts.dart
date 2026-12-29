// The questions of a page as dialogs.

import 'package:material_ui/material_ui.dart';

import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';
import '../../computers/ui/dialogs.dart' show ComputerTextField;
import '../data/browser_controller.dart';
import 'browser_texts.dart';

class ScreenPrompts implements BrowserPrompts {
  ScreenPrompts(this._context);

  /// The screen's context, null once it is gone.
  final BuildContext? Function() _context;

  @override
  Future<bool> badCertificate(String host, String why) async =>
      await _ask<bool>(BrowserTexts.certTitle(host), BrowserTexts.certBody(why), const [
        PdDialogAction(BrowserTexts.cancel, false, style: PdButtonStyle.fill),
        PdDialogAction(BrowserTexts.certOpen, true, danger: true),
      ]) ??
      false;

  @override
  Future<void> alert(String host, String message) =>
      _ask<bool>(BrowserTexts.says(host), message, const [PdDialogAction(BrowserTexts.ok, true)]);

  @override
  Future<bool> confirm(String host, String message) async =>
      await _ask<bool>(BrowserTexts.says(host), message, const [
        PdDialogAction(BrowserTexts.cancel, false),
        PdDialogAction(BrowserTexts.ok, true, style: PdButtonStyle.fill),
      ]) ??
      false;

  @override
  Future<String?> prompt(String host, String message, String initial) async => (await _fields(
    title: BrowserTexts.says(host),
    message: message,
    fields: [('', initial, false)],
    done: BrowserTexts.ok,
  ))?.first;

  @override
  Future<(String, String)?> password(String host, String realm) async {
    final v = await _fields(
      title: BrowserTexts.passwordTitle(host),
      message: realm,
      fields: const [(BrowserTexts.userField, '', false), (BrowserTexts.passwordField, '', true)],
      done: BrowserTexts.signIn,
    );
    return v == null ? null : (v[0], v[1]);
  }

  @override
  void notice(String text) {
    final c = _context();
    if (c == null) return;
    ScaffoldMessenger.of(c)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text(text, style: PdText.body),
        backgroundColor: PdColors.highest,
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 3),
      ));
  }

  Future<T?> _ask<T>(String title, String message, List<PdDialogAction<T>> actions) async {
    final c = _context();
    return c == null ? null : showPdConfirm<T>(c, title: title, message: message, actions: actions);
  }

  Future<List<String>?> _fields({
    required String title,
    required String message,
    required List<(String, String, bool)> fields,
    required String done,
  }) async {
    final c = _context();
    if (c == null) return null;
    return showPdDialog<List<String>>(c, (_) => _FieldsDialog(title: title, message: message, fields: fields, done: done));
  }
}

class _FieldsDialog extends StatefulWidget {
  const _FieldsDialog({required this.title, required this.message, required this.fields, required this.done});

  final String title;
  final String message;

  /// Label, first value, hidden.
  final List<(String, String, bool)> fields;
  final String done;

  @override
  State<_FieldsDialog> createState() => _FieldsDialogState();
}

class _FieldsDialogState extends State<_FieldsDialog> {
  late final _values = [for (final f in widget.fields) TextEditingController(text: f.$2)];

  @override
  void dispose() {
    for (final v in _values) {
      v.dispose();
    }
    super.dispose();
  }

  void _done() => Navigator.of(context).pop([for (final v in _values) v.text]);

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: PdDialog(
      title: widget.title,
      width: (MediaQuery.sizeOf(context).width - 2 * PdSpace.s24).clamp(0, PdSize.dialogWidth).toDouble(),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: PdSpace.s24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (widget.message.isNotEmpty) Text(widget.message, style: PdText.sheetSub),
              for (final (i, f) in widget.fields.indexed) ...[
                const SizedBox(height: PdSpace.s10),
                ComputerTextField(
                  controller: _values[i],
                  label: f.$1.isEmpty ? null : f.$1,
                  autofocus: i == 0,
                  obscure: f.$3,
                  onSubmitted: i == widget.fields.length - 1 ? (_) => _done() : null,
                ),
              ],
            ],
          ),
        ),
        PdFullButtons(
          row: true,
          children: [
            PdButton(BrowserTexts.cancel, size: PdButtonSize.large, expand: true, onPressed: () => Navigator.of(context).pop()),
            PdButton.fill(widget.done, size: PdButtonSize.large, expand: true, onPressed: _done),
          ],
        ),
      ],
    ),
  );
}
