// Live data providers: links to the computers, the chat store and one chat
// sync engine per open chat. The saved computers (computerStoreProvider) live
// in lib/features/computers/data and are re-exported here; main.dart
// overrides them and starts the store → links feeder (lib/app/live.dart).
// Wave 1 screens (P0, P6, P7, T5, pairing) read live data; the rest still use
// lib/data/mock/providers.dart until their wave.

import 'dart:async';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../features/housekeeping/limits.dart';
import 'link/link.dart';
import 'sync/chat_sync.dart';
import 'sync/models.dart';
import 'sync/store.dart';

export '../features/computers/data/providers.dart'
    show computerStoreProvider, savedComputerProvider, savedComputersProvider;
export 'link/link.dart'
    show
        LinkAddr,
        LinkHello,
        LinkHub,
        LinkNotice,
        LinkOffline,
        LinkOnline,
        LinkRemoved,
        LinkState,
        LinkStatus,
        LinkTarget,
        PdLink,
        Workspace,
        // accessFromHello is not re-exported: the computers store has one of
        // the same name (features/computers/data/computer.dart).
        isAllowedLinkHost,
        linkAddrKind;
export 'sync/chat_sync.dart' show ChatRef, ChatSync, ChatSyncHub;
export 'sync/models.dart';

/// Every computer's link. Paused / resumed with the app by the background
/// policy (lib/features/background, started in main.dart), which also
/// decides which computers stay connected in the background.
final linkHubProvider = Provider<LinkHub>((ref) {
  final hub = LinkHub();
  ref.onDispose(hub.dispose);
  return hub;
});

/// The link of one computer (by computer id).
final linkProvider = Provider.family<PdLink, String>((ref, computer) => ref.watch(linkHubProvider).link(computer));

/// What a screen shows about one computer's link; changes with the link.
final linkStatusProvider = NotifierProvider.autoDispose.family<LinkStatusNotifier, LinkStatus, String>(
  LinkStatusNotifier.new,
);

class LinkStatusNotifier extends Notifier<LinkStatus> {
  LinkStatusNotifier(this.computer);

  final String computer;

  @override
  LinkStatus build() {
    final link = ref.watch(linkProvider(computer));
    final sub = link.statusChanges.listen((s) => state = s);
    ref.onDispose(sub.cancel);
    return link.status;
  }
}

/// The phone's copy of its chats (opened once, closed with the container).
final chatStoreProvider = Provider<Future<ChatStore>>((ref) {
  final store = ChatStore.open();
  ref.onDispose(() => unawaited(store.then((s) => s.close()).catchError((Object _) {})));
  return store;
});

/// Whether the app is in the background (set by the background policy).
final offScreenProvider = Provider<ValueNotifier<bool>>((ref) {
  final off = ValueNotifier(false);
  ref.onDispose(off.dispose);
  return off;
});

final chatSyncHubProvider = Provider<ChatSyncHub>((ref) {
  final hub = ChatSyncHub(
    store: ref.watch(chatStoreProvider),
    linkOf: (c) => ref.read(linkProvider(c)),
    maxParked: ref.watch(memoryLimitsProvider).chats,
  );
  final off = ref.watch(offScreenProvider);
  void changed() => hub.background(off.value);
  off.addListener(changed);
  ref.onDispose(() {
    off.removeListener(changed);
    unawaited(hub.dispose());
  });
  return hub;
});

/// The engine of one chat, for actions: `send`, `retry`, `discard`,
/// `loadOlder`, `resync`. Kept by the hub a while after the last screen left.
final chatSyncProvider = Provider.autoDispose.family<ChatSync, ChatRef>((ref, chat) {
  final hub = ref.watch(chatSyncHubProvider);
  final sync = hub.acquire(chat);
  ref.onDispose(() => hub.release(chat));
  return sync;
});

/// What a chat screen draws; a new value only when the content changed.
final chatViewProvider = NotifierProvider.autoDispose.family<ChatViewNotifier, ChatView, ChatRef>(ChatViewNotifier.new);

class ChatViewNotifier extends Notifier<ChatView> {
  ChatViewNotifier(this.chat);

  final ChatRef chat;

  @override
  ChatView build() {
    final sync = ref.watch(chatSyncProvider(chat));
    final sub = sync.views.listen((v) => state = v);
    ref.onDispose(sub.cancel);
    return sync.view;
  }

  @override
  bool updateShouldNotify(ChatView previous, ChatView next) => !identical(previous, next);
}
