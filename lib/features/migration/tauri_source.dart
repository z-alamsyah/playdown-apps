// Where the Tauri app (1.0.x) left its data on this phone (REL-1).
//
// The Tauri app kept two files in its Android data folder (Tauri
// `app_data_dir()` = `Context.getDataDir()`, TR/lib.rs:180-190):
//
//   <dataDir>/computers.json   paired computers; tokens `sealed:` + base64(iv12 ‖
//                              AES-256-GCM) under the Keystore alias
//                              `playdown-tokens` (TR/store.rs, Alerts.kt:57-93)
//   <dataDir>/prefs.json       alert prefs (TR/alerts.rs `Prefs`, snake_case)
//
// The Flutter store lives at `<dataDir>/files/computers.json`
// (getApplicationSupportDirectory = Context.getFilesDir), so the two never
// collide. Only the release build has the Tauri app's id
// (`com.zico.playdown.mobile`); the debug build (`.dev`) never finds anything.
//
// The `pd/migration` channel (Kotlin `migration/TauriMigrationChannel.kt`):
//
//   read             -> null when neither file exists, else
//                       {dir: String, computers: String?, prefs: String?,
//                        oversize: List<String>}   (files above 1 MiB are not
//                        read; their names are in `oversize`)
//   drop {names}     -> List<String> the names actually deleted; only the
//                       names in [TauriFiles.all] are accepted, anything else
//                       is ignored
//
// The Tauri app was a WebView, so it also left the Android WebView's own data
// in the same folder: `app_webview/` (localStorage with the recent / seen
// folders and device name, caches) and two WebView SharedPreferences files.
// This app never opens a WebView, so once the computers are moved they are
// deleted too (best effort; only those exact names, never `files/`,
// `app_flutter/` or other `shared_prefs/` files).
//
// Where the channel is missing (not registered, tests, iOS) the Android build
// falls back to plain file access on `dirname(getApplicationSupportDirectory)`
// (the same folder); other platforms have nothing to migrate.
//
// Owner: W7-A.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

/// The Tauri app's file names in its data folder.
abstract final class TauriFiles {
  static const computers = 'computers.json';

  /// Tauri's atomic write (`path.with_extension("json.tmp")`).
  static const computersTmp = 'computers.json.tmp';
  static const prefs = 'prefs.json';

  /// The Tauri WebView's data folder (Chromium `app_webview/`, holds the old
  /// localStorage). Deleted as a whole tree, links not followed.
  static const webviewDir = 'app_webview';

  /// The Tauri WebView's SharedPreferences files.
  static const webviewPrefs = 'shared_prefs/WebViewChromiumPrefs.xml';
  static const webviewVisits = 'shared_prefs/AwOriginVisitLoggerPrefs.xml';

  /// What the Tauri WebView left; deleted once the computers are moved.
  static const webview = [webviewDir, webviewPrefs, webviewVisits];

  /// Every file the migration may delete.
  static const all = [computers, computersTmp, prefs, ...webview];

  /// Bigger files are not read (a real one is a few KiB).
  static const maxBytes = 1024 * 1024;
}

/// What the Tauri app left behind. Null fields: that file is not there (or
/// is in [oversize]).
class TauriData {
  const TauriData({required this.dir, this.computers, this.prefs, this.oversize = const []});

  /// The folder the files are in (for the report; never shown to the user).
  final String dir;

  /// Raw text of `computers.json`.
  final String? computers;

  /// Raw text of `prefs.json`.
  final String? prefs;

  /// Files that exist but are larger than [TauriFiles.maxBytes].
  final List<String> oversize;

  bool get hasComputersFile => computers != null || oversize.contains(TauriFiles.computers);
  bool get hasPrefsFile => prefs != null || oversize.contains(TauriFiles.prefs);
}

/// Reads and removes the Tauri app's files.
abstract class TauriSource {
  /// Null when there is nothing from the Tauri app on this phone.
  Future<TauriData?> read();

  /// Deletes the given files (names from [TauriFiles.all]; others are
  /// ignored; [TauriFiles.webviewDir] goes as a whole tree). Returns the
  /// names that were deleted.
  Future<List<String>> drop(List<String> names);
}

/// Plain file access on [dir] (tests, and the fallback when the channel is
/// not registered).
class FileTauriSource implements TauriSource {
  FileTauriSource(this.dir);

  final String dir;

  @override
  Future<TauriData?> read() async {
    String? computers, prefs;
    final oversize = <String>[];
    Future<String?> load(String name) async {
      final f = File(p.join(dir, name));
      try {
        if (!await f.exists()) return null;
        if (await f.length() > TauriFiles.maxBytes) {
          oversize.add(name);
          return null;
        }
        final bytes = await f.readAsBytes();
        try {
          return utf8.decode(bytes);
        } on FormatException {
          return ''; // not UTF-8: unreadable, but it is there
        }
      } on FileSystemException {
        return null;
      }
    }

    computers = await load(TauriFiles.computers);
    prefs = await load(TauriFiles.prefs);
    if (computers == null && prefs == null && oversize.isEmpty) return null;
    return TauriData(dir: dir, computers: computers, prefs: prefs, oversize: List.unmodifiable(oversize));
  }

  @override
  Future<List<String>> drop(List<String> names) async {
    final done = <String>[];
    for (final n in names) {
      if (!TauriFiles.all.contains(n)) continue;
      final path = p.join(dir, n);
      try {
        switch (await FileSystemEntity.type(path, followLinks: false)) {
          case FileSystemEntityType.notFound:
            continue;
          case FileSystemEntityType.link:
            await Link(path).delete(); // the link only, never its target
          case FileSystemEntityType.directory:
            if (n != TauriFiles.webviewDir) continue; // a file name that is a folder: leave it
            await Directory(path).delete(recursive: true); // links inside are removed, not followed
          default:
            await File(path).delete();
        }
        done.add(n);
      } on FileSystemException {
        // left in place; the next start tries again (best effort)
      }
    }
    return done;
  }
}

/// [TauriSource] over the `pd/migration` channel (Android), falling back to
/// [FileTauriSource] on `dirname(getApplicationSupportDirectory())` when the
/// channel is not registered.
class ChannelTauriSource implements TauriSource {
  ChannelTauriSource({MethodChannel? channel, Future<TauriSource?> Function()? fallback, bool? android})
    : _ch = channel ?? const MethodChannel(channelName),
      _fallback = fallback ?? _defaultFallback,
      _android = android ?? Platform.isAndroid;

  static const channelName = 'pd/migration';

  final MethodChannel _ch;
  final Future<TauriSource?> Function() _fallback;
  final bool _android;
  TauriSource? _resolvedFallback;
  bool _useFallback = false;

  static Future<TauriSource?> _defaultFallback() async {
    final support = (await getApplicationSupportDirectory()).path;
    return FileTauriSource(p.dirname(support));
  }

  Future<TauriSource?> _fb() async {
    _useFallback = true;
    return _resolvedFallback ??= await _fallback();
  }

  @override
  Future<TauriData?> read() async {
    if (!_android) return null; // the Tauri app shipped on Android only
    if (_useFallback) return (await _fb())?.read();
    final Object? raw;
    try {
      raw = await _ch.invokeMethod<Object?>('read');
    } on MissingPluginException {
      return (await _fb())?.read();
    }
    if (raw is! Map) return null;
    final dir = raw['dir'];
    final c = raw['computers'], pr = raw['prefs'], over = raw['oversize'];
    return TauriData(
      dir: dir is String ? dir : '',
      computers: c is String ? c : null,
      prefs: pr is String ? pr : null,
      oversize: List.unmodifiable([
        if (over is List)
          for (final o in over)
            if (o is String) o,
      ]),
    );
  }

  @override
  Future<List<String>> drop(List<String> names) async {
    if (!_android) return const [];
    final allowed = [for (final n in names) if (TauriFiles.all.contains(n)) n];
    if (allowed.isEmpty) return const [];
    if (_useFallback) return (await _fb())?.drop(allowed) ?? const [];
    try {
      final r = await _ch.invokeMethod<List<Object?>>('drop', {'names': allowed});
      return [for (final x in r ?? const []) if (x is String) x];
    } on MissingPluginException {
      return (await _fb())?.drop(allowed) ?? const [];
    }
  }
}
