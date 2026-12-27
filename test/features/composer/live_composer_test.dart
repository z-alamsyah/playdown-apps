// The live composer (CHAT-4) against a fake computer: attachments (photos,
// camera, limits), "@path", the Mode / Model / Effort sheets, the "/" list,
// drafts, voice, Stop and view-only. Acceptance checks of FEATURE_MAP CHAT-4
// that need no device.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/app/theme/theme.dart';
import 'package:playdown_mobile/data/providers.dart';
import 'package:playdown_mobile/data/sync/store.dart';
import 'package:playdown_mobile/features/composer/attachments.dart';
import 'package:playdown_mobile/features/composer/composer_providers.dart';
import 'package:playdown_mobile/features/composer/drafts.dart';
import 'package:playdown_mobile/features/composer/live_composer.dart';
import 'package:playdown_mobile/features/composer/model_sheet.dart';
import 'package:playdown_mobile/features/composer/project_files.dart';
import 'package:playdown_mobile/features/composer/voice.dart';
import 'package:playdown_mobile/features/files/ui/files_providers.dart' show filesPortProvider;
import 'package:playdown_mobile/features/files/ui/memory_files_port.dart';
import 'package:playdown_mobile/ui/chat/composer.dart';
import 'package:playdown_mobile/ui/chat/pictures.dart' show PictureViewer;
import 'package:playdown_mobile/ui/chrome/chrome.dart' show PdSheet;

import '../../data/support.dart';
import 'support.dart';

const _chat = ChatRef('pc', 'r1');

Future<ChatStore> _noStore() => Future<ChatStore>.error(StateError('no store in this test'))..ignore();

// As the desktop sends it (remote.ts simpleMeta).
Json _meta({bool busy = false, String? effort, bool ultra = false, String mode = 'default', String? cwd = '/proj'}) => {
  'st': busy ? 'working' : 'idle',
  'busy': busy,
  'mode': mode,
  'model': 'opus',
  'modelName': 'Opus 5.5',
  'effort': effort,
  'ultra': ultra,
  'ultraOk': true,
  'cwd': ?cwd,
  'models': [
    {'v': 'opus', 't': 'Opus 5.5', 's': 'Most capable, for hard work'},
    {'v': 'sonnet', 't': 'Sonnet 5.5', 's': 'Fast and capable, for everyday work'},
    {'v': 'claude-opus-4-8', 't': 'Opus 4.8', 's': 'Earlier version', 'e': true},
  ],
  'levels': [
    ['low', 'Low'],
    ['medium', 'Medium'],
    ['high', 'High'],
    ['xhigh', 'Extra high'],
    ['max', 'Max'],
  ],
  'modes': [
    ['default', 'Manual', 'Asks before edits and most commands', false],
    ['acceptEdits', 'Accept edits', 'Edits and deletes project files without asking', false],
    ['plan', 'Plan', 'Explores and presents a plan before editing', false],
    ['bypassPermissions', 'Bypass permissions', 'Runs even dangerous commands without asking', true],
  ],
};

const _cmds = [
  ['compact', 'summarise the conversation'],
  ['review', 'review the open changes'],
  ['init', 'write CLAUDE.md'],
];

class _Rig {
  _Rig({bool viewOnly = false}) : link = FakeLink(viewOnly: viewOnly);

  final FakeLink link;
  final clock = FakeClock();
  final desk = FakeDesktop('r1', 2);
  final voice = FakeVoiceEngine();
  final photos = FakeAttachmentSource();
  final loads = <String>[];
  DraftStore drafts = MemoryDraftStore();
  late final ChatSyncHub hub = ChatSyncHub(store: _noStore(), linkOf: (_) => link, clock: clock);

  /// The names of all files; null = they do not come.
  Object? treeError;
  Completer<void>? treeWait;
  final folder = MemoryFilesPort()
    ..dir('/proj')
    ..dir('/proj/src')
    ..file('/proj/src/list.ts')
    ..file('/proj/README.md');

  Future<ProjectTree> load(String computer, String root) async {
    loads.add(root);
    await treeWait?.future;
    if (treeError != null) throw treeError!;
    return fakeTree(root);
  }

  Widget app({Widget? body}) => ProviderScope(
    overrides: [
      chatSyncHubProvider.overrideWithValue(hub),
      draftStoreProvider.overrideWithValue(drafts),
      voiceEngineProvider.overrideWithValue(voice),
      attachmentSourceProvider.overrideWithValue(photos),
      projectTreeLoaderProvider.overrideWithValue(load),
      filesPortProvider.overrideWith((ref, _) => folder),
    ],
    child: MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: buildPdTheme(),
      home: Scaffold(
        body: body ??
            const Column(
              children: [
                Expanded(child: SizedBox()),
                LiveComposer(chat: _chat),
              ],
            ),
      ),
    ),
  );

  /// The computer answers the attach, then [meta] / [cmds] arrive.
  Future<void> pump(WidgetTester t, {Json? meta, bool cmds = true}) async {
    t.view.physicalSize = const Size(360, 760);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    addTearDown(hub.dispose);
    await t.pumpWidget(app());
    await t.pump();
    final reply = desk.attachReply(link.last('ui_attach')!);
    link.deliver({...reply, 'meta': meta ?? _meta(), 'cmds': ?(cmds ? _cmds : null)});
    await frames(t);
  }

  void update(Json meta) => link.deliver(desk.ui(fromIx: desk.n, meta: meta));
}

Future<void> frames(WidgetTester t, [int n = 3]) async {
  for (var i = 0; i < n; i++) {
    await t.pump(const Duration(milliseconds: 20));
  }
}

/// Lets the sheet animations finish.
Future<void> settleSheet(WidgetTester t) async {
  for (var i = 0; i < 20; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

String _field(WidgetTester t) => t.widget<TextField>(find.byType(TextField)).controller!.text;
Composer _composer(WidgetTester t) => t.widget<Composer>(find.byType(Composer));

Future<void> _closeSheet(WidgetTester t) async {
  await t.tapAt(const Offset(180, 20));
  await settleSheet(t);
}

void main() {
  testWidgets('a gallery photo becomes a chip and goes with the message', (t) async {
    final r = _Rig();
    await r.pump(t);
    await t.tap(find.byIcon(PdIcons.plus));
    await settleSheet(t);
    expect(find.text('Add to message'), findsOneWidget);
    await t.tap(find.text('Photos'));
    await settleSheet(t);
    expect(r.photos.limits, [6], reason: 'the picker may return up to the 6 that fit');
    expect(find.text('IMG_2041…'), findsOneWidget, reason: 'at most 8 characters of the name');

    await t.tap(find.byIcon(PdIcons.up));
    await frames(t);
    final send = r.link.last('ui_send')!;
    expect(send['text'], '');
    expect((send['files'] as List).single, {'name': 'IMG_2041.jpg', 'mime': 'image/jpeg', 'data': isA<String>()});
    expect(find.text('IMG_2041…'), findsNothing, reason: 'the chips clear once sent');
  });

  testWidgets('camera adds a photo; a seventh is refused with the Tauri text; ✕ removes a chip', (t) async {
    final r = _Rig();
    r.photos.gallery = [for (var i = 0; i < 6; i++) PickedMedia(name: 'p$i.jpg', bytes: fakeJpeg())];
    await r.pump(t);
    await t.tap(find.byIcon(PdIcons.plus));
    await settleSheet(t);
    await t.tap(find.text('Photos'));
    await settleSheet(t);
    expect(_composer(t).attachments.length, 6);

    await t.tap(find.byIcon(PdIcons.plus));
    await settleSheet(t);
    await t.tap(find.text('Camera'));
    await settleSheet(t);
    expect(r.photos.cameras, 0, reason: 'no room: the camera does not open');
    expect(find.text('At most 6 attachments.'), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
    expect(find.text('At most 6 attachments.'), findsNothing, reason: 'the message goes after 3.5 s');

    await t.tap(find.bySemanticsLabel('Remove').first);
    await frames(t);
    expect(_composer(t).attachments.length, 5);
    await t.tap(find.byIcon(PdIcons.plus));
    await settleSheet(t);
    await t.tap(find.text('Camera'));
    await settleSheet(t);
    expect(r.photos.cameras, 1);
    expect(_composer(t).attachments.last.label, 'scaled_1.jpg');
  });

  testWidgets('Device file: uploaded with the message; what cannot go is said', (t) async {
    final r = _Rig();
    await r.pump(t);
    Future<void> add() async {
      await t.tap(find.byIcon(PdIcons.plus));
      await settleSheet(t);
      await t.tap(find.text('Device file'));
      await settleSheet(t);
    }

    await add();
    expect(r.photos.limits, [6]);
    expect(find.text('notes.pd…'), findsOneWidget);
    expect(r.loads, isEmpty, reason: 'not the project picker');

    r.photos.device = [PickedMedia(name: 'film.mp4', bytes: Uint8List(0), size: 90 * 1024 * 1024)];
    await add();
    expect(find.text('film.mp4 is over 5.0 MB.'), findsOneWidget);
    r.photos.device = [PickedMedia(name: 'none.txt', bytes: Uint8List(0), size: 0)];
    await add();
    expect(find.text('none.txt is empty.'), findsOneWidget);
    r.photos.device = [for (var i = 0; i < 6; i++) PickedMedia(name: 'f$i.txt', bytes: Uint8List.fromList([65]))];
    await add();
    expect(_composer(t).attachments.length, 6);
    expect(find.text('At most 6 attachments.'), findsOneWidget);
    r.photos.error = StateError('gone');
    await t.tap(find.bySemanticsLabel('Remove').last);
    await frames(t);
    await add();
    expect(find.text('Could not read the file'), findsOneWidget);

    await t.tap(find.byIcon(PdIcons.up));
    await frames(t);
    final files = r.link.last('ui_send')!['files'] as List;
    expect(files.length, 5);
    expect(files.first, {'name': 'notes.pdf', 'mime': 'application/pdf', 'data': 'JVBERg=='});
    await t.pump(const Duration(seconds: 4));
  });

  group('external keyboard', () {
    Future<_Rig> typing(WidgetTester t, String text, {Json? meta}) async {
      final r = _Rig();
      await r.pump(t, meta: meta);
      await t.showKeyboard(find.byType(TextField));
      if (text.isNotEmpty) await t.enterText(find.byType(TextField), text);
      await t.pump();
      return r;
    }

    Future<void> shiftEnter(WidgetTester t, {LogicalKeyboardKey key = LogicalKeyboardKey.enter}) async {
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyDownEvent(key);
      await t.sendKeyRepeatEvent(key);
      await t.sendKeyUpEvent(key);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await frames(t);
    }

    testWidgets('Shift+Enter sends once and keeps the focus', (t) async {
      final r = await typing(t, 'run the tests');
      await shiftEnter(t);
      expect([for (final m in r.link.sent) if (m['op'] == 'ui_send') m['text']], ['run the tests']);
      expect(_field(t), '');
      expect(t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus, isTrue);
    });

    testWidgets('Enter alone is left to the field (a new line)', (t) async {
      final r = await typing(t, 'one');
      expect(await t.sendKeyEvent(LogicalKeyboardKey.enter), isFalse, reason: 'not taken: the system types it');
      await frames(t);
      expect(r.link.last('ui_send'), isNull);
      expect(_field(t), 'one');
      final field = t.widget<TextField>(find.byType(TextField));
      expect((field.keyboardType, field.maxLines), (TextInputType.multiline, 6));
    });

    testWidgets('nothing typed: Shift+Enter sends nothing and does not stop Claude', (t) async {
      final r = await typing(t, '', meta: _meta(busy: true));
      expect(find.byIcon(PdIcons.stop), findsOneWidget);
      await shiftEnter(t);
      expect(r.link.last('ui_interrupt'), isNull);
      expect(r.link.last('ui_send'), isNull);
    });
  });

  testWidgets('a refused camera says so', (t) async {
    final r = _Rig();
    r.photos.error = const AttachmentDenied('Camera access is off: allow it in the phone settings.');
    await r.pump(t);
    await t.tap(find.byIcon(PdIcons.plus));
    await settleSheet(t);
    await t.tap(find.text('Camera'));
    await settleSheet(t);
    expect(find.text('Camera access is off: allow it in the phone settings.'), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('Project file → README.md puts "@README.md " in the text (project picker)', (t) async {
    final r = _Rig();
    await r.pump(t);
    await t.enterText(find.byType(TextField), 'look at');
    await t.tap(find.byIcon(PdIcons.plus));
    await settleSheet(t);
    await t.tap(find.text('Project file'));
    await settleSheet(t);
    expect(r.loads, ['/proj'], reason: 'the session folder (meta.cwd)');
    expect(find.text('From proj. Inserts @path into your message.'), findsOneWidget);
    expect(find.text('README.md'), findsOneWidget);
    expect(find.text('list.ts'), findsNothing, reason: 'it is inside src');

    Future<void> search(String q) async {
      await t.enterText(find.descendant(of: find.byKey(const ValueKey('files-search')), matching: find.byType(TextField)), q);
      await t.pump();
    }

    await search('lis');
    expect(find.text('list.ts'), findsOneWidget);
    await search('read');
    expect(find.text('list.ts'), findsNothing);
    await t.tap(find.text('README.md'));
    await settleSheet(t);
    expect(_field(t), 'look at @README.md ');
  });

  testWidgets('Project file: folders open one by one, also while the names do not come', (t) async {
    final r = _Rig()..treeWait = Completer<void>();
    await r.pump(t);
    Future<void> open() async {
      await t.tap(find.byIcon(PdIcons.plus));
      await settleSheet(t);
      await t.tap(find.text('Project file'));
      await settleSheet(t);
    }

    await open();
    await t.tap(find.text('src'));
    await settleSheet(t);
    expect(find.text('README.md'), findsNothing);
    await t.tap(find.text('proj'));
    await settleSheet(t);
    expect(find.text('README.md'), findsOneWidget);

    // Searching meanwhile: this folder, and it says so.
    final field = find.descendant(of: find.byKey(const ValueKey('files-search')), matching: find.byType(TextField));
    await t.enterText(field, 'e');
    await t.pump();
    expect(find.text('README.md'), findsOneWidget);
    expect(find.textContaining('Getting all file names'), findsOneWidget);
    r.treeError = Exception('the computer did not answer');
    r.treeWait!.complete();
    await frames(t);
    expect(find.text('README.md'), findsOneWidget);
    expect(find.textContaining('(the computer did not answer)'), findsOneWidget);
    r.treeError = null;
    await t.tap(find.text('Try again'));
    await frames(t);
    await t.enterText(field, 'list');
    await t.pump();
    expect(find.text('list.ts'), findsOneWidget);

    await t.enterText(field, '');
    await t.pump();
    await t.tap(find.text('src'));
    await settleSheet(t);
    await t.tap(find.text('list.ts'));
    await settleSheet(t);
    expect(_field(t), '@src/list.ts ');

    // Offline: what this device has.
    r.folder.setOnline(false);
    r.treeError = Exception('not connected');
    await open();
    expect(find.text('README.md'), findsOneWidget);
    await t.enterText(field, 'list');
    await t.pump();
    expect(find.text('list.ts'), findsOneWidget);
  });

  testWidgets('Project file without a known folder says so', (t) async {
    final r = _Rig();
    await r.pump(t, meta: _meta(cwd: null));
    await t.tap(find.byIcon(PdIcons.plus));
    await settleSheet(t);
    await t.tap(find.text('Project file'));
    await settleSheet(t);
    expect(find.text('This session has no project folder.'), findsOneWidget);
    expect(r.loads, isEmpty);
    await _closeSheet(t);
  });

  testWidgets('Effort High sends ui_effort; the pill follows the computer; Auto; busy disables', (t) async {
    final r = _Rig();
    await r.pump(t);
    expect(_composer(t).modelLabel, 'Opus 5.5');
    await t.tap(find.text('Opus 5.5').last);
    await settleSheet(t);
    expect(find.text('Model'), findsOneWidget);
    expect(find.text('EFFORT · AUTO'), findsOneWidget);
    expect(find.text('Opus 4.8'), findsNothing, reason: 'folded under Earlier versions');

    await t.tap(find.text('High'));
    await t.pump();
    expect(r.link.last('ui_effort'), {'op': 'ui_effort', 'level': 'high', 'id': 'r1'});
    expect(find.text('EFFORT · HIGH'), findsOneWidget, reason: 'shows the pick at once');

    r.update(_meta(effort: 'high'));
    await frames(t);
    expect(_composer(t).modelLabel, 'Opus 5.5 · High');

    await t.tap(find.byKey(const ValueKey('effort-auto')));
    await t.pump();
    expect(r.link.last('ui_effort')!['level'], 'auto');
    await _closeSheet(t);

    await t.pump(ComposerPicks.hold); // Auto was not taken

    // While Claude works the desktop ignores effort: disabled.
    r.update(_meta(effort: 'high', busy: true));
    await frames(t);
    final before = r.link.ops('ui_effort').length;
    await t.tap(find.text('Opus 5.5 · High'));
    await settleSheet(t);
    expect(find.text('EFFORT · HIGH (WAIT UNTIL CLAUDE IS IDLE)'), findsOneWidget);
    await t.tap(find.text('Low'));
    await t.tap(find.byKey(const ValueKey('effort-auto')));
    await t.pump();
    expect(r.link.ops('ui_effort').length, before);
    await _closeSheet(t);
    await t.pump(ComposerPicks.hold);
  });

  testWidgets('Ultracode row (ultraOk) toggles; a model row sends ui_model and closes', (t) async {
    final r = _Rig();
    await r.pump(t);
    await t.tap(find.text('Opus 5.5').last);
    await settleSheet(t);
    await t.tap(find.text('Ultracode off'));
    await t.pump();
    expect(r.link.last('ui_effort'), {'op': 'ui_effort', 'level': 'ultracode', 'on': true, 'id': 'r1'});

    await t.tap(find.text('Earlier versions'));
    await t.pump();
    expect(find.text('Opus 4.8'), findsOneWidget);
    await t.tap(find.text('Sonnet 5.5'));
    await settleSheet(t);
    expect(r.link.last('ui_model'), {'op': 'ui_model', 'model': 'sonnet', 'id': 'r1'});
    expect(find.text('Model'), findsNothing, reason: 'the sheet closed');
  });

  testWidgets('Mode: Plan sends ui_mode at once; Bypass asks first', (t) async {
    final r = _Rig();
    await r.pump(t);
    await t.tap(find.byKey(const ValueKey('composer-mode')));
    await settleSheet(t);
    expect(find.text('For this session. Claude asks less as you go down.'), findsOneWidget);
    await t.tap(find.text('Plan'));
    await settleSheet(t);
    expect(r.link.last('ui_mode'), {'op': 'ui_mode', 'mode': 'plan', 'id': 'r1'});

    await t.tap(find.byKey(const ValueKey('composer-mode')));
    await settleSheet(t);
    await t.tap(find.text('Bypass permissions'));
    await settleSheet(t);
    expect(find.text('Turn on Bypass permissions?'), findsOneWidget);
    await t.tap(find.text('Cancel'));
    await settleSheet(t);
    expect(r.link.ops('ui_mode').length, 1);
    await t.tap(find.text('Bypass permissions'));
    await settleSheet(t);
    await t.tap(find.text('Turn on'));
    await settleSheet(t);
    expect(r.link.last('ui_mode')!['mode'], 'bypassPermissions');

    r.update(_meta(mode: 'bypassPermissions'));
    await frames(t);
    expect(_composer(t).bypass, isTrue, reason: 'red line while Bypass is on');
  });

  testWidgets('the mode is an icon; a picked mode or model shows at once and stays', (t) async {
    final r = _Rig();
    await r.pump(t);
    expect(find.text('Manual'), findsNothing);
    Icon icon() => t.widget(find.descendant(of: find.byKey(const ValueKey('composer-mode')), matching: find.byType(Icon)));
    expect(icon().icon, PdIcons.shield);
    await t.tap(find.byKey(const ValueKey('composer-mode')));
    await settleSheet(t);
    await t.tap(find.text('Plan'));
    await settleSheet(t);
    expect(icon().icon, PdIcons.list, reason: 'before the computer says so');
    r.update(_meta(mode: 'plan'));
    await frames(t);
    await t.pump(ComposerPicks.hold);
    expect(icon().icon, PdIcons.list);

    await t.tap(find.text('Opus 5.5').last);
    await settleSheet(t);
    await t.tap(find.text('Sonnet 5.5'));
    await settleSheet(t);
    expect(_composer(t).modelLabel, 'Sonnet 5.5');
    // The computer's modelName stays the old one until Claude answers.
    r.update({..._meta(mode: 'plan'), 'model': 'sonnet'});
    await frames(t);
    await t.pump(ComposerPicks.hold);
    expect(_composer(t).modelLabel, 'Sonnet 5.5');
  });

  testWidgets('a pick the computer refuses goes back', (t) async {
    final r = _Rig();
    await r.pump(t);
    await t.tap(find.byKey(const ValueKey('composer-mode')));
    await settleSheet(t);
    await t.tap(find.text('Plan'));
    await settleSheet(t);
    expect(_composer(t).modeLabel, 'Plan');
    await t.pump(ComposerPicks.hold);
    expect(_composer(t).modeLabel, 'Manual');
  });

  testWidgets('a tap outside puts the keyboard away; scrolling and the own buttons keep it', (t) async {
    final r = _Rig();
    await r.pump(t);
    bool focused() => t.widget<EditableText>(find.byType(EditableText)).focusNode.hasFocus;
    await t.tap(find.byType(TextField));
    await t.pump();
    expect(focused(), isTrue);
    await t.dragFrom(const Offset(180, 200), const Offset(0, 120));
    await t.pump();
    expect(focused(), isTrue);
    await t.enterText(find.byType(TextField), 'hi');
    await t.tap(find.byIcon(PdIcons.up));
    await frames(t);
    expect(focused(), isTrue);
    await t.tapAt(const Offset(180, 200));
    await t.pump();
    expect(focused(), isFalse);
  });

  testWidgets('phone and tablet: a sheet takes at most 80% of the screen and its rows scroll', (t) async {
    final r = _Rig();
    await r.pump(t, meta: {
      ..._meta(),
      'models': [for (var i = 0; i < 40; i++) {'v': 'm$i', 't': 'Model $i', 's': 'about $i'}],
    });
    for (final size in const [Size(360, 760), Size(1180, 720)]) {
      t.view.physicalSize = size;
      await t.pump();
      await t.tap(find.text('Opus 5.5').last);
      await settleSheet(t);
      expect(t.getSize(find.byType(PdSheet)).height, lessThanOrEqualTo(size.height * .8 + .01));
      expect(find.text('Model 39').hitTestable(), findsNothing);
      await t.drag(find.text('Model 2'), const Offset(0, -4000));
      await settleSheet(t);
      expect(find.text('Model 39').hitTestable(), findsOneWidget);
      await _closeSheet(t);
    }
  });

  testWidgets('typing "/" lists the 3 desktop commands; a tap puts one in', (t) async {
    final r = _Rig();
    await r.pump(t);
    await t.enterText(find.byType(TextField), '/');
    await t.pump();
    expect(find.text('/compact'), findsOneWidget);
    expect(find.text('/review'), findsOneWidget);
    expect(find.text('/init'), findsOneWidget);
    expect(find.text('review the open changes'), findsOneWidget);

    await t.enterText(find.byType(TextField), '/rev');
    await t.pump();
    expect(find.text('/compact'), findsNothing);
    await t.tap(find.text('/review'));
    await t.pump();
    expect(_field(t), '/review ');
    expect(find.text('/review'), findsNothing, reason: 'the list closes after the word');

    await t.enterText(find.byType(TextField), 'and/or');
    await t.pump();
    expect(find.text('/compact'), findsNothing);
  });

  testWidgets('a draft survives leaving the chat and coming back; send clears it', (t) async {
    final r = _Rig();
    await r.pump(t);
    await t.enterText(find.byType(TextField), 'half a thought');
    await t.pump(LiveComposer.draftDelay);
    expect(r.drafts.read(draftKey(_chat)), 'half a thought');

    // Leave (the composer goes away) and come back.
    await t.pumpWidget(r.app(body: const SizedBox()));
    await t.pumpWidget(r.app());
    await t.pump();
    expect(_field(t), 'half a thought');

    await t.tap(find.byIcon(PdIcons.up));
    await frames(t);
    expect(r.link.last('ui_send')!['text'], 'half a thought');
    expect(r.drafts.read(draftKey(_chat)), isNull);
  });

  testWidgets('what is attached stays with its chat: another tab, a picker that outlives its screen', (t) async {
    final r = _Rig();
    await r.pump(t);
    Future<void> pick() async {
      await t.tap(find.byIcon(PdIcons.plus));
      await settleSheet(t);
      await t.tap(find.text('Photos'));
      await settleSheet(t);
    }

    await pick();
    await t.pumpWidget(r.app(body: const SizedBox()));
    await t.pumpWidget(r.app());
    await t.pump();
    expect(_composer(t).attachments.single.label, 'IMG_2041.jpg');

    // Another chat shows its own; the picked photo goes to the chat it was for.
    final late = r.photos.wait = Completer<void>();
    await pick();
    await t.pumpWidget(r.app(body: const LiveComposer(chat: ChatRef('mac', 'other'))));
    await t.pump();
    late.complete();
    await frames(t);
    expect(_composer(t).attachments, isEmpty);
    await t.pumpWidget(r.app());
    await t.pump();
    expect(_composer(t).attachments, hasLength(2));
  });

  testWidgets('a tap on a picture chip shows it; other files have nothing to show', (t) async {
    final r = _Rig();
    await r.pump(t);
    for (final what in ['Photos', 'Device file']) {
      await t.tap(find.byIcon(PdIcons.plus));
      await settleSheet(t);
      await t.tap(find.text(what));
      await settleSheet(t);
    }
    await t.tap(find.text('notes.pd…'));
    await settleSheet(t);
    expect(find.byType(PictureViewer), findsNothing);
    await t.tap(find.text('IMG_2041…'));
    await settleSheet(t);
    expect(find.byType(PictureViewer), findsOneWidget);
    t.takeException(); // the fake picture cannot be drawn
  });

  testWidgets('a draft kept from an earlier run fills the field (app restart)', (t) async {
    final r = _Rig()..drafts = MemoryDraftStore(initial: {draftKey(_chat): 'from before'});
    await r.pump(t);
    expect(_field(t), 'from before');
  });

  testWidgets('voice: words in grey until settled, ■ keeps, ✕ drops, Send sends', (t) async {
    final r = _Rig();
    await r.pump(t);
    await t.tap(find.byIcon(PdIcons.mic));
    await frames(t);
    expect(r.voice.listening, isTrue);
    var v = _composer(t).voice!;
    expect(v.timer, '● 0:00');

    r.voice.say('cek lagi');
    r.voice.say('cek lagi test');
    await t.pump(const Duration(milliseconds: 1100));
    v = _composer(t).voice!;
    expect(v.transcript, 'cek lagi ');
    expect(v.tentative, 'test');
    expect(v.timer, '● 0:01');
    expect(v.wave, isNotEmpty);

    // ■: voice off, the text stays to edit.
    await t.tap(find.byIcon(PdIcons.stop));
    await frames(t);
    expect(_composer(t).voice, isNull);
    expect(_field(t), 'cek lagi test');

    // ✕: what was heard goes, the text before stays.
    await t.tap(find.byIcon(PdIcons.mic));
    await frames(t);
    r.voice.say('nope');
    await t.pump();
    expect(_composer(t).voice!.tentative, 'nope');
    await t.tap(find.byIcon(PdIcons.close));
    await frames(t);
    expect(_field(t), 'cek lagi test');

    // Send while recording: stop and send at once.
    await t.tap(find.byIcon(PdIcons.mic));
    await frames(t);
    r.voice.say('dong');
    await t.pump();
    await t.tap(find.byIcon(PdIcons.up));
    await frames(t);
    expect(r.link.last('ui_send')!['text'], 'cek lagi test dong');
    expect(_composer(t).voice, isNull);
    expect(_field(t), isEmpty);
  });

  testWidgets('voice: the language button switches while recording and is kept', (t) async {
    final r = _Rig();
    await r.pump(t);
    await t.tap(find.byIcon(PdIcons.mic));
    await frames(t);
    final first = r.voice.language;
    final button = find.byKey(const ValueKey('voice-language'));
    expect(t.getSize(button).height, greaterThanOrEqualTo(36));
    r.voice.say('halo');
    await t.tap(button);
    await frames(t);
    expect(r.voice.language, isNot(first));
    expect(r.voice.listening, isTrue);
    final now = r.voice.language;
    await t.tap(find.byIcon(PdIcons.stop));
    await frames(t);
    await t.tap(find.byIcon(PdIcons.mic));
    await frames(t);
    expect(r.voice.language, now);
    await t.tap(find.byIcon(PdIcons.close));
    await frames(t);
  });

  testWidgets('Effort on Auto: a drag or a tap beside the track picks a stop', (t) async {
    final r = _Rig();
    await r.pump(t);
    await t.tap(find.text('Opus 5.5'));
    await t.pumpAndSettle();
    final slider = t.getRect(find.byKey(const ValueKey('effort-slider')));
    await t.tapAt(slider.topLeft + const Offset(32, 4));
    await t.pumpAndSettle();
    expect(r.link.last('ui_effort')!['level'], 'low');
    await t.tap(find.byKey(const ValueKey('effort-auto')));
    await t.pumpAndSettle();
    expect(r.link.last('ui_effort')!['level'], 'auto');
    await t.dragFrom(slider.topLeft + const Offset(40, 20), const Offset(285, 0));
    await t.pumpAndSettle();
    expect(r.link.last('ui_effort')!['level'], 'max');
  });

  testWidgets('a sheet ends clear above the three system buttons', (t) async {
    final r = _Rig();
    await r.pump(t);
    t.view.padding = const FakeViewPadding(bottom: 48);
    await t.pump();
    await t.tap(find.text('Opus 5.5'));
    await t.pumpAndSettle();
    expect(t.getRect(find.byKey(const ValueKey('effort-ultracode'))).bottom, lessThanOrEqualTo(760 - 48 - 16));
  });

  testWidgets('voice: the recognizer stopping by itself keeps the text', (t) async {
    final r = _Rig();
    await r.pump(t);
    await t.tap(find.byIcon(PdIcons.mic));
    await frames(t);
    r.voice.say('all of it', isFinal: true);
    r.voice.done();
    await frames(t);
    expect(_composer(t).voice, isNull);
    expect(_field(t), 'all of it');
  });

  testWidgets('voice: no recognizer → the keyboard-mic hint', (t) async {
    final r = _Rig()..voice.available = false;
    await r.pump(t);
    await t.tap(find.byIcon(PdIcons.mic));
    await frames(t);
    expect(_composer(t).voice, isNull);
    expect(find.text('Use the microphone on your keyboard to dictate.'), findsOneWidget);
    await t.pump(const Duration(seconds: 4));
  });

  testWidgets('busy: ■ stops Claude; with text, Send keeps it until Claude is done', (t) async {
    final r = _Rig();
    await r.pump(t, meta: _meta(busy: true));
    expect(_composer(t).sendMode, ComposerSendMode.stop);
    await t.tap(find.byIcon(PdIcons.stop));
    expect(r.link.last('ui_interrupt'), {'op': 'ui_interrupt', 'id': 'r1'});
    await t.enterText(find.byType(TextField), 'next');
    await t.pump();
    expect(_composer(t).sendMode, ComposerSendMode.send);
    await t.tap(find.byIcon(PdIcons.up));
    await t.pump();
    expect(t.widget<TextField>(find.byType(TextField)).controller!.text, isEmpty);
  });

  testWidgets('view-only: no typing, no sheets', (t) async {
    final r = _Rig(viewOnly: true);
    await r.pump(t);
    expect(t.widget<TextField>(find.byType(TextField)).enabled, isFalse);
    expect(_composer(t).sendMode, ComposerSendMode.disabled);
    await t.tap(find.byIcon(PdIcons.plus));
    await settleSheet(t);
    expect(find.text('Add to message'), findsNothing);
  });

  testWidgets('showModelSheet (contract for W3-A) opens the live sheet of that chat', (t) async {
    final r = _Rig();
    await r.pump(t);
    final ctx = t.element(find.byType(LiveComposer));
    unawaited(showModelSheet(ctx, computerId: 'pc', sessionId: 'r1'));
    await settleSheet(t);
    expect(find.byType(LiveModelSheet), findsOneWidget);
    expect(find.text('Sonnet 5.5'), findsOneWidget);
    await t.tap(find.text('Max'));
    await t.pump();
    expect(r.link.last('ui_effort')!['level'], 'max');
    await _closeSheet(t);
    await t.pump(ComposerPicks.hold);
  });
}
