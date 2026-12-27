// Source scanners for the REL-2 parity checks (W7-B): which channel methods
// the Dart app calls, which the Kotlin side answers, which the Swift side
// answers. Plain text parsing on purpose: no build, no device.
import 'dart:io';

/// ios/Runner/AppDelegate.swift once it carries the W7-B policy, else the
/// unit's version under native_wip.
File swiftAppDelegate() {
  final live = File('ios/Runner/AppDelegate.swift');
  if (live.existsSync() && live.readAsStringSync().contains('enum PdIosPolicy')) return live;
  return File('native_wip/W7-B/ios/Runner/AppDelegate.swift');
}

/// `native_wip/<unit>/android` of every unit (Kotlin written beside the APK
/// under test, not yet copied into android/).
List<Directory> nativeWipAndroidDirs() {
  final root = Directory('native_wip');
  if (!root.existsSync()) return const [];
  return [
    for (final u in root.listSync().whereType<Directory>())
      if (Directory('${u.path}/android').existsSync()) Directory('${u.path}/android'),
  ];
}

/// The text between [open] (an index of '[' or '{') and its matching closer.
String matched(String s, int open) {
  final o = s[open], c = o == '[' ? ']' : (o == '{' ? '}' : ')');
  var depth = 0;
  var inStr = false;
  for (var i = open; i < s.length; i++) {
    final ch = s[i];
    if (ch == '"' && (i == 0 || s[i - 1] != r'\')) inStr = !inStr;
    if (inStr) continue;
    if (ch == '/' && i + 1 < s.length && s[i + 1] == '/') {
      i = s.indexOf('\n', i);
      if (i < 0) break;
      continue;
    }
    if (ch == o) depth++;
    if (ch == c) {
      depth--;
      if (depth == 0) return s.substring(open + 1, i);
    }
  }
  throw StateError('unbalanced $o at $open');
}

String _noLineComments(String s) => s.split('\n').map((l) {
  final i = l.indexOf('//');
  return i < 0 ? l : l.substring(0, i);
}).join('\n');

class SwiftChannels {
  SwiftChannels._(this.path, this.source, this.channels, this.implemented, this.fixed, this.handleCases);

  final String path;
  final String source;

  /// Channel names the plugin registers.
  final Set<String> channels;

  /// Per channel: methods with real work in `handle`.
  final Map<String, Set<String>> implemented;

  /// Per channel: fixed answers, as text ('true', 'false', 'null', '[]').
  final Map<String, Map<String, String>> fixed;

  /// Per channel: the string cases of its Swift handler ([handlerOf]).
  final Map<String, List<String>> handleCases;

  /// The Swift function that switches over a channel's methods.
  static const handlerOf = {'pd/platform': 'func handle(', 'pd/alerts': 'func handleAlerts(', 'pd/browser': 'func handleBrowser(', 'pd/files': 'func handleFiles(', 'pd/housekeeping': 'func handleHousekeeping('};

  /// Per channel: everything iOS answers.
  Map<String, Set<String>> get handled => {
    for (final ch in channels) ch: {...?implemented[ch], ...?fixed[ch]?.keys},
  };

  static SwiftChannels read(File f) => parse(f.readAsStringSync(), path: f.path);

  static SwiftChannels parse(String src, {String path = '<memory>'}) {
    // `static let channel = "pd/platform"` → {channel: pd/platform}
    final consts = {
      for (final m in RegExp(r'static let (\w+) = "(pd/[^"]+)"').allMatches(src)) m.group(1)!: m.group(2)!,
    };
    String chOf(String expr) {
      final e = expr.trim();
      if (e.startsWith('"')) return e.substring(1, e.length - 1);
      return consts[e.split('.').last] ?? (throw StateError('unknown channel constant $e'));
    }

    final registered = {
      for (final m in RegExp(r'FlutterMethodChannel\(name:\s*([\w."/]+)').allMatches(src)) chOf(m.group(1)!),
      for (final m in RegExp(r'FlutterEventChannel\(name:\s*([\w."/]+)').allMatches(src)) chOf(m.group(1)!),
    };

    Map<String, String> entries(String body) => {
      for (final m in RegExp(r'^\s*(\w+):\s*\[', multiLine: true).allMatches(body))
        chOf(m.group(1)!): matched(body, m.end - 1),
    };

    final implBody = matched(src, src.indexOf('[', src.indexOf('=', src.indexOf('static let implemented'))));
    final implemented = {
      for (final e in entries(implBody).entries)
        e.key: {for (final m in RegExp(r'"(\w+)"').allMatches(_noLineComments(e.value))) m.group(1)!},
    };

    final fixedBody = matched(src, src.indexOf('[', src.indexOf('=', src.indexOf('static let fixedAnswers'))));
    String answer(String a) => switch (a) {
      '.nothing' => 'null',
      '.emptyList' => '[]',
      '.bool(true)' => 'true',
      '.bool(false)' => 'false',
      _ when a.startsWith('.string(') => a.substring(8, a.length - 1),
      _ => throw StateError('unknown answer $a'),
    };
    final fixed = {
      for (final e in entries(fixedBody).entries)
        e.key: {
          for (final m in RegExp(r'"(\w+)":\s*(\.\w+(?:\([^)]*\))?)').allMatches(_noLineComments(e.value)))
            m.group(1)!: answer(m.group(2)!),
        },
    };

    final cases = <String, List<String>>{};
    handlerOf.forEach((ch, fn) {
      final at = src.indexOf(fn);
      if (at < 0) return;
      final body = matched(src, src.indexOf('{', at));
      // Only the outer switch over call.method: cases before `default:`.
      final outer = body.substring(0, body.indexOf('default:'));
      cases[ch] = [
        for (final m in RegExp(r'^\s*case ((?:"\w+"(?:,\s*)?)+):', multiLine: true).allMatches(outer))
          for (final n in RegExp(r'"(\w+)"').allMatches(m.group(1)!)) n.group(1)!,
      ];
    });
    return SwiftChannels._(path, src, registered, implemented, fixed, cases);
  }
}

class DartCall {
  DartCall(this.channel, this.method, this.file, {required this.guarded});
  final String channel;
  final String method;
  final String file;

  /// The file catches MissingPluginException.
  final bool guarded;
}

class DartEventChannel {
  DartEventChannel(this.channel, this.file, {required this.androidGuarded});
  final String channel;
  final String file;
  final bool androidGuarded;
}

class DartChannels {
  DartChannels._(this.calls, this.eventChannels);
  final List<DartCall> calls;
  final List<DartEventChannel> eventChannels;

  static final _channelLit = RegExp(r"""(?:Method|Event)Channel\(\s*'(pd/[^']+)'""");
  static final _channelConst = RegExp(r"""(?:static )?const (\w+) = '(pd/[^']+)'""");
  static final _channelByConst = RegExp(r'MethodChannel\(\s*(\w+)\s*\)');
  static final _eventLit = RegExp(r"""EventChannel\(\s*'(pd/[^']+)'""");
  static final _invoke = RegExp(r"""invoke(?:Map|List)?Method\b[^(;]*\(\s*'(\w+)'""");

  /// A private wrapper that passes its `method` argument on to invokeMethod:
  /// `Future<T?> _call<T>(String method, …)`.
  static final _wrapperDecl = RegExp(r'(\w+)<T>\(\s*String method\b');

  static DartChannels scan(Directory lib) {
    final calls = <DartCall>[];
    final events = <DartEventChannel>[];
    for (final f in lib.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.dart'))) {
      final src = f.readAsStringSync();
      if (!src.contains('pd/')) continue;
      final consts = {for (final m in _channelConst.allMatches(src)) m.group(1)!: m.group(2)!};
      final names = <String>{
        for (final m in _channelLit.allMatches(src)) m.group(1)!,
        for (final m in _channelByConst.allMatches(src))
          if (consts[m.group(1)] != null) consts[m.group(1)]!,
      };
      for (final m in _eventLit.allMatches(src)) {
        events.add(DartEventChannel(m.group(1)!, f.path,
            androidGuarded: src.contains('isAndroid') || src.contains('TargetPlatform.android')));
      }
      final methods = {for (final m in _invoke.allMatches(src)) m.group(1)!};
      for (final w in _wrapperDecl.allMatches(src)) {
        final call = RegExp('\\b${RegExp.escape(w.group(1)!)}\\b[^(;]*\\(\\s*\'(\\w+)\'');
        methods.addAll([for (final m in call.allMatches(src)) m.group(1)!]);
      }
      if (methods.isEmpty) continue;
      final methodChannels = names.difference({for (final e in _eventLit.allMatches(src)) e.group(1)!});
      if (methodChannels.length != 1) {
        throw StateError('${f.path}: ${methodChannels.length} pd/* method channels ($methodChannels); '
            'extend DartChannels.scan to attribute its calls');
      }
      final guarded = src.contains('MissingPluginException');
      for (final m in methods) {
        calls.add(DartCall(methodChannels.single, m, f.path, guarded: guarded));
      }
    }
    return DartChannels._(calls, events);
  }
}

class KotlinChannels {
  KotlinChannels._(this.methods, this.files);

  /// Per channel: the methods a `when (call.method)` answers.
  final Map<String, Set<String>> methods;
  final Map<String, Set<String>> files;

  static final _channel = RegExp(r'"(pd/[^"]+)"');
  static final _when = RegExp(r'when\s*\(\s*call\.method\s*\)\s*\{');
  static final _branch = RegExp(r'^\s*((?:"\w+"\s*,?\s*)+)->', multiLine: true);

  static KotlinChannels scan(List<Directory> roots) {
    final methods = <String, Set<String>>{};
    final files = <String, Set<String>>{};
    for (final root in roots) {
      if (!root.existsSync()) continue;
      for (final f in root.listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.kt'))) {
        final found = parse(f.readAsStringSync(), path: f.path);
        if (found == null) continue;
        (methods[found.$1] ??= {}).addAll(found.$2);
        if (found.$2.isNotEmpty) (files[found.$1] ??= {}).add(f.path);
      }
    }
    return KotlinChannels._(methods, files);
  }

  /// The channel and the methods one Kotlin source answers; null when it has
  /// no `when (call.method)`.
  static (String, Set<String>)? parse(String src, {String path = '<memory>'}) {
    final whens = _when.allMatches(src).toList();
    if (whens.isEmpty) return null;
    final chans = {for (final m in _channel.allMatches(src)) m.group(1)!};
    // A handler file without its own channel name serves pd/platform
    // (MainActivity / PdPlatformChannel delegate to it).
    final ch = chans.length == 1 ? chans.single : (chans.isEmpty ? 'pd/platform' : null);
    if (ch == null) throw StateError('$path: several channels $chans; extend KotlinChannels.scan');
    final out = <String>{};
    for (final w in whens) {
      // Only the top level of the when: nested blocks are bodies, not branches.
      final top = _topLevel(matched(src, w.end - 1));
      for (final b in _branch.allMatches(top)) {
        for (final n in RegExp(r'"(\w+)"').allMatches(b.group(1)!)) {
          out.add(n.group(1)!);
        }
      }
    }
    return (ch, out);
  }

  /// [body] with every nested {…} block blanked out.
  static String _topLevel(String body) {
    final out = StringBuffer();
    var depth = 0;
    for (var i = 0; i < body.length; i++) {
      final ch = body[i];
      if (ch == '{') depth++;
      if (depth == 0) out.write(ch);
      if (ch == '}') depth--;
    }
    return out.toString();
  }
}
