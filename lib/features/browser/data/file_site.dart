// Files of a computer as pages: `http://<random>.files.playdown.internal/…`.
//
// No such host exists. The browser's pages all go through [LocalProxy], in
// this app, which hands these to a [FileSite]: it reads the file from the
// computer (`GET /file`, as Downloads does). So the key of this device stays
// in the app, no page ever sees it, and what a page names next to itself
// (css, js, pictures) loads as from a web server.
//
// Each address stands for one folder. A page can read that folder only, and
// nothing hidden in it (`.env`, `.git`), except next to the page itself. The
// random name keeps other sites from asking for files: they can't guess it.

import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../downloads/data/download_source.dart';
import '../../files/data/paths.dart';
import '../../prefs/prefs_store.dart';
import 'address.dart';

/// What the browser shows as a page. Android's WebView has no PDF viewer.
bool opensInBrowser(String path) => switch (_ext(path)) {
  'html' || 'htm' || 'xhtml' || 'svg' => true,
  'pdf' => defaultTargetPlatform == TargetPlatform.iOS,
  _ => false,
};

String _ext(String path) {
  final name = baseName(path);
  final i = name.lastIndexOf('.');
  return i < 0 ? '' : name.substring(i + 1).toLowerCase();
}

/// The folder behind an address.
@immutable
class SharedFolder {
  const SharedFolder(this.computer, this.base, this.own);

  final String computer;

  /// Nothing outside it is read.
  final String base;

  /// Where the page is: hidden folders on the way to it are fine.
  final String own;

  static SharedFolder? of(Object? j) => switch (j) {
    {'computer': final String c, 'base': final String b, 'own': final String o} => SharedFolder(c, b, o),
    _ => null,
  };

  Map<String, String> toJson() => {'computer': computer, 'base': base, 'own': own};

  /// The full path of [parts] (decoded); null when a page may not read it.
  String? fileAt(List<String> parts) {
    var at = base;
    for (final p in parts) {
      if (p.isEmpty || p == '..' || p == '.' || p.contains(RegExp(r'[/\\\x00]'))) return null;
      at = joinName(at, p);
      if (p.startsWith('.') && !isInside(own, at)) return null;
    }
    return at;
  }

  /// [joinPath] trims the name, and a file's name may begin with a space.
  static String joinName(String dir, String name) => '${joinPath(dir, 'x').replaceFirst(RegExp(r'x$'), '')}$name';

  @override
  bool operator ==(Object other) =>
      other is SharedFolder && other.computer == computer && other.base == base && other.own == own;

  @override
  int get hashCode => Object.hash(computer, base, own);
}

/// `{host: {computer, base, own}}`, the one used last at the end. Kept, so the
/// tabs of the last run open again.
final browserFilesPref = PrefKeys.json('browser.files');

final fileAddressesProvider = Provider<FileAddresses>((ref) => FileAddresses(ref.watch(prefsStoreProvider)));

class FileAddresses {
  FileAddresses(this._prefs, {Random? random}) : _random = random ?? Random.secure();

  static const most = 60;

  final PrefsStore _prefs;
  final Random _random;

  /// The address of [path]. [root]: the folder its page may read, when it is
  /// in there; else the one it is in.
  Uri addressOf(String computer, String path, {required String root}) {
    final own = parentOf(path);
    final folder = SharedFolder(computer, isInside(path, root) ? trimSep(root) : own, own);
    final all = {..._prefs.get(browserFilesPref)};
    var host = [
      for (final e in all.entries)
        if (SharedFolder.of(e.value) == folder) e.key,
    ].firstOrNull;
    host ??= '${[for (var i = 0; i < 16; i++) _random.nextInt(256).toRadixString(16).padLeft(2, '0')].join()}$fileHostEnd';
    all.remove(host);
    all[host] = folder.toJson();
    while (all.length > most) {
      all.remove(all.keys.first);
    }
    unawaited(_prefs.set(browserFilesPref, all));
    return Uri(scheme: 'http', host: host, pathSegments: relativeTo(folder.base, path).split('/'));
  }

  SharedFolder? folderOf(String host) => SharedFolder.of(_prefs.get(browserFilesPref)[host.toLowerCase()]);

  /// The file behind [url]; null when it is no such address.
  String? pathOf(Uri url) {
    final parts = _decoded(url.path);
    return isFileAddress(url) && parts != null ? folderOf(url.host)?.fileAt(parts) : null;
  }
}

List<String>? _decoded(String path) {
  try {
    return [for (final p in path.split('/')) if (p.isNotEmpty) Uri.decodeComponent(p)];
  } catch (_) {
    return null;
  }
}

/// An answer to a page.
class FileAnswer {
  const FileAnswer(this.status, this.headers, [this.body = const Stream.empty()]);

  factory FileAnswer.says(String status, String text) {
    final page = utf8.encode(
      '<!doctype html><meta charset="utf-8"><meta name="viewport" content="width=device-width">'
      '<title>${text.split('.').first}</title><body style="font:16px system-ui;margin:2em">'
      '${const HtmlEscape().convert(text)}',
    );
    return FileAnswer(status, {
      'Content-Type': 'text/html; charset=utf-8',
      'Content-Length': '${page.length}',
    }, Stream.value(page));
  }

  /// "200 OK".
  final String status;
  final Map<String, String> headers;
  final Stream<List<int>> body;
}

/// Answers the pages of one computer.
class FileSite {
  FileSite(this.computer, this._addresses, this._source);

  /// The computer sends 16 files at once, to all its devices together.
  static const atOnce = 6;

  final String computer;
  final FileAddresses _addresses;
  final DownloadSource _source;

  final Map<String, String> _tags = {};
  final Queue<Completer<void>> _waiting = Queue();
  int _busy = 0;

  void close() => _source.close();

  /// The answer to `[method] [target]` ("/docs/a.html?x"). Throws when the
  /// computer can't be asked: [DownloadRefused] (too old, removed) or
  /// anything else (not connected).
  Future<FileAnswer> answer(String host, String method, String target, {String? range}) async {
    if (method != 'GET' && method != 'HEAD') return const FileAnswer('405 Method Not Allowed', {'Content-Length': '0'});
    final folder = _addresses.folderOf(host);
    if (folder == null || folder.computer != computer) {
      return FileAnswer.says('404 Not Found', 'This address has ended. Open the file from the chat again.');
    }
    final at = target.split(RegExp('[?#]')).first;
    final parts = _decoded(at);
    final asDir = at.endsWith('/');
    final path = parts == null ? null : folder.fileAt([...parts, if (asDir) 'index.html']);
    if (path == null) return FileAnswer.says('403 Forbidden', 'Pages can’t read this file.');

    final m = RegExp(r'^bytes=(\d+)-(\d*)$').firstMatch(range ?? '');
    final tag = _tags[path];
    var from = m == null ? 0 : int.parse(m[1]!);
    // Only of the version it has the beginning of.
    if (from > 0 && tag == null) from = 0;

    await _enter();
    final DownloadPart part;
    try {
      part = await _open(path, from, tag);
    } on DownloadRefused catch (e) {
      _leave();
      switch (e.why) {
        case DownloadRefusal.old || DownloadRefusal.notPaired:
          rethrow;
        case DownloadRefusal.notFile when !asDir:
          return FileAnswer('302 Found', {'Location': '${at.replaceFirst(RegExp('^/+'), '/')}/', 'Content-Length': '0'});
        case DownloadRefusal.gone || DownloadRefusal.notFile:
          return FileAnswer.says('404 Not Found', 'Not found on this computer: $path');
        case DownloadRefusal.notAllowed || DownloadRefusal.unreadable:
          return FileAnswer.says('403 Forbidden', 'This computer doesn’t let Playdown read $path');
        case DownloadRefusal.failed:
          return FileAnswer.says('500 Internal Server Error', 'This computer couldn’t read $path');
      }
    } catch (_) {
      _leave();
      rethrow;
    }
    if (part.tag case final t?) {
      if (_tags.length > 500) _tags.clear();
      _tags[path] = t;
    }
    // A part was asked for, and this is where it starts.
    final partial = m != null && part.from == int.parse(m[1]!) && part.from < part.total;
    final last = partial && m[2]!.isNotEmpty ? min(int.parse(m[2]!), part.total - 1) : part.total - 1;
    final length = last - part.from + 1;
    if (length < 0) {
      _drop(part);
      return const FileAnswer('416 Range Not Satisfiable', {'Content-Length': '0'});
    }
    if (method == 'HEAD') _drop(part);
    return FileAnswer(
      partial ? '206 Partial Content' : '200 OK',
      {
        'Content-Type': contentType(path),
        'Content-Length': '$length',
        if (partial) 'Content-Range': 'bytes ${part.from}-$last/${part.total}',
        'Accept-Ranges': 'bytes',
        // Claude may be changing it.
        'Cache-Control': 'no-store',
        'Referrer-Policy': 'same-origin',
        'Cross-Origin-Resource-Policy': 'same-origin',
      },
      method == 'HEAD' ? const Stream.empty() : _bytes(part.bytes, length),
    );
  }

  Future<DownloadPart> _open(String path, int from, String? tag) async {
    try {
      return await _source.open(path, from: from, tag: tag);
    } on HttpException {
      // Busy with other devices' files.
      await Future<void>.delayed(const Duration(milliseconds: 400));
      return _source.open(path, from: from, tag: tag);
    }
  }

  Stream<List<int>> _bytes(Stream<List<int>> from, int length) async* {
    var left = length;
    try {
      if (left == 0) return;
      await for (final b in from) {
        if (b.length >= left) {
          yield b.length == left ? b : b.sublist(0, left);
          return;
        }
        left -= b.length;
        yield b;
      }
    } finally {
      _leave();
    }
  }

  void _drop(DownloadPart part) {
    unawaited(part.bytes.listen((_) {}, onError: (Object _) {}).cancel());
    _leave();
  }

  Future<void> _enter() async {
    if (_busy < atOnce) {
      _busy++;
      return;
    }
    final turn = Completer<void>();
    _waiting.add(turn);
    await turn.future;
  }

  void _leave() => _waiting.isEmpty ? _busy-- : _waiting.removeFirst().complete();
}

String contentType(String path) => switch (_ext(path)) {
  'html' || 'htm' => 'text/html; charset=utf-8',
  'xhtml' => 'application/xhtml+xml',
  'svg' => 'image/svg+xml',
  'pdf' => 'application/pdf',
  'css' => 'text/css; charset=utf-8',
  'js' || 'mjs' || 'cjs' => 'text/javascript; charset=utf-8',
  'json' || 'map' || 'webmanifest' => 'application/json',
  'wasm' => 'application/wasm',
  'xml' => 'application/xml',
  'txt' || 'md' || 'log' || 'csv' || 'ts' || 'tsx' || 'jsx' || 'yaml' || 'yml' => 'text/plain; charset=utf-8',
  'png' || 'apng' => 'image/png',
  'jpg' || 'jpeg' => 'image/jpeg',
  'gif' => 'image/gif',
  'webp' => 'image/webp',
  'avif' => 'image/avif',
  'ico' => 'image/x-icon',
  'bmp' => 'image/bmp',
  'woff' => 'font/woff',
  'woff2' => 'font/woff2',
  'ttf' => 'font/ttf',
  'otf' => 'font/otf',
  'mp4' || 'm4v' => 'video/mp4',
  'webm' => 'video/webm',
  'mov' => 'video/quicktime',
  'mp3' => 'audio/mpeg',
  'm4a' => 'audio/mp4',
  'wav' => 'audio/wav',
  'ogg' => 'audio/ogg',
  _ => 'application/octet-stream',
};
