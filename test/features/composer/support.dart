// Fakes for the composer tests: a speech recognizer, a photo source and a
// project folder.

import 'dart:async';
import 'dart:typed_data';

import 'package:playdown_mobile/features/composer/attachments.dart';
import 'package:playdown_mobile/features/composer/project_files.dart';
import 'package:playdown_mobile/features/composer/voice.dart';

class FakeVoiceEngine implements VoiceEngine {
  FakeVoiceEngine({this.available = true});

  bool available;
  int starts = 0, stops = 0, cancels = 0;
  String? language;
  void Function(String, bool)? _words;
  void Function(double)? _level;
  void Function(String, bool)? _error;
  void Function()? _done;

  bool get listening => _words != null;

  @override
  Future<bool> start({
    required String language,
    required void Function(String words, bool isFinal) onWords,
    required void Function(double level) onLevel,
    required void Function(String error, bool permanent) onError,
    required void Function() onDone,
  }) async {
    starts++;
    this.language = language;
    if (!available) return false;
    _words = onWords;
    _level = onLevel;
    _error = onError;
    _done = onDone;
    return true;
  }

  void say(String words, {bool isFinal = false}) => _words?.call(words, isFinal);
  void level(double l) => _level?.call(l);
  void fail(String error, {bool permanent = true}) => _error?.call(error, permanent);
  void done() => _done?.call();

  void _off() {
    _words = null;
    _level = null;
    _error = null;
    _done = null;
  }

  @override
  Future<void> setLanguage(String language) async => this.language = language;

  @override
  Future<void> stop() async {
    stops++;
    _off();
  }

  @override
  Future<void> cancel() async {
    cancels++;
    _off();
  }
}

/// A tiny JPEG-looking file (the bytes only need the JPEG magic).
Uint8List fakeJpeg([int size = 32]) => Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, ...List.filled(size - 4, 1)]);

class FakeAttachmentSource implements AttachmentSource {
  List<PickedMedia> gallery = [PickedMedia(name: 'IMG_2041.jpg', bytes: fakeJpeg(), mime: 'image/jpeg')];
  PickedMedia? shot = PickedMedia(name: 'scaled_1.jpg', bytes: fakeJpeg(48));
  Object? error;
  final List<int> limits = [];
  int cameras = 0;

  /// The picker stays open until this completes.
  Completer<void>? wait;

  @override
  Future<List<PickedMedia>> photos({required int limit}) async {
    limits.add(limit);
    await wait?.future;
    if (error != null) throw error!;
    return gallery.take(limit).toList();
  }

  List<PickedMedia> device = [PickedMedia(name: 'notes.pdf', bytes: Uint8List.fromList([37, 80, 68, 70]))];

  @override
  Future<List<PickedMedia>> files({required int limit}) async {
    limits.add(limit);
    if (error != null) throw error!;
    return device;
  }

  /// Picked while the app was gone.
  List<PickedMedia> missed = const [];

  @override
  Future<List<PickedMedia>> lost() async => missed;

  @override
  Future<PickedMedia?> camera() async {
    cameras++;
    if (error != null) throw error!;
    return shot;
  }
}

/// A project folder as list_dir_tree would give it.
ProjectTree fakeTree(String root) => parseProjectTree(root, {
  'nodes': [
    {
      'name': 'src',
      'path': '$root/src',
      'is_dir': true,
      'children': [
        {'name': 'list.ts', 'path': '$root/src/list.ts', 'is_dir': false},
      ],
    },
    {'name': 'README.md', 'path': '$root/README.md', 'is_dir': false},
  ],
  'truncated': false,
});
