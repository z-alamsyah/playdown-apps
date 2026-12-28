// Live data: links to the computers, the chat store and one chat
// sync engine per open chat. The saved computers (ComputerStore) live
// in lib/features/computers/data and are re-exported here; main.dart
// puts them in and starts the store → links feeder (lib/app/live.dart).
// Wave 1 screens (P0, P6, P7, T5, pairing) read live data; the rest still use
// lib/data/mock/cubits.dart until their wave.

import 'dart:async';

import 'package:flutter/foundation.dart' show ValueNotifier;

import '../app/di/di.dart';
import '../features/housekeeping/limits.dart';
import 'link/link.dart';
import 'sync/chat_sync.dart';
import 'sync/models.dart';
import 'sync/store.dart';

export '../features/computers/data/cubits.dart'
    show ComputerStore, SavedComputerCubit, SavedComputersCubit;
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

/// What a screen shows about one computer's link; changes with the link.
class LinkStatusCubit extends AppCubit<LinkStatus> {
  LinkStatusCubit(Deps deps, this.computer) : super(deps.read<PdLink>(computer).status) {
    follow(deps.read<PdLink>(computer).statusChanges, emit);
  }

  final String computer;
}

/// The phone's copy of its chats (opened once, closed with the container).
class AppChatStore extends Held<Future<ChatStore>> {
  const AppChatStore(super.it);
}

/// Whether the app is in the background (set by the background policy).
class OffScreen extends Held<ValueNotifier<bool>> {
  const OffScreen(super.it);
}

/// What a chat screen draws; a new value only when the content changed.
class ChatViewCubit extends AppCubit<ChatView> {
  ChatViewCubit(Deps deps, ChatRef chat) : this._(deps.lease<ChatSync>(chat), chat);

  ChatViewCubit._(Lease<ChatSync> sync, this.chat) : super(sync.it.view) {
    onClose(sync.release);
    follow(sync.it.views, emit);
  }

  final ChatRef chat;
}

void registerData(Deps deps) {
  // Every computer's link. Paused / resumed with the app by the background
  // policy (lib/features/background, started in main.dart), which also
  // decides which computers stay connected in the background.
  deps.lazy<LinkHub>((deps) {
    final hub = LinkHub();
    deps.onClose(hub.dispose);
    return hub;
  });
  // The link of one computer (by computer id).
  deps.keyed<PdLink, String>((deps, computer) => deps.read<LinkHub>().link(computer));
  deps.keyed<LinkStatusCubit, String>(LinkStatusCubit.new, temporary: true);
  deps.lazy<AppChatStore>((deps) {
    final store = ChatStore.open();
    deps.onClose(() => unawaited(store.then((s) => s.close()).catchError((Object _) {})));
    return AppChatStore(store);
  });
  deps.lazy<OffScreen>((deps) {
    final off = ValueNotifier(false);
    deps.onClose(off.dispose);
    return OffScreen(off);
  });
  deps.lazy<ChatSyncHub>((deps) {
    final hub = ChatSyncHub(
      store: deps.read<AppChatStore>().it,
      linkOf: (c) => deps.read<PdLink>(c),
      maxParked: deps.read<MemoryLimits>().chats,
    );
    final off = deps.read<OffScreen>().it;
    void changed() => hub.background(off.value);
    off.addListener(changed);
    deps.onClose(() {
      off.removeListener(changed);
      unawaited(hub.dispose());
    });
    return hub;
  });
  // The engine of one chat, for actions: `send`, `retry`, `discard`,
  // `loadOlder`, `resync`. Kept by the hub a while after the last screen left.
  deps.keyed<ChatSync, ChatRef>((deps, chat) {
    final hub = deps.read<ChatSyncHub>();
    final sync = hub.acquire(chat);
    deps.onClose(() => hub.release(chat));
    return sync;
  }, temporary: true);
  deps.keyed<ChatViewCubit, ChatRef>(ChatViewCubit.new, temporary: true);
}
