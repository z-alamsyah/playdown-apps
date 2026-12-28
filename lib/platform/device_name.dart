// "This device's name" in the pairing form: the name typed last time, else
// the platform default (Tauri: localStorage `pd-device-name`, defaulting to
// the Android model; PD/src/tablet/TabletApp.svelte:248-249, 325).
// Owner: W1-B.

import 'dart:async';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../app/di/di.dart';
import 'platform.dart';

/// Longest name `POST /pair` accepts (TR/lib.rs: deviceName ≤ 200).
const maxDeviceName = 200;

/// Where the typed name is kept: `<app support>/device_name.txt`. Tests
/// override it with a temp folder.
class AppSupportDirCubit extends LoadCubit<Directory> {
  AppSupportDirCubit(Deps deps) : super(deps, (deps) => getApplicationSupportDirectory());
}

/// The name to prefill; [set]
/// remembers what the user typed (call it when pairing starts).
class DeviceNameSettingCubit extends LoadCubit<String> {
  DeviceNameSettingCubit(this.deps)
    : super(deps, (deps) async {
        try {
          final f = await _file(deps.read<AppSupportDirCubit>());
          if (await f.exists()) {
            final saved = cleanDeviceName(await f.readAsString());
            if (saved.isNotEmpty) return saved;
          }
        } on FileSystemException {
          // fall back to the default
        }
        return deps.read<PdPlatform>().deviceName();
      });

  final Deps deps;

  static Future<File> _file(AppSupportDirCubit support) async =>
      File(p.join((await support.future).path, 'device_name.txt'));

  /// Remembers [name] (cleaned). A blank name forgets the typed one and goes
  /// back to the platform default.
  Future<void> set(String name) async {
    final clean = cleanDeviceName(name);
    final f = await _file(deps.read<AppSupportDirCubit>());
    if (clean.isEmpty) {
      if (await f.exists()) await f.delete();
      found(await deps.read<PdPlatform>().deviceName());
      return;
    }
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(clean, flush: true);
    await tmp.rename(f.path);
    found(clean);
  }
}

/// One line, trimmed, at most [maxDeviceName] characters.
String cleanDeviceName(String s) {
  final one = s.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();
  return one.length > maxDeviceName ? one.substring(0, maxDeviceName).trim() : one;
}

void registerDeviceName(Deps deps) {
  deps.lazy<AppSupportDirCubit>(AppSupportDirCubit.new);
  deps.lazy<DeviceNameSettingCubit>(DeviceNameSettingCubit.new);
}
