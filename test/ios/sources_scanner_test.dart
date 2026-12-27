// The parity scanners (support/sources.dart) on small fixtures: a gap in the
// Swift file is seen, and Kotlin bodies / nested whens do not count as
// methods. Proves ios_channel_parity_test.dart can fail.
//
// Owner: W7-B.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

import 'support/sources.dart';

void main() {
  final real = swiftAppDelegate().readAsStringSync();

  test('removing one fixed answer from the Swift file is seen', () {
    final full = SwiftChannels.parse(real);
    expect(full.handled['pd/alerts'], contains('takeOpen'));
    final cut = SwiftChannels.parse(real.replaceFirst('"takeOpen": .nothing,', ''));
    expect(cut.handled['pd/alerts'], isNot(contains('takeOpen')));
  });

  test('a case added to handle() without `implemented` is seen', () {
    final extra = real.replaceFirst('    case "endBackgroundGrace":', '    case "brandNew":\n      result(nil)\n    case "endBackgroundGrace":');
    final s = SwiftChannels.parse(extra);
    expect(s.handleCases['pd/platform'], contains('brandNew'));
    expect(s.implemented['pd/platform'], isNot(contains('brandNew')));
  });

  test('comments inside the tables are not methods', () {
    final s = SwiftChannels.parse(real);
    for (final v in s.handled.values) {
      expect(v.every((m) => RegExp(r'^\w+$').hasMatch(m)), isTrue);
    }
    expect(s.handled['pd/platform'], isNot(contains('NOTIF')));
  });

  test('Kotlin: only top-level branches of `when (call.method)` count', () {
    const kt = '''
class X {
  companion object { const val CHANNEL = "pd/alerts" }
  override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
    when (call.method) {
      "postAlert" -> {
        when (kind) { "needsYou" -> 1 }
        result.success(call.argument<String>("key"))
      }
      "a", "b" -> result.success(null)
      else -> result.notImplemented()
    }
  }
  fun other(kind: String) = when (kind) { "finished" -> 2; else -> 3 }
}
''';
    final (ch, methods) = KotlinChannels.parse(kt)!;
    expect(ch, 'pd/alerts');
    expect(methods, {'postAlert', 'a', 'b'});
  });

  test('Kotlin without a channel name serves pd/platform; without a when, nothing', () {
    expect(KotlinChannels.parse('fun f(call: MethodCall) { when (call.method) { "x" -> 1 } }')!.$1, 'pd/platform');
    expect(KotlinChannels.parse('class Y { val CHANNEL = "pd/alerts" }'), isNull);
  });

  test('Dart: direct calls and `_call<T>(method)` wrappers are both found', () {
    final dir = Directory('test/ios/.scan_fixture')..createSync(recursive: true);
    addTearDown(() => dir.deleteSync(recursive: true));
    File('${dir.path}/a.dart').writeAsStringSync('''
const chName = 'pd/alerts';
class A {
  final _ch = const MethodChannel(chName);
  Future<T?> _call<T>(String method, [Object? args]) async {
    try { return await _ch.invokeMethod<T>(method, args); } on MissingPluginException { return null; }
  }
  Future<void> x() => _call<Map<Object?, Object?>>('takeOpen');
  Future<void> y() => _ch.invokeMethod<List<Object?>>('activeAlerts');
}
''');
    File('${dir.path}/b.dart').writeAsStringSync('''
class B { final c = const MethodChannel('pd/platform'); Future<void> z() => c.invokeMethod('seal', {}); }
''');
    final d = DartChannels.scan(dir);
    final got = {for (final c in d.calls) '${c.channel}:${c.method}:${c.guarded}'};
    expect(got, {'pd/alerts:takeOpen:true', 'pd/alerts:activeAlerts:true', 'pd/platform:seal:false'});
  });
}
