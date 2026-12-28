// The `pd/files` channel: files the person asked to keep, on this device.
//
//   create {name} → id            an unfinished file, not visible to others yet
//   write {id, bytes} → null      adds to its end
//   finish {id} → {uri, name, place?}   there now, as `name` ("a (1).txt" when
//       taken) in the folder `place`; without a place (iOS) the person
//       chooses one: `share` shows where to save it
//   discard {id} → null           takes the unfinished file away
//   open {uri} → bool             in another app; false = no app for it
//   share {uri} → bool            the system's share sheet
//
// Android: Download/Playdown through MediaStore (Android 10+), which needs no
// permission. Errors: "full" (no room), "unsupported", "failed".

import 'package:flutter/services.dart';

import '../../../app/di/di.dart';

class SavedFile {
  const SavedFile({required this.uri, required this.name, this.place});

  final String uri;
  final String name;

  /// The folder it is in; null = the person still chooses one.
  final String? place;
}

class SaveError implements Exception {
  const SaveError(this.code);

  /// 'full' | 'unsupported' | 'failed'
  final String code;

  @override
  String toString() => 'save: $code';
}

abstract interface class FileSaver {
  Future<int> create(String name);
  Future<void> write(int id, Uint8List bytes);
  Future<SavedFile> finish(int id);
  Future<void> discard(int id);
  Future<bool> open(String uri);
  Future<bool> share(String uri);
}

class ChannelFileSaver implements FileSaver {
  const ChannelFileSaver();

  static const _channel = MethodChannel('pd/files');

  Future<T?> _guard<T>(Future<T?> call) async {
    try {
      return await call;
    } on MissingPluginException {
      throw const SaveError('unsupported');
    } on PlatformException catch (e) {
      throw SaveError(e.code == 'full' || e.code == 'unsupported' ? e.code : 'failed');
    }
  }

  @override
  Future<int> create(String name) async =>
      await _guard(_channel.invokeMethod<int>('create', {'name': name})) ?? (throw const SaveError('failed'));

  @override
  Future<void> write(int id, Uint8List bytes) => _guard(_channel.invokeMethod<void>('write', {'id': id, 'bytes': bytes}));

  @override
  Future<SavedFile> finish(int id) async {
    final m = await _guard(_channel.invokeMapMethod<String, Object?>('finish', {'id': id}));
    final uri = m?['uri'], name = m?['name'];
    if (uri is! String || name is! String) throw const SaveError('failed');
    return SavedFile(uri: uri, name: name, place: m!['place'] as String?);
  }

  @override
  Future<void> discard(int id) => _guard(_channel.invokeMethod<void>('discard', {'id': id}));

  @override
  Future<bool> open(String uri) async => await _guard(_channel.invokeMethod<bool>('open', {'uri': uri})) ?? false;

  @override
  Future<bool> share(String uri) async => await _guard(_channel.invokeMethod<bool>('share', {'uri': uri})) ?? false;
}

void registerDownloadsDataFileSaver(Deps deps) {
  deps.lazy<FileSaver>((deps) => const ChannelFileSaver());
}
