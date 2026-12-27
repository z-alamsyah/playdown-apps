// Phone session screen (P4) and all its states:
//   P4a  title tapped → open-session chips under the header, chat dimmed .5
//   P4b  + → Add to message sheet        P4c  Mode sheet
//   P4d  Model sheet                     P4e  mic → voice on
//   P5   ⋮ → session menu (⋮ highlighted, chat dimmed .55)
//
// The state screens (P4a…P5) build this view with [initial] set, so the
// picture is complete on its own; the golden tests also reach every state
// from the plain view with real taps.
//
// This is the mock session screen (goldens, gallery, mock ids). A session of
// a paired computer shows live_session.dart; both share the header pieces,
// the P4a panel, the swipe and the P5 menu (features/session/ui).
//
// Owner: W2-C (session screen).

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../app/icons.dart';
import '../../app/router.dart';
import '../../app/theme/tokens.dart';
import '../../data/mock/fixtures.dart';
import '../../data/mock/providers.dart';
import '../../data/models.dart';
import '../../ui/chat/chat.dart';
import '../../ui/chrome/chrome.dart';
import '../../features/session/ui/session_shell_ui.dart';
import 'composer_sheets.dart';
import 'mock_extra.dart';

/// A state of the session screen to open on the first frame.
enum SessionState { none, chips, add, mode, model, voice, menu }

class SessionView extends ConsumerStatefulWidget {
  const SessionView({super.key, required this.sessionId, this.items, this.initial = SessionState.none});

  final String sessionId;

  /// Transcript override (the mockup shows a shorter chat behind some
  /// states). Defaults to [chatProvider] for [sessionId].
  final List<ChatItem>? items;
  final SessionState initial;

  @override
  ConsumerState<SessionView> createState() => _SessionViewState();
}

class _SessionViewState extends ConsumerState<SessionView> {
  final _text = TextEditingController();
  final _sent = <ChatItem>[];
  final _attachments = <String>[];

  bool _chips = false;
  bool _menu = false;
  bool _muted = false;
  ComposerOpen _sheet = ComposerOpen.none;
  ComposerVoice? _voice;
  String? _title;

  @override
  void initState() {
    super.initState();
    switch (widget.initial) {
      case SessionState.none:
        break;
      case SessionState.chips:
        _chips = true;
      case SessionState.voice:
        _voice = _mockVoice;
      case SessionState.add || SessionState.mode || SessionState.model || SessionState.menu:
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          switch (widget.initial) {
            case SessionState.add:
              _openSheet(ComposerOpen.attach);
            case SessionState.mode:
              _openSheet(ComposerOpen.mode);
            case SessionState.model:
              _openSheet(ComposerOpen.model);
            case SessionState.menu:
              _openMenu();
            default:
              break;
          }
        });
    }
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  static const _mockVoice = ComposerVoice(
    timer: Mock.voiceTimer,
    wave: Mock.voiceWave,
    listeningLabel: Mock.voiceListening,
    transcript: Mock.voiceTranscript,
    tentative: Mock.voiceTentative,
  );

  // ------------------------------------------------------------ navigation
  GoRouter? get _router => GoRouter.maybeOf(context);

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

  void _openFiles(Session? s) => _router?.push(Routes.files(s?.folderId ?? Mock.webApp.id));

  void _openMeters() {
    final s = _session;
    _router?.push(s == null ? Routes.sessionMeters(widget.sessionId) : Routes.sessionMetersOf(s.computerId, s.id));
  }

  void _switchTo(Session s) {
    setState(() => _chips = false);
    if (s.id == widget.sessionId) return;
    _router?.replace(Routes.sessionOf(s.computerId, s.id));
  }

  /// The mock sessions before / after this one (swipe right / left).
  Session? _neighbour(List<Session> all, int step) {
    final i = all.indexWhere((s) => s.id == widget.sessionId);
    if (i < 0) return null;
    final j = i + step;
    return j >= 0 && j < all.length ? all[j] : null;
  }

  // ------------------------------------------------------------ overlays
  Future<void> _openSheet(ComposerOpen which) async {
    setState(() {
      _chips = false;
      _sheet = which;
    });
    await showPdSheet<void>(
      context,
      (ctx) => switch (which) {
        ComposerOpen.attach => AddSheet(onPick: _onAdd),
        ComposerOpen.mode => const ModeSheet(),
        _ => const ModelSheet(),
      },
    );
    if (mounted) setState(() => _sheet = ComposerOpen.none);
  }

  void _onAdd(AddChoice c) {
    setState(() {
      switch (c) {
        case AddChoice.photos:
          _attachments.add(PhoneBMock.photoAttachment);
        case AddChoice.camera:
          _attachments.add(PhoneBMock.cameraAttachment);
        case AddChoice.deviceFile:
          _attachments.add(PhoneBMock.fileAttachment);
        case AddChoice.projectFile:
          _text.text = '${_text.text}${PhoneBMock.fileMention}';
          _text.selection = TextSelection.collapsed(offset: _text.text.length);
      }
    });
  }

  Future<void> _openMenu() async {
    setState(() {
      _chips = false;
      _menu = true;
    });
    await showPdMenu(
      context,
      entries: sessionMenuEntries(viewOnly: false, muted: _muted, onSelect: _onMenu),
    );
    if (mounted) setState(() => _menu = false);
  }

  void _onMenu(SessionMenuAction a) {
    // The menu route is popping; act after it is gone.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      switch (a) {
        case SessionMenuAction.rename:
          final name = await showRenameSession(context, current: _titleNow);
          // '' goes back to the automatic name.
          if (name != null && mounted) setState(() => _title = name.isEmpty ? null : name);
        case SessionMenuAction.meters:
          _openMeters();
        case SessionMenuAction.mute:
          setState(() => _muted = !_muted);
        case SessionMenuAction.stop:
          // Mock: nothing runs (the live screen interrupts the session).
          break;
        case SessionMenuAction.close:
          final ok = await confirmCloseSession(context, name: _titleNow);
          if (ok && mounted) _back();
      }
    });
  }

  String get _titleNow => _title ?? _session?.title ?? widget.sessionId;

  // ------------------------------------------------------------ composer
  void _send(String text) {
    final t = _voice != null ? '${_voice!.transcript}${_voice!.tentative}' : text;
    if (t.trim().isEmpty && _attachments.isEmpty) return;
    setState(() {
      _voice = null;
      _sent.add(UserMessage(t.trim(), time: PhoneBMock.sentTime));
      _attachments.clear();
      _text.clear();
    });
    ref.read(composerProvider.notifier).setRecording(false);
  }

  void _startVoice() {
    setState(() => _voice = _mockVoice);
    ref.read(composerProvider.notifier).setRecording(true);
  }

  void _stopVoice({required bool keep}) {
    final v = _voice;
    setState(() {
      _voice = null;
      if (keep && v != null) {
        _text.text = '${_text.text}${v.transcript}${v.tentative}';
        _text.selection = TextSelection.collapsed(offset: _text.text.length);
      }
    });
    ref.read(composerProvider.notifier).setRecording(false);
  }

  Session? get _session => ref.read(sessionProvider(widget.sessionId));

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider(widget.sessionId));
    final List<ChatItem> base = widget.items ?? ref.watch(chatProvider(widget.sessionId));
    final items = <ChatItem>[...base, ..._sent];
    final composer = ref.watch(composerProvider);
    final mode = Mock.modes.firstWhere((m) => m.id == composer.modeId, orElse: () => Mock.modes.first);
    final sheetOpen = _sheet != ComposerOpen.none;
    final pad = MediaQuery.paddingOf(context);

    final header = PdAppBar(
      onBack: _back,
      title: _title ?? session?.title ?? widget.sessionId,
      badge: session?.badge,
      subtitle: [PdIcons.pc, _whereLine(session)],
      // Under a composer sheet the mockup shows the bare title (P4b–P4d).
      chevron: sheetOpen ? PdTitleChevron.none : (_chips ? PdTitleChevron.open : PdTitleChevron.closed),
      onTitleTap: () => setState(() => _chips = !_chips),
      actions: sheetOpen
          ? const []
          : [
              PdIconButton(PdIcons.folder, tooltip: 'Files', onPressed: () => _openFiles(session)),
              PdIconButton(PdIcons.more, tooltip: 'Session menu', on: _menu, onPressed: _openMenu),
            ],
    );

    Widget chat = ChatList(items: items);
    if (!_chips && !_menu) {
      final all = ref.watch(sessionsProvider);
      final prev = _neighbour(all, -1), next = _neighbour(all, 1);
      chat = SessionSwipe(
        onPrevious: prev == null ? null : () => _switchTo(prev),
        onNext: next == null ? null : () => _switchTo(next),
        child: chat,
      );
    }
    final dim = _chips ? .5 : (_menu ? .55 : 1.0);
    if (dim < 1) chat = Opacity(opacity: dim, child: chat);
    if (_chips) {
      chat = GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => setState(() => _chips = false),
        child: AbsorbPointer(child: chat),
      );
    }

    return Scaffold(
      backgroundColor: PdColors.bg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: pad.top),
          header,
          if (_chips) _OpenSessions(current: widget.sessionId, onPick: _switchTo),
          Expanded(child: chat),
          Composer(
            modeLabel: mode.label,
            modeIcon: PdIcons.byId[mode.iconId],
            modelLabel: composer.model,
            controller: _text,
            open: _sheet,
            bypass: mode.danger,
            voice: _voice,
            attachments: [
              for (var i = 0; i < _attachments.length; i++)
                ComposerAttachment(label: _attachments[i], onRemove: () => setState(() => _attachments.removeAt(i))),
            ],
            onAttach: () => _openSheet(ComposerOpen.attach),
            onMode: () => _openSheet(ComposerOpen.mode),
            onModel: () => _openSheet(ComposerOpen.model),
            onMic: _startVoice,
            onSend: _send,
            onVoiceCancel: () => _stopVoice(keep: false),
            onVoiceStop: () => _stopVoice(keep: true),
          ),
          SizedBox(height: pad.bottom),
        ],
      ),
    );
  }

  String _whereLine(Session? s) {
    if (s == null) return Mock.sessionHeaderSub;
    final c = ref.read(computerProvider(s.computerId));
    final f = ref.read(folderProvider(s.folderId));
    if (c == null || f == null) return Mock.sessionHeaderSub;
    return '${c.name} · ${f.name}';
  }
}

/// P4a: "Open sessions · 6" chips (the mockup's) under the header.
class _OpenSessions extends ConsumerWidget {
  const _OpenSessions({required this.current, required this.onPick});

  final String current;
  final ValueChanged<Session> onPick;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sessions = ref.watch(sessionsProvider);
    final chips = Mock.openSessionChips;
    return OpenSessionsPanel(
      label: Mock.openSessionsLabel,
      chips: [
        for (var i = 0; i < chips.length && i < sessions.length; i++)
          OpenSessionChip(
            label: chips[i].$1,
            dot: chips[i].$2,
            selected: sessions[i].id == current,
            onTap: () => onPick(sessions[i]),
          ),
      ],
    );
  }
}
