// What an offline copy needs from a computer: the list of a project's files
// (`GET /files` on playdown-remote, proto 9, src/listing.rs) and the files
// (`GET /file`, as downloads do).

import 'dart:convert';
import 'dart:io';

import '../../../app/di/di.dart';
import '../../../data/json_worker.dart';
import '../../../data/link/link.dart';
import '../../downloads/data/download_source.dart';
import 'copy_store.dart' show CopyFile;

/// The first companion protocol with `/files`.
const copyProto = 9;

class CopyList {
  const CopyList(this.files, {this.skipped = 0});

  final List<CopyFile> files;
  final int skipped;

  int get bytes => files.fold(0, (n, f) => n + f.size);
}

/// More files than any project has.
class TooManyFiles implements Exception {
  const TooManyFiles();
}

abstract interface class CopySource implements DownloadSource {
  /// Throws [DownloadRefused] or [TooManyFiles] when it is no use trying
  /// again, anything else when the computer could not be reached now.
  Future<CopyList> list(String root);
}

/// A new source for a computer. Tests override it.
class CopySources extends Held<CopySource Function()> {
  const CopySources(super.it);
}

class LinkCopySource extends LinkSource implements CopySource {
  LinkCopySource(super.link);

  @override
  Future<CopyList> list(String root) async {
    final (target, addr) = await reach(copyProto);
    final res = await (await client.getUrl(target.filesUriFor(addr, root))).close().timeout(const Duration(seconds: 90));
    final body = await res.transform(utf8.decoder).join().timeout(const Duration(seconds: 90));
    if (res.statusCode == 413) throw const TooManyFiles();
    if (res.statusCode != 200) {
      final why = refusalOf(res.statusCode, body);
      if (why != null) throw DownloadRefused(why);
      throw HttpException('status ${res.statusCode}');
    }
    return parseCopyList(await JsonWorker.shared.decode(body));
  }
}

CopyList parseCopyList(Object? j) {
  if (j is! Map || j['files'] is! List) throw const FormatException('no files');
  return CopyList([
    for (final f in j['files'] as List)
      if (f case [final String rel, final int size, final int changed] when _plain(rel))
        CopyFile(rel: rel, size: size, changed: changed),
  ], skipped: j['skipped'] is int ? j['skipped'] as int : 0);
}

/// Inside the project, as the computer lists them.
bool _plain(String rel) => rel.isNotEmpty && rel.split('/').every((p) => p.isNotEmpty && p != '.' && p != '..');

void registerOfflineCopyDataCopySource(Deps deps) {
  deps.keyed<CopySources, String>((deps, computer) => CopySources(() => LinkCopySource(deps.read<PdLink>(computer))));
}
