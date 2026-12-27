// The quick way into the browser from the other screens: the tablet's rail
// ([openBrowser]) and the phone's toolbar (quick_bar.dart). It opens over the
// screen it was called from, which stays as it is, so going back is one tap.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/router.dart';
import '../../../app/shell/adaptive.dart';
import '../../../app/shell/open_pages.dart';
import '../../../app/shell/quick_where.dart';
import '../../computers/ui/providers.dart' show computerViewsProvider;
import '../../prefs/prefs_store.dart';
import '../data/browser_controller.dart';
import '../data/file_site.dart';

/// The computer whose browser opens: the one with pages open now (they would
/// be lost by going to another), else [near] (the session's or folder's), else
/// one with tabs kept from before, else any; connected ones first. Null when
/// no computer is saved.
String? browserComputer(WidgetRef ref, {String? near}) {
  final all = ref.read(computerViewsProvider);
  final now = ref.read(browserProvider);
  bool known(String id) => all.any((c) => c.id == id);
  if (now.tabs.any((t) => !t.blank) && known(now.computer)) return now.computer;
  if (near != null) return near;
  final kept = ref.read(prefsStoreProvider).get(browserTabsPref);
  final order = [...all.where((c) => c.online), ...all.where((c) => !c.online)];
  for (final c in order) {
    if (kept.containsKey(c.id)) return c.id;
  }
  return order.isEmpty ? null : order.first.id;
}

/// The pages kept open (or to open again) in the browser of computer [cid].
int browserTabCount(WidgetRef ref, String cid) {
  final now = ref.read(browserProvider);
  if (now.computer == cid) return now.tabs.where((t) => !t.blank).length;
  final kept = ref.read(prefsStoreProvider).get(browserTabsPref)[cid];
  final tabs = kept is Map ? kept['tabs'] : null;
  return tabs is List ? tabs.where((t) => t is Map && '${t['url'] ?? ''}'.isNotEmpty).length : 0;
}

/// The computer whose browser opens. [near]'s, unless pages of another
/// one are open now; then, and with no [near], the person picks. Null = none.
Future<String?> pickBrowserComputer(BuildContext context, WidgetRef ref, {String? near}) async {
  final now = ref.read(browserProvider);
  final elsewhere =
      now.computer != near &&
      now.tabs.any((t) => !t.blank) &&
      ref.read(computerViewsProvider).any((c) => c.id == now.computer);
  if (near != null && !elsewhere) return near;
  return askComputer(context, ref, title: 'Browser on which computer?', tabs: true);
}

/// Shows [url] in the browser of computer [cid], over this screen.
void openPageOn(BuildContext context, WidgetRef ref, String cid, Uri url) {
  final router = GoRouter.maybeOf(context);
  if (router == null) return;
  final page = '${isTabletLayout(context) ? Routes.tHome : ''}${Routes.browser(cid)}';
  final path = Uri.parse(page).path;
  if (backToPage(router, (u) => u.path == path)) {
    unawaited(ref.read(browserProvider.notifier).open(cid, url: url));
  } else {
    unawaited(router.push('$page?url=${Uri.encodeQueryComponent('$url')}'));
  }
}

/// Shows the file [path] (in full) of computer [cid] as a page. [root]: the
/// folder it belongs to, whose files it may load.
void openFilePage(BuildContext context, WidgetRef ref, String cid, String path, {required String root}) =>
    openPageOn(context, ref, cid, ref.read(fileAddressesProvider).addressOf(cid, path, root: root));

/// Tablet: shows the browser over this screen, with its tabs as they were left.
/// On Space [near] is the folder's computer; elsewhere (null) the person picks,
/// as on the phone, unless there is only one.
Future<void> openBrowser(BuildContext context, WidgetRef ref, {String? near}) async {
  final router = GoRouter.maybeOf(context);
  if (router == null) return;
  if (near == null && ref.read(computerViewsProvider).isEmpty) return router.go(Routes.tComputers);
  final cid = near == null
      ? await pickBrowserComputer(context, ref)
      : browserComputer(ref, near: near);
  if (cid == null) return;
  unawaited(router.push('${Routes.tHome}${Routes.browser(cid)}'));
}
