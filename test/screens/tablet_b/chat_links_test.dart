// Links in a live chat, through the whole app. A web page opens in Playdown's
// browser: the tab that has it, else a new one. A path shows the file where
// it is in Files, marked, and a tap there opens it.

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/misc.dart' show Override;
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:playdown_mobile/app/router.dart';
import 'package:playdown_mobile/data/link/link.dart';
import 'package:playdown_mobile/data/providers.dart'
    show ChatSyncHub, LinkStatusNotifier, chatStoreProvider, chatSyncHubProvider, linkStatusProvider;
import 'package:playdown_mobile/data/sync/store.dart' show ChatStore;
import 'package:playdown_mobile/features/browser/data/browser_controller.dart';
import 'package:playdown_mobile/features/browser/data/browser_platform.dart';
import 'package:playdown_mobile/features/browser/data/file_site.dart' show fileAddressesProvider;
import 'package:playdown_mobile/features/browser/data/page.dart';
import 'package:playdown_mobile/features/browser/data/tunnel.dart';
import 'package:playdown_mobile/features/browser/ui/browser_screen.dart';
import 'package:playdown_mobile/features/computers/ui/computer_view.dart';
import 'package:playdown_mobile/features/computers/ui/providers.dart' show computerViewsProvider;
import 'package:playdown_mobile/features/files/data/files_repo.dart';
import 'package:playdown_mobile/features/files/data/providers.dart' show filesRepoProvider;
import 'package:playdown_mobile/features/files/ui/files_panel_live.dart';
import 'package:playdown_mobile/features/files/ui/files_providers.dart' show filesPortProvider;
import 'package:playdown_mobile/features/files/ui/memory_files_port.dart';
import 'package:playdown_mobile/features/files/ui/p7c_live.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';
import 'package:playdown_mobile/features/session/data/providers.dart' show sessionLiveProvider;
import 'package:playdown_mobile/screens/phone_b/live_session.dart';
import 'package:playdown_mobile/ui/chrome/chrome.dart';

import '../../data/support.dart' show FakeClock, FakeDesktop, FakeLink;
import '../../features/files/data/fakes.dart' show FakeFilesLink, FakeFs;
import 'w2d_support.dart';

class _Platform implements BrowserPlatform {
  @override
  Future<void> guard(int id, void Function() onGone) async {}
  @override
  void unguard(int id) {}
  @override
  Future<bool> setProxy({required int port, required String user, required String password}) async => true;
  @override
  Future<bool> clearData() async => true;
}

class _Page implements BrowserPage {
  @override
  Widget view() => const Text('the page');
  @override
  void load(Uri url) {}
  @override
  void reload() {}
  @override
  void back() {}
  @override
  void forward() {}
  @override
  void dispose() {}
}

class _Up extends LinkStatusNotifier {
  _Up(super.computer);
  @override
  LinkStatus build() => const LinkStatus(state: LinkState.up, proto: 9);
}

const _reply =
    'Fixed in `src/login/form.ts:12`, see also src/login/deep/file39.ts here.\n\n'
    'Try [the page](http://localhost:3000/login) or `localhost:3000/login`, [docs](https://docs.dev/a) too.\n\n'
    'Gone: `src/gone.ts`, page: `docs/plan.html`';

void main() {
  late FakeLink link;

  List<Override> overrides() {
    link = FakeLink();
    final fs = FakeFs();
    final port = MemoryFilesPort();
    void file(String p) {
      fs.file(p, 'x');
      port.file(p, size: 1);
    }

    port
      ..dir(officeRoot)
      ..dir('$officeRoot/src')
      ..dir('$officeRoot/docs')
      ..dir('$officeRoot/src/login')
      ..dir('$officeRoot/src/login/deep');
    file('$officeRoot/src/login/form.ts');
    file('$officeRoot/docs/plan.html');
    for (var i = 10; i < 50; i++) {
      file('$officeRoot/src/login/deep/file$i.ts');
    }
    final files = FakeFilesLink(fs: fs);
    return [
      ...liveOverrides(twoComputers(), prefs: MemoryPrefsStore()).take(4),
      chatSyncHubProvider.overrideWith((ref) {
        final hub = ChatSyncHub(
          store: Future<ChatStore>.error(StateError('no store in this test'))..ignore(),
          linkOf: (_) => link,
          clock: FakeClock(),
        );
        ref.onDispose(hub.dispose);
        return hub;
      }),
      linkStatusProvider.overrideWith2(_Up.new),
      filesRepoProvider.overrideWith((ref, _) => FilesRepo(linkOf: () => files)),
      filesPortProvider.overrideWith((ref, _) => port),
      browserPlatformProvider.overrideWithValue(_Platform()),
      browserPageFactoryProvider.overrideWithValue((_) => _Page()),
      computerViewsProvider.overrideWithValue(const [
        ComputerView(
          id: 'office',
          name: 'Office Mac',
          computerName: 'Office Mac',
          phase: LinkPhase.online,
          viewOnly: false,
          statusLine: '',
          shortStatus: '',
          detailLine: '',
        ),
      ]),
      sessionLiveProvider.overrideWith((ref, _) => true),
      chatStoreProvider.overrideWith((ref) => Future<ChatStore>.error(StateError('no store in this test'))..ignore()),
      tunnelOpenerProvider.overrideWith(
        (ref, _) =>
            (h, p, {plain = false}) async => throw const TunnelException(TunnelFailure.refused),
      ),
    ];
  }

  Future<void> frames(WidgetTester t) async {
    for (var i = 0; i < 12; i++) {
      await t.pump(const Duration(milliseconds: 60));
    }
  }

  Future<void> chat(WidgetTester t) async {
    final desk = FakeDesktop('c1', 0, sid: 's1')..add({
      'k': 'a',
      'd': true,
      'rows': [
        {'t': 'text', 'x': _reply},
      ],
    });
    link.deliver({
      ...desk.attachReply(link.last('ui_attach')!),
      'meta': {'st': 'idle', 'busy': false, 'sid': 's1', 'cwd': officeRoot},
    });
    await frames(t);
  }

  Future<void> phone(WidgetTester t) async {
    await pumpTabletApp(t, Routes.sessions, overrides());
    t.view.physicalSize = const Size(360, 760);
    await frames(t);
    final router = GoRouter.of(t.element(find.byType(Navigator).first));
    router.go(Routes.sessions);
    await frames(t);
    router.push(Routes.sessionOf('office', 'c1')).ignore();
    await frames(t);
    await chat(t);
  }

  /// Taps the link [text] inside a longer text.
  Future<void> tapText(WidgetTester t, String text) async {
    var done = false;
    for (final w in t.widgetList<RichText>(find.byType(RichText))) {
      w.text.visitChildren((s) {
        if (s is TextSpan && s.text == text && s.recognizer is TapGestureRecognizer) {
          (s.recognizer! as TapGestureRecognizer).onTap!();
          done = true;
        }
        return !done;
      });
      if (done) break;
    }
    expect(done, isTrue, reason: 'no link "$text"');
    await frames(t);
  }

  Future<void> proxy(WidgetTester t) async {
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await frames(t);
  }

  Future<void> end(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(BrowserController.idleAfter + const Duration(seconds: 1));
  }

  testWidgets('phone: a page opens in the browser in a tab of its own, and the next time in that tab', (t) async {
    await phone(t);
    List<String> tabs() => [for (final x in containerOf(t).read(browserProvider).tabs) x.url];
    String? shown() => containerOf(t).read(browserProvider).tab?.url;
    Future<void> back() async {
      GoRouter.of(t.element(find.byType(BrowserScreen))).pop();
      await frames(t);
      expect(find.byType(LiveSessionScreen), findsOneWidget);
    }

    await tapText(t, 'the page');
    await proxy(t);
    expect(find.byType(BrowserScreen), findsOneWidget);
    expect(tabs(), ['http://localhost:3000/login'], reason: 'the empty tab is used');
    await back();
    await tapText(t, 'docs');
    await proxy(t);
    expect(tabs(), ['http://localhost:3000/login', 'https://docs.dev/a']);
    expect(shown(), 'https://docs.dev/a');
    await back();
    // The code span names the first page: its tab, no third one.
    await t.tap(find.text('localhost:3000/login'));
    await frames(t);
    await proxy(t);
    expect(tabs(), hasLength(2));
    expect(shown(), 'http://localhost:3000/login');
    await end(t);
  });

  testWidgets('phone: a path shows the file in its folder, marked and on screen; a tap there opens it', (t) async {
    await phone(t);
    await t.tap(find.text('src/login/form.ts:12'));
    await frames(t);
    P7cLiveScreen files() => t.widget<P7cLiveScreen>(find.byType(P7cLiveScreen));
    expect((files().root, files().path, files().show), (officeRoot, 'src/login', 'form.ts'));
    Finder mark(String name) => find.ancestor(of: find.text(name), matching: find.byType(ColoredBox));
    expect(mark('form.ts').evaluate().length, mark('deep').evaluate().length + 1);
    GoRouter.of(t.element(find.byType(P7cLiveScreen))).pop();
    await frames(t);

    // Plain text; far down a long folder.
    await tapText(t, 'src/login/deep/file39.ts');
    expect(files().path, 'src/login/deep');
    final row = t.getRect(find.text('file39.ts'));
    expect(row.top, greaterThan(100));
    expect(row.bottom, lessThan(700));
    expect(find.text('file10.ts'), findsNothing);
    await t.tap(find.text('file39.ts'));
    await frames(t);
    expect(
      GoRouter.of(t.element(find.byType(Navigator).first)).routerDelegate.currentConfiguration.last.matchedLocation,
      '/files/office/edit',
    );
    await end(t);
  });

  testWidgets('phone: hold the path of a page, Open in Browser: a tab with that file, the same one next time', (t) async {
    await phone(t);
    Future<void> open() async {
      await t.longPress(find.text('docs/plan.html'));
      await frames(t);
      await t.tap(find.text('Open in Browser'));
      await frames(t);
      await proxy(t);
      expect(find.byType(BrowserScreen), findsOneWidget);
    }

    await open();
    final c = containerOf(t);
    final tab = c.read(browserProvider).tab!;
    expect(c.read(browserProvider).computer, 'office');
    expect(c.read(fileAddressesProvider).pathOf(Uri.parse(tab.url)), '$officeRoot/docs/plan.html');
    expect(tab.label, 'plan.html');
    GoRouter.of(t.element(find.byType(BrowserScreen))).pop();
    await frames(t);
    await open();
    expect(c.read(browserProvider).tabs, hasLength(1));
    await end(t);
  });

  testWidgets('tablet: Files, hold a page: Open in Browser; not on other files', (t) async {
    await pumpTabletApp(t, Routes.tFolderOf('office', officeRoot, session: 'c1'), overrides());
    await chat(t);
    await tapText(t, 'src/login/deep/file39.ts');
    await frames(t);
    await t.longPress(find.text('file39.ts'));
    await frames(t);
    expect(find.text('Copy relative path'), findsOneWidget);
    expect(find.text('Open in Browser'), findsNothing);
    await t.tapAt(const Offset(900, 700));
    await frames(t);
    await t.tap(find.text('docs/plan.html'));
    await frames(t);
    await t.longPress(find.text('plan.html'));
    await frames(t);
    await t.tap(find.text('Open in Browser'));
    await frames(t);
    await proxy(t);
    final c = containerOf(t);
    expect(find.byType(BrowserScreen), findsOneWidget);
    expect(
      c.read(fileAddressesProvider).pathOf(Uri.parse(c.read(browserProvider).tab!.url)),
      '$officeRoot/docs/plan.html',
    );
    await end(t);
  });

  testWidgets('phone: Files, hold a page: Open in Browser', (t) async {
    await phone(t);
    await t.tap(find.text('docs/plan.html'));
    await frames(t);
    await t.longPress(find.text('plan.html'));
    await frames(t);
    await t.tap(find.text('Open in Browser'));
    await frames(t);
    await proxy(t);
    expect(find.byType(BrowserScreen), findsOneWidget);
    expect(containerOf(t).read(browserProvider).tab!.label, 'plan.html');
    await end(t);
  });

  testWidgets('phone: a file that is not there is said, nothing opens', (t) async {
    await phone(t);
    await t.tap(find.text('src/gone.ts'));
    await frames(t);
    expect(find.text('Not found on this computer: src/gone.ts'), findsOneWidget);
    expect(find.byType(P7cLiveScreen), findsNothing);
    await t.pump(const Duration(seconds: 5));
    await end(t);
  });

  testWidgets('tablet: a path opens the Files panel at the file, marked, not as a tab', (t) async {
    await pumpTabletApp(t, Routes.tFolderOf('office', officeRoot, session: 'c1'), overrides());
    await chat(t);
    expect(find.byType(LiveFilesPanel), findsNothing);
    await tapText(t, 'src/login/deep/file39.ts');
    await frames(t);
    expect(find.byType(LiveFilesPanel), findsOneWidget);
    PdTreeRow row(String name) =>
        t.widget<PdTreeRow>(find.ancestor(of: find.text(name), matching: find.byType(PdTreeRow)));
    expect(row('file39.ts').selected, isTrue);
    expect(t.getRect(find.text('file39.ts')).bottom, lessThan(tabletSize.height));
    // With the panel open: another one.
    await t.tap(find.text('src/login/form.ts:12'));
    await frames(t);
    expect(row('form.ts').selected, isTrue);
    expect(row('file39.ts').selected, isFalse);
    await end(t);
  });
}
