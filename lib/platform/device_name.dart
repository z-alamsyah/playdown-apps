// "This device's name" in the pairing form: the name typed last time, else
// the platform default (Tauri: localStorage `pd-device-name`, defaulting to
// the Android model; PD/src/tablet/TabletApp.svelte:248-249, 325).
// Owner: W1-B.

import 'dart:async';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import 'platform.dart';

/// Longest name `POST /pair` accepts (TR/lib.rs: deviceName ≤ 200).
const maxDeviceName = 200;

/// Where the typed name is kept: `<app support>/device_name.txt`. Tests
/// override it with a temp folder.
final appSupportDirProvider = FutureProvider<Directory>((ref) => getApplicationSupportDirectory());

/// The name to prefill; `ref.read(deviceNameSettingProvider.notifier).set(x)`
/// remembers what the user typed (call it when pairing starts).
final deviceNameSettingProvider = AsyncNotifierProvider<DeviceNameSetting, String>(DeviceNameSetting.new);

class DeviceNameSetting extends AsyncNotifier<String> {
  Future<File> _file() async => File(p.join((await ref.read(appSupportDirProvider.future)).path, 'device_name.txt'));

  @override
  Future<String> build() async {
    try {
      final f = await _file();
      if (await f.exists()) {
        final saved = cleanDeviceName(await f.readAsString());
        if (saved.isNotEmpty) return saved;
      }
    } on FileSystemException {
      // fall back to the default
    }
    return ref.read(pdPlatformProvider).deviceName();
  }

  /// Remembers [name] (cleaned). A blank name forgets the typed one and goes
  /// back to the platform default.
  Future<void> set(String name) async {
    final clean = cleanDeviceName(name);
    final f = await _file();
    if (clean.isEmpty) {
      if (await f.exists()) await f.delete();
      state = AsyncData(await ref.read(pdPlatformProvider).deviceName());
      return;
    }
    await f.parent.create(recursive: true);
    final tmp = File('${f.path}.tmp');
    await tmp.writeAsString(clean, flush: true);
    await tmp.rename(f.path);
    state = AsyncData(clean);
  }
}

/// One line, trimmed, at most [maxDeviceName] characters.
String cleanDeviceName(String s) {
  final one = s.replaceAll(RegExp(r'[\r\n\t]+'), ' ').trim();
  return one.length > maxDeviceName ? one.substring(0, maxDeviceName).trim() : one;
}
