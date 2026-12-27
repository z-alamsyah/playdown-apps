// Riverpod access to the saved computers (PAIR-3). Owner: W1-B.
//
// main.dart opens the store before the first frame and overrides
// [computerStoreProvider]:
//
//   final platform = ChannelPdPlatform();
//   final store = await openComputerStore(platform);
//   runApp(ProviderScope(overrides: [
//     pdPlatformProvider.overrideWithValue(platform),
//     computerStoreProvider.overrideWithValue(store),
//   ], child: ...));
//
// Tests and goldens override it with `JsonComputerStore.memory(...)`, or
// override [savedComputersProvider] directly.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../platform/platform.dart';
import 'computer.dart';
import 'store.dart';

export 'computer.dart';
export 'store.dart' show JsonComputerStore;

/// File name inside the app support folder (same as the Tauri app).
const computersFileName = 'computers.json';

/// Opens `<app support>/computers.json`, unsealing the tokens.
Future<JsonComputerStore> openComputerStore(PdPlatform platform, {String? dir}) async {
  final base = dir ?? (await getApplicationSupportDirectory()).path;
  return JsonComputerStore.open(path: p.join(base, computersFileName), platform: platform);
}

/// The saved computers. Must be overridden (see the top of this file): there
/// is no safe default, an empty in-memory store would lose every pairing.
final computerStoreProvider = Provider<ComputerStore>(
  (ref) => throw StateError(
    'computerStoreProvider is not set: override it with openComputerStore(...) in main.dart, '
    'or with JsonComputerStore.memory(...) in tests',
  ),
);

/// The saved computers, live. Empty list = show the welcome screen (P0).
final savedComputersProvider = StreamProvider<List<SavedComputer>>(
  (ref) => ref.watch(computerStoreProvider).changes(),
);

/// One saved computer by id, null when unknown (or forgotten).
final savedComputerProvider = Provider.family<SavedComputer?, String>((ref, id) {
  final list = ref.watch(savedComputersProvider).value ?? const <SavedComputer>[];
  for (final c in list) {
    if (c.id == id) return c;
  }
  return null;
});
