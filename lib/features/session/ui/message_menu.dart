// The menu of a message held in a chat (desktop: right-click, ClaudeView.svelte
// `messageItems` and links.ts `menuFor`).
//
//   on a link       Open in Browser, Copy Link
//   on a path       Open in Playdown, Open in Browser (a page), Copy Path
//   your message    Fork session from here, Copy message
//                   not sent: Retry, Copy message, Delete
//   Claude's reply  Copy message

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/icons.dart';
import '../../../app/router.dart';
import '../../../app/shell/adaptive.dart';
import '../../../data/providers.dart';
import '../../../ui/chat/chat_scope.dart';
import '../../../ui/chat/link_target.dart';
import '../../../ui/chat/turns.dart' show copyMessage;
import '../../../ui/chrome/chrome.dart';
import '../../browser/data/file_site.dart' show opensInBrowser;
import '../../composer/drafts.dart';
import '../../sessions/data/actions.dart' show SessionActionError;
import '../../sessions/data/providers.dart' show sessionActionsProvider, sessionsSnapshotProvider;
import '../../sessions/data/models.dart' show SessionKey;

abstract final class MessageMenuTexts {
  static const fork = 'Fork session from here';
  static const copy = 'Copy message';
  static const retry = 'Retry';
  static const delete = 'Delete';
  static const openBrowser = 'Open in Browser';
  static const openLink = 'Open Link';
  static const copyLink = 'Copy Link';
  static const openPath = 'Open in Playdown';
  static const copyPath = 'Copy Path';

  static const forking = 'Forking…';
  static const notConnected = 'Not connected to the computer: fork once it is back.';
  static const update = 'Update Playdown on the computer to fork from here.';
  static const failed = "Couldn't fork from this message: what came before it may not be loaded on the computer.";
}

/// Opens the menu for [press] in [chat].
void showMessageMenu(
  BuildContext context,
  WidgetRef ref,
  ChatRef chat,
  ChatPress press, {
  required ChatUiState ui,
  required bool viewOnly,
  required void Function(String link) onOpenLink,
  required void Function(String path) onOpenFile,
  required void Function(String cid) onRetry,
}) {
  PdMenuEntry item(IconData icon, String label, VoidCallback onTap, {bool danger = false}) =>
      PdMenuEntry.item(icon: icon, label: label, danger: danger, onTap: onTap);
  void copy(String text) => unawaited(copyMessage(ui, text, ''));

  final send = press.send;
  final entries = [
    if (press.link case final link?)
      ...switch (linkTarget(link)) {
        WebTarget(:final url) => [
          item(PdIcons.globe, MessageMenuTexts.openBrowser, () => onOpenLink(link)),
          item(PdIcons.link, MessageMenuTexts.copyLink, () => copy('$url')),
        ],
        FileTarget(:final path) => [
          item(PdIcons.file, MessageMenuTexts.openPath, () => onOpenLink(link)),
          if (opensInBrowser(path)) item(PdIcons.globe, MessageMenuTexts.openBrowser, () => onOpenFile(path)),
          item(PdIcons.copy, MessageMenuTexts.copyPath, () => copy(_fullPath(ref, chat, path))),
        ],
        null => [
          item(PdIcons.link, MessageMenuTexts.openLink, () => onOpenLink(link)),
          item(PdIcons.copy, MessageMenuTexts.copyLink, () => copy(link)),
        ],
      },
    if (send != null && send.state == SendState.failed)
      item(PdIcons.reload, MessageMenuTexts.retry, () => onRetry(send.cid)),
    if (press.mine && press.turnKey.isNotEmpty && !viewOnly)
      item(PdIcons.branch, MessageMenuTexts.fork, () => unawaited(forkFrom(context, ref, chat, press, flash: ui.showFlash))),
    if (press.text.isNotEmpty)
      item(PdIcons.copy, MessageMenuTexts.copy, () => unawaited(copyMessage(ui, press.text, press.copyKey))),
    if (send != null && send.state == SendState.failed)
      item(PdIcons.close, MessageMenuTexts.delete, () => ref.read(chatSyncProvider(chat)).discard(send.cid), danger: true),
  ];
  if (entries.isEmpty) return;
  unawaited(HapticFeedback.selectionClick());
  unawaited(showPdMenuAt(context, press.at, entries));
}

/// [path] in full when it is under the chat's folder ("src/a.ts").
String _fullPath(WidgetRef ref, ChatRef chat, String path) {
  final cwd = ref.read(chatViewProvider(chat)).meta?['cwd'];
  if (cwd is! String || !path.contains('/') || RegExp(r'^(~|/|[A-Za-z]:)').hasMatch(path)) return path;
  return '$cwd/${path.startsWith('./') ? path.substring(2) : path}';
}

/// A new session with the conversation before the message; the message itself
/// goes in its composer, to edit and send again.
Future<void> forkFrom(
  BuildContext context,
  WidgetRef ref,
  ChatRef chat,
  ChatPress press, {
  required void Function(String message) flash,
}) async {
  final view = ref.read(chatViewProvider(chat));
  if (!view.connected) return flash(MessageMenuTexts.notConnected);
  if (view.meta?['fork'] != true) return flash(MessageMenuTexts.update);
  final from = ref.read(sessionsSnapshotProvider).session(SessionKey(chat.computer, chat.rowId));
  final drafts = ref.read(draftStoreProvider);
  final router = GoRouter.maybeOf(context);
  final tablet = isTabletLayout(context);
  flash(MessageMenuTexts.forking);
  final SessionKey? key;
  try {
    key = await ref
        .read(sessionActionsProvider)
        .fork(chat.computer, ws: from?.ws, row: chat.rowId, turnKey: press.turnKey);
  } on SessionActionError catch (e) {
    if (context.mounted) flash(e.text);
    return;
  }
  if (key == null) {
    if (context.mounted) flash(MessageMenuTexts.failed);
    return;
  }
  await drafts.write(draftKey(ChatRef(key.computer, key.id)), press.text);
  // Somewhere else meanwhile: the new session is in the list.
  if (!context.mounted) return;
  final root = from?.root;
  if (tablet) {
    if (root != null) router?.go(Routes.tFolderOf(key.computer, root, session: key.id));
  } else {
    unawaited(router?.push(Routes.sessionOf(key.computer, key.id)));
  }
}
