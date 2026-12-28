import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';

/// Riverpod 3.3 (the last for this Dart) may ask for a refresh while a page
/// that comes back on screen is being built; Flutter objects in debug builds
/// only, a release build draws it in the same pass. Fixed in Riverpod 3.5
/// ("resuming a consumer with a diamond-shaped provider dependency graph").
/// Every other error still fails the test.
void allowRiverpodResume() {
  final before = FlutterError.onError;
  FlutterError.onError = (d) {
    final stack = '${d.stack}';
    if (d.exceptionAsString().contains('called during build') &&
        stack.contains('_UncontrolledProviderScopeState.scheduleRefresh') &&
        stack.contains('ConsumerStatefulElement._updateTickerMode')) {
      return;
    }
    before?.call(d);
  };
  addTearDown(() => FlutterError.onError = before);
}
