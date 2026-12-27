// Bugs found live on the emulators (BR-D1…BR-D6), fixed in round 1.

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:playdown_mobile/app/icons.dart';
import 'package:playdown_mobile/features/browser/data/address.dart';
import 'package:playdown_mobile/features/browser/data/browser_controller.dart';
import 'package:playdown_mobile/features/browser/data/browser_platform.dart';
import 'package:playdown_mobile/features/browser/data/page.dart';
import 'package:playdown_mobile/features/browser/data/tunnel.dart';
import 'package:playdown_mobile/features/browser/ui/browser_screen.dart';
import 'package:playdown_mobile/features/browser/ui/browser_texts.dart';
import 'package:playdown_mobile/features/prefs/prefs_store.dart';

import 'browser_test.dart' show FakePage, FakePlatform;

class NoticePrompts implements BrowserPrompts {
  final notices = <String>[];
  @override
  void notice(String text) => notices.add(text);
  @override
  Future<(String, String)?> password(String host, String realm) async => null;
  @override
  Future<bool> badCertificate(String host, String why) async => false;
  @override
  Future<void> alert(String host, String message) async {}
  @override
  Future<bool> confirm(String host, String message) async => false;
  @override
  Future<String?> prompt(String host, String message, String initial) async => null;
}

void main() {
  late FakePlatform platform;
  late List<FakePage> pages;
  late MemoryPrefsStore prefs;

  ProviderContainer container() {
    final c = ProviderContainer(overrides: [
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

  Future<ProviderContainer> show(WidgetTester t) async {
    t.view.physicalSize = const Size(400, 800);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final c = container();
    await t.pumpWidget(UncontrolledProviderScope(
      container: c,
      child: const MaterialApp(home: BrowserScreen(computerId: 'm1')),
    ));
    await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await t.pump();
    return c;
  }

  Future<void> leave(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
    await t.pump(BrowserController.idleAfter + const Duration(seconds: 1));
  }

  Future<void> type(WidgetTester t, String text) async {
    await t.enterText(find.byType(TextField), text);
    await t.testTextInput.receiveAction(TextInputAction.go);
    await t.pump();
  }

  group('BR-D6 tab title', () {
    test('the address the WebView gives as title is not a title; the real one read later is', () async {
      final c = container();
      final b = c.read(browserProvider.notifier);
      await b.open('m1');
      b.go('flutter webview proxy');
      const rewritten = 'https://www.google.com/search?q=flutter+webview+proxy&sei=abc';
      pages.single.host.onUrl(rewritten);
      pages.single.host.onFinished(rewritten, rewritten);
      expect(c.read(browserProvider).tab!.label, 'google.com');
      pages.single.host.onTitle('flutter webview proxy - Google Search');
      expect(c.read(browserProvider).tab!.label, 'flutter webview proxy - Google Search');
      // Kept for the next run, and a later address-as-title does not undo it.
      pages.single.host.onTitle(rewritten);
      expect(c.read(browserProvider).tab!.title, 'flutter webview proxy - Google Search');
      final saved = prefs.get(browserTabsPref)['m1'] as Map;
      expect((saved['tabs'] as List).single['title'], 'flutter webview proxy - Google Search');
    });

    test('a tab kept with the address as its title shows the host', () {
      const t = BrowserTab(id: 1, url: 'https://www.google.com/search?q=a', title: 'https://www.google.com/search?q=a');
      expect(t.label, 'google.com');
      expect(pageTitle('about:blank'), '');
      expect(pageTitle('  Jira  '), 'Jira');
      expect(pageTitle('What is https://a.com about'), 'What is https://a.com about');
    });
  });

  group('BR-D1 clear data', () {
    test('says so when the WebView kept the password-dialog sign-ins', () async {
      final c = container();
      final b = c.read(browserProvider.notifier);
      final prompts = NoticePrompts();
      b.prompts = prompts;
      await b.open('m1', url: Uri.parse('http://localhost:8080/auth'));
      await b.clearData();
      expect(prompts.notices.last, 'Cookies and site data cleared');
      platform.clearsSignIns = false;
      await b.clearData();
      expect(prompts.notices.last, contains('stay signed in until the app restarts'));
      expect(platform.cleared, 2);
    });
  });

  group('BR-D4 / BR-D2 addresses', () {
    test('an address followed by words is a search; spaces in a path stay an address', () {
      expect(
        addressOf('https://example.complaydown tunnel test').toString(),
        'https://www.google.com/search?q=https%3A%2F%2Fexample.complaydown+tunnel+test',
      );
      expect(addressOf('http://a b').toString(), 'https://www.google.com/search?q=http%3A%2F%2Fa+b');
      expect(addressOf('https://example.com/a b').toString(), 'https://example.com/a%20b');
    });

    test('a name of the local network gets http://, with or without a port', () {
      expect(addressOf('office-mac.local:7499').toString(), 'http://office-mac.local:7499');
      expect(addressOf('Office-Mac.LOCAL/x').toString(), 'http://office-mac.local/x');
      expect(addressOf('git.corp:8443/x').toString(), 'https://git.corp:8443/x');
    });
  });

  group('BR-D2 / BR-D3 / BR-D5 error page', () {
    testWidgets('an https address with a port can be tried with http://', (t) async {
      await show(t);
      await type(t, 'git.corp:8443');
      pages.single.host.onFailed('https://git.corp:8443/', 'net::ERR_SSL_PROTOCOL_ERROR');
      await t.pump();
      await t.tap(find.text(BrowserTexts.tryHttp));
      await t.pump();
      expect(pages.single.loads.last, 'http://git.corp:8443/');
      await leave(t);
    });

    testWidgets("a WebView error reads as a sentence, not Chromium's code", (t) async {
      await show(t);
      await type(t, 'localhost:1');
      pages.single.host.onFailed('http://localhost:1/', 'net::ERR_UNSAFE_PORT');
      await t.pump();
      expect(find.textContaining('net::'), findsNothing);
      expect(find.textContaining('ERR_'), findsNothing);
      expect(find.text(BrowserTexts.pageFailed('net::ERR_UNSAFE_PORT', 'localhost:1', 'the computer')), findsOneWidget);
      await leave(t);
    });

    test('known codes have sentences; iOS sentences and unknown codes stay readable', () {
      String f(String m) => BrowserTexts.pageFailed(m, 'mac.local:7499', 'Office Mac');
      expect(f('net::ERR_SSL_PROTOCOL_ERROR'), contains('only speak http://'));
      expect(f('net::ERR_NAME_NOT_RESOLVED'), "Office Mac can't find mac.local:7499. Check the address.");
      expect(f('net::ERR_CERT_AUTHORITY_INVALID'), contains('certificate'));
      expect(f('A server with the specified hostname could not be found.'),
          'mac.local:7499\nA server with the specified hostname could not be found.');
      expect(f('net::ERR_SOMETHING_NEW'), "mac.local:7499 didn't open (net::ERR_SOMETHING_NEW).");
      for (final m in ['net::ERR_UNSAFE_PORT', 'net::ERR_CONNECTION_REFUSED', 'net::ERR_TIMED_OUT', 'net::ERR_EMPTY_RESPONSE']) {
        expect(f(m), isNot(contains('ERR_')), reason: m);
      }
    });

    testWidgets('no lock on the error page of an https address that never loaded', (t) async {
      await show(t);
      await type(t, 'nosuchhost-pd.invalid');
      expect(find.byIcon(PdIcons.lock), findsOneWidget, reason: 'loading an https address');
      pages.single.host.onFailed('https://nosuchhost-pd.invalid/', 'net::ERR_NAME_NOT_RESOLVED');
      await t.pump();
      expect(find.byIcon(PdIcons.lock), findsNothing);
      expect(find.bySemanticsLabel('Secure'), findsNothing);
      expect(find.byIcon(PdIcons.info), findsOneWidget);
      await leave(t);
    });
  });
}
