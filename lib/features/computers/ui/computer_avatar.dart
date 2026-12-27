import 'package:flutter/widgets.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../ui/chrome/chrome.dart';
import '../data/computer_color.dart';
import 'computer_view.dart';

/// A computer's icon in its colour; grey while it is not connected.
class ComputerAvatar extends StatelessWidget {
  const ComputerAvatar(this.computer, {super.key, this.iconSize = PdSize.avatarIcon});

  final ComputerView computer;
  final double iconSize;

  @override
  Widget build(BuildContext context) {
    final color = computer.color.of(context);
    return PdAvatar(
      icon: PdIcons.pc,
      iconSize: iconSize,
      terminal: !computer.online,
      background: computer.online ? computerTint(color, .22, PdColors.elev) : null,
      foreground: computer.online ? color : null,
    );
  }
}
