// A computer's name and colour, as Edit computer and the last step of adding
// one ask them, and the colour picker.

import 'package:material_ui/material_ui.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';
import '../data/computer_color.dart';
import 'computer_view.dart';
import 'dialogs.dart' show ComputerTextField, computerDialogWidth;

class ComputerIdentityFields extends StatelessWidget {
  const ComputerIdentityFields({
    super.key,
    required this.name,
    required this.computerName,
    required this.color,
    required this.onColor,
    this.autofocus = false,
    this.onSubmitted,
  });

  final TextEditingController name;

  /// The computer's own name: used when [name] is left blank.
  final String computerName;
  final ComputerColor color;
  final ValueChanged<ComputerColor> onColor;
  final bool autofocus;
  final VoidCallback? onSubmitted;

  Future<void> _pick(BuildContext context) async {
    FocusScope.of(context).unfocus();
    final c = await showComputerColorPicker(context, color);
    if (c != null) onColor(c);
  }

  @override
  Widget build(BuildContext context) => Column(
    mainAxisSize: MainAxisSize.min,
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      ComputerTextField(
        controller: name,
        autofocus: autofocus,
        label: ComputerTexts.nameField,
        hint: computerName,
        onSubmitted: onSubmitted == null ? null : (_) => onSubmitted!(),
      ),
      const SizedBox(height: PdSpace.s8),
      Semantics(
        button: true,
        label: '${ComputerTexts.colorField}: ${color.label}',
        excludeSemantics: true,
        child: PdTap(
          key: const ValueKey('computer-color'),
          onTap: () => _pick(context),
          radius: PdRadius.r8,
          child: SizedBox(
            height: 52,
            child: Row(
              children: [
                Expanded(child: Text(ComputerTexts.colorField, style: PdText.body)),
                _Disc(color.of(context), size: 22),
                const SizedBox(width: PdSpace.s8),
                Text(color.label, style: PdText.body.copyWith(color: PdColors.muted)),
                const SizedBox(width: PdSpace.s4),
                const Icon(PdIcons.down, size: 20, color: PdColors.muted),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

class _Disc extends StatelessWidget {
  const _Disc(this.color, {required this.size, this.child});

  final Color color;
  final double size;
  final Widget? child;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    alignment: Alignment.center,
    decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    child: child,
  );
}

/// The ten colours; a tap picks one. Null when closed without picking.
Future<ComputerColor?> showComputerColorPicker(BuildContext context, ComputerColor current) =>
    showPdDialog<ComputerColor>(
      context,
      (ctx) => PdDialog(
        title: ComputerTexts.colorTitle,
        width: computerDialogWidth(ctx),
        children: [
          for (var row = 0; row < 2; row++)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: PdSpace.s16, vertical: PdSpace.s4),
              child: Row(
                children: [
                  for (final c in ComputerColor.values.skip(row * 5).take(5))
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: c == current,
                        label: c.label,
                        excludeSemantics: true,
                        child: PdTap(
                          key: ValueKey('color-${c.name}'),
                          onTap: () => Navigator.of(ctx).pop(c),
                          radius: PdRadius.r12,
                          child: Padding(
                            padding: const EdgeInsets.symmetric(vertical: PdSpace.s8),
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                _Disc(
                                  c.of(ctx),
                                  size: 40,
                                  child: c == current ? const Icon(PdIcons.check, size: 22, color: PdColors.bg) : null,
                                ),
                                const SizedBox(height: PdSpace.s6),
                                Text(
                                  c.label,
                                  maxLines: 1,
                                  style: PdText.small.copyWith(color: c == current ? PdColors.text : PdColors.muted),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
