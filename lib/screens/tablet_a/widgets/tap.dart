// Tap helpers for the tablet_a screens.
//
// [TaTap] is a plain tap target without ink, for whole cards and tiles that
// have no ripple in the mockup. (PdTap keeps the inherited text style and
// the theme carries no Material line heights, so chrome components can take
// their own onTap too.)
//
// Owner: tablet_a screen builder.

import 'package:flutter/widgets.dart';


/// Opaque tap target without ink (keeps the child's text metrics).
class TaTap extends StatelessWidget {
  const TaTap({super.key, required this.child, this.onTap, this.semanticLabel});

  final Widget child;
  final VoidCallback? onTap;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => Semantics(
    button: onTap != null,
    label: semanticLabel,
    child: GestureDetector(behavior: HitTestBehavior.opaque, onTap: onTap, child: child),
  );
}
