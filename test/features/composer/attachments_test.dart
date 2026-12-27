// Attachments (CHAT-4): picture detection, names, the Tauri limits (6 files,
// 12 MB of base64, 5 MB per plain file) and their messages.

import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/sync/models.dart';
import 'package:playdown_mobile/features/composer/attachments.dart';

Uint8List _jpeg([int size = 64]) => Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, ...List.filled(size - 4, 7)]);
Uint8List _png() => Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3]);
Uint8List _gif() => Uint8List.fromList(ascii.encode('GIF89a...'));
Uint8List _webp() => Uint8List.fromList([...ascii.encode('RIFF'), 0, 0, 0, 0, ...ascii.encode('WEBPVP8 ')]);
Uint8List _heic() => Uint8List.fromList([0, 0, 0, 0x18, ...ascii.encode('ftypheic'), 1, 2, 3]);

SendFile _file(int dataChars) => SendFile(name: 'x', mime: 'image/jpeg', data: 'A' * dataChars);

void main() {
  test('sniffImageMime knows the four picture types and nothing else', () {
    expect(sniffImageMime(_jpeg()), 'image/jpeg');
    expect(sniffImageMime(_png()), 'image/png');
    expect(sniffImageMime(_gif()), 'image/gif');
    expect(sniffImageMime(_webp()), 'image/webp');
    expect(sniffImageMime(_heic()), isNull);
    expect(sniffImageMime(Uint8List(0)), isNull);
  });

  test('a picture keeps its bytes, gets the type from them and a matching name', () {
    final p = prepareAttachment(PickedMedia(name: 'IMG_2041.HEIC', bytes: _jpeg(), mime: 'image/heic'));
    expect(p.error, isNull);
    expect(p.file!.name, 'IMG_2041.jpg');
    expect(p.file!.mime, 'image/jpeg');
    expect(base64Decode(p.file!.data), _jpeg());
    expect(p.file!.thumb, isNotNull);
    expect(p.file!.size, 64);

    final png = prepareAttachment(PickedMedia(name: 'shot.png', bytes: _png()));
    expect(png.file!.name, 'shot.png');
    expect(png.file!.mime, 'image/png');

    final nameless = prepareAttachment(PickedMedia(name: '', bytes: _jpeg()));
    expect(nameless.file!.name, 'photo.jpg');
  });

  test('a format the phone cannot draw goes as a plain file (Tauri addPlain)', () {
    final p = prepareAttachment(PickedMedia(name: 'IMG_1.HEIC', bytes: _heic()));
    expect(p.file!.name, 'IMG_1.HEIC');
    expect(p.file!.mime, 'image/heic');
    expect(p.file!.thumb, isNull);
    final unknown = prepareAttachment(PickedMedia(name: 'blob', bytes: _heic()));
    expect(unknown.file!.mime, 'application/octet-stream');
    final told = prepareAttachment(PickedMedia(name: 'a.bin', bytes: _heic(), mime: 'application/x-thing'));
    expect(told.file!.mime, 'application/x-thing');
  });

  test('plain files over 5 MB are refused with the Tauri text', () {
    final big = Uint8List(AttachLimits.maxFile + 1);
    final p = prepareAttachment(PickedMedia(name: 'movie.mov', bytes: big));
    expect(p.file, isNull);
    expect(p.error, 'movie.mov is over 5.0 MB.');
  });

  test('long names are cut to the desktop limit and keep their extension', () {
    final p = prepareAttachment(PickedMedia(name: '${'n' * 300}.jpg', bytes: _jpeg()));
    expect(p.file!.name.length, AttachLimits.maxName);
    expect(p.file!.name, endsWith('.jpg'));
  });

  test('at most 6 attachments, at most 12 MB of base64 in one message', () {
    final six = [for (var i = 0; i < 6; i++) _file(10)];
    expect(whyNotKeep(six, _file(10)), 'At most 6 attachments.');
    expect(whyNotKeep(six.sublist(0, 5), _file(10)), isNull);
    final full = [_file(AttachLimits.maxTotal - 5)];
    expect(whyNotKeep(full, _file(6)), 'Too much to send at once.');
    expect(whyNotKeep(full, _file(5)), isNull);
  });

  test('addAttachments keeps what fits and reports the first problem', () {
    final have = [for (var i = 0; i < 5; i++) _file(10)];
    final (out, msg) = addAttachments(have, [
      PickedMedia(name: 'a.jpg', bytes: _jpeg()),
      PickedMedia(name: 'b.jpg', bytes: _jpeg()),
    ]);
    expect(out.length, 6);
    expect(out.last.name, 'a.jpg');
    expect(msg, 'At most 6 attachments.');

    final (none, ok) = addAttachments(const [], [PickedMedia(name: 'a.jpg', bytes: _jpeg())]);
    expect(none.single.mime, 'image/jpeg');
    expect(ok, isNull);
  });

  test('fileSize as lib.ts', () {
    expect(fileSize(100), '1 KB');
    expect(fileSize(340 * 1024), '340 KB');
    expect(fileSize(5 * 1024 * 1024), '5.0 MB');
    expect(fileSize(1258291), '1.2 MB');
  });

  test('the wire form is name / mime / data only', () {
    final p = prepareAttachment(PickedMedia(name: 'a.jpg', bytes: _jpeg()));
    expect(p.file!.toWire().keys, ['name', 'mime', 'data']);
  });
}
