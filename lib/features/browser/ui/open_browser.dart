// The quick way into the browser from the other screens: the tablet's rail
// ([openBrowser]) and the phone's toolbar (quick_bar.dart). It opens over the
// screen it was called from, which stays as it is, so going back is one tap.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:go_router/go_router.dart';

import '../../../app/di/di.dart';
import '../../../app/router.dart';
import '../../../app/shell/adaptive.dart';
import '../../../app/shell/open_pages.dart';
import '../../../app/shell/quick_where.dart';
import '../../computers/ui/cubits.dart';
import '../../prefs/prefs_store.dart';
import '../data/browser_controller.dart';
import '../data/file_site.dart';

/// The computer whose browser opens: the one with pages open now (they would
/// be lost by going to another), else [near] (the session's or folder's), else
/// one with tabs kept from before, else any; connected ones first. Null when
/// no computer is saved.
String? browserComputer(BuildContext context, {String? near}) {
  final all = context.read<ComputerViewsCubit>().state;
  final now = context.read<BrowserCubit>().state;
  bool known(String id) => all.any((c) => c.id == id);
  if (now.tabs.any((t) => !t.blank) && known(now.computer)) return now.computer;
  if (near != null) return _browsing(context, near);
  final kept = context.read<PrefsStore>().get(browserTabsPref);
  final own = all.where((c) => c.via == null);
  final order = [...own.where((c) => c.online), ...own.where((c) => !c.online)];
  for (final c in order) {
    if (kept.containsKey(c.id)) return c.id;
  }
  return order.isEmpty ? null : order.first.id;
}

/// A Member of a group has no browser of its own yet: its Master's.
String _browsing(BuildContext context, String cid) =>
    context.read<ComputerViewsCubit>().state.where((c) => c.id == cid).firstOrNull?.via ?? cid;

/// The pages kept open (or to open again) in the browser of computer [cid].
int browserTabCount(BuildContext context, String cid) {
  final now = context.read<BrowserCubit>().state;
  if (now.computer == cid) return now.tabs.where((t) => !t.blank).length;
  final kept = context.read<PrefsStore>().get(browserTabsPref)[cid];
  final tabs = kept is Map ? kept['tabs'] : null;
  return tabs is List ? tabs.where((t) => t is Map && '${t['url'] ?? ''}'.isNotEmpty).length : 0;
}

/// The computer whose browser opens. [near]'s, unless pages of another
/// one are open now; then, and with no [near], the person picks. Null = none.
Future<String?> pickBrowserComputer(BuildContext context, {String? near}) async {
  if (near != null) near = _browsing(context, near);
  final now = context.read<BrowserCubit>().state;
  final elsewhere =
      now.computer != near &&
      now.tabs.any((t) => !t.blank) &&
      context.read<ComputerViewsCubit>().state.any((c) => c.id == now.computer);
  if (near != null && !elsewhere) return near;
  return askComputer(context, title: 'Browser on which computer?', tabs: true);
}

/// Shows [url] in the browser of computer [cid], over this screen.
void openPageOn(BuildContext context, String cid, Uri url) {
  final router = GoRouter.maybeOf(context);
  if (router == null) return;
  final page = '${isTabletLayout(context) ? Routes.tHome : ''}${Routes.browser(cid)}';
  final path = Uri.parse(page).path;
  if (backToPage(router, (u) => u.path == path)) {
    unawaited(context.read<BrowserCubit>().open(cid, url: url));
  } else {
    unawaited(router.push('$page?url=${Uri.encodeQueryComponent('$url')}'));
  }
}

/// Shows the file [path] (in full) of computer [cid] as a page. [root]: the
/// folder it belongs to, whose files it may load.
void openFilePage(BuildContext context, String cid, String path, {required String root}) =>
    openPageOn(context, cid, context.read<FileAddresses>().addressOf(cid, path, root: root));

/// Tablet: shows the browser over this screen, with its tabs as they were left.
/// On Space [near] is the folder's computer; elsewhere (null) the person picks,
/// as on the phone, unless there is only one.
Future<void> openBrowser(BuildContext context, {String? near}) async {
  final router = GoRouter.maybeOf(context);
  if (router == null) return;
  if (near == null && context.read<ComputerViewsCubit>().state.isEmpty) return router.go(Routes.tComputers);
  var cid = near == null ? null : browserComputer(context, near: near);
  if (near == null) cid = await pickBrowserComputer(context);
  if (cid == null) return;
  unawaited(router.push('${Routes.tHome}${Routes.browser(cid)}'));
}
