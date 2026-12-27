// The browser: tabs that show pages over a paired computer's network.
//
// One computer at a time (the WebViews of an app share one proxy). Its tabs
// are kept across restarts, in the preferences. A page stays loaded until its
// tab is closed, also while another screen is shown (user decision
// 2026-12-25), whatever memory the device has (2026-12-27). Only when the
// system itself runs out of memory do the tabs not in front sleep: their page
// loads again when it is picked. Once no page is left, the proxy stops after
// [BrowserController.idleAfter], so nothing is kept busy.
//
// The system may also end the process that draws the pages: the tab in front
// loads again by itself, the others when they are picked.
//
// No page is opened before the WebView took the proxy: a page that cannot go
// through the computer is not opened at all.

import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../data/providers.dart' show linkProvider;
import '../../computers/ui/wiring.dart' show computerStoreSeamProvider;
import '../../downloads/data/download_source.dart' show downloadSourceProvider;
import '../../prefs/prefs_store.dart';
import 'address.dart';
import 'browser_platform.dart';
import 'file_site.dart';
import 'local_proxy.dart';
import 'page.dart';
import 'tunnel.dart';

/// Opens connections for a computer. Tests override it.
final tunnelOpenerProvider = Provider.family<TunnelOpener, String>((ref, computer) {
  final tunnels = LinkTunnels(ref.watch(linkProvider(computer)));
  ref.onDispose(tunnels.close);
  return tunnels.open;
});

/// Hands `mailto:` and the like to the phone. Tests override it.
final browserOtherAppProvider = Provider<Future<bool> Function(Uri)>(
  (ref) => (u) => launchUrl(u, mode: LaunchMode.externalApplication),
);

enum BrowserPhase { closed, starting, ready, unsupported, failed }

/// What a tab shows instead of its page.
@immutable
class PageProblem {
  const PageProblem(this.url, this.why, this.message);

  final String url;

  /// The computer's side of it, when that is where it went wrong.
  final TunnelFailure? why;

  /// The WebView's own words.
  final String message;
}

@immutable
class BrowserTab {
  const BrowserTab({
    required this.id,
    this.url = '',
    this.title = '',
    this.link = '',
    this.progress = 100,
    this.back = false,
    this.forward = false,
    this.problem,
  });

  final int id;

  /// '' = a new tab.
  final String url;
  final String title;

  /// The address it was opened with; the site may have gone on from there.
  final String link;

  /// 100 = done.
  final int progress;
  final bool back;
  final bool forward;
  final PageProblem? problem;

  bool get blank => url.isEmpty;
  bool get loading => progress < 100;
  String get label {
    // Tabs kept from before may have the address as their title.
    final shown = pageTitle(title);
    return shown.isNotEmpty ? shown : (blank ? 'New tab' : hostLabel(url));
  }

  BrowserTab copyWith({
    String? url,
    String? title,
    String? link,
    int? progress,
    bool? back,
    bool? forward,
    PageProblem? Function()? problem,
  }) => BrowserTab(
    id: id,
    url: url ?? this.url,
    title: title ?? this.title,
    link: link ?? this.link,
    progress: progress ?? this.progress,
    back: back ?? this.back,
    forward: forward ?? this.forward,
    problem: problem == null ? this.problem : problem(),
  );
}

@immutable
class BrowserState {
  const BrowserState({
    this.computer = '',
    this.phase = BrowserPhase.closed,
    this.tabs = const [],
    this.active = -1,
    this.trusted = const {},
  });

  final String computer;
  final BrowserPhase phase;
  final List<BrowserTab> tabs;

  /// Id of the tab shown.
  final int active;

  /// Sites opened although their certificate is not good, in this run.
  final Set<String> trusted;

  BrowserTab? get tab {
    for (final t in tabs) {
      if (t.id == active) return t;
    }
    return null;
  }

  BrowserState copyWith({BrowserPhase? phase, List<BrowserTab>? tabs, int? active, Set<String>? trusted}) => BrowserState(
    computer: computer,
    phase: phase ?? this.phase,
    tabs: tabs ?? this.tabs,
    active: active ?? this.active,
    trusted: trusted ?? this.trusted,
  );
}

/// The questions a page can ask; the screen answers them while it is shown.
abstract interface class BrowserPrompts {
  Future<(String, String)?> password(String host, String realm);
  Future<bool> badCertificate(String host, String why);
  Future<void> alert(String host, String message);
  Future<bool> confirm(String host, String message);
  Future<String?> prompt(String host, String message, String initial);
  void notice(String text);
}

/// `{computer id: {active: index, tabs: [{url, title}]}}`
final browserTabsPref = PrefKeys.json('browser.tabs');

final browserProvider = NotifierProvider<BrowserController, BrowserState>(BrowserController.new);

class BrowserController extends Notifier<BrowserState> {
  static const mostTabs = 30;
  static const idleAfter = Duration(minutes: 10);

  /// A page lost again this soon after it was loaded by itself is left alone.
  static const lostAgain = Duration(seconds: 30);

  LocalProxy? _proxy;

  /// The pages loaded, the one shown last at the end.
  final Map<int, BrowserPage> _pages = {};
  Timer? _idle;
  int _ids = 0;
  int _gen = 0;

  /// Nobody looks: nothing loads by itself.
  bool _resting = false;

  /// When a lost page was loaded by itself, by tab.
  final Map<int, DateTime> _reloaded = {};

  /// Set by the screen while it is shown.
  BrowserPrompts? prompts;

  @override
  BrowserState build() {
    ref.onDispose(() {
      _idle?.cancel();
      _dropPages();
      unawaited(_proxy?.stop());
    });
    return const BrowserState();
  }

  /// Shows the browser for [computer]; with [url], the tab that has it open,
  /// else a new one.
  Future<void> open(String computer, {Uri? url}) async {
    _idle?.cancel();
    _resting = false;
    if (state.computer != computer) {
      _dropPages();
      await _proxy?.stop();
      _proxy = null;
      _restore(computer);
    }
    if (url != null) _addOrPick(url);
    // A file is opened to see how it is now; its page was loaded before.
    final again = url != null && isFileAddress(url) ? _pages[state.active] : null;
    await _start();
    if (again != null && identical(_pages[state.active], again)) reload();
  }

  /// The screen is gone, or the app is in the background.
  void rest() {
    if (!ref.mounted) return;
    _resting = true;
    _idle?.cancel();
    _idle = Timer(idleAfter, () {
      if (_pages.isNotEmpty) return;
      unawaited(_proxy?.stop());
      _proxy = null;
    });
  }

  /// Back in front.
  Future<void> wake() async {
    _idle?.cancel();
    _resting = false;
    if (state.phase != BrowserPhase.closed) await _start();
  }

  /// The proxy is up and the WebView uses it; then the shown tab loads.
  Future<void> _start() async {
    final gen = ++_gen;
    final computer = state.computer;
    final old = _proxy;
    if (old != null && state.phase == BrowserPhase.ready && await old.alive()) {
      if (gen == _gen) _show();
      return;
    }
    if (gen != _gen) return;
    state = state.copyWith(phase: BrowserPhase.starting);
    await old?.stop();
    final proxy = LocalProxy(
      ref.read(tunnelOpenerProvider(computer)),
      files: FileSite(computer, ref.read(fileAddressesProvider), ref.read(downloadSourceProvider(computer))()),
    );
    var phase = BrowserPhase.failed;
    try {
      await proxy.start();
      final taken = await ref
          .read(browserPlatformProvider)
          .setProxy(port: proxy.port, user: LocalProxy.user, password: proxy.password);
      phase = taken ? BrowserPhase.ready : BrowserPhase.unsupported;
    } catch (e) {
      debugPrint('browser: could not start ($e)');
    }
    if (gen != _gen || !ref.mounted) return unawaited(proxy.stop());
    if (phase == BrowserPhase.ready) {
      _proxy = proxy;
    } else {
      _proxy = null;
      unawaited(proxy.stop());
    }
    state = state.copyWith(phase: phase);
    _show();
  }

  Future<void> retryStart() => _start();

  // ---- tabs ----

  BrowserPage? pageOf(int id) => _pages[id];

  void newTab([Uri? url]) {
    if (_add(url)) _show();
  }

  void _addOrPick(Uri url) {
    for (final t in state.tabs) {
      // The page itself, or where the site went from that same link.
      if (_same(t.url, url) || (_same(t.link, url) && Uri.tryParse(t.url)?.host == url.host)) {
        state = state.copyWith(active: t.id);
        _save();
        return;
      }
    }
    final tab = state.tab;
    if (tab == null || !tab.blank) {
      _add(url);
      return;
    }
    // An empty tab is there to be used.
    _change(tab.id, (t) => t.copyWith(url: '$url', link: '$url'));
    _save();
  }

  static bool _same(String a, Uri b) {
    String plain(Uri u) => '${u.path == '/' ? u.replace(path: '') : u}';
    final u = a.isEmpty ? null : Uri.tryParse(a);
    return u != null && plain(u) == plain(b);
  }

  bool _add(Uri? url) {
    if (state.tabs.length >= mostTabs) {
      prompts?.notice('Close a tab first: $mostTabs are open');
      return false;
    }
    final tab = BrowserTab(id: ++_ids, url: '${url ?? ''}', link: '${url ?? ''}');
    // Next to the tab it came from.
    final at = state.tabs.indexWhere((t) => t.id == state.active) + 1;
    state = state.copyWith(tabs: [...state.tabs]..insert(at, tab), active: tab.id);
    _save();
    return true;
  }

  void select(int id) {
    if (!state.tabs.any((t) => t.id == id)) return;
    state = state.copyWith(active: id);
    _save();
    _show();
  }

  void close(int id) {
    final i = state.tabs.indexWhere((t) => t.id == id);
    if (i < 0) return;
    _pages.remove(id)?.dispose();
    _reloaded.remove(id);
    var tabs = [...state.tabs]..removeAt(i);
    // There is always a tab to type in.
    if (tabs.isEmpty) tabs = [BrowserTab(id: ++_ids)];
    state = state.copyWith(
      tabs: tabs,
      active: state.active == id ? tabs[i.clamp(0, tabs.length - 1)].id : state.active,
    );
    _save();
    _show();
  }

  /// Every tab and its page.
  void closeAll() {
    _dropPages();
    final tab = BrowserTab(id: ++_ids);
    state = state.copyWith(tabs: [tab], active: tab.id);
    _save();
  }

  /// Opens what the person typed, in the shown tab.
  void go(String typed) {
    final url = addressOf(typed);
    if (url == null) {
      prompts?.notice("That address can't be opened");
      return;
    }
    load(url);
  }

  void load(Uri url) {
    final tab = state.tab;
    if (tab == null) return;
    _change(tab.id, (t) => t.copyWith(url: url.toString(), title: '', progress: 0, problem: () => null));
    _save();
    final page = _pages[tab.id];
    page == null ? _show() : page.load(url);
  }

  void reload() {
    final tab = state.tab;
    if (tab == null || tab.blank) return;
    final failed = tab.problem;
    _change(tab.id, (t) => t.copyWith(progress: 0, problem: () => null));
    final page = _pages[tab.id];
    if (page == null) return _show();
    // What failed may never have become the page's own address.
    final again = failed == null ? null : Uri.tryParse(failed.url);
    again == null ? page.reload() : page.load(again);
  }

  void back() => _pages[state.active]?.back();
  void forward() => _pages[state.active]?.forward();

  /// Cookies, storage and cache of every site; the tabs load again.
  Future<void> clearData() async {
    _dropPages();
    final all = await ref.read(browserPlatformProvider).clearData();
    if (!ref.mounted) return;
    state = state.copyWith(trusted: const {});
    _show();
    // An older Android WebView keeps the sign-ins of its own password dialog
    // in memory, out of reach, until the app ends.
    prompts?.notice(
      all
          ? 'Cookies and site data cleared'
          : 'Cookies and site data cleared. Sites you signed in to with a password dialog stay signed in until the app restarts',
    );
  }

  /// Makes sure the shown tab has its page.
  void _show() {
    final tab = state.tab;
    if (tab == null || state.phase != BrowserPhase.ready) return;
    final have = _pages.remove(tab.id);
    if (have != null) _pages[tab.id] = have;
    if (tab.blank || have != null) return;
    final url = Uri.tryParse(tab.url);
    if (url == null || !isWebPage(url)) return;
    final made = ref.read(browserPageFactoryProvider)(_Host(this, tab.id));
    _pages[tab.id] = made;
    _change(tab.id, (t) => t.copyWith(progress: 0, back: false, forward: false, problem: () => null));
    made.load(url);
  }

  /// Lets the pages shown longest ago go until [keep] are loaded, never the
  /// one in front. False when there was none.
  bool sleep({int keep = 1}) {
    var any = false;
    for (final id in List.of(_pages.keys)) {
      if (_pages.length <= keep) break;
      if (id == state.active) continue;
      _pages.remove(id)!.dispose();
      _change(id, (t) => t.copyWith(progress: 100, back: false, forward: false));
      any = true;
    }
    return any;
  }

  /// The page of tab [id] is lost.
  void _lost(int id) {
    if (!ref.mounted) return;
    _pages.remove(id)?.dispose();
    _change(id, (t) => t.copyWith(progress: 100, back: false, forward: false));
    if (id != state.active || _resting) return;
    final now = DateTime.now(), last = _reloaded[id];
    if (last != null && now.difference(last) < lostAgain) {
      _change(id, (t) => t.copyWith(problem: () => PageProblem(t.url, null, 'The page stopped')));
      return;
    }
    _reloaded[id] = now;
    _show();
  }

  void _dropPages() {
    for (final p in _pages.values) {
      p.dispose();
    }
    _pages.clear();
  }

  void _change(int id, BrowserTab Function(BrowserTab) how) {
    if (!ref.mounted) return;
    state = state.copyWith(tabs: [for (final t in state.tabs) t.id == id ? how(t) : t]);
  }

  /// For the pages: they may still talk after the app let go of us.
  BrowserState? get _now => ref.mounted ? state : null;

  void _otherApp(Uri url) => ref.read(browserOtherAppProvider)(url).ignore();

  void _trust(String host) {
    if (ref.mounted) state = state.copyWith(trusted: {...state.trusted, host});
  }

  // ---- kept across restarts ----

  void _restore(String computer) {
    final saved = ref.read(prefsStoreProvider).get(browserTabsPref)[computer];
    final tabs = <BrowserTab>[];
    var active = 0;
    if (saved is Map) {
      final list = saved['tabs'];
      if (list is List) {
        for (final t in list.take(mostTabs)) {
          if (t is Map) tabs.add(BrowserTab(id: ++_ids, url: '${t['url'] ?? ''}', title: '${t['title'] ?? ''}'));
        }
      }
      final a = saved['active'];
      if (a is int) active = a;
    }
    if (tabs.isEmpty) tabs.add(BrowserTab(id: ++_ids));
    state = BrowserState(
      computer: computer,
      phase: BrowserPhase.starting,
      tabs: tabs,
      active: tabs[active.clamp(0, tabs.length - 1)].id,
    );
  }

  void _save() {
    if (!ref.mounted) return;
    final store = ref.read(prefsStoreProvider);
    // Tabs of a computer that was forgotten go with it.
    final saved = ref.read(computerStoreSeamProvider)?.all;
    final known = saved == null ? null : {for (final c in saved) c.id};
    unawaited(store.set(browserTabsPref, {
      for (final e in store.get(browserTabsPref).entries)
        if (known == null || known.contains(e.key)) e.key: e.value,
      state.computer: {
        'active': state.tabs.indexWhere((t) => t.id == state.active),
        'tabs': [
          for (final t in state.tabs) {'url': t.url, 'title': t.title},
        ],
      },
    }));
  }
}

/// What the page of tab [id] tells and asks.
class _Host implements PageHost {
  _Host(this.c, this.id);

  final BrowserController c;
  final int id;

  String get _site {
    for (final t in c._now?.tabs ?? const <BrowserTab>[]) {
      if (t.id == id) return hostLabel(t.url);
    }
    return '';
  }

  /// Only the tab the person looks at may ask something.
  BrowserPrompts? get _ask => c._now?.active == id ? c.prompts : null;

  @override
  void onStarted(String url) {
    if (url == 'about:blank') return;
    c._change(id, (t) => t.copyWith(url: url, title: t.url == url ? null : '', progress: 5, problem: () => null));
  }

  @override
  void onUrl(String url) {
    final u = Uri.tryParse(url);
    if (u == null || !isWebPage(u)) return;
    c._change(id, (t) => t.problem != null ? t : t.copyWith(url: url));
  }

  @override
  void onProgress(int percent) => c._change(id, (t) => t.copyWith(progress: percent));

  @override
  void onFinished(String url, String? title) {
    final real = pageTitle(title);
    c._change(id, (t) => t.copyWith(title: t.problem == null && real.isNotEmpty ? real : null, progress: 100));
    c._save();
  }

  @override
  void onTitle(String? title) {
    final real = pageTitle(title);
    if (real.isEmpty) return;
    var changed = false;
    c._change(id, (t) {
      if (t.problem != null || t.title == real) return t;
      changed = true;
      return t.copyWith(title: real);
    });
    if (changed) c._save();
  }

  @override
  void onFailed(String? url, String message) {
    final proxy = c._proxy;
    c._change(id, (t) {
      final at = url == null || url.isEmpty ? t.url : url;
      final host = Uri.tryParse(at)?.host ?? '';
      return t.copyWith(url: at, progress: 100, problem: () => PageProblem(at, proxy?.failureFor(host), message));
    });
  }

  @override
  void onGone() => c._lost(id);

  @override
  void onHistory({required bool back, required bool forward}) =>
      c._change(id, (t) => t.copyWith(back: back, forward: forward));

  @override
  void onNewTab(Uri url) {
    if (c._now?.active == id) c.newTab(url);
  }

  @override
  void onOtherApp(Uri url) {
    if (_ask != null) c._otherApp(url);
  }

  @override
  void onDownload(Uri url) {
    c._change(id, (t) => t.copyWith(progress: 100));
    _ask?.notice("Files can't be downloaded here yet");
  }

  @override
  Future<(String, String)?> onPassword(String host, String realm) async {
    final p = c._proxy;
    // Our own proxy asks: the realm is as secret as the password.
    if (p != null && realm == p.realm) return (LocalProxy.user, p.password);
    return _ask?.password(host, realm);
  }

  @override
  Future<bool> onBadCertificate(String host, String why) async {
    if (c._now?.trusted.contains(host) ?? false) return true;
    final ok = await _ask?.badCertificate(host, why) ?? false;
    if (ok) c._trust(host);
    return ok;
  }

  @override
  Future<void> onAlert(String message) async => _ask?.alert(_site, message);

  @override
  Future<bool> onConfirm(String message) async => await _ask?.confirm(_site, message) ?? false;

  @override
  Future<String?> onPrompt(String message, String initial) async => _ask?.prompt(_site, message, initial);
}
