import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/ui/chrome/gallery.dart';

import 'chrome_golden.dart';

void main() {
  testWidgets('chrome settings', (t) => chromeGolden(t, 'settings', ChromeGallery.settings));
}
