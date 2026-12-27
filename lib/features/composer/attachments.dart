// Attachments for a message (CHAT-4): photos from the gallery and the camera,
// and any file of this device (the desktop saves it and gives Claude its path).
//
// Port of PD/src/tablet/phone/chat/lib.ts + PhoneChat.svelte `keep` /
// `addImage` / `addPlain`:
//   - pictures are shrunk on the phone to at most 1600 px on the long side,
//     JPEG quality 0.85 (here the picker does it natively: image_picker
//     `maxWidth` / `maxHeight` / `imageQuality`);
//   - a format the phone cannot draw (HEIC…) goes as a plain file, untouched;
//     plain files at most 5 MB;
//   - at most 6 attachments, at most 12 MB of base64 in one message.
// The desktop's own limits (`ui_send`: name ≤ 200, mime ≤ 100, data ≤ 8 M
// characters, request ≤ 16 MiB) are always below these.
//
// Owner: W3-B (composer).

import 'dart:async';
import 'dart:convert';

// Always there: it is what file_picker itself uses on Android.
// ignore: depend_on_referenced_packages
import 'package:android_file_picker/android_file_picker.dart' show FilePickerAndroid;
import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:image_picker/image_picker.dart';

import '../../data/sync/models.dart';
import '../housekeeping/files.dart';
import 'composer_texts.dart';

abstract final class AttachLimits {
  static const maxFiles = 6;
  static const maxFile = 5 * 1024 * 1024;
  static const maxTotal = 12 * 1024 * 1024;
  static const maxSide = 1600.0;
  static const quality = 85;

  /// Desktop limits on one file (`ui_send`).
  static const maxName = 200;
  static const maxMime = 100;
  static const maxData = 8000000;
}

/// lib.ts `fileSize`: "1.2 MB" / "340 KB".
String fileSize(int n) =>
    n >= 1048576 ? '${(n / 1048576).toStringAsFixed(1)} MB' : '${(n / 1024).round().clamp(1, 1 << 30)} KB';

/// The picture type of [b] from its first bytes, for the four types Claude
/// takes as pictures (jpeg / png / gif / webp); null for anything else.
String? sniffImageMime(Uint8List b) {
  bool at(int i, List<int> sig) {
    if (b.length < i + sig.length) return false;
    for (var k = 0; k < sig.length; k++) {
      if (b[i + k] != sig[k]) return false;
    }
    return true;
  }

  if (at(0, const [0xFF, 0xD8, 0xFF])) return 'image/jpeg';
  if (at(0, const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) return 'image/png';
  if (at(0, const [0x47, 0x49, 0x46, 0x38])) return 'image/gif';
  if (at(0, const [0x52, 0x49, 0x46, 0x46]) && at(8, const [0x57, 0x45, 0x42, 0x50])) return 'image/webp';
  return null;
}

const _extOf = {'image/jpeg': '.jpg', 'image/png': '.png', 'image/gif': '.gif', 'image/webp': '.webp'};

const _mimeOfExt = {
  'heic': 'image/heic',
  'heif': 'image/heif',
  'jpg': 'image/jpeg',
  'jpeg': 'image/jpeg',
  'png': 'image/png',
  'gif': 'image/gif',
  'webp': 'image/webp',
  'pdf': 'application/pdf',
  'txt': 'text/plain',
  'md': 'text/markdown',
  'json': 'application/json',
  'mp4': 'video/mp4',
  'mov': 'video/quicktime',
};

String _stem(String name) {
  final dot = name.lastIndexOf('.');
  return dot > 0 ? name.substring(0, dot) : name;
}

String _clipName(String name) {
  if (name.length <= AttachLimits.maxName) return name;
  final dot = name.lastIndexOf('.');
  final ext = dot > 0 && name.length - dot <= 10 ? name.substring(dot) : '';
  return name.substring(0, AttachLimits.maxName - ext.length) + ext;
}

/// Something a picker gave back.
class PickedMedia {
  const PickedMedia({required this.name, required this.bytes, this.mime, this.size});

  final String name;
  final Uint8List bytes;

  /// What the picker says it is (may be null or wrong; the bytes decide for pictures).
  final String? mime;

  /// Its real size, when it was too large to be read ([bytes] is empty then).
  final int? size;
}

/// A picked file turned into what goes with the message, or why it cannot.
class PreparedAttachment {
  const PreparedAttachment._(this.file, this.error);

  final SendFile? file;
  final String? error;
}

/// Turns picked bytes into a [SendFile]: pictures keep their (already shrunk)
/// bytes and a `.jpg`-style name; anything else goes as it is, at most 5 MB.
PreparedAttachment prepareAttachment(PickedMedia m) {
  if ((m.size ?? 0) > AttachLimits.maxFile) {
    return PreparedAttachment._(null, ComposerTexts.overSize(_clipName(m.name), AttachLimits.maxFile));
  }
  // The desktop drops a file without content.
  if (m.bytes.isEmpty) return PreparedAttachment._(null, ComposerTexts.empty(_clipName(m.name)));
  final picture = sniffImageMime(m.bytes);
  if (picture != null) {
    final stem = _stem(m.name.isEmpty ? 'photo' : m.name);
    final name = _clipName('${stem.isEmpty ? 'photo' : stem}${_extOf[picture]}');
    final data = base64Encode(m.bytes);
    if (data.length > AttachLimits.maxData) {
      return PreparedAttachment._(null, ComposerTexts.overSize(name, AttachLimits.maxFile));
    }
    return PreparedAttachment._(
      SendFile(name: name, mime: picture, data: data, thumb: m.bytes, size: m.bytes.length),
      null,
    );
  }
  final name = _clipName(m.name.isEmpty ? 'file' : m.name);
  if (m.bytes.length > AttachLimits.maxFile) {
    return PreparedAttachment._(null, ComposerTexts.overSize(name, AttachLimits.maxFile));
  }
  final dot = name.lastIndexOf('.');
  final ext = dot > 0 ? name.substring(dot + 1).toLowerCase() : '';
  var mime = (m.mime != null && m.mime!.isNotEmpty) ? m.mime! : (_mimeOfExt[ext] ?? 'application/octet-stream');
  if (mime.length > AttachLimits.maxMime) mime = 'application/octet-stream';
  return PreparedAttachment._(
    SendFile(name: name, mime: mime, data: base64Encode(m.bytes), size: m.bytes.length),
    null,
  );
}

/// Why [f] cannot join [have] (PhoneChat.svelte `keep`), or null when it can.
String? whyNotKeep(List<SendFile> have, SendFile f) {
  if (have.length >= AttachLimits.maxFiles) return ComposerTexts.tooMany(AttachLimits.maxFiles);
  final total = have.fold<int>(0, (n, x) => n + x.data.length);
  if (total + f.data.length > AttachLimits.maxTotal) return ComposerTexts.tooMuch;
  return null;
}

/// Adds each picked file in order. Returns the new list and the first
/// message to show (a file that does not fit is left out, the rest go on).
(List<SendFile>, String?) addAttachments(List<SendFile> have, Iterable<PickedMedia> picked) {
  final out = List<SendFile>.of(have);
  String? msg;
  for (final m in picked) {
    if (out.length >= AttachLimits.maxFiles) {
      msg ??= ComposerTexts.tooMany(AttachLimits.maxFiles);
      break;
    }
    final p = prepareAttachment(m);
    final f = p.file;
    if (f == null) {
      msg ??= p.error;
      continue;
    }
    final why = whyNotKeep(out, f);
    if (why != null) {
      msg ??= why;
      continue;
    }
    out.add(f);
  }
  return (out, msg);
}

/// Where photos and files come from. Tests pass a fake.
abstract class AttachmentSource {
  /// Pictures from the gallery, at most [limit] (≥ 1). Empty when cancelled.
  Future<List<PickedMedia>> photos({required int limit});

  /// A photo from the camera; null when cancelled.
  Future<PickedMedia?> camera();

  /// Any files of this device. Those after the first [limit], and those too
  /// large to send, come without their bytes. Empty when cancelled.
  Future<List<PickedMedia>> files({required int limit});

  /// What was picked while the app was gone: with little memory Android ends
  /// it while a picker or the camera is open. Empty when nothing was.
  Future<List<PickedMedia>> lost();
}

/// Thrown when the phone refuses access (camera / photos).
class AttachmentDenied implements Exception {
  const AttachmentDenied(this.text);

  final String text;

  @override
  String toString() => text;
}

/// The picker calls a shrunk copy `scaled_<name>`, and Android's own gives a
/// photo only a number: `scaled_1000000033.jpg` is `photo-033.jpg`.
String photoName(String name) {
  final n = name.startsWith('scaled_') ? name.substring(7) : name;
  final m = RegExp(r'^\d*?(\d{1,3})(\.\w+)?$').firstMatch(n);
  return m == null ? n : 'photo-${m[1]}${m[2] ?? ''}';
}

/// image_picker: the picker shrinks pictures natively (1600 px, quality 85).
class ImagePickerSource implements AttachmentSource {
  ImagePickerSource([ImagePicker? picker]) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  static Future<PickedMedia> _read(XFile f) async =>
      PickedMedia(name: photoName(f.name), bytes: await f.readAsBytes(), mime: f.mimeType);

  /// The copies the pickers made go as soon as the picked bytes are read, or
  /// nothing came of it.
  static Future<T> _tidy<T>(Future<T> Function() pick) async {
    final copies = await pickerCopies();
    final before = await copies?.paths() ?? const <String>{};
    try {
      return await pick();
    } finally {
      unawaited(copies?.clean(except: before));
    }
  }

  @override
  Future<List<PickedMedia>> photos({required int limit}) => _tidy(() async {
    try {
      final List<XFile> files;
      if (limit <= 1) {
        final one = await _picker.pickImage(
          source: ImageSource.gallery,
          maxWidth: AttachLimits.maxSide,
          maxHeight: AttachLimits.maxSide,
          imageQuality: AttachLimits.quality,
          requestFullMetadata: false,
        );
        files = one == null ? const [] : [one];
      } else {
        files = await _picker.pickMultiImage(
          maxWidth: AttachLimits.maxSide,
          maxHeight: AttachLimits.maxSide,
          imageQuality: AttachLimits.quality,
          limit: limit,
          requestFullMetadata: false,
        );
      }
      return [for (final f in files) await _read(f)];
    } on PlatformException catch (e) {
      if (e.code.contains('denied')) throw const AttachmentDenied(ComposerTexts.photosDenied);
      rethrow;
    }
  });

  @override
  Future<List<PickedMedia>> lost() async {
    if (defaultTargetPlatform != TargetPlatform.android) return const [];
    return _tidy(() async {
      final out = <PickedMedia>[];
      try {
        final r = await _picker.retrieveLostData();
        for (final f in r.files ?? const <XFile>[]) {
          out.add(await _read(f));
        }
      } catch (_) {} // nothing to be had from it
      try {
        final r = await FilePickerAndroid().retrieveLostData();
        for (final f in r?.files ?? const <PlatformFile>[]) {
          final size = f.lengthSync() ?? await f.length() ?? 0;
          final bytes = size <= AttachLimits.maxFile ? await f.readAsBytes() : Uint8List(0);
          out.add(PickedMedia(name: f.name, bytes: bytes, size: size));
        }
      } catch (_) {}
      return out;
    });
  }

  @override
  Future<List<PickedMedia>> files({required int limit}) => _tidy(() async {
    final picked = await FilePicker.pickFiles();
    return [
      for (final (i, f) in picked.indexed)
        await () async {
          final size = f.lengthSync() ?? await f.length() ?? 0;
          final read = i < limit && size <= AttachLimits.maxFile;
          return PickedMedia(name: f.name, bytes: read ? await f.readAsBytes() : Uint8List(0), size: size);
        }(),
    ];
  });

  @override
  Future<PickedMedia?> camera() => _tidy(() async {
    try {
      final f = await _picker.pickImage(
        source: ImageSource.camera,
        maxWidth: AttachLimits.maxSide,
        maxHeight: AttachLimits.maxSide,
        imageQuality: AttachLimits.quality,
        requestFullMetadata: false,
      );
      return f == null ? null : await _read(f);
    } on PlatformException catch (e) {
      if (e.code.contains('denied')) throw const AttachmentDenied(ComposerTexts.cameraDenied);
      rethrow;
    }
  });
}

/// The photo source of the composer (tests override it with a fake).
final attachmentSourceProvider = Provider<AttachmentSource>((ref) => ImagePickerSource());
