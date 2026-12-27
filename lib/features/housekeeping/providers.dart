// Starts the housekeeping with the app's own stores (main.dart overrides
// [housekeeperProvider]; without that, in mock mode and tests, there is none).

import 'dart:io';

import 'package:flutter/painting.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/offline/offline_store.dart';
import '../../data/providers.dart' show chatStoreProvider, chatSyncHubProvider;
import '../browser/data/browser_controller.dart' show browserProvider;
import '../editor/data/doc_store.dart' show openEditorsProvider;
import 'housekeeper.dart';
import 'limits.dart';

final housekeeperProvider = Provider<Housekeeper?>((ref) => null);

/// What is in memory, the cheapest to get back first.
List<MemoryStep> memorySteps(Ref ref) => [
  ({required bool hard}) {
    final c = PaintingBinding.instance.imageCache;
    final any = c.currentSizeBytes > 0;
    c.clear();
    return any;
  },
  // The chats left last stay longest.
  ({required bool hard}) => ref.read(chatSyncHubProvider).closeParked(hard ? 1 : 3),
  ({required bool hard}) => ref.read(chatSyncHubProvider).tighten(),
  ({required bool hard}) {
    var any = false;
    for (final docs in ref.read(openEditorsProvider)) {
      if (docs.letGo()) any = true;
    }
    return any;
  },
];

Housekeeper appHousekeeper(Ref ref, {Directory? support, Directory? cache}) {
  final h = Housekeeper(
    chats: ref.watch(chatStoreProvider),
    openChats: () => ref.read(chatSyncHubProvider).chatKeys,
    offline: ref.watch(offlineStoreProvider),
    openFiles: ref.watch(openFilesStoreProvider),
    support: support,
    cache: cache,
    memory: ref.watch(memoryLimitsProvider),
    steps: memorySteps(ref),
    outOfMemory: () => ref.read(browserProvider.notifier).sleep(),
    beforeBackground: () {
      for (final docs in ref.read(openEditorsProvider)) {
        docs.keepEditsNow();
      }
    },
  );
  ref.onDispose(h.stop);
  return h;
}
