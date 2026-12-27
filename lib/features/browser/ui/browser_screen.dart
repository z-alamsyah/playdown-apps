// The browser over a computer's network: /browser/:cid, /t/browser/:cid.
//
// Phone: back (one page) · address · reload · tabs (a sheet) · ⋮, the page
// below. The quick button (app/shell/quick_bar.dart) goes to the session;
// Android's back too, once there is no page to go back to.
// Tablet: inside the shell (the rail only), the tabs in a row above the
// same bar; "Browser" on the rail opens and leaves it.

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../../app/icons.dart';
import '../../../app/router.dart' show Routes;
import '../../../app/shell/adaptive.dart';
import '../../../app/shell/tablet_shell.dart';
import '../../../app/theme/tokens.dart';
import '../../../data/mock/providers.dart' show TabletPanel, tabletLayoutProvider;
import '../../../data/providers.dart' show linkStatusProvider;
import '../../sessions/ui/tablet/desk.dart' show deskProvider;
import '../../../ui/chrome/chrome.dart';
import '../../computers/ui/providers.dart' show computerViewProvider;
import '../data/address.dart';
import '../data/browser_controller.dart';
import '../data/file_site.dart' show fileAddressesProvider;
import '../data/tunnel.dart' show tunnelProto;
import 'browser_prompts.dart';
import 'browser_texts.dart';

class BrowserScreen extends ConsumerStatefulWidget {
  const BrowserScreen({super.key, required this.computerId, this.url});

  final String computerId;

  /// Opened in a new tab.
  final Uri? url;

  @override
  ConsumerState<BrowserScreen> createState() => _BrowserScreenState();
}

class _BrowserScreenState extends ConsumerState<BrowserScreen> {
  late final BrowserController _browser = ref.read(browserProvider.notifier);
  late final ScreenPrompts _prompts = ScreenPrompts(() => mounted ? context : null);
  late final AppLifecycleListener _life;

  @override
  void initState() {
    super.initState();
    _life = AppLifecycleListener(onHide: _browser.rest, onShow: () => unawaited(_browser.wake()));
    // Providers may not change while the tree is built.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _browser.prompts = _prompts;
      unawaited(_browser.open(widget.computerId, url: widget.url));
    });
  }

  @override
  void dispose() {
    _life.dispose();
    if (identical(_browser.prompts, _prompts)) {
      _browser.prompts = null;
      _browser.rest();
    }
    super.dispose();
  }

  void _leave() {
    final router = GoRouter.maybeOf(context);
    if (router == null) {
      Navigator.of(context).maybePop();
    } else if (router.canPop()) {
      router.pop();
    } else {
      router.go(isTabletLayout(context) ? Routes.tHome : Routes.sessions);
    }
  }

  /// Tablet: what is open under the browser (its tabs and split are as they
  /// were left).
  String get _under {
    final router = GoRouter.maybeOf(context);
    return router != null && router.canPop() ? router.routerDelegate.currentConfiguration.uri.path : '';
  }

  bool get _overFolder => _under.startsWith('${Routes.tHome}/folder/');
  bool get _overDesk => _under == Routes.tDesk;

  /// Files, Search, Meters, Outline: back to the folder with that panel.
  void _panel(RailItem item) {
    final layout = ref.read(tabletLayoutProvider.notifier);
    layout.setPanel(panelOfRail(item) ?? TabletPanel.none);
    _overFolder || _overDesk ? _leave() : openWork(context, ref);
  }

  void _split() {
    if (_overDesk) {
      ref.read(deskProvider.notifier).toggleSplit();
      return _leave();
    }
    ref.read(tabletLayoutProvider.notifier).toggleSplit();
    _overFolder ? _leave() : openWork(context, ref);
  }

  void _hideBar() {
    ref.read(tabletLayoutProvider.notifier).toggleFolderBar();
    _leave();
  }

  Future<void> _clear() async {
    final ok = await showPdConfirm<bool>(
      context,
      title: BrowserTexts.clearTitle,
      message: BrowserTexts.clearBody,
      actions: const [
        PdDialogAction(BrowserTexts.cancel, false),
        PdDialogAction(BrowserTexts.clearDo, true, danger: true),
      ],
    );
    if (ok == true) await _browser.clearData();
  }

  String? _fileOf(BrowserTab tab) {
    final url = Uri.tryParse(tab.url);
    return url == null ? null : ref.read(fileAddressesProvider).pathOf(url);
  }

  void _menu(BrowserTab? tab) => showPdMenu(
    context,
    top: MediaQuery.paddingOf(context).top + 46,
    entries: [
      if (tab?.forward ?? false)
        PdMenuEntry.item(icon: PdIcons.forward, label: BrowserTexts.forward, onTap: _browser.forward),
      PdMenuEntry.item(icon: PdIcons.plus, label: BrowserTexts.newTab, onTap: _browser.newTab),
      if (tab != null && !tab.blank)
        PdMenuEntry.item(
          icon: PdIcons.link,
          label: _fileOf(tab) == null ? BrowserTexts.copyLink : BrowserTexts.copyPath,
          onTap: () {
            // A file's address means nothing outside this browser.
            final file = _fileOf(tab);
            unawaited(Clipboard.setData(ClipboardData(text: file ?? tab.url)));
            _prompts.notice(file == null ? BrowserTexts.copied : BrowserTexts.copiedPath);
          },
        ),
      const PdMenuEntry.divider(),
      PdMenuEntry.item(icon: PdIcons.close, label: BrowserTexts.closeAll, onTap: _browser.closeAll),
      PdMenuEntry.item(icon: PdIcons.close, label: BrowserTexts.clear, danger: true, onTap: _clear),
    ],
  );

  void _tabs() => showPdSheet<void>(context, (_) => const _TabsSheet());

  @override
  Widget build(BuildContext context) {
    final all = ref.watch(browserProvider);
    // Until `open` ran, the state may still be another computer's.
    final s = all.computer == widget.computerId ? all : const BrowserState();
    final tab = s.tab;
    final name = ref.watch(computerViewProvider(widget.computerId))?.name ?? 'the computer';
    final link = ref.watch(linkStatusProvider(widget.computerId));
    final known = link.online && link.proto > 0;
    final wide = isTabletLayout(context);
    final pad = MediaQuery.paddingOf(context);
    final keyboard = MediaQuery.viewInsetsOf(context).bottom;

    final Widget body;
    if (known && link.viewOnly) {
      body = const _Message(title: BrowserTexts.viewOnlyTitle, body: BrowserTexts.viewOnlyBody);
    } else if (known && link.proto < tunnelProto) {
      body = _Message(title: BrowserTexts.oldTitle, body: BrowserTexts.oldBody(name));
    } else if (s.phase == BrowserPhase.unsupported) {
      body = const _Message(title: BrowserTexts.unsupportedTitle, body: BrowserTexts.unsupportedBody);
    } else if (s.phase == BrowserPhase.failed) {
      body = _Message(
        title: BrowserTexts.failedTitle,
        actions: [PdButton.tonal(BrowserTexts.tryAgain, onPressed: _browser.retryStart)],
      );
    } else if (tab == null || tab.blank) {
      body = _Message(icon: PdIcons.globe, title: BrowserTexts.blankTitle(name), body: BrowserTexts.blankBody(name));
    } else if (tab.problem case final problem?) {
      final host = hostLabel(problem.url);
      final u = Uri.tryParse(problem.url);
      body = _Message(
        title: BrowserTexts.problemTitle,
        body: problem.why == null
            ? BrowserTexts.pageFailed(problem.message, host, name)
            : BrowserTexts.problem(problem.why!, u?.host ?? host, name),
        actions: [
          PdButton.tonal(BrowserTexts.tryAgain, onPressed: _browser.reload),
          // With its port too (`mac.local:7499`): a server there may well
          // speak http only. Uri drops an explicit :443, so none is kept.
          if (u != null && u.isScheme('https'))
            PdButton.text(BrowserTexts.tryHttp, onPressed: () => _browser.load(u.replace(scheme: 'http'))),
        ],
      );
    } else {
      body = KeyedSubtree(key: ValueKey(tab.id), child: _browser.pageOf(tab.id)?.view() ?? const SizedBox.expand());
    }

    final content = Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (wide) _TabRow(state: s),
        SizedBox(
          height: PdSize.appBar,
          child: Row(
            children: [
              const SizedBox(width: PdSpace.s4),
              Opacity(
                opacity: tab?.back ?? false ? 1 : .35,
                child: PdIconButton(
                  PdIcons.back,
                  tooltip: BrowserTexts.back,
                  onPressed: tab?.back ?? false ? _browser.back : null,
                ),
              ),
              const SizedBox(width: PdSpace.s4),
              Expanded(
                child: _AddressBar(
                  key: ValueKey(('address', tab?.id)),
                  tab: tab,
                  trusted: tab != null && s.trusted.contains(hostLabel(tab.url)),
                  failed: tab?.problem != null,
                  onGo: _browser.go,
                ),
              ),
              if (tab != null && !tab.blank)
                PdIconButton(PdIcons.reload, tooltip: BrowserTexts.reload, onPressed: _browser.reload),
              if (!wide) _TabCount(count: s.tabs.length, onTap: _tabs),
              PdIconButton(PdIcons.more, tooltip: 'More', onPressed: () => _menu(tab)),
              const SizedBox(width: PdSpace.s4),
            ],
          ),
        ),
        SizedBox(
          height: 2,
          child: tab != null && tab.loading
              ? LinearProgressIndicator(
                  value: tab.progress / 100,
                  color: PdColors.primary,
                  backgroundColor: PdColors.bg,
                )
              : null,
        ),
        Expanded(child: body),
      ],
    );

    return PopScope(
      canPop: !(tab?.back ?? false),
      onPopInvokedWithResult: (popped, _) {
        if (!popped) _browser.back();
      },
      child: Scaffold(
        backgroundColor: PdColors.bg,
        // The page makes room for the keyboard here, not the system.
        resizeToAvoidBottomInset: false,
        body: DefaultTextStyle(
          style: PdText.body,
          child: wide
              ? TabletShell(
                  selected: RailItem.browser,
                  space: _overFolder,
                  desk: _overDesk,
                  onBrowser: _leave,
                  onPanel: _panel,
                  onSplit: _split,
                  onHideBar: _hideBar,
                  child: content,
                )
              : Padding(
                  padding: EdgeInsets.fromLTRB(
                    pad.left,
                    pad.top,
                    pad.right,
                    keyboard > pad.bottom ? keyboard : pad.bottom,
                  ),
                  child: content,
                ),
        ),
      ),
    );
  }
}

/// The host of the page with a lock; tapped, the whole address to edit.
class _AddressBar extends StatefulWidget {
  const _AddressBar({super.key, required this.tab, required this.trusted, this.failed = false, required this.onGo});

  final BrowserTab? tab;

  /// Opened although its certificate is not good.
  final bool trusted;

  /// The page did not open: there is no secure connection to show a lock for.
  final bool failed;
  final ValueChanged<String> onGo;

  @override
  State<_AddressBar> createState() => _AddressBarState();
}

class _AddressBarState extends State<_AddressBar> {
  final _text = TextEditingController();
  late final _focus = FocusNode()..addListener(_focused);

  String get _url => widget.tab?.url ?? '';

  @override
  void initState() {
    super.initState();
    _text.text = hostLabel(_url);
  }

  @override
  void didUpdateWidget(_AddressBar old) {
    super.didUpdateWidget(old);
    if (!_focus.hasFocus && old.tab?.url != _url) _text.text = hostLabel(_url);
  }

  void _focused() {
    if (_focus.hasFocus) {
      _text.text = _url;
      _text.selection = TextSelection(baseOffset: 0, extentOffset: _text.text.length);
    } else {
      _text.text = hostLabel(_url);
    }
    setState(() {});
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final secure = _url.startsWith('https://') && !widget.trusted && !widget.failed;
    return Container(
      height: 40,
      padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12),
      decoration: BoxDecoration(color: PdColors.high, borderRadius: BorderRadius.circular(20)),
      child: Row(
        children: [
          if (_url.isNotEmpty && !_focus.hasFocus) ...[
            Icon(
              secure ? PdIcons.lock : PdIcons.info,
              size: 16,
              semanticLabel: secure ? 'Secure' : 'Not secure',
              color: widget.trusted ? PdColors.warn : PdColors.muted,
            ),
            const SizedBox(width: PdSpace.s8),
          ],
          Expanded(
            child: TextField(
              controller: _text,
              focusNode: _focus,
              style: PdText.body,
              cursorColor: PdColors.primary,
              keyboardType: TextInputType.url,
              textInputAction: TextInputAction.go,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration.collapsed(
                hintText: BrowserTexts.hint,
                hintStyle: PdText.body.copyWith(color: PdColors.faint),
              ),
              onSubmitted: (v) {
                if (v.trim().isNotEmpty) widget.onGo(v);
              },
              onTapOutside: (_) => _focus.unfocus(),
            ),
          ),
        ],
      ),
    );
  }
}

/// The number of tabs in a small square.
class _TabCount extends StatelessWidget {
  const _TabCount({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Tooltip(
    message: BrowserTexts.tabs,
    child: PdTap(
      onTap: onTap,
      radius: PdSize.iconButton / 2,
      child: SizedBox.square(
        dimension: PdSize.iconButton,
        child: Center(
          child: Container(
            width: 22,
            height: 22,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              border: Border.all(color: PdColors.muted, width: 1.6),
              borderRadius: BorderRadius.circular(PdRadius.r6),
            ),
            child: Text(
              '$count',
              style: PdText.small.copyWith(color: PdColors.muted, fontWeight: FontWeight.w700, height: 1),
            ),
          ),
        ),
      ),
    ),
  );
}

/// Every tab (phone).
class _TabsSheet extends ConsumerWidget {
  const _TabsSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(browserProvider);
    final browser = ref.read(browserProvider.notifier);
    return ConstrainedBox(
      constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .7),
      child: PdSheet(
        title: BrowserTexts.tabs,
        action: BrowserTexts.newTab,
        onAction: () {
          Navigator.of(context).pop();
          browser.newTab();
        },
        bottomPadding: PdSpace.s16 + MediaQuery.paddingOf(context).bottom,
        children: [
          Flexible(
            child: ListView(
              shrinkWrap: true,
              padding: const EdgeInsets.symmetric(horizontal: PdSpace.s12),
              children: [
                for (final t in s.tabs)
                  Container(
                    decoration: BoxDecoration(
                      color: t.id == s.active ? PdColors.sc : null,
                      borderRadius: BorderRadius.circular(PdRadius.r12),
                    ),
                    child: PdTap(
                      radius: PdRadius.r12,
                      onTap: () {
                        Navigator.of(context).pop();
                        browser.select(t.id);
                      },
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(PdSpace.s12, PdSpace.s6, PdSpace.s4, PdSpace.s6),
                        child: Row(
                          children: [
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(t.label, style: PdText.body, maxLines: 1, overflow: TextOverflow.ellipsis),
                                  if (!t.blank)
                                    Text(hostLabel(t.url), style: PdText.small, maxLines: 1, overflow: TextOverflow.ellipsis),
                                ],
                              ),
                            ),
                            PdIconButton(
                              PdIcons.close,
                              iconSize: 18,
                              tooltip: 'Close ${t.label}',
                              onPressed: () => browser.close(t.id),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Every tab (tablet).
class _TabRow extends ConsumerWidget {
  const _TabRow({required this.state});

  final BrowserState state;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final browser = ref.read(browserProvider.notifier);
    return SizedBox(
      height: 42,
      child: Row(
        children: [
          Flexible(
            child: ListView(
              scrollDirection: Axis.horizontal,
              shrinkWrap: true,
              padding: const EdgeInsets.only(left: PdSpace.s8, top: PdSpace.s4),
              children: [
                for (final t in state.tabs)
                  Container(
                    width: 200,
                    margin: const EdgeInsets.only(right: PdSpace.s4),
                    decoration: BoxDecoration(
                      color: t.id == state.active ? PdColors.high : null,
                      borderRadius: BorderRadius.circular(PdRadius.r12),
                    ),
                    child: PdTap(
                      radius: PdRadius.r12,
                      onTap: () => browser.select(t.id),
                      child: Row(
                        children: [
                          const SizedBox(width: PdSpace.s12),
                          Expanded(
                            child: Text(
                              t.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: PdText.where.copyWith(color: t.id == state.active ? PdColors.text : PdColors.muted),
                            ),
                          ),
                          PdIconButton(
                            PdIcons.close,
                            size: 36,
                            iconSize: 16,
                            tooltip: 'Close ${t.label}',
                            onPressed: () => browser.close(t.id),
                          ),
                        ],
                      ),
                    ),
                  ),
              ],
            ),
          ),
          PdIconButton(PdIcons.plus, size: 40, tooltip: BrowserTexts.newTab, onPressed: browser.newTab),
        ],
      ),
    );
  }
}

/// Words where a page would be.
class _Message extends StatelessWidget {
  const _Message({required this.title, this.body = '', this.icon, this.actions = const []});

  final IconData? icon;
  final String title;
  final String body;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(PdSpace.s24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null) ...[PdAvatar(icon: icon!, size: 64, iconSize: 32), const SizedBox(height: PdSpace.s16)],
            Text(title, style: PdText.cardTitle, textAlign: TextAlign.center),
            if (body.isNotEmpty) ...[
              const SizedBox(height: PdSpace.s8),
              Text(body, style: PdText.where.copyWith(height: PdLineHeight.preview), textAlign: TextAlign.center),
            ],
            if (actions.isNotEmpty) ...[
              const SizedBox(height: PdSpace.s16),
              Wrap(spacing: PdSpace.s8, runSpacing: PdSpace.s8, alignment: WrapAlignment.center, children: actions),
            ],
          ],
        ),
      ),
    ),
  );
}
