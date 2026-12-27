// Attachments of messages not sent yet, on the device.

import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/data/sync/models.dart';
import 'package:playdown_mobile/features/composer/attachments.dart';
import 'package:playdown_mobile/features/composer/unsent_files.dart';

import 'support.dart';

void main() {
  test('names of picked photos', () {
    expect(photoName('scaled_1000000033.jpg'), 'photo-033.jpg');
    expect(photoName('scaled_IMG_2041.jpg'), 'IMG_2041.jpg');
    expect(photoName('20.png'), 'photo-20.png');
    expect(photoName('Screenshot 1.png'), 'Screenshot 1.png');
  });

  late Directory dir;
  setUp(() => dir = Directory.systemTemp.createTempSync('pd_unsent'));
  tearDown(() => dir.deleteSync(recursive: true));

  final photo = prepareAttachment(PickedMedia(name: 'a.jpg', bytes: fakeJpeg())).file!;
  final pdf = prepareAttachment(PickedMedia(name: 'b.pdf', bytes: Uint8List.fromList([1, 2, 3]))).file!;

  test('kept across a restart, with the picture; removed when none are left', () async {
    final a = UnsentFiles(dir);
    await a.write('mac\nc1', [photo, pdf]);
    await a.write('mac\nc1', [pdf, photo]);

    final b = UnsentFiles(dir);
    expect(b.peek('mac\nc1'), isNull, reason: 'not read yet');
    final got = await b.read('mac\nc1');
    expect([for (final f in got) f.toWire()], [pdf.toWire(), photo.toWire()]);
    expect(got.first.thumb, isNull);
    expect(got.last.thumb, photo.thumb);
    expect(await b.read('mac\nc2'), isEmpty);

    await b.write('mac\nc1', const []);
    expect(dir.listSync(), isEmpty);
  });

  test('let go of in memory, still on the device', () async {
    final a = UnsentFiles(dir);
    await a.write('mac\nc1', [pdf]);
    a.forget('mac\nc1');
    await a.settled();
    await Future<void>.delayed(Duration.zero);
    expect(a.peek('mac\nc1'), isNull);
    expect((await a.read('mac\nc1')).single.name, 'b.pdf');
  });

  test('a picker that was open when the app ended is known, once, for its chat', () async {
    final a = UnsentFiles(dir);
    await a.picking('mac\nc1');
    expect(await a.wasPicking('mac\nc1'), isFalse, reason: 'it is open now');
    final b = UnsentFiles(dir);
    expect(await b.wasPicking('mac\nc2'), isFalse);
    expect(await b.wasPicking('mac\nc1'), isTrue);
    expect(await b.wasPicking('mac\nc1'), isFalse);

    await b.picking('mac\nc1');
    await b.picking(null);
    expect(await UnsentFiles(dir).wasPicking('mac\nc1'), isFalse);
  });

  test('goes with its computer', () async {
    final a = UnsentFiles(dir);
    await a.write('mac\nc1', const [SendFile(name: 'x', mime: 'y', data: 'AAAA')]);
    await a.write('gone\nc1', [pdf]);
    await UnsentFiles(dir).keepOnly({'mac'});
    final b = UnsentFiles(dir);
    expect(await b.read('mac\nc1'), hasLength(1));
    expect(await b.read('gone\nc1'), isEmpty);
  });
}
