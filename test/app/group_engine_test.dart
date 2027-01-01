// The phone with a real group: two engines on this Mac (each with a home of its
// own and a made-up Tailscale, built with `--features demo`), the second a
// Member of the first, and this app paired with the first only.
//
//   PD_ENGINE=<playdown-engine> PD_TEST_CLAUDE=<engine/tests/claude.py> \
//     flutter test test/app/group_engine_test.dart

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/di/app_deps.dart';
import 'package:playdown_mobile/app/di/di.dart';
import 'package:playdown_mobile/app/live.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/data/sync/chat_sync.dart';
import 'package:playdown_mobile/data/sync/models.dart';
import 'package:playdown_mobile/features/browser/data/tunnel.dart';
import 'package:playdown_mobile/features/computers/data/cubits.dart';
import 'package:playdown_mobile/features/computers/data/from_pair.dart';
import 'package:playdown_mobile/features/computers/ui/cubits.dart';
import 'package:playdown_mobile/features/computers/ui/wiring.dart';
import 'package:playdown_mobile/features/downloads/data/download_source.dart';
import 'package:playdown_mobile/features/pairing/data/pairing.dart';
import 'package:playdown_mobile/features/sessions/data/actions.dart';
import 'package:playdown_mobile/features/sessions/data/index.dart';

import '../data/support.dart' show StoreFile;

final _bin = Platform.environment['PD_ENGINE'], _claude = Platform.environment['PD_TEST_CLAUDE'];

Future<T> until<T extends Object>(T? Function() ok, String what, {int seconds = 20}) async {
  final end = DateTime.now().add(Duration(seconds: seconds));
  while (true) {
    final v = ok();
    if (v != null && v != false) return v;
    if (DateTime.now().isAfter(end)) fail('waited in vain: $what');
    await Future<void>.delayed(const Duration(milliseconds: 20));
  }
}

/// A computer with an engine, and what its own window would say and hear.
class _Computer {
  _Computer._(this.dir, this.port);

  final Directory dir;
  final int port;
  late WebSocket _window;
  final _answers = <int, Completer<Object?>>{};
  final _said = <Json>[];
  var _rid = 0;

  String get home => '${dir.path}/home';
  String get person => '${dir.path}/person';
  String get net => '${dir.path}/net';

  static Future<_Computer> start(String name) async {
    // Short: the path of a socket has 104 characters at most.
    final dir = Directory('/tmp').createTempSync('pd-g');
    final free = await ServerSocket.bind('127.0.0.1', 0);
    final c = _Computer._(dir, free.port);
    await free.close();
    Directory(c.home).createSync();
    Process.runSync('chmod', ['700', c.home]);
    Directory('${c.person}/work').createSync(recursive: true);
    File('${c.person}/work/$name.txt').writeAsStringSync('from $name');
    c._program('${c.person}/programs/claude', File(_claude!).readAsStringSync());
    for (final f in ['.profile', '.zprofile']) {
      File('${c.person}/$f').writeAsStringSync('export PATH="\$HOME/programs:\$PATH"\n');
    }
    File('${c.net}/addresses')
      ..createSync(recursive: true)
      ..writeAsStringSync('127.0.0.1\n');
    c._program('${c.net}/tailscale', r'''
#!/bin/sh
case "$*" in
'status --json') echo '{"BackendState":"Running","CertDomains":[],"TailscaleIPs":["127.0.0.1"]}' ;;
'serve status --json') echo '{}' ;;
*) exit 1 ;;
esac
'''.trimLeft());
    await c.go();
    await c.ask('group_rename', {'node': (await c.state())['node'], 'name': name});
    await c.ask('workspace_open', {'path': '${c.person}/work'});
    return c;
  }

  void _program(String path, String text) {
    File(path)
      ..createSync(recursive: true)
      ..writeAsStringSync(text);
    Process.runSync('chmod', ['+x', path]);
  }

  // Nothing of whoever runs the test.
  Future<ProcessResult> _run(List<String> args) => Process.run(
    _bin!,
    args,
    environment: {
      'HOME': person,
      'PATH': '/usr/bin:/bin',
      'SHELL': '/bin/sh',
      'PLAYDOWN_ENGINE_HOME': home,
      'PLAYDOWN_ENGINE_PORT': '$port',
      'PLAYDOWN_ENGINE_TAILNET': net,
      'PLAYDOWN_ENGINE_TELEGRAM': 'http://127.0.0.1:9',
      'PLAYDOWN_ENGINE_UPDATES': 'http://127.0.0.1:9',
      'PLAYDOWN_ENGINE_BROWSER': '$net/browser',
      'PLAYDOWN_ENGINE_OPEN': '/usr/bin/false',
    },
    includeParentEnvironment: false,
  );

  Future<void> go() async {
    final r = await _run(['start']);
    if (r.exitCode != 0) fail('start: ${r.stdout}${r.stderr}');
    final client = HttpClient()
      ..connectionFactory = (_, _, _) =>
          Socket.startConnect(InternetAddress('$home/engine.sock', type: InternetAddressType.unix), 0);
    _window = await WebSocket.connect('ws://localhost/ws?engine=1', customClient: client);
    _window.listen((m) {
      final e = jsonDecode('$m') as Json;
      if (e['ev'] != 'rpc_result') return _said.add(e);
      final a = _answers.remove(e['rid']);
      e['ok'] == true ? a?.complete(e['result']) : a?.completeError('${e['error']}');
    });
  }

  Future<void> stop() => _run(['stop']);

  Future<Object?> ask(String cmd, [Json args = const {}]) {
    final c = _answers[++_rid] = Completer();
    _window.add(jsonEncode({'op': 'rpc', 'rid': _rid, 'cmd': cmd, 'args': args}));
    return c.future
        .timeout(const Duration(seconds: 20))
        .onError<Object>((e, _) => throw StateError('$cmd: $e'));
  }

  /// This one in the list of its group.
  Future<Json> state() async =>
      ((await ask('group_state'))! as Json)['computers'].cast<Json>().firstWhere((Json c) => c['self'] == true) as Json;

  Future<Json> hears(String ev, bool Function(Json e) which) =>
      until(() => _said.where((e) => e['ev'] == ev && which(e)).lastOrNull, '$ev of the engine');

  /// The open pairing window.
  Future<Json> invites() async {
    await ask('remote_pair', {'open': true});
    final e = await hears('remote', (e) => e['line'] is Map && e['line']['event'] == 'pairing' && e['line']['open'] == true);
    return e['line'] as Json;
  }

  Future<void> end() async {
    await stop();
    dir.deleteSync(recursive: true);
  }
}

void main() {
  test('paired with the Master, all of the group is there', () async {
    WidgetsFlutterBinding.ensureInitialized();
    HttpOverrides.global = null;
    final [mini, linux] = await Future.wait([_Computer.start('mini'), _Computer.start('linux')]);
    addTearDown(() => Future.wait([mini.end(), linux.end()]));
    await mini.ask('settings_set', {'key': 'remoteAccess', 'value': true});
    await mini.hears('remote', (e) => e['line']['event'] == 'network' && e['line']['state'] == 'ready');

    // The phone, with the code of the Master.
    final open = await mini.invites();
    final link = parsePairLink('${open['app']['link']}')!;
    final pairing = startPairing(addrs: link.addrs, code: link.code, deviceName: 'Phone', platform: 'test');
    final asked = await mini.hears('remote', (e) => e['line']['event'] == 'request' && e['line']['pid'] != null);
    await mini.ask('remote_decide', {'pid': asked['line']['pid'], 'approve': true, 'access': 'full'});
    final paired = await pairing.result;

    final store = JsonComputerStore.memory();
    final deps = appDeps([
      put<ComputerStore>(store),
      make<ComputerStoreSeam>((deps) => ComputerStoreSeam(deps.read<ComputerStore>())),
    ]);
    addTearDown(deps.close);
    deps
      ..read<ComputerLinkFeeder>()
      ..read<SessionsIndex>();
    final master = (await saveFromPair(store, paired)).id;
    final hub = deps.read<LinkHub>();
    await until(() => hub.link(master).online, 'the Master');

    // The other computer joins while the phone looks.
    final code = await mini.invites();
    await linux.ask('group_join', {'link': code['computer']['link']});
    final wants = await mini.hears('group', (e) => e['request'] != null);
    await mini.ask('group_decide', {'req': wants['request']['req'], 'approve': true});
    final member = await until(() => store.all.where((c) => c.via == master).firstOrNull, 'the Member');
    final id = member.id, there = hub.link(id);
    expect(member.name, 'linux');
    await until(() => there.online && there.status.workspaces.isNotEmpty, 'its folders');
    expect(store.all.first.node, isNotNull);
    final views = deps.read<ComputerViewsCubit>();
    await until(() => views.state.length == 2 && views.state.last.online, 'its card');
    expect(views.state.last.statusLine, 'via mini · Full access');

    // Its files.
    final work = '${linux.person}/work';
    final files = await there.rpc<Object?>('list_dir', {'path': work});
    expect('$files', contains('linux.txt'));
    final part = await LinkSource(there).open('$work/linux.txt');
    expect(utf8.decode([for (final b in await part.bytes.toList()) ...b]), 'from linux');
    await expectLater(
      LinkTunnels(there).open('localhost', 80),
      throwsA(isA<TunnelException>().having((e) => e.why, 'why', TunnelFailure.group)),
    );

    // A terminal and a chat there, started like on any computer.
    final actions = deps.read<SessionActions>();
    final ws = await actions.ensureWindow(id, work);
    final term = await actions.newTerminal(id, ws);
    expect(term!.computer, id);
    expect([for (final s in hub.link(master).status.sessions) s['id']], isEmpty);
    final chat = await actions.newChat(id, ws: ws);
    final file = StoreFile();
    final kept = await file.open();
    final sync = ChatSync(link: there, store: Future.value(kept), computer: id, rowId: chat!.id);
    await sync.open();
    await until(() => sync.view.seen, 'the chat');
    Future<void> says(String text, [List<SendFile> files = const []]) async {
      sync.send(text, files: files);
      await until(
        () => sync.view.sends.isEmpty && sync.view.meta?['busy'] != true && jsonEncode([for (final t in sync.view.turns) t.json]).contains(text),
        'an answer to $text',
      );
    }

    await says('hello there');
    // Large enough to go up in parts.
    final data = base64Encode(List.filled(300000, 7));
    await says('with a file', [SendFile(name: 'big.bin', mime: 'application/octet-stream', data: data)]);

    // The Master goes and comes back: what was open on the Member goes on.
    await mini.stop();
    await until(() => views.state.last.groupStatus == 'Waiting for mini', 'waiting');
    await mini.go();
    await until(() => there.online, 'both are back', seconds: 40);
    await says('again');

    // The Member goes and comes back.
    await linux.stop();
    await until(() => there.status.offline, 'it is gone');
    expect(hub.link(master).online, isTrue);
    expect(views.state.last.groupStatus, startsWith('Offline since'));
    await linux.go();
    await until(() => there.online, 'it is back', seconds: 30);

    // Out of the group: gone from the phone.
    await mini.ask('group_remove', {'node': id});
    await until(() => store.all.length == 1, 'it left');
    await sync.close();
    await kept.close();
    file.delete();
  }, skip: _bin == null || _claude == null ? 'PD_ENGINE and PD_TEST_CLAUDE are not set' : false, timeout: const Timeout(Duration(minutes: 3)));
}
