// The device's file picker, several files at once. In one place because its
// package differs between this branch and the one for iOS 12.

// Always there: it is what file_picker itself uses on Android.
// ignore: depend_on_referenced_packages
import 'package:android_file_picker/android_file_picker.dart' show FilePickerAndroid;
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart' show XFile;

/// The files picked, none when the picker was closed. They are read later
/// from the copies the picker leaves (housekeeping removes those).
Future<List<XFile>> pickAnyFiles({bool several = true}) async {
  final picked = await FilePicker.pickFiles();
  return _read(several ? picked : picked.take(1));
}

/// Files picked while Android ended the app.
Future<List<XFile>> lostFiles() async => _read((await FilePickerAndroid().retrieveLostData())?.files ?? const []);

List<XFile> _read(Iterable<PlatformFile> files) => [
  for (final f in files)
    if (f.path != null) XFile(f.path!, name: f.name),
];
