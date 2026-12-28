// The saved computers (PAIR-3). Owner: W1-B.
//
// main.dart opens the store before the first frame and puts it in:
//
//   final platform = ChannelPdPlatform();
//   final store = await openComputerStore(platform);
//   final deps = appDeps([
//     put<PdPlatform>(platform),
//     put<ComputerStore>(store),
//   ]);
//
// Tests and goldens put in `JsonComputerStore.memory(...)`.

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../app/di/di.dart';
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

/// The saved computers, following the store.
class SavedComputersCubit extends AppCubit<List<SavedComputer>> {
  SavedComputersCubit(Deps deps) : super(deps.read<ComputerStore>().all) {
    follow(deps.read<ComputerStore>().changes(), emit);
  }
}

/// One saved computer by id, null when unknown (or forgotten).
class SavedComputerCubit extends ComputedCubit<SavedComputer?> {
  SavedComputerCubit(Deps deps, String id)
    : super(deps, (deps) {
        final list = deps.watch<SavedComputersCubit>().state;
        for (final c in list) {
          if (c.id == id) return c;
        }
        return null;
      });
}

void registerComputersData(Deps deps) {
  // The saved computers. Must be overridden (see the top of this file): there
  // is no safe default, an empty in-memory store would lose every pairing.
  deps.lazy<ComputerStore>((deps) => throw StateError(
      'ComputerStore is not set: put in openComputerStore(...) in main.dart, '
      'or with JsonComputerStore.memory(...) in tests',
    ));
  deps.lazy<SavedComputersCubit>(SavedComputersCubit.new);
  deps.keyed<SavedComputerCubit, String>(SavedComputerCubit.new);
}
