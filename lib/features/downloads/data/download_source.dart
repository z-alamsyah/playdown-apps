// Reads a file of the computer over `GET /file` on playdown-remote (proto 8,
// src/download.rs): any kind, any size, from where an earlier try stopped.

import 'dart:async';
import 'dart:io';

import '../../../app/di/di.dart';
import '../../../data/link/link.dart';

/// The first companion protocol with `/file`.
const downloadProto = 8;

/// Why a file could not be had; trying again by itself would not help.
enum DownloadRefusal { old, notPaired, notAllowed, unreadable, gone, notFile, failed }

class DownloadRefused implements Exception {
  const DownloadRefused(this.why);

  final DownloadRefusal why;

  @override
  String toString() => 'download refused: ${why.name}';
}

/// The rest of a file, on its way.
class DownloadPart {
  const DownloadPart({required this.from, required this.total, required this.bytes, this.tag});

  /// Where [bytes] start: 0 when the file changed since the last try.
  final int from;
  final int total;

  /// This version of the file.
  final String? tag;
  final Stream<List<int>> bytes;
}

/// One file's connection to the computer.
abstract interface class DownloadSource {
  /// Throws [DownloadRefused] when it is no use trying again, anything else
  /// when the computer could not be reached now.
  Future<DownloadPart> open(String path, {int from = 0, String? tag});

  /// Ends it at once, a try under way too.
  void close();
}

/// A new source for a computer. Tests override it.
class DownloadSources extends Held<DownloadSource Function()> {
  const DownloadSources(super.it);
}

DownloadRefusal? refusalOf(int status, String text) => switch (status) {
  400 => DownloadRefusal.notFile,
  401 => DownloadRefusal.notPaired,
  403 => text.contains('does not let') ? DownloadRefusal.unreadable : DownloadRefusal.notAllowed,
  404 => DownloadRefusal.gone,
  503 => null, // busy: later
  _ => DownloadRefusal.failed,
};

class LinkSource implements DownloadSource {
  LinkSource(this.link, {this.linkWait = const Duration(seconds: 20)});

  final PdLink link;
  final Duration linkWait;

  final HttpClient client = HttpClient()
    ..connectionTimeout = const Duration(seconds: 8)
    ..autoUncompress = false;

  /// The computer and the address the link is up on now, once it is. Throws
  /// when its companion is older than [proto].
  Future<(LinkTarget, LinkAddr)> reach(int proto) async {
    var s = link.status;
    if (!s.online || s.proto == 0) {
      s = await link.statusChanges.firstWhere((s) => s.online && s.proto > 0).timeout(linkWait);
    }
    final target = link.target;
    if (target == null || !target.paired) throw const DownloadRefused(DownloadRefusal.notPaired);
    if (s.proto < proto) throw const DownloadRefused(DownloadRefusal.old);
    return (target, target.addrs.firstWhere((a) => a.addr == s.addr, orElse: () => LinkAddr(addr: s.addr, kind: s.kind)));
  }

  @override
  Future<DownloadPart> open(String path, {int from = 0, String? tag}) async {
    final (target, addr) = await reach(downloadProto);
    final ask = await client.getUrl(target.fileUriFor(addr, path));
    ask.headers.set(HttpHeaders.acceptEncodingHeader, 'identity');
    if (from > 0 && tag != null) {
      ask.headers
        ..set(HttpHeaders.rangeHeader, 'bytes=$from-')
        ..set(HttpHeaders.ifRangeHeader, tag);
    }
    final res = await ask.close().timeout(const Duration(seconds: 30));
    if (res.statusCode != 200 && res.statusCode != 206) {
      final text = await res.map(String.fromCharCodes).join();
      final why = refusalOf(res.statusCode, text);
      if (why != null) throw DownloadRefused(why);
      throw HttpException('status ${res.statusCode}');
    }
    final start = res.statusCode == 206 ? from : 0;
    return DownloadPart(
      from: start,
      total: start + res.contentLength,
      tag: res.headers.value(HttpHeaders.etagHeader),
      bytes: res,
    );
  }

  @override
  void close() => client.close(force: true);
}

void registerDownloadsDataDownloadSource(Deps deps) {
  deps.keyed<DownloadSources, String>((deps, computer) => DownloadSources(() => LinkSource(deps.read<PdLink>(computer))));
}
