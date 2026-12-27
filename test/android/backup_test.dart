// Android backs up nothing of the app: chats, files and pairings stay on the
// device.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('no backup and no transfer to another device', () {
    final app = RegExp(r'<application[^>]*>').firstMatch(File('android/app/src/main/AndroidManifest.xml').readAsStringSync())![0]!;
    expect(app, contains('android:allowBackup="false"'));
    expect(app, contains('android:dataExtractionRules="@xml/data_extraction_rules"'));
    final rules = File('android/app/src/main/res/xml/data_extraction_rules.xml').readAsStringSync();
    expect(rules, isNot(contains('<include')));
    for (final part in ['cloud-backup', 'device-transfer']) {
      final body = RegExp('<$part>(.*?)</$part>', dotAll: true).firstMatch(rules)![1]!;
      for (final d in ['root', 'file', 'database', 'sharedpref', 'external']) {
        expect(body, contains('<exclude domain="$d" />'), reason: part);
      }
    }
  });
}
