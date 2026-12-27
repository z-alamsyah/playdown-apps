// A picture decoded no larger than it is looked at: a 12 MP photo takes about
// 48 MB decoded whole. Never larger than it is, and its shape stays.

import 'dart:typed_data';

import 'package:flutter/widgets.dart';

/// [bytes] at most [width] x [height] logical pixels, times [zoom] for
/// looking closer.
ImageProvider sizedPicture(BuildContext context, Uint8List bytes, {required Size size, double zoom = 1}) {
  final k = MediaQuery.devicePixelRatioOf(context) * zoom;
  return ResizeImage(
    MemoryImage(bytes),
    width: (size.width * k).ceil(),
    height: (size.height * k).ceil(),
    policy: ResizeImagePolicy.fit,
  );
}

/// A whole-screen picture that can be zoomed: twice the screen.
ImageProvider screenPicture(BuildContext context, Uint8List bytes) =>
    sizedPicture(context, bytes, size: MediaQuery.sizeOf(context), zoom: 2);
