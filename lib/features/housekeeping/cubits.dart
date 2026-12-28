// Starts the housekeeping with the app's own stores (main.dart overrides
// [AppHousekeeper]; without that, in mock mode and tests, there is none).

import 'dart:io';

import 'package:flutter/painting.dart';

import '../../app/di/di.dart';
import '../../data/cubits.dart';
import '../../data/offline/offline_store.dart';
import '../browser/data/browser_controller.dart';
import '../editor/data/doc_store.dart';
import 'housekeeper.dart';
import 'limits.dart';

class AppHousekeeper extends Held<Housekeeper?> {
  const AppHousekeeper(super.it);
}

/// What is in memory, the cheapest to get back first.
List<MemoryStep> memorySteps(Deps deps) => [
  ({required bool hard}) {
    final c = PaintingBinding.instance.imageCache;
    final any = c.currentSizeBytes > 0;
    c.clear();
    return any;
  },
  // The chats left last stay longest.
  ({required bool hard}) => deps.read<ChatSyncHub>().closeParked(hard ? 1 : 3),
  ({required bool hard}) => deps.read<ChatSyncHub>().tighten(),
  ({required bool hard}) {
    var any = false;
    for (final docs in deps.read<OpenEditors>().it) {
      if (docs.letGo()) any = true;
    }
    return any;
  },
];

Housekeeper appHousekeeper(Deps deps, {Directory? support, Directory? cache}) {
  final h = Housekeeper(
    chats: deps.read<AppChatStore>().it,
    openChats: () => deps.read<ChatSyncHub>().chatKeys,
    offline: deps.read<OfflineStore>(),
    openFiles: deps.read<OpenFilesStore>().it,
    support: support,
    cache: cache,
    memory: deps.read<MemoryLimits>(),
    steps: memorySteps(deps),
    outOfMemory: () => deps.read<BrowserCubit>().sleep(),
    beforeBackground: () {
      for (final docs in deps.read<OpenEditors>().it) {
        docs.keepEditsNow();
      }
    },
  );
  deps.onClose(h.stop);
  return h;
}

void registerHousekeeping(Deps deps) {
  deps.lazy<AppHousekeeper>((deps) => AppHousekeeper(null));
}
