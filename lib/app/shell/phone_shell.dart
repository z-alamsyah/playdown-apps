// Phone shell: the two top-level phone screens (P1 Sessions, P6 Computers)
// over the toolbar (quick_bar.dart), which is always there on them. Every
// other page has the round button at the edge instead.
//
// Owner: chrome components agent (may restyle internals with lib/ui/chrome
// widgets). The public API below is frozen: screens use it.

import 'package:material_ui/material_ui.dart';

import '../../data/mock/fixtures.dart';
import '../theme/tokens.dart';
import 'quick_bar.dart';

enum PhoneTab { sessions, computers }

class PhoneShell extends StatelessWidget {
  const PhoneShell({
    super.key,
    required this.tab,
    required this.child,
    this.fab,
    this.sessionsBadge = Mock.needsYouBadge,
  });

  final PhoneTab tab;

  /// Screen content between the status bar and the toolbar.
  final Widget child;

  /// Extended FAB above the toolbar.
  final Widget? fab;
  final int? sessionsBadge;

  /// Around the toolbar.
  static const side = PdSpace.s12;
  static const above = PdSpace.s8;
  static const below = PdSpace.s14;

  /// The room the toolbar takes above the system's buttons.
  static const toolbar = above + QuickBar.height + below;

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    return ColoredBox(
      color: PdColors.bg,
      child: Stack(
        children: [
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(height: pad.top),
              Expanded(
                child: MediaQuery.removePadding(
                  context: context,
                  removeTop: true,
                  removeBottom: true,
                  child: child,
                ),
              ),
              Padding(
                padding: EdgeInsets.fromLTRB(side, above, side, below + pad.bottom),
                child: QuickBar(
                  items: QuickItem.pages,
                  selected: switch (tab) {
                    PhoneTab.sessions => QuickItem.session,
                    PhoneTab.computers => QuickItem.computers,
                  },
                  badge: sessionsBadge,
                  onPick: QuickBarScope.maybeOf(context),
                ),
              ),
            ],
          ),
          if (fab != null)
            Positioned(right: PdSpace.s16, bottom: toolbar + PdSpace.s8 + pad.bottom, child: fab!),
        ],
      ),
    );
  }
}
