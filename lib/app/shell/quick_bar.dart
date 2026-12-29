// Phone: the toolbar. On the lists of sessions and computers it is always
// there, at the bottom (PhoneShell). Every other page has the round button at
// the edge of the screen, which opens it.
//
//   button   not on the welcome and pairing pages, on the tablet (it has the
//            rail), under a menu or sheet, or while the keyboard is open
//   tap      the toolbar, over the page
//   hold     picks it up: moved, it goes to the side it is let go nearest to
//            and stays at that height (`quick.button`); let go where it was,
//            session ↔ browser at once
//   drag     moves it too, without waiting
//
// Both have colours of their own in each theme ([QuickLook]), so they stand
// out from the page and from the app's sheets.
//
// What a page is about comes from where the person is: the files, session,
// browser or computer on screen, or the session or files the bar was used
// from ([_scope], forgotten back on a list). When that does not say which
// computer or folder, a sheet asks (quick_where.dart); Session shows the list.
//
// A page that is still open under the current one is gone back to, as it was
// left; anything else opens on top, so back works as always.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart' show kTouchSlop;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../features/browser/ui/open_browser.dart';
import '../../features/computers/ui/cubits.dart';
import '../../features/downloads/ui/downloads_overlay.dart' show OpenPopups;
import '../../features/editor/ui/outline_views.dart';
import '../../features/files/ui/files_cubits.dart' show FilesRoutes;
import '../../features/prefs/prefs_store.dart';
import '../../features/search/search.dart' show SearchMode, SearchRoutes;
import '../../features/sessions/data/cubits.dart';
import '../../features/sessions/ui/phone/home_port.dart';
import '../../features/settings/theme/appearance.dart';
import '../../features/settings/theme/palettes.dart';
import '../di/di.dart';
import '../icons.dart';
import '../router.dart';
import '../theme/tokens.dart';
import 'adaptive.dart';
import 'open_pages.dart';
import 'phone_shell.dart';
import 'quick_where.dart';

/// `{left: bool, y: 0…1}`: the side, and the height in the room it may take.
final quickButtonPref = PrefKeys.json('quick.button');

/// In the order of the toolbar.
enum QuickItem {
  search,
  session,
  browser,
  files,
  computers,
  meters,
  settings,

  /// Only in the editor.
  outline;

  static final pages = [...values]..remove(outline);
}

/// The item whose page is at [uri]; null where the button is not shown.
QuickItem? quickItemAt(Uri uri) => switch (uri.pathSegments) {
  [] || ['resume'] => QuickItem.session,
  ['computers', _] when uri.queryParameters['tab'] == 'meters' => QuickItem.meters,
  ['computers', ...] => QuickItem.computers,
  ['settings'] => QuickItem.settings,
  ['session', _, _, 'meters'] => QuickItem.meters,
  ['session', ...] => QuickItem.session,
  ['browser', _] => QuickItem.browser,
  ['files', _, 'search'] => QuickItem.search,
  ['files', _, ...] => QuickItem.files,
  _ => null,
};

/// Whether the page at [uri] has the toolbar itself.
bool hasToolbar(Uri uri) => switch (uri.pathSegments) {
  [] || ['computers'] => true,
  _ => false,
};

/// Lets the toolbar of a page (PhoneShell) open what the button's opens.
class QuickBarScope extends InheritedWidget {
  const QuickBarScope({super.key, required this.pick, required super.child});

  final ValueChanged<QuickItem> pick;

  /// Null in a page shown alone (tests, the gallery).
  static ValueChanged<QuickItem>? maybeOf(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<QuickBarScope>()?.pick;

  @override
  bool updateShouldNotify(QuickBarScope old) => old.pick != pick;
}

class QuickBarOverlay extends StatefulWidget {
  const QuickBarOverlay({super.key, required this.router, required this.popups, required this.child});

  final GoRouter router;
  final OpenPopups popups;
  final Widget child;

  @override
  State<QuickBarOverlay> createState() => _QuickBarOverlayState();
}

class _QuickBarOverlayState extends State<QuickBarOverlay> {
  static const _width = 44.0;
  static const _height = 52.0;

  /// Room for the app bar above and the composer below.
  static const _top = 64.0;
  static const _bottom = 132.0;

  Uri _at = Uri();

  /// The session and the files page last on screen, and the later of the two
  /// ([_scope]). Forgotten on a list that is not over them.
  Uri? _session;
  Uri? _files;
  Uri? _scope;

  /// Browser computer picked for a session's computer, while its pages stay open.
  final Map<String, String> _browserFor = {};

  /// While dragged: the button's top left corner.
  Offset? _drag;

  /// Held: where it was picked up, and whether it was moved since.
  Offset _heldAt = Offset.zero;
  bool _carried = false;

  @override
  void initState() {
    super.initState();
    widget.router.routerDelegate.addListener(_moved);
    SchedulerBinding.instance.addPostFrameCallback((_) => _shown = true);
  }

  @override
  void dispose() {
    widget.router.routerDelegate.removeListener(_moved);
    _keepFromBackGesture(null);
    super.dispose();
  }

  /// The first frame was drawn.
  bool _shown = false;

  /// The router also tells while the tree is built, the first time outside a
  /// frame (runApp).
  void _moved() {
    if (!_shown || SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) {
      SchedulerBinding.instance.addPostFrameCallback((_) => _look());
    } else {
      _look();
    }
  }

  void _look() {
    if (!mounted) return;
    final matches = widget.router.routerDelegate.currentConfiguration;
    if (matches.isEmpty) return;
    final uri = uriOfMatch(matches.last, matches.uri);
    if (uri == _at) return;
    final item = quickItemAt(uri);
    // The old one-id form (mock data) has no computer.
    if (item == QuickItem.session && uri.pathSegments.length == 3) _scope = _session = uri;
    if (item == QuickItem.files && (uri.queryParameters['root'] ?? '').isNotEmpty) _scope = _files = uri;
    if (const {'', 'resume', 'computers', 'settings'}.contains(uri.pathSegments.firstOrNull ?? '')) {
      final open = {for (final m in matches.matches) uriOfMatch(m, matches.uri)};
      if (!open.contains(_session)) _session = null;
      if (!open.contains(_files)) _files = null;
      if (!open.contains(_scope)) _scope = _session ?? _files;
    }
    setState(() => _at = uri);
  }

  // ---------------------------------------------------------------- places

  /// The computer and folder the pages are about; the root is empty when only
  /// the computer is known, null when nothing is.
  ({String computer, String root})? get _place {
    ({String computer, String root})? of(Uri? u) => switch (u?.pathSegments) {
      ['files', final cid, ...] => (computer: cid, root: u!.queryParameters['root'] ?? ''),
      ['session', final cid, final sid, ...] => (
        computer: cid,
        root: context.read<SessionRootOf>().it(cid, sid) ?? '',
      ),
      ['browser' || 'computers', final cid] => (computer: cid, root: ''),
      _ => null,
    };
    final here = of(_at), from = of(_scope);
    if (here == null) return from;
    // The browser and a computer's page have no folder of their own. The
    // browser was opened from the session; a computer's page is a choice.
    if (here.root.isNotEmpty || from == null) return here;
    return here.computer == from.computer || _at.pathSegments.first == 'browser' ? from : here;
  }

  /// Goes back to the newest open page [same] accepts, else opens [location].
  void _show(bool Function(Uri uri) same, String location) {
    if (!backToPage(widget.router, same)) unawaited(widget.router.push(location));
  }

  /// Files and Search: the folder of [_place], else the picked one.
  Future<({String computer, String root})?> _folder(BuildContext context, String title) async {
    final place = _place;
    if (place != null && place.root.isNotEmpty) return place;
    final (:folder, :none) = await askFolder(context, title: title, computer: place?.computer);
    if (none) {
      unawaited(widget.router.push(place == null ? Routes.computers : Routes.computer(place.computer)));
    }
    return folder == null ? null : (computer: folder.computerId, root: folder.root);
  }

  Future<String?> _browserComputer(BuildContext context, String? near) async {
    final before = _browserFor[near];
    if (before != null && browserTabCount(context, before) > 0) return before;
    final cid = await pickBrowserComputer(context, near: near);
    if (cid != null && near != null) _browserFor[near] = cid;
    return cid;
  }

  Future<void> _open(QuickItem item) async {
    final exact = !(item == QuickItem.computers && _at.pathSegments.length > 1);
    if (item == quickItemAt(_at) && exact) return;
    final context = widget.router.routerDelegate.navigatorKey.currentContext;
    if (context == null) return;
    final place = _place;
    switch (item) {
      case QuickItem.session:
        final last = _session;
        if (last == null) return widget.router.go(Routes.sessions);
        _show((u) => u.path == last.path, '$last');
      case QuickItem.browser:
        if (context.read<ComputerViewsCubit>().state.isEmpty) return widget.router.go(Routes.computers);
        final cid = await _browserComputer(context, place?.computer);
        if (cid == null || !mounted) return;
        _show((u) => u.path == Uri.parse(Routes.browser(cid)).path, Routes.browser(cid));
      case QuickItem.files:
        final at = await _folder(context, 'Files of which folder?');
        if (at == null || !mounted) return;
        bool here(Uri u) =>
            quickItemAt(u) == QuickItem.files &&
            u.pathSegments[1] == at.computer &&
            u.queryParameters['root'] == at.root;
        final last = _files;
        _show(here, last != null && here(last) ? '$last' : FilesRoutes.browse(at.computer, at.root));
      case QuickItem.search:
        final at = await _folder(context, 'Search in which folder?');
        if (at == null || !mounted) return;
        final page = SearchRoutes.page(at.computer, at.root, mode: SearchMode.all);
        _show((u) => u.path == Uri.parse(page).path && u.queryParameters['root'] == at.root, page);
      case QuickItem.outline:
        context.read<OutlineAskCubit>().ask();
      case QuickItem.meters:
        // The session's own while it is what the person is at.
        if (_session?.pathSegments case [_, final cid, final sid] when place?.computer == cid) {
          return unawaited(widget.router.push(Routes.sessionMetersOf(cid, sid)));
        }
        if (context.read<ComputerViewsCubit>().state.isEmpty) return widget.router.go(Routes.computers);
        final cid = place?.computer ?? await askComputer(context, title: 'Meters of which computer?');
        if (cid == null || !mounted) return;
        unawaited(widget.router.push(Routes.computer(cid, meters: true)));
      case QuickItem.computers:
        // From the list of sessions to the other list: no page on top.
        if (_at.pathSegments.isEmpty) return widget.router.go(Routes.computers);
        _show((u) => u.path == Routes.computers, Routes.computers);
      case QuickItem.settings:
        _show((u) => u.path == Routes.settings, Routes.settings);
    }
  }

  void _pick(QuickItem item) => unawaited(_open(item));

  void _toggle() {
    unawaited(_open(quickItemAt(_at) == QuickItem.browser ? QuickItem.session : QuickItem.browser));
  }

  Future<void> _bar() async {
    final context = widget.router.routerDelegate.navigatorKey.currentContext;
    if (context == null) return;
    final now = quickItemAt(_at);
    final needsYou = context.read<PhoneNeedsYouCountCubit>().state;
    final picked = await showModalBottomSheet<QuickItem>(
      context: context,
      backgroundColor: const Color(0x00000000),
      barrierColor: const Color(0x33000000),
      elevation: 0,
      builder: (sheet) => Padding(
        padding: EdgeInsets.fromLTRB(
          PhoneShell.side,
          0,
          PhoneShell.side,
          PhoneShell.below + MediaQuery.paddingOf(sheet).bottom,
        ),
        child: QuickBar(
          selected: now,
          badge: needsYou == 0 ? null : needsYou,
          items: [
            ...QuickItem.pages,
            if (_at.pathSegments.length == 3 && _at.pathSegments.last == 'edit') QuickItem.outline,
          ],
          onPick: Navigator.of(sheet).pop,
        ),
      ),
    );
    if (picked != null && mounted) unawaited(_open(picked));
  }

  // ---------------------------------------------------------------- button

  /// A drag that starts on the button is not Android's back gesture.
  Rect? _kept;
  void _keepFromBackGesture(Rect? r) {
    if (r == _kept) return;
    _kept = r;
    unawaited(_tellSystem(r));
  }

  static Future<void> _tellSystem(Rect? r) async {
    try {
      await const MethodChannel('pd/platform')
          .invokeMethod<void>('gestureExclusion', r == null ? null : [r.left, r.top, r.right, r.bottom]);
    } on MissingPluginException {
      // Not Android: nothing to tell.
    }
  }

  @override
  Widget build(BuildContext context) {
    final media = MediaQuery.of(context);
    return ValueListenableBuilder(
      valueListenable: widget.popups.any,
      child: QuickBarScope(pick: _pick, child: widget.child),
      builder: (context, covered, child) {
        final shown = !covered && !isTabletLayout(context) && media.viewInsets.bottom == 0 && quickItemAt(_at) != null && !hasToolbar(_at);
        if (!shown && _kept != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) => _keepFromBackGesture(null));
        }
        return Stack(fit: StackFit.passthrough, children: [child!, if (shown) _button(media)]);
      },
    );
  }

  Widget _button(MediaQueryData media) {
    final size = media.size;
    final top = media.padding.top + _top;
    final room = math.max(0.0, size.height - media.padding.bottom - _bottom - _height - top);
    final kept = context.watchPref(quickButtonPref);
    final left = kept['left'] == true;
    final y = switch (kept['y']) {
      final num v => v.toDouble().clamp(0.0, 1.0),
      _ => .5,
    };
    final drag = _drag;
    final at = drag ?? Offset(left ? 0 : size.width - _width, top + y * room);
    if (drag == null) {
      final r = at & const Size(_width, _height);
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _keepFromBackGesture(_scaled(r, media.devicePixelRatio));
      });
    }
    void moveTo(Offset to) => setState(
      () => _drag = Offset(to.dx.clamp(0, size.width - _width), to.dy.clamp(top, top + room)),
    );
    // To the side it is nearest to.
    void letGo() {
      final to = _drag ?? at;
      unawaited(
        context.read<PrefsStore>().set(quickButtonPref, {
          'left': to.dx + _width / 2 < size.width / 2,
          'y': room == 0 ? 0.0 : (to.dy - top) / room,
        }),
      );
      setState(() => _drag = null);
    }

    final look = QuickLook.of(context.watch<ActivePaletteCubit>().state.name);
    const round = Radius.circular(_height / 2);
    return AnimatedPositioned(
      duration: drag == null ? const Duration(milliseconds: 180) : Duration.zero,
      curve: Curves.easeOut,
      left: at.dx,
      top: at.dy,
      width: _width,
      height: _height,
      child: Semantics(
        button: true,
        label: 'Quick bar',
        onTapHint: 'open',
        onLongPressHint: 'switch between session and browser',
        child: GestureDetector(
          key: const ValueKey('quick-button'),
          behavior: HitTestBehavior.opaque,
          onTap: _bar,
          onLongPressStart: (_) {
            unawaited(HapticFeedback.mediumImpact());
            _heldAt = at;
            _carried = false;
            setState(() => _drag = at);
          },
          onLongPressMoveUpdate: (d) {
            _carried |= d.offsetFromOrigin.distance > kTouchSlop;
            if (_carried) moveTo(_heldAt + d.offsetFromOrigin);
          },
          onLongPressEnd: (_) {
            letGo();
            if (!_carried) _toggle();
          },
          onPanStart: (_) => setState(() => _drag = at),
          onPanUpdate: (d) => moveTo((_drag ?? at) + d.delta),
          onPanCancel: () => setState(() => _drag = null),
          onPanEnd: (_) => letGo(),
          child: AnimatedScale(
            scale: drag == null ? 1 : 1.12,
            duration: const Duration(milliseconds: 120),
            child: DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(colors: look.fill),
                border: Border.all(color: look.line.first, width: 1.5),
                borderRadius: drag != null
                    ? const BorderRadius.all(round)
                    : BorderRadius.horizontal(left: left ? Radius.zero : round, right: left ? round : Radius.zero),
              ),
              child: Icon(PdIcons.apps, size: 22, color: look.on),
            ),
          ),
        ),
      ),
    );
  }

  static Rect _scaled(Rect r, double by) => Rect.fromLTRB(r.left * by, r.top * by, r.right * by, r.bottom * by);
}

/// The colours of the button and the bar in one theme.
enum QuickLook {
  /// Dark, with a blue line.
  dark(
    fill: [Color(0xFF0F1F38), Color(0xFF122A4A)],
    line: [Color(0xFF4C9BFF), Color(0xFF8CC4FF)],
    on: Color(0xFFD6E6FA),
    picked: [Color(0xFF66AAFF), Color(0xFF94C8FF)],
    onPicked: Color(0xFF0A1E3A),
  ),

  /// Navy.
  dimmed(
    fill: [Color(0xFF17357A), Color(0xFF1F4A9C)],
    line: [Color(0xFF5F8DE8), Color(0xFF86B0F5)],
    on: Color(0xFFDEE9FF),
    picked: [Color(0xFFD5E4FF), Color(0xFFE6F0FF)],
    onPicked: Color(0xFF17357A),
  ),

  /// Bright blue.
  light(
    fill: [Color(0xFF2563EB), Color(0xFF3B8BF5)],
    line: [Color(0xFF8DBBFF), Color(0xFFB8DAFF)],
    on: Color(0xFFFFFFFF),
    picked: [Color(0xFFFFFFFF), Color(0xFFEDF5FF)],
    onPicked: Color(0xFF1D4FC0),
  );

  const QuickLook({required this.fill, required this.line, required this.on, required this.picked, required this.onPicked});

  final List<Color> fill;
  final List<Color> line;
  final Color on;
  final List<Color> picked;
  final Color onPicked;

  static QuickLook of(PdThemeName theme) => switch (theme) {
    PdThemeName.dark => dark,
    PdThemeName.dimmed => dimmed,
    PdThemeName.light => light,
  };
}

/// The toolbar: a capsule with every page, in a row that scrolls sideways.
/// The last one on screen is cut in half, which shows that there are more.
class QuickBar extends StatefulWidget {
  const QuickBar({super.key, required this.items, this.selected, this.badge, this.onPick});

  static const height = 74.0;

  final List<QuickItem> items;
  final QuickItem? selected;

  /// Sessions that wait for an answer.
  final int? badge;
  final ValueChanged<QuickItem>? onPick;

  @override
  State<QuickBar> createState() => _QuickBarState();
}

class _QuickBarState extends State<QuickBar> {
  static const _line = 2.0;
  static const _side = 7.0;

  /// An item's least width: four and a half of them on a phone 360 wide.
  static const _item = 72.0;

  ScrollController? _scroll;

  /// The width of an item in a row [room] wide (without its left padding).
  double _width(double room) {
    final n = widget.items.length;
    if (n * _item <= room - _side) return (room - _side) / n;
    return room / (math.max(1, (room / _item - .5).floor()) + .5);
  }

  @override
  void dispose() {
    _scroll?.dispose();
    super.dispose();
  }

  static (String, IconData) _look(QuickItem i) => switch (i) {
    QuickItem.search => ('Search', PdIcons.search),
    QuickItem.session => ('Session', PdIcons.chat),
    QuickItem.browser => ('Browser', PdIcons.globe),
    QuickItem.files => ('File', PdIcons.file),
    QuickItem.computers => ('Computer', PdIcons.pc),
    QuickItem.meters => ('Meter', PdIcons.speed),
    QuickItem.settings => ('Settings', PdIcons.gear),
    QuickItem.outline => ('Outline', PdIcons.list),
  };

  @override
  Widget build(BuildContext context) {
    final look = QuickLook.of(context.watch<ActivePaletteCubit>().state.name);
    return Container(
      key: const ValueKey('quick-bar'),
      height: QuickBar.height,
      padding: const EdgeInsets.all(_line),
      decoration: BoxDecoration(
        gradient: LinearGradient(colors: look.line),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          gradient: LinearGradient(colors: look.fill),
          borderRadius: BorderRadius.circular(30 - _line),
        ),
        child: MediaQuery.withClampedTextScaling(
          maxScaleFactor: 1.2,
          child: LayoutBuilder(
            builder: (context, c) {
              final width = _width(c.maxWidth - _side);
              // Starts with the current one on screen.
              final end = widget.items.length * width + 2 * _side - c.maxWidth;
              _scroll ??= ScrollController(
                initialScrollOffset: ((widget.items.indexWhere((i) => i == widget.selected) - 3) * width)
                    .clamp(0, math.max(0, end)),
              );
              return SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                controller: _scroll,
                padding: const EdgeInsets.all(_side),
                child: Row(
                  children: [for (final i in widget.items) _button(look, i, width)],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  Widget _button(QuickLook look, QuickItem i, double width) {
    final picked = i == widget.selected;
    final color = picked ? look.onPicked : look.on;
    final (label, icon) = _look(i);
    final badge = i == QuickItem.session ? widget.badge : null;
    return Semantics(
      button: true,
      selected: picked,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: widget.onPick == null ? null : () => widget.onPick!(i),
        child: Container(
          width: width,
          height: QuickBar.height - 2 * (_line + _side),
          padding: const EdgeInsets.symmetric(horizontal: 1),
          decoration: picked
              ? BoxDecoration(
                  gradient: LinearGradient(colors: look.picked),
                  borderRadius: BorderRadius.circular(PdRadius.r20),
                )
              : null,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  Icon(icon, size: 23, color: color),
                  if (badge != null)
                    Positioned(
                      left: 13,
                      top: -5,
                      child: Container(
                        constraints: const BoxConstraints(minWidth: PdSize.navBadge),
                        height: PdSize.navBadge,
                        padding: const EdgeInsets.symmetric(horizontal: 4),
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: PdColors.danger,
                          borderRadius: BorderRadius.circular(PdSize.navBadge / 2),
                        ),
                        child: Text('$badge', style: PdText.navBadge),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: PdSpace.s3),
              FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  label,
                  maxLines: 1,
                  style: PdText.small.copyWith(fontSize: PdFontSize.s11, fontWeight: FontWeight.w600, color: color),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
