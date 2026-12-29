// P4 for a live session of a paired computer (SESS-7): the session screen's
// header over the live chat (chat sync v2, LiveChatBody) or, for a terminal,
// a placeholder until the phone terminal arrives (wave 3).
//
//   title + ⌄   → a sheet with every open session (all computers) and what
//                 it is doing; a tap switches
//   swipe ← / → → next / previous open session
//   edge button → the browser and the rest, and back (quick_bar.dart)
//   folder      → the session folder's file browser (P7c live, wave 4)
//   ⋮           → P5: Rename · Meters · Mute alerts · Stop · Close session
//                 (Rename / Stop / Close hidden on a view-only device)
//
// A session that disappears while open (closed on the computer) ends the
// view, as in the Tauri app (Dock.svelte). The mock P4 (SessionView) stays
// for goldens, the gallery and mock ids.
//
// Owner: W2-C (session screen).

import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../app/di/di.dart';
import '../../app/icons.dart';
import '../../app/router.dart';
import '../../app/theme/tokens.dart';
import '../../data/cubits.dart';
import '../../features/files/ui/files_cubits.dart' show FilesRoutes;
import '../../features/session/data/cubits.dart';
import '../../features/session/data/session_actions.dart';
import '../../features/session/data/session_shell.dart';
import '../../features/session/ui/session_shell_ui.dart';
import '../../features/session/ui/session_texts.dart';
import '../../features/session/ui/sessions_sheet.dart';
import '../../features/sessions/data/cubits.dart';
import '../../features/sessions/data/local_store.dart';
import '../../features/terminal/terminal.dart' show PhoneTerminalView;
import '../../ui/chat/chat.dart';
import '../../ui/chrome/chrome.dart';

class LiveSessionScreen extends StatefulWidget {
  const LiveSessionScreen({
    super.key,
    required this.computer,
    required this.id,
    this.title,
    this.computerName,
    this.listWait = const Duration(seconds: 3),
  });

  final String computer;

  /// The session (row) id on [computer].
  final String id;

  /// Title until the computer lists the session.
  final String? title;

  /// The computer's name when the phone does not keep it (a `/dev` link).
  final String? computerName;

  /// How long a session the computer does not list is waited for after the
  /// link is up (its `sessions` list follows the hello).
  final Duration listWait;

  @override
  State<LiveSessionScreen> createState() => _LiveSessionScreenState();
}

class _LiveSessionScreenState extends State<LiveSessionScreen> {
  bool _sessions = false;
  bool _menu = false;

  /// Listed by its computer while this screen was open.
  bool _seen = false;
  ShellKind? _kind;

  /// The name it was last listed under (kept while Playdown is closed or the
  /// computer is offline, when the row is not listed).
  String? _lastName;
  bool _left = false;

  bool _waited = false;
  Timer? _wait;

  SessionKey get _key => SessionKey(widget.computer, widget.id);
  ChatRef get _chat => ChatRef(widget.computer, widget.id);

  @override
  void initState() {
    super.initState();
    _wait = Timer(widget.listWait, () {
      if (mounted) setState(() => _waited = true);
    });
  }

  @override
  void dispose() {
    _wait?.cancel();
    super.dispose();
  }

  // ------------------------------------------------------------ navigation
  GoRouter? get _router => GoRouter.maybeOf(context);

  /// Leaves once (Close, or the session closed on the computer).
  void _leave() {
    if (_left) return;
    _left = true;
    _back();
  }

  void _back() {
    final r = _router;
    if (r == null) {
      Navigator.of(context).maybePop();
    } else if (r.canPop()) {
      r.pop();
    } else {
      r.go(Routes.sessions);
    }
  }

  void _switchTo(SessionKey k) {
    if (k == _key) return;
    _router?.replace(Routes.sessionOf(k.computer, k.id));
  }

  Future<void> _openSessions() async {
    setState(() => _sessions = true);
    final to = await showPdSheet<SessionKey>(
      context,
      (sheet) => OpenSessionsSheet(current: _key, onPick: (k) => Navigator.of(sheet).pop(k)),
    );
    if (!mounted) return;
    setState(() => _sessions = false);
    if (to != null) _switchTo(to);
  }

  /// The session's folder in the file browser (wave 4); the computer's
  /// projects when the folder is not known.
  void _openFiles() {
    final root = context.read<SessionRootOf>().it(widget.computer, widget.id);
    _router?.push(root == null || root.isEmpty ? Routes.computer(widget.computer) : FilesRoutes.browse(widget.computer, root));
  }

  void _openMeters() => _router?.push(Routes.sessionMetersOf(widget.computer, widget.id));

  // ------------------------------------------------------------------ menu
  Future<void> _openMenu(ShellKind? kind, bool viewOnly) async {
    setState(() => _menu = true);
    await showPdMenu(
      context,
      entries: sessionMenuEntries(
        viewOnly: viewOnly,
        muted: _muted(kind),
        onSelect: (a) => _onMenu(a, kind),
      ),
    );
    if (mounted) setState(() => _menu = false);
  }

  void _onMenu(SessionMenuAction a, ShellKind? kind) {
    // The menu route is popping; act after it is gone.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      final actions = context.read<ShellActions>();
      switch (a) {
        case SessionMenuAction.rename:
          final name = await showRenameSession(context, current: _name(context.read<ShellSessionCubit>(_key).state, kind));
          if (name != null && mounted) actions.rename(_key, name);
        case SessionMenuAction.meters:
          _openMeters();
        case SessionMenuAction.mute:
          await _toggleMute(kind);
        case SessionMenuAction.stop:
          if (kind != null) actions.stop(_key, kind);
        case SessionMenuAction.close:
          final ok = await confirmCloseSession(context, name: _name(context.read<ShellSessionCubit>(_key).state, kind));
          if (ok && mounted) {
            actions.close(_key);
            _leave();
          }
      }
    });
  }

  // ------------------------------------------------------------------ mute
  String? _sid(ShellKind? kind) {
    if (kind != ShellKind.chat) return null;
    final sid = context.read<ChatViewCubit>(_chat).state.meta?['sid'];
    return sid is String && sid.isNotEmpty ? sid : null;
  }

  /// The ids this session may be muted under (the sessions data's mutes,
  /// per computer): the chat's Claude session id (when known) and the row id.
  List<String> _muteIds(ShellKind? kind) {
    final sid = _sid(kind);
    return [if (sid != null) muteIdOf(widget.id, sid: sid), muteIdOf(widget.id)];
  }

  bool _muted(ShellKind? kind) {
    final muted = context.read<SessionMutesCubit>(widget.computer).state;
    return _muteIds(kind).any(muted.contains);
  }

  Future<void> _toggleMute(ShellKind? kind) async {
    final local = context.read<SessionsLocal>();
    final ids = _muteIds(kind);
    if (_muted(kind)) {
      for (final id in ids) {
        await local.setMuted(widget.computer, id, false);
      }
    } else {
      await local.setMuted(widget.computer, ids.first, true);
    }
    if (mounted) setState(() {});
  }

  // ----------------------------------------------------------------- build
  String _name(ShellSession? s, ShellKind? kind) {
    if (s != null && s.name.isNotEmpty) return s.name;
    if (_lastName != null && _lastName!.isNotEmpty) return _lastName!;
    if (widget.title != null && widget.title!.isNotEmpty) return widget.title!;
    return switch (kind) {
      ShellKind.terminal => SessionTexts.terminalTitle,
      ShellKind.chat => SessionTexts.chatTitle,
      null => widget.id,
    };
  }

  @override
  Widget build(BuildContext context) {
    final s = context.watch<ShellSessionCubit>(_key).state;
    final c = context.watch<ShellComputerCubit>(widget.computer).state;
    final sw = context.watch<SessionSwitcherCubit>(_key).state;
    if (s != null) {
      _seen = true;
      _kind = s.kind;
      if (s.name.isNotEmpty) _lastName = s.name;
    }
    // While Playdown is closed there, the last list is stale: as offline.
    final presence = shellPresence(listed: s != null && c.live, online: c.live, seen: _seen, waited: _waited);
    // Under another screen it would close that one: it goes when it is on top
    // again (which builds it again).
    final onTop = ModalRoute.isCurrentOf(context) ?? true;
    if (presence == ShellPresence.closed && !_left && onTop) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && (ModalRoute.of(context)?.isCurrent ?? true)) _leave();
      });
    }
    // Offline and never listed here: show the phone's copy of the chat (a
    // terminal has nothing kept).
    final kind = s?.kind ?? _kind ?? (presence == ShellPresence.offline ? ShellKind.chat : null);
    if (kind == ShellKind.chat) {
      // Rebuild when the chat's sid arrives (mute key).
      context.select((ChatViewCubit c) => c.state.meta?['sid'], _chat);
    }
    final computerName = c.name ?? widget.computerName;
    final pad = MediaQuery.paddingOf(context);

    final header = PdAppBar(
      onBack: _back,
      title: _name(s, kind),
      badge: (s?.kind ?? kind) == ShellKind.chat ? 'UI' : null,
      subtitle: [
        PdIcons.pc,
        sessionWhereLine(s, computerName: computerName, offline: !c.online, playdownClosed: c.playdownClosed),
      ],
      chevron: _sessions ? PdTitleChevron.open : PdTitleChevron.closed,
      onTitleTap: _openSessions,
      actions: [
        PdIconButton(PdIcons.folder, tooltip: 'Files', onPressed: _openFiles),
        PdIconButton(PdIcons.more, tooltip: 'Session menu', on: _menu, onPressed: () => _openMenu(kind, c.viewOnly)),
      ],
    );

    Widget body = switch (presence) {
      ShellPresence.listed || ShellPresence.offline => switch (kind) {
        ShellKind.chat => LiveChatBody(chat: _chat),
        ShellKind.terminal => PhoneTerminalView(computerId: widget.computer, sessionId: widget.id),
        null => const _Message(text: SessionTexts.loading),
      },
      ShellPresence.waiting => const _Message(text: SessionTexts.loading),
      ShellPresence.missing => _Message(text: SessionTexts.missing(computerName), action: SessionTexts.back, onAction: _back),
      ShellPresence.closed => const SizedBox.shrink(),
    };
    // No swipe over a terminal: a sideways drag there selects text (long
    // press) or goes to the program (mouse); the sessions sheet still works.
    if (!_menu && kind != ShellKind.terminal) {
      body = SessionSwipe(
        onPrevious: sw.previous == null ? null : () => _switchTo(sw.previous!),
        onNext: sw.next == null ? null : () => _switchTo(sw.next!),
        child: body,
      );
    }
    if (_menu) body = Opacity(opacity: .55, child: body);

    return Scaffold(
      backgroundColor: PdColors.bg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: pad.top),
          header,
          Expanded(child: body),
          // LiveChatBody keeps its composer above the gesture bar itself.
          SizedBox(height: pad.bottom),
        ],
      ),
    );
  }
}

/// A centred line (loading, no longer open) with an optional button.
class _Message extends StatelessWidget {
  const _Message({required this.text, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => Center(
    child: Padding(
      padding: const EdgeInsets.all(PdSpace.s24),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(text, style: PdText.body.copyWith(color: PdColors.muted), textAlign: TextAlign.center),
          if (action != null) ...[
            const SizedBox(height: PdSpace.s16),
            PdButton(action!, onPressed: onAction),
          ],
        ],
      ),
    ),
  );
}
