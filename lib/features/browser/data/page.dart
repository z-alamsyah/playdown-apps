// One open page (a WebView). The controller and the screen use it through
// [BrowserPage], so tests run without a WebView.

import 'dart:async';

import 'package:flutter/widgets.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';
import 'package:webview_flutter_wkwebview/webview_flutter_wkwebview.dart';

import '../../../app/di/di.dart';
import '../../../platform/pick_files.dart';
import 'address.dart';
import 'browser_platform.dart';

/// What a page tells, and asks, its tab.
abstract interface class PageHost {
  void onStarted(String url);
  void onUrl(String url);
  void onProgress(int percent);
  void onFinished(String url, String? title);

  /// The title as read later: the page set it after it finished, or changed
  /// its address in place (search pages do both).
  void onTitle(String? title);

  /// The page itself (not a picture in it) could not be shown.
  void onFailed(String? url, String message);

  /// The page is lost: the system ended the process that drew it.
  void onGone();

  /// The page's own history, for the back button.
  void onHistory({required bool back, required bool forward});

  /// A link that asks for a tab of its own.
  void onNewTab(Uri url);

  /// `mailto:` and the like.
  void onOtherApp(Uri url);

  /// The link is a file to save, which the browser does not do.
  void onDownload(Uri url);

  /// User and password for [realm] at [host]; null = no.
  Future<(String, String)?> onPassword(String host, String realm);

  /// Open [host] although its certificate is not good?
  Future<bool> onBadCertificate(String host, String why);

  Future<void> onAlert(String message);
  Future<bool> onConfirm(String message);
  Future<String?> onPrompt(String message, String initial);
}

abstract interface class BrowserPage {
  Widget view();
  void load(Uri url);
  void reload();
  void back();
  void forward();

  /// Stops everything the page does. It is not used again.
  void dispose();
}

typedef PageFactory = BrowserPage Function(PageHost host);

/// Opens a page. Tests override it.
class BrowserPageFactory extends Held<PageFactory> {
  const BrowserPageFactory(super.it);
}

class WebViewPage implements BrowserPage {
  WebViewPage(this.host, this._platform) {
    _ready = _setUp();
  }

  final PageHost host;
  final BrowserPlatform _platform;
  int? _guard;

  /// Nothing may be asked of the WebView any more.
  bool _dead = false;
  late final WebViewController _web;
  late final Future<void> _ready;
  bool _gone = false;

  /// The last address a navigation was allowed for, until a page starts.
  String? _asked;
  DateTime _askedAt = DateTime.fromMillisecondsSinceEpoch(0);

  /// Links with `target="_blank"` open a tab. Left alone, the WebView loads
  /// them over the page they are on.
  static const _newTabs = '''
(function () {
  if (window.__pdTabs) return;
  window.__pdTabs = true;
  document.addEventListener('click', function (e) {
    if (e.defaultPrevented || !e.isTrusted) return;
    var a = e.target && e.target.closest ? e.target.closest('a[target]') : null;
    if (!a || a.hasAttribute('download') || !/^https?:/i.test(a.href)) return;
    var t = a.getAttribute('target').toLowerCase();
    if (!t || t === '_self' || t === '_top' || t === '_parent' || window.frames[t]) return;
    e.preventDefault();
    PdNewTab.postMessage(a.href);
  });
})();
''';

  DateTime _lastNewTab = DateTime.fromMillisecondsSinceEpoch(0);

  Future<void> _setUp() async {
    final params = WebViewPlatform.instance is WebKitWebViewPlatform
        ? WebKitWebViewControllerCreationParams(allowsInlineMediaPlayback: true)
        : const PlatformWebViewControllerCreationParams();
    // Camera, microphone: not for a page.
    _web = WebViewController.fromPlatformCreationParams(params, onPermissionRequest: (r) => r.deny());
    final platform = _web.platform;
    await _web.setJavaScriptMode(JavaScriptMode.unrestricted);
    await _web.setBackgroundColor(const Color(0xFFFFFFFF));
    await _web.addJavaScriptChannel('PdNewTab', onMessageReceived: (m) {
      // A page can call this without a tap: one tab at a time.
      final now = DateTime.now();
      if (now.difference(_lastNewTab) < const Duration(milliseconds: 600)) return;
      _lastNewTab = now;
      final u = Uri.tryParse(m.message);
      if (!_gone && u != null && isWebPage(u)) host.onNewTab(u);
    });
    await _web.setNavigationDelegate(NavigationDelegate(
      onNavigationRequest: _onNavigation,
      onPageStarted: (url) {
        _asked = null;
        _titles++; // the title of the page before is not this one's

        if (_gone) return;
        host.onStarted(url);
        unawaited(_history());
      },
      onPageFinished: (url) => unawaited(_finished(url)),
      onProgress: (p) {
        if (!_gone) host.onProgress(p);
      },
      onUrlChange: (c) {
        final url = c.url;
        if (_gone || url == null) return;
        host.onUrl(url);
        unawaited(_history());
        unawaited(_title());
      },
      onWebResourceError: (e) {
        // -999: a newer navigation took over (iOS).
        if (e.errorType == WebResourceErrorType.webContentProcessTerminated) return _lost();
        if (_gone || e.isForMainFrame != true || e.errorCode == -999) return;
        host.onFailed(e.url, e.description);
      },
      onHttpAuthRequest: (r) async {
        final c = _gone ? null : await host.onPassword(r.host, r.realm ?? '');
        c == null ? r.onCancel() : r.onProceed(WebViewCredential(user: c.$1, password: c.$2));
      },
      onSslAuthError: (e) async {
        final platform = e.platform;
        final site = switch (platform) {
          AndroidSslAuthError(:final url) => hostLabel(url),
          WebKitSslAuthError(:final host, :final port) => port == 443 ? host : '$host:$port',
          _ => '',
        };
        final why = platform.description;
        final go = !_gone && site.isNotEmpty && await host.onBadCertificate(site, why);
        await (go ? e.proceed() : e.cancel());
      },
    ));
    if (platform is AndroidWebViewController) {
      final id = _guard = platform.webViewIdentifier;
      await _platform.guard(id, _lost);
    }
    await _web.setOnJavaScriptAlertDialog((r) => _gone ? Future.value() : host.onAlert(r.message));
    await _web.setOnJavaScriptConfirmDialog((r) => _gone ? Future.value(false) : host.onConfirm(r.message));
    await _web.setOnJavaScriptTextInputDialog(
      (r) async => (_gone ? null : await host.onPrompt(r.message, r.defaultText ?? '')) ?? '',
    );
    if (platform is AndroidWebViewController) {
      // Lay a page out as its own viewport says, as Chrome does.
      await platform.setUseWideViewPort(true);
      await platform.setOnShowFileSelector(_pickFiles);
    } else if (platform is WebKitWebViewController) {
      await platform.setAllowsBackForwardNavigationGestures(true);
    }
    // This is a browser, not a page inside an app: without the WebView mark
    // sites treat it as one (some sign-in pages refuse to open otherwise).
    final agent = await _web.getUserAgent();
    if (agent != null && agent.contains('; wv)')) {
      await _web.setUserAgent(agent.replaceFirst('; wv)', ')').replaceFirst(RegExp(r'Version/\d+\.\d+ '), ''));
    }
  }

  void _lost() {
    if (_dead) return;
    _dead = true;
    if (!_gone) host.onGone();
  }

  NavigationDecision _onNavigation(NavigationRequest r) {
    final u = Uri.tryParse(r.url);
    if (_gone || u == null) return NavigationDecision.prevent;
    if (!r.isMainFrame) return NavigationDecision.navigate;
    if (u.isScheme('about') || u.isScheme('blob') || u.isScheme('data')) return NavigationDecision.navigate;
    if (!isWebPage(u)) {
      if (isForAnotherApp(u)) host.onOtherApp(u);
      return NavigationDecision.prevent;
    }
    // Android: a file to save comes back here instead of starting a page, and
    // allowing it would load it again, without end.
    final now = DateTime.now();
    final again = _asked == r.url && now.difference(_askedAt) < const Duration(seconds: 20);
    if (again && WebViewPlatform.instance is AndroidWebViewPlatform) {
      _asked = null;
      host.onDownload(u);
      return NavigationDecision.prevent;
    }
    _asked = r.url;
    _askedAt = now;
    return NavigationDecision.navigate;
  }

  Future<void> _finished(String url) async {
    if (_gone) return;
    try {
      await _web.runJavaScript(_newTabs);
    } catch (_) {
      // Not a page scripts run in (a picture, a PDF).
    }
    final title = await _web.getTitle();
    if (_gone) return;
    host.onFinished(url, title);
    await _history();
    if (pageTitle(title).isEmpty) await _title();
  }

  /// Reads the title again until the page has one of its own: the WebView
  /// tells no title change, and at "finished" it may still give the address.
  Future<void> _title() async {
    final gen = ++_titles;
    for (final wait in const [0, 300, 1000, 3000]) {
      if (wait > 0) await Future<void>.delayed(Duration(milliseconds: wait));
      if (_gone || gen != _titles) return;
      final String? title;
      try {
        title = await _web.getTitle();
      } catch (_) {
        return;
      }
      if (_gone || gen != _titles) return;
      if (pageTitle(title).isNotEmpty) return host.onTitle(title);
    }
  }

  /// The newest [_title] reads; an older one stops.
  int _titles = 0;

  Future<void> _history() async {
    final back = await _web.canGoBack();
    final forward = await _web.canGoForward();
    if (!_gone) host.onHistory(back: back, forward: forward);
  }

  Future<List<String>> _pickFiles(FileSelectorParams p) async {
    final picked = await pickAnyFiles(several: p.mode == FileSelectorMode.openMultiple);
    return [for (final f in picked) Uri.file(f.path).toString()];
  }

  void _do(Future<void> Function() what) => unawaited(_ready.then((_) => _gone ? null : what()));

  @override
  Widget view() => FutureBuilder<void>(
    future: _ready,
    builder: (_, s) =>
        s.connectionState == ConnectionState.done && !s.hasError ? WebViewWidget(controller: _web) : const SizedBox.expand(),
  );

  @override
  void load(Uri url) => _do(() {
    _asked = null;
    return _web.loadRequest(url);
  });

  @override
  void reload() => _do(_web.reload);

  @override
  void back() => _do(_web.goBack);

  @override
  void forward() => _do(_web.goForward);

  @override
  void dispose() {
    if (_gone) return;
    _gone = true;
    if (_guard case final id?) _platform.unguard(id);
    if (_dead) return;
    // The plugin frees the WebView with its controller, at some later time;
    // an empty page ends sounds, timers and connections now.
    unawaited(_ready.then((_) => _web.loadRequest(Uri.parse('about:blank'))).catchError((Object _) {}));
  }
}

void registerBrowserDataPage(Deps deps) {
  deps.lazy<BrowserPageFactory>((deps) => BrowserPageFactory((host) => WebViewPage(host, deps.read<BrowserPlatform>())));
}
