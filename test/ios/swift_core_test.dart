// Runs test/ios/swift/run_core_test.sh: the PdIosCore block of the iOS
// AppDelegate.swift compiled for the Mac (seal format, permission answers,
// fixed answers) and the sealed format cross-checked against Android's
// javax.crypto calls. Skipped where there is no Swift compiler.
//
// Owner: W7-B.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  test('PdIosCore compiles on the Mac and passes its checks', () async {
    if (!Platform.isMacOS || Process.runSync('which', ['xcrun']).exitCode != 0) {
      return markTestSkipped('needs macOS with xcrun swiftc');
    }
    final r = await Process.run('bash', ['test/ios/swift/run_core_test.sh']);
    final out = '${r.stdout}${r.stderr}';
    // ignore: avoid_print
    print(out.trim());
    expect(r.exitCode, 0, reason: out);
    expect(out, matches(RegExp(r'ok \d+ checks')));
  }, timeout: const Timeout(Duration(minutes: 4)));
}
