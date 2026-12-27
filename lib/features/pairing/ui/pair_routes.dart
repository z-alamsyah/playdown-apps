// Locations of the pairing screens and the navigation between them.
// The router (integrator) maps:
//   /pair       → PairAddScreen(link: pairLinkFromUri(state.uri))
//   /pair/scan  → PairScanScreen()
//   /pair/wait  → PairProgressScreen()
// and the tablet twins /t/pair, /t/pair/scan, /t/pair/wait to the same
// screens (they adapt to the width).
//
// Owner: W1-D (pairing + computers UI).

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../../app/shell/adaptive.dart';
import '../data/pairing.dart';

abstract final class PairRoutes {
  static const add = '/pair';
  static const scan = '/pair/scan';
  static const wait = '/pair/wait';

  static const tAdd = '/t/pair';
  static const tScan = '/t/pair/scan';
  static const tWait = '/t/pair/wait';

  /// [phone] (one of the phone locations above) for the current layout.
  static String forLayout(BuildContext context, String phone) => isTabletLayout(context) ? '/t$phone' : phone;
}

/// Opens the Add screen (P0 "Pair a computer", P6 FAB, T5 "Add").
void openPairing(BuildContext context) => GoRouter.maybeOf(context)?.push(PairRoutes.forLayout(context, PairRoutes.add));

void pushPairScan(BuildContext context) => GoRouter.maybeOf(context)?.push(PairRoutes.forLayout(context, PairRoutes.scan));

void pushPairWait(BuildContext context) => GoRouter.maybeOf(context)?.push(PairRoutes.forLayout(context, PairRoutes.wait));

/// The scanner hands over to the progress screen (Back then returns to Add).
void replaceWithPairWait(BuildContext context) =>
    GoRouter.maybeOf(context)?.pushReplacement(PairRoutes.forLayout(context, PairRoutes.wait));

/// Back one screen; [fallback] when there is nothing to pop.
void pairBack(BuildContext context, {String fallback = '/computers'}) {
  final router = GoRouter.maybeOf(context);
  if (router == null) {
    Navigator.maybeOf(context)?.maybePop();
    return;
  }
  if (router.canPop()) {
    router.pop();
  } else {
    router.go(fallback);
  }
}

/// A `playdown://pair?c=…&a=…&n=…` deep link as the router sees it: the
/// query on any path (`/?c=…`, `/pair?c=…`). Null when it is not a pairing link.
PairLink? pairLinkFromUri(Uri uri) {
  final q = uri.queryParametersAll;
  if (!q.containsKey('c') || !q.containsKey('a')) return null;
  try {
    return parsePairLink('playdown://pair?${uri.query}');
  } catch (_) {
    return null;
  }
}
