// Small helpers shared by the phone_a screens: router-safe navigation and the
// static "sheet over Sessions" backdrop used by the P2 / P3 / P3b pictures.
//
// Owner: phone_a screen builder.


import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../app/theme/tokens.dart';
import '../../../data/mock/fixtures.dart';
import '../../../ui/chrome/chrome.dart';

/// `context.go` when a GoRouter is above (the app), no-op otherwise (golden
/// tests render screens without a router).
void phoneAGo(BuildContext context, String location) => GoRouter.maybeOf(context)?.go(location);

/// `context.push` when a GoRouter is above.
void phoneAPush(BuildContext context, String location) => GoRouter.maybeOf(context)?.push(location);

/// `context.pushReplacement` when a GoRouter is above: the new page takes the
/// current one's place, so Back skips it (P3c → resumed session → Back = P1).
void phoneAReplace(BuildContext context, String location) =>
    GoRouter.maybeOf(context)?.pushReplacement(location);

/// Back: pops the router stack, or goes to [fallback] when there is nothing
/// to pop (deep link).
void phoneABack(BuildContext context, {String fallback = Routes.sessions}) {
  final router = GoRouter.maybeOf(context);
  if (router == null) {
    Navigator.maybePop(context);
    return;
  }
  if (router.canPop()) {
    router.pop();
  } else {
    router.go(fallback);
  }
}

/// Bottom padding of a sheet ([pdSheetBottom]).
double phoneASheetBottom(BuildContext context) => pdSheetBottom(context);

/// Static picture of a sheet state over the Sessions screen, as the mockup
/// draws it: the screen behind shows only the "Sessions" app bar, then the
/// .55 scrim over everything (status bar included), then [sheet] pinned to
/// the bottom.
class PhoneASheetBackdrop extends StatelessWidget {
  const PhoneASheetBackdrop({super.key, required this.sheet});

  final Widget sheet;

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
              const PdAppBar(title: Mock.t1Title),
            ],
          ),
          const Positioned.fill(child: PdScrim()),
          Positioned(left: 0, right: 0, bottom: 0, child: sheet),
        ],
      ),
    );
  }
}

