// The device's file picker, several files at once. In one place because its
// package differs between the versions for old and for new Flutter.

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart' show XFile;

/// The files picked, none when the picker was closed. They are read later
/// from the copies the picker leaves (housekeeping removes those).
Future<List<XFile>> pickAnyFiles({bool several = true}) async {
  final r = await FilePicker.pickFiles(allowMultiple: several);
  return [
    for (final f in r?.files ?? const <PlatformFile>[])
      if (f.path != null) XFile(f.path!, name: f.name),
  ];
}
