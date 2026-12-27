import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/app/router.dart';
import 'package:playdown_mobile/data/link/link.dart' show LinkState, LinkStatus;
import 'package:playdown_mobile/data/providers.dart' show LinkStatusNotifier, linkStatusProvider;
import 'package:playdown_mobile/features/browser/data/browser_controller.dart';
import 'package:playdown_mobile/features/browser/data/browser_platform.dart';
import 'package:playdown_mobile/features/browser/data/page.dart';
import 'package:playdown_mobile/features/browser/data/tunnel.dart';
import 'package:playdown_mobile/features/browser/ui/browser_screen.dart';
import 'package:playdown_mobile/features/browser/ui/browser_texts.dart';
import 'package:playdown_mobile/features/housekeeping/limits.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';

class FakePage implements BrowserPage {
  FakePage(this.host);
  final PageHost host;
  final loads = <String>[];
  var backs = 0;
  var gone = false;
  @override
  Widget view() => Text('page ${loads.last}');
  @override
  void load(Uri url) {
    loads.add('$url');
    host.onStarted('$url');
  }

  @override
  void reload() => loads.add(loads.last);
  @override
  void back() => backs++;
  @override
  void forward() {}
  @override
  void dispose() => gone = true;
}

class FakePlatform implements BrowserPlatform {
  @override
  Future<void> guard(int id, void Function() onGone) async {}
  @override
  void unguard(int id) {}
  bool takes = true;
  int proxies = 0;
  int cleared = 0;

  /// What clearData answers: false = HTTP auth sign-ins stayed (older WebView).
  bool clearsSignIns = true;
  String password = '';
  @override
  Future<bool> setProxy({required int port, required String user, required String password}) async {
    proxies++;
    this.password = password;
    return takes;
  }

  @override
  Future<bool> clearData() async {
    cleared++;
    return clearsSignIns;
  }
}

/// The link of a computer, as the companion's hello said.
class FixedLink extends LinkStatusNotifier {
  FixedLink(super.computer, this.status);
  final LinkStatus status;
  @override
  LinkStatus build() => status;
}

void main() {
  late FakePlatform platform;
  late List<FakePage> pages;
  late MemoryPrefsStore prefs;

  ProviderContainer container({LinkStatus? link, MemoryLimits? memory}) {
    final c = ProviderContainer(overrides: [
      if (memory != null) memoryLimitsProvider.overrideWithValue(memory),
      if (link != null) linkStatusProvider('m1').overrideWith(() => FixedLink('m1', link)),
      prefsStoreProvider.overrideWithValue(prefs),
      browserPlatformProvider.overrideWithValue(platform),
      browserPageFactoryProvider.overrideWithValue((h) {
        final p = FakePage(h);
        pages.add(p);
        return p;
      }),
      tunnelOpenerProvider.overrideWith((ref, _) => (h, p, {plain = false}) async => throw const TunnelException(TunnelFailure.refused)),
    ]);
    addTearDown(c.dispose);
    return c;
  }

  setUp(() {
    platform = FakePlatform();
    pages = [];
    prefs = MemoryPrefsStore();
  });

  test('no page is opened when the WebView does not take the proxy', () async {
    platform.takes = false;
    final c = container();
    final b = c.read(browserProvider.notifier);
    await b.open('m1', url: Uri.parse('https://a.corp/'));
    expect(c.read(browserProvider).phase, BrowserPhase.unsupported);
    b.go('b.corp');
    b.newTab(Uri.parse('https://c.corp/'));
    b.reload();
    expect(pages, isEmpty);
  });

  test('tabs: each has its page; a closed one goes; they come back after a restart', () async {
    final c = container();
    final b = c.read(browserProvider.notifier);
    BrowserState s() => c.read(browserProvider);
    await b.open('m1');
    expect(s().tabs.single.blank, isTrue);
    expect(pages, isEmpty);
    b.go('a.corp');
    b.newTab(Uri.parse('https://b.corp/'));
    expect([for (final p in pages) p.loads.single], ['https://a.corp', 'https://b.corp/']);
    pages[0].host.onFinished('https://a.corp/', 'Site A');
    expect([for (final t in s().tabs) t.label], ['Site A', 'b.corp']);
    b.select(s().tabs.first.id);
    expect(pages.length, 2, reason: 'the page was still loaded');
    // A link of the tab in front opens next to it; one behind may not.
    pages[1].host.onNewTab(Uri.parse('https://pop.corp/'));
    expect(s().tabs.length, 2);
    pages[0].host.onNewTab(Uri.parse('https://c.corp/'));
    expect([for (final t in s().tabs) t.url], ['https://a.corp', 'https://c.corp/', 'https://b.corp/']);
    b.close(s().active);
    expect(pages[2].gone, isTrue);
    expect(s().tab!.url, 'https://b.corp/');

    final c2 = container();
    await c2.read(browserProvider.notifier).open('m1');
    final again = c2.read(browserProvider);
    expect([for (final t in again.tabs) t.label], ['Site A', 'b.corp']);
    expect(again.tab!.url, 'https://b.corp/');
    // Another computer has tabs of its own.
    await c2.read(browserProvider.notifier).open('m2');
    expect(c2.read(browserProvider).tabs.single.blank, isTrue);
    expect(platform.proxies, 3);
    for (final t in [...s().tabs]) {
      b.close(t.id);
    }
    expect(s().tabs.single.blank, isTrue);
  });

  test('every page stays loaded, whatever the RAM; only when the system runs out do others sleep', () async {
    final c = container(memory: MemoryLimits.forRam(2 * 1024 * mb));
    BrowserState s() => c.read(browserProvider);
    final b = c.read(browserProvider.notifier);
    await b.open('m1', url: Uri.parse('https://t0.corp/'));
    for (var i = 1; i < 12; i++) {
      b.newTab(Uri.parse('https://t$i.corp/'));
    }
    int tab(int i) => s().tabs.firstWhere((t) => t.url == 'https://t$i.corp/').id;
    expect(pages.any((p) => p.gone), isFalse);
    b.select(tab(0));
    expect(pages.length, 12, reason: 'still loaded');
    expect(b.sleep(), isTrue);
    expect([for (final p in pages) if (!p.gone) p.loads.single], ['https://t0.corp/'], reason: 'the one in front stays');
    expect(b.sleep(), isFalse);
    b.select(tab(7));
    expect(pages.last.loads, ['https://t7.corp/'], reason: 'it loads again');
    expect(s().tabs.length, 12);
    b.closeAll();
    expect(pages.every((p) => p.gone), isTrue);
    expect(c.read(browserProvider).tabs.single.blank, isTrue);
  });

  test('the system ended the pages: the one in front loads again, others when picked, no endless loop', () async {
    final c = container();
    BrowserState s() => c.read(browserProvider);
    final b = c.read(browserProvider.notifier);
    await b.open('m1', url: Uri.parse('https://a.corp/'));
    b.newTab(Uri.parse('https://b.corp/'));
    final all = [...pages];
    for (final p in all) {
      p.host.onGone();
    }
    expect(all.every((p) => p.gone), isTrue);
    expect([for (final p in pages.skip(2)) p.loads.single], ['https://b.corp/']);
    b.select(s().tabs.first.id);
    expect(pages.last.loads, ['https://a.corp/']);
    expect(pages.length, 4);
    // It takes the process down each time.
    b.select(s().tabs.last.id);
    pages[2].host.onGone();
    expect(pages.length, 4);
    expect(s().tab!.problem, isNotNull);
    b.reload();
    expect(pages.length, 5, reason: 'the person may try');
    // Nobody looks: it waits for that.
    b.select(s().tabs.first.id);
    b.rest();
    pages[3].host.onGone();
    expect(pages.length, 5);
    await b.wake();
    expect(pages.last.loads, ['https://a.corp/']);
    b.closeAll();
    b.rest();
  });

  test("the proxy's password goes to the proxy only; a site's question to the person", () async {
    final c = container();
    final b = c.read(browserProvider.notifier);
    await b.open('m1', url: Uri.parse('https://a.corp/'));
    // A site cannot know the realm of this run.
    expect(await pages.single.host.onPassword('127.0.0.1', 'playdown'), isNull);
    expect(await pages.single.host.onBadCertificate('a.corp', ''), isFalse, reason: 'nobody to ask');
  });

  Future<ProviderContainer> show(WidgetTester t, {Size size = const Size(400, 800), LinkStatus? link}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final c = container(link: link);
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: const MaterialApp(home: BrowserScreen(computerId: 'm1')),
    ));
    // The proxy is a real socket.
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pump();
    return c;
  }

  /// A sheet's animation starts on the first frame.
  Future<void> settle(WidgetTester t) async {
    await t.pump();
    await t.pump(const Duration(milliseconds: 500));
  }

  /// The idle timer of the screen that went.
  Future<void> leave(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(BrowserController.idleAfter + const Duration(seconds: 1));
  }

  testWidgets('phone: type an address, open a tab, switch in the sheet', (t) async {
    final c = await show(t);
    expect(find.text(BrowserTexts.blankTitle('the computer')), findsOneWidget);
    await t.enterText(find.byType(TextField), 'a.corp');
    await t.testTextInput.receiveAction(TextInputAction.go);
    await t.pump();
    expect(find.text('page https://a.corp'), findsOneWidget);
    await t.tap(find.byTooltip(BrowserTexts.tabs));
    await settle(t);
    await t.tap(find.text(BrowserTexts.newTab));
    await settle(t);
    expect(c.read(browserProvider).tabs.length, 2);
    expect(find.text('page https://a.corp'), findsNothing);
    await t.tap(find.byTooltip(BrowserTexts.tabs));
    await settle(t);
    await t.tap(find.text('a.corp').last);
    await settle(t);
    expect(find.text('page https://a.corp'), findsOneWidget);
    await leave(t);
    expect(pages.any((p) => p.gone), isFalse, reason: 'kept while away');
  });

  testWidgets('tablet: the tabs are in a row; back goes back in the page', (t) async {
    final c = await show(t, size: const Size(1180, 800));
    c.read(browserProvider.notifier).go('a.corp');
    await t.pump();
    pages.single.host.onHistory(back: true, forward: false);
    await t.pump();
    await t.tap(find.byTooltip(BrowserTexts.newTab));
    await t.pump();
    expect(find.byTooltip('Close New tab'), findsOneWidget);
    await t.tap(find.text('a.corp').first);
    await t.pump();
    await t.binding.handlePopRoute();
    expect(pages.single.backs, 1);
    await leave(t);
  });

  testWidgets('a site that failed says why, and http:// can be tried', (t) async {
    await show(t);
    await t.enterText(find.byType(TextField), 'a.corp');
    await t.testTextInput.receiveAction(TextInputAction.go);
    await t.pump();
    pages.single.host.onFailed('https://a.corp/', 'net::ERR_X');
    await t.pump();
    expect(find.textContaining('net::ERR_X'), findsOneWidget);
    expect(find.byIcon(PdIcons.reload), findsOneWidget);
    await t.tap(find.text(BrowserTexts.tryHttp));
    await t.pump();
    expect(pages.single.loads.last, 'http://a.corp/');
    await leave(t);
  });

  testWidgets('a view-only device is told it needs full access', (t) async {
    await show(t, link: const LinkStatus(state: LinkState.up, proto: tunnelProto, viewOnly: true));
    expect(find.text(BrowserTexts.viewOnlyTitle), findsOneWidget);
    expect(find.text(BrowserTexts.viewOnlyBody), findsOneWidget);
    await leave(t);
  });

  testWidgets('an older companion (proto < 7) is told to update', (t) async {
    await show(t, link: const LinkStatus(state: LinkState.up, proto: tunnelProto - 1));
    expect(find.text(BrowserTexts.oldTitle), findsOneWidget);
    expect(find.text(BrowserTexts.oldBody('the computer')), findsOneWidget);
    await leave(t);
  });

  testWidgets('a current companion with full access shows the browser', (t) async {
    await show(t, link: const LinkStatus(state: LinkState.up, proto: tunnelProto));
    expect(find.text(BrowserTexts.blankTitle('the computer')), findsOneWidget);
    expect(find.text(BrowserTexts.oldTitle), findsNothing);
    await leave(t);
  });

  test('phone and tablet have the same place', () {
    final at = Routes.browser('m/1', url: 'http://localhost:3000/?a=b');
    expect(at, '/browser/m%2F1?url=http%3A%2F%2Flocalhost%3A3000%2F%3Fa%3Db');
    expect(phoneToTablet(Uri.parse(at)), '/t/browser/m%2F1');
    expect(tabletToPhone(Uri.parse('/t/browser/m%2F1')), '/browser/m%2F1');
  });
}
