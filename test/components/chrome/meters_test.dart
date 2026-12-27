import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/ui/chrome/gallery.dart';

import 'chrome_golden.dart';

void main() {
  testWidgets('chrome meters', (t) => chromeGolden(t, 'meters', ChromeGallery.meters));
}
