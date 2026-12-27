// Dialogs and the ⋮ menu of a paired computer: Edit (name, colour), Access (read-only,
// D-5), Keep connected, Companion version, Forget (D-6), Open another
// folder (workspace_open) and the Removed dialog (D-3, ported from the Tauri
// app: TabletApp.svelte "Removed from {name}").
//
// Owner: W1-D (pairing + computers UI).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';
import '../data/computer_color.dart';
import 'computer_view.dart';
import 'identity_fields.dart';
import 'providers.dart';

/// The computers list (the router maps it to `/t/computers` on tablets).
const computersLocation = '/computers';

/// Goes to the computers list, when a router is present.
void goComputers(BuildContext context) => GoRouter.maybeOf(context)?.go(computersLocation);

/// The router shows a pairing screen (`/pair…`, `/t/pair…`): pairing again
/// is how a removed computer comes back, so the Removed dialog must not
/// leave it (a pairing link opened for that computer would be lost).
bool onPairingRoute(BuildContext context) {
  final router = GoRouter.maybeOf(context);
  if (router == null) return false;
  final path = router.routerDelegate.currentConfiguration.uri.path;
  return path == '/pair' || path.startsWith('/pair/') || path == '/t/pair' || path.startsWith('/t/pair/');
}

double computerDialogWidth(BuildContext context) =>
    (MediaQuery.sizeOf(context).width - 2 * PdSpace.s24).clamp(0, PdSize.dialogWidth).toDouble();

/// An underlined text field in the dialog style .
class ComputerTextField extends StatelessWidget {
  const ComputerTextField({
    super.key,
    required this.controller,
    this.hint,
    this.label,
    this.mono = false,
    this.autofocus = false,
    this.onSubmitted,
    this.onChanged,
    this.keyboardType,
    this.textCapitalization = TextCapitalization.none,
    this.enabled = true,
    this.obscure = false,
  });

  final TextEditingController controller;
  final String? hint;
  final String? label;
  final bool mono;
  final bool autofocus;
  final ValueChanged<String>? onSubmitted;
  final ValueChanged<String>? onChanged;
  final TextInputType? keyboardType;
  final TextCapitalization textCapitalization;
  final bool enabled;

  /// A password.
  final bool obscure;

  @override
  Widget build(BuildContext context) {
    final style = mono
        ? PdText.body.copyWith(fontFamily: PdFonts.mono, fontFamilyFallback: PdFonts.monoFallback)
        : PdText.body;
    return TextField(
      controller: controller,
      autofocus: autofocus,
      enabled: enabled,
      obscureText: obscure,
      autocorrect: false,
      enableSuggestions: false,
      keyboardType: keyboardType,
      textCapitalization: textCapitalization,
      style: style,
      cursorColor: PdColors.primary,
      onSubmitted: onSubmitted,
      onChanged: onChanged,
      decoration: InputDecoration(
        isDense: true,
        labelText: label,
        labelStyle: PdText.where,
        floatingLabelStyle: PdText.where.copyWith(color: PdColors.primary),
        hintText: hint,
        hintStyle: style.copyWith(color: PdColors.faint),
        enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: PdColors.outline)),
        focusedBorder: const UnderlineInputBorder(borderSide: BorderSide(color: PdColors.primary)),
        disabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: PdColors.border)),
      ),
    );
  }
}

/// Edit computer: its name and colour on this device (the computer keeps its
/// own name). A blank name goes back to the computer's.
Future<void> showEditComputer(BuildContext context, WidgetRef ref, ComputerView c) async {
  final r = await showPdDialog<({String name, ComputerColor color})>(context, (ctx) => _EditDialog(computer: c));
  if (r == null) return;
  await saveComputerIdentity(ref, c.id, computerName: c.computerName, name: r.name, color: r.color);
}

/// Saves what the name and colour fields say.
Future<void> saveComputerIdentity(
  WidgetRef ref,
  String id, {
  required String computerName,
  required String name,
  required ComputerColor color,
}) => ref
    .read(computerActionsProvider)
    .edit(id, alias: name.trim() == computerName ? '' : name.trim(), color: color);

class _EditDialog extends StatefulWidget {
  const _EditDialog({required this.computer});

  final ComputerView computer;

  @override
  State<_EditDialog> createState() => _EditDialogState();
}

class _EditDialogState extends State<_EditDialog> {
  late final _name = TextEditingController(text: widget.computer.name);
  late ComputerColor _color = widget.computer.color;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _save() => Navigator.of(context).pop((name: _name.text, color: _color));

  @override
  Widget build(BuildContext context) => PdDialog(
    title: ComputerTexts.editTitle,
    width: computerDialogWidth(context),
    children: [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: PdSpace.s24),
        child: ComputerIdentityFields(
          name: _name,
          computerName: widget.computer.computerName,
          color: _color,
          onColor: (c) => setState(() => _color = c),
          onSubmitted: _save,
        ),
      ),
      PdFullButtons(
        row: true,
        children: [
          PdButton(
            ComputerTexts.cancel,
            size: PdButtonSize.large,
            expand: true,
            onPressed: () => Navigator.of(context).pop(),
          ),
          PdButton.fill(ComputerTexts.save, size: PdButtonSize.large, expand: true, onPressed: _save),
        ],
      ),
    ],
  );
}

/// D-5: access is read-only on the phone.
Future<void> showAccessInfo(BuildContext context, ComputerView c) => showPdConfirm<bool>(
  context,
  title: c.accessLabel,
  message: '${ComputerTexts.accessHelp}.',
  actions: const [PdDialogAction(ComputerTexts.ok, true)],
);

/// Confirms, then forgets [c] (self-unpair first when the computer supports
/// it). True when it was forgotten.
Future<bool> confirmForgetComputer(BuildContext context, WidgetRef ref, ComputerView c) async {
  final ok = await showPdConfirm<bool>(
    context,
    title: ComputerTexts.forgetTitle,
    message: ComputerTexts.forgetBody,
    actions: const [
      PdDialogAction(ComputerTexts.keep, false),
      PdDialogAction(ComputerTexts.forget, true, danger: true),
    ],
  );
  if (ok != true) return false;
  await ref.read(computerActionsProvider).forget(c.id);
  return true;
}

/// "Removed from {name}": the only way out is back to the computers list.
Future<void> showRemovedDialog(BuildContext context, String name) => showPdDialog<void>(
  context,
  dismissible: false,
  (ctx) => PdConfirmDialog<bool>(
    title: ComputerTexts.removedTitle(name),
    message: ComputerTexts.removedBody,
    width: computerDialogWidth(ctx),
    actions: const [PdDialogAction(ComputerTexts.backToComputers, true, style: PdButtonStyle.text)],
  ),
);

/// Shows the Removed dialog once per computer when the computer (any, or
/// only [computerId]) removes this device. Place it under a router and a
/// Navigator (a screen body, or the app's builder).
class RemovedComputerListener extends ConsumerStatefulWidget {
  const RemovedComputerListener({super.key, required this.child, this.computerId, this.dialogContext});

  final Widget child;

  /// Only this computer (P7 / T5 detail); null = every computer.
  final String? computerId;

  /// Where the dialog opens when this listener sits above the Navigator
  /// (the app's builder: the router's navigator context). Null = this
  /// widget's own context.
  final BuildContext? Function()? dialogContext;

  @override
  ConsumerState<RemovedComputerListener> createState() => _RemovedComputerListenerState();
}

class _RemovedComputerListenerState extends ConsumerState<RemovedComputerListener> {
  bool _showing = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _check(ref.read(removedComputersProvider)));
  }

  void _check(Set<String> removed) {
    if (!mounted || _showing) return;
    final ctx = widget.dialogContext == null ? context : widget.dialogContext!();
    if (ctx == null || !ctx.mounted) {
      // The navigator is not built yet (first frame): look again after it.
      if (removed.isNotEmpty) {
        WidgetsBinding.instance.addPostFrameCallback((_) => _check(ref.read(removedComputersProvider)));
      }
      return;
    }
    for (final id in removed) {
      if (widget.computerId != null && id != widget.computerId) continue;
      if (!ref.read(removedShownProvider.notifier).claim(id)) continue;
      final name = ref.read(computerViewProvider(id))?.name ?? 'the computer';
      _showing = true;
      showRemovedDialog(ctx, name).then((_) {
        _showing = false;
        if (mounted && ctx.mounted && !onPairingRoute(ctx)) goComputers(ctx);
      });
      return;
    }
  }

  @override
  Widget build(BuildContext context) {
    ref.listen(removedComputersProvider, (_, next) => _check(next));
    return widget.child;
  }
}

/// "Open another folder…": a typed path → `workspace_open`, waiting for the
/// new window. Returns the new window's `ws` (null when cancelled).
Future<String?> showOpenFolderDialog(BuildContext context, WidgetRef ref, String computerId) =>
    showPdDialog<String>(context, (ctx) => _OpenFolderDialog(computerId: computerId, width: computerDialogWidth(ctx)));

class _OpenFolderDialog extends ConsumerStatefulWidget {
  const _OpenFolderDialog({required this.computerId, required this.width});

  final String computerId;
  final double width;

  @override
  ConsumerState<_OpenFolderDialog> createState() => _OpenFolderDialogState();
}

class _OpenFolderDialogState extends ConsumerState<_OpenFolderDialog> {
  final _ctl = TextEditingController();
  bool _opening = false;
  String _error = '';

  @override
  void dispose() {
    _ctl.dispose();
    super.dispose();
  }

  Future<void> _open() async {
    final root = _ctl.text.trim();
    if (root.isEmpty || _opening) return;
    setState(() {
      _opening = true;
      _error = '';
    });
    try {
      final ws = await ref.read(computerActionsProvider).openFolder(widget.computerId, root);
      if (mounted) Navigator.of(context).pop(ws);
    } on OpenFolderError catch (e) {
      if (mounted) setState(() => _error = e.text);
    } finally {
      if (mounted) setState(() => _opening = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final online = ref.watch(computerViewProvider(widget.computerId))?.online ?? false;
    return PdDialog(
      title: ComputerTexts.openFolderTitle,
      width: widget.width,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: PdSpace.s24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ComputerTextField(
                controller: _ctl,
                autofocus: true,
                mono: true,
                label: ComputerTexts.openFolderField,
                hint: ComputerTexts.openFolderHint,
                keyboardType: TextInputType.url,
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _open(),
              ),
              const SizedBox(height: PdSpace.s10),
              Text(
                ComputerTexts.openFolderHelp,
                style: PdText.small.copyWith(height: PdLineHeight.preview),
              ),
              if (_error.isNotEmpty) ...[
                const SizedBox(height: PdSpace.s10),
                Text(
                  _error,
                  style: PdText.where.copyWith(color: PdColors.danger, height: PdLineHeight.preview),
                ),
              ],
            ],
          ),
        ),
        PdFullButtons(
          row: true,
          children: [
            PdButton(
              ComputerTexts.cancel,
              size: PdButtonSize.large,
              expand: true,
              onPressed: () => Navigator.of(context).pop(),
            ),
            Opacity(
              opacity: (!online || _opening || _ctl.text.trim().isEmpty) ? .38 : 1,
              child: PdButton.fill(
                _opening ? ComputerTexts.opening : ComputerTexts.open,
                size: PdButtonSize.large,
                expand: true,
                onPressed: (!online || _opening || _ctl.text.trim().isEmpty) ? null : _open,
              ),
            ),
          ],
        ),
      ],
    );
  }
}

/// Opens a recent (closed) folder on the computer; errors in a dialog.
Future<void> openRecentFolder(BuildContext context, WidgetRef ref, String computerId, String root) async {
  try {
    await ref.read(computerActionsProvider).openFolder(computerId, root);
  } on OpenFolderError catch (e) {
    if (!context.mounted) return;
    await showPdConfirm<bool>(
      context,
      title: ComputerTexts.openFailedTitle,
      message: e.text,
      actions: const [PdDialogAction(ComputerTexts.ok, true)],
    );
  }
}

/// The P7 ⋮ menu (MK caption: Rename (now Edit), Access (view only / full), Keep
/// connected (per computer), Companion version, Forget).
List<PdMenuEntry> computerMenuEntries({
  required ComputerView computer,
  required bool keepConnected,
  required VoidCallback onEdit,
  required VoidCallback onAccess,
  required VoidCallback onKeepConnected,
  required VoidCallback onForget,
  bool showKeepConnected = true,
}) => [
  PdMenuEntry.item(icon: PdIcons.edit, label: ComputerTexts.editTitle, onTap: onEdit),
  PdMenuEntry.item(icon: PdIcons.shield, label: 'Access: ${computer.accessLabel}', onTap: onAccess),
  // Not on iOS: no background connection there (D-15, REL-2).
  if (showKeepConnected)
    PdMenuEntry.item(icon: PdIcons.link, label: 'Keep connected: ${keepConnected ? 'On' : 'Off'}', onTap: onKeepConnected),
  PdMenuEntry.item(icon: PdIcons.info, label: '${ComputerTexts.companion} ${computer.version ?? '–'}'),
  const PdMenuEntry.divider(),
  PdMenuEntry.item(icon: PdIcons.close, label: ComputerTexts.forget, danger: true, onTap: onForget),
];
