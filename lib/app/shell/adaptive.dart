// Phone vs tablet decision. shortestSide >= 600 → tablet shell (left rail +
// folder bar + content); otherwise the phone shell. Orientation does not
// change the class (shortestSide is the same in portrait and landscape).
// Owner: foundation.

import 'package:flutter/widgets.dart';

const double kTabletShortestSide = 600;

bool isTabletSize(Size size) => size.shortestSide >= kTabletShortestSide;

bool isTabletLayout(BuildContext context) => isTabletSize(MediaQuery.sizeOf(context));

/// Holds the current layout class so the router can re-run its redirect when
/// the window changes class (foldables, split-screen, iPad multitasking).
class LayoutClass extends ChangeNotifier {
  bool _tablet = false;
  bool _known = false;

  bool get isTablet => _tablet;
  bool get isKnown => _known;

  void update(bool tablet) {
    if (_known && tablet == _tablet) return;
    _tablet = tablet;
    _known = true;
    // Notify after the frame: the router listens and may rebuild.
    WidgetsBinding.instance.addPostFrameCallback((_) => notifyListeners());
  }
}

final LayoutClass layoutClass = LayoutClass();
