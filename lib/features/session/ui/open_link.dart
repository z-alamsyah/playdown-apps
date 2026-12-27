// A link or a path tapped in a chat.
//
//   web page   Playdown's browser: the tab that has it open, else a new one
//   file       where it is in Files, marked there; a tap in Files opens it.
//              Phone: the folder's page. Tablet: the workspace's Files panel.
//              Held, "Open in Browser": the file as a page ([openChatFile])

import 'dart:async';
import 'dart:io' show InternetAddress;

import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../app/shell/adaptive.dart';
import '../../../data/mock/providers.dart' show TabletPanel, tabletLayoutProvider;
import '../../../data/providers.dart' show ChatRef, chatViewProvider;
import '../../../ui/chat/link_target.dart';
import '../../browser/data/address.dart' show isForAnotherApp;
import '../../browser/ui/open_browser.dart' show browserComputer, openFilePage, openPageOn;
import '../../files/data/errors.dart';
import '../../files/data/find_path.dart';
import '../../files/data/paths.dart';
import '../../files/data/providers.dart' show filesRepoProvider;
import '../../files/ui/files_providers.dart' show FilesRoutes, filesRevealProvider;
import '../../sessions/data/providers.dart' show sessionRootLookupProvider;

abstract final class LinkTexts {
  static String notOpened(String url) => "Couldn't open the link: $url";
  static String notFound(String path) => 'Not found on this computer: $path';
  static String several(int n, String path) => '$n files are named $path: use Search in Files';
  static String outside(String path) => 'Outside the folder that is open: $path';
}

Future<void> openChatLink(
  BuildContext context,
  WidgetRef ref,
  ChatRef chat,
  String link, {
  required void Function(String message) flash,
}) async {
  final target = linkTarget(link) ?? linkTarget(_decoded(link));
  switch (target) {
    case WebTarget(:final url):
      _openPage(context, ref, chat, url);
    case FileTarget():
      try {
        await _showFile(context, ref, chat, target, flash);
      } catch (e) {
        flash(filesError(e).text);
      }
    case null:
      final uri = Uri.tryParse(link);
      var ok = false;
      if (uri != null && isForAnotherApp(uri)) {
        ok = await launchUrl(uri, mode: LaunchMode.externalApplication).catchError((Object _) => false);
      }
      if (!ok) flash(LinkTexts.notOpened(link));
  }
}

/// Shows the file [path] (as the chat has it) as a page in the browser.
Future<void> openChatFile(
  BuildContext context,
  WidgetRef ref,
  ChatRef chat,
  String path, {
  required void Function(String message) flash,
}) async {
  try {
    final (:root, :found) = await _find(ref, chat, path);
    if (!context.mounted) return;
    if (found == null || found.isDir) return flash(LinkTexts.notFound(path));
    if (found.several > 0) return flash(LinkTexts.several(found.several, path));
    openFilePage(context, ref, chat.computer, found.path, root: root);
  } catch (e) {
    flash(filesError(e).text);
  }
}

String _decoded(String s) {
  try {
    return Uri.decodeComponent(s);
  } catch (_) {
    return s;
  }
}

/// An address that means something on [the chat's computer]'s network only.
bool _isLocal(String host) =>
    !host.contains('.') || host.endsWith('.local') || host.endsWith('.localhost') || InternetAddress.tryParse(host) != null;

void _openPage(BuildContext context, WidgetRef ref, ChatRef chat, Uri url) => openPageOn(
  context,
  ref,
  _isLocal(url.host) ? chat.computer : browserComputer(ref, near: chat.computer) ?? chat.computer,
  url,
);

/// Where [path] of the chat is. [root] is the chat's folder, '' when that is
/// not known.
Future<({String root, FoundPath? found})> _find(WidgetRef ref, ChatRef chat, String path) async {
  final cwd = switch (ref.read(chatViewProvider(chat)).meta?['cwd']) {
    final String s when RegExp(r'^(/|[A-Za-z]:)').hasMatch(s) => s,
    _ => null,
  };
  final root = ref.read(sessionRootLookupProvider)(chat.computer, chat.rowId) ?? cwd ?? '';
  if (root.isEmpty) return (root: '', found: null);
  return (root: root, found: await findPath(ref.read(filesRepoProvider(chat.computer)), path, root: root, cwd: cwd));
}

Future<void> _showFile(
  BuildContext context,
  WidgetRef ref,
  ChatRef chat,
  FileTarget target,
  void Function(String message) flash,
) async {
  final (:root, :found) = await _find(ref, chat, target.path);
  if (!context.mounted) return;
  if (root.isEmpty) return flash(LinkTexts.notFound(target.path));
  if (found == null || found.several > 0) {
    if (found != null) {
      flash(LinkTexts.several(found.several, target.path));
    } else if (target.clear) {
      flash(LinkTexts.notFound(target.path));
    }
    return;
  }
  final inside = isInside(found.path, root);
  if (isTabletLayout(context)) {
    if (!inside) return flash(LinkTexts.outside(found.path));
    ref.read(filesRevealProvider.notifier).show(chat.computer, root, found.path, isDir: found.isDir);
    ref.read(tabletLayoutProvider.notifier).setPanel(TabletPanel.files);
    return;
  }
  final dir = found.isDir ? found.path : parentOf(found.path);
  final base = inside ? root : dir;
  unawaited(
    GoRouter.maybeOf(context)?.push(
      FilesRoutes.browse(
        chat.computer,
        base,
        path: relativeTo(base, dir),
        show: found.isDir ? '' : baseName(found.path),
      ),
    ),
  );
}
