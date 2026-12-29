// "Studio is offline. Last updated 14:03." with Reconnect: above anything
// shown from what this device kept while its computer cannot be reached.

import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';

class PdOfflineBar extends StatelessWidget {
  const PdOfflineBar(
    this.text, {
    super.key,
    this.onReconnect,
    this.busy = false,
    this.margin = const EdgeInsets.fromLTRB(PdSpace.s12, PdSpace.s8, PdSpace.s12, PdSpace.s4),
  });

  static const reconnect = 'Reconnect';

  final String text;
  final VoidCallback? onReconnect;

  /// On its way to the computer: a spinner instead of the cloud and the button.
  final bool busy;
  final EdgeInsets margin;

  @override
  Widget build(BuildContext context) => Container(
    margin: margin,
    padding: const EdgeInsets.fromLTRB(PdSpace.s12, PdSpace.s4, PdSpace.s4, PdSpace.s4),
    decoration: BoxDecoration(
      color: PdColors.elev,
      borderRadius: BorderRadius.circular(PdRadius.r12),
      border: Border.all(color: PdColors.border),
    ),
    constraints: const BoxConstraints(minHeight: 40),
    child: Row(
      children: [
        if (busy)
          const Padding(
            padding: EdgeInsets.all(2),
            child: SizedBox.square(
              dimension: 12,
              child: CircularProgressIndicator(strokeWidth: 1.5, color: PdColors.primary),
            ),
          )
        else
          const Icon(Icons.cloud_off, size: 16, color: PdColors.muted),
        const SizedBox(width: PdSpace.s8),
        Expanded(child: Text(text, style: PdText.small)),
        if (onReconnect != null && !busy)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: onReconnect,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: PdSpace.s10, vertical: PdSpace.s8),
              child: Text(
                reconnect,
                style: PdText.small.copyWith(color: PdColors.primary, fontWeight: FontWeight.w500),
              ),
            ),
          ),
      ],
    ),
  );
}
