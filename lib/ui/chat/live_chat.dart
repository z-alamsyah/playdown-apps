// A live chat (chat sync v2): the transcript of one chat from the phone's
// copy + the computer, what Claude waits on, and the composer. Used by the
// phone session screen (P4) and the tablet workspace's agent tabs.
//
// - The first frame shows what the phone's copy has ([ChatView] from the
//   engine). "Loading…" only for a chat with nothing kept yet.
// - Send: the message shows at once (a pending bubble with a small spinner),
//   the composer clears and keeps the keyboard, the view goes to the bottom.
// - While Claude works the round button is ■ Stop (`ui_interrupt`) with
//   nothing typed, and Send with text: the desktop takes no message mid-turn
//   (remote.ts `canSend`), so it waits on the phone ("Sends when Claude is
//   done · Cancel") and goes out after the turn.
// - Cards (Perm.svelte): questions (every one, multi-select, Submit / Skip),
//   a plan (auto-accept / ask / keep planning), a permission (Yes, "Yes,
//   always", No + reason). None of their buttons on a device that may look
//   only.
// - Rows open (tool rows, workflows, agents: tool_card.dart,
//   workflow_card.dart); pictures open in a viewer; long-press copies your
//   message; day dividers between days.
// - Above the composer: the session's error, "N agents running" (opens the
//   background sheet; a row goes to its card) and the status bar.
// - The Model pill opens the composer unit's model / effort sheet
//   ([showModelSheet]); the composer itself can be swapped for the composer
//   unit's ([liveComposerBuilderProvider]).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/theme/tokens.dart';
import '../../data/providers.dart';
import '../../data/sync/debug.dart';
import '../../features/computers/ui/providers.dart' show arrivingComputerProvider, computerActionsProvider, offlineComputerProvider;
import '../../features/session/ui/message_menu.dart';
import '../../features/composer/composer_providers.dart';
import '../../features/composer/live_composer.dart';
import '../../features/composer/live_meta.dart' show sendModeOf;
import '../../features/composer/mode_sheet.dart';
import '../../features/composer/model_sheet.dart';
import '../../features/session/ui/open_link.dart';
import '../chrome/chrome.dart';
import 'blocks.dart';
import 'chat_list.dart';
import 'chat_scope.dart';
import 'chat_status.dart';
import 'composer.dart';
import 'composer_slot.dart';
import 'live_format.dart';
import 'live_list.dart';
import 'turns.dart' show replyText;
import 'markdown.dart';
import 'messages.dart';
import 'pending_cards.dart';

class LiveChatBody extends ConsumerStatefulWidget {
  const LiveChatBody({
    super.key,
    required this.chat,
    this.centeredWidth,
    this.padding = ChatList.phonePadding,
    this.composerMargin = Composer.defaultMargin,
  });

  final ChatRef chat;

  /// Tablet single panel: transcript and composer in a centred column this
  /// wide (740, or 800 without a side panel).
  final double? centeredWidth;

  /// `.chat` padding when not centred (phone 6 16, tablet split 10–12 16).
  final EdgeInsets padding;
  final EdgeInsets composerMargin;

  /// Under a pending card on a device that may only look (desktop Perm.svelte).
  static const viewOnlyNote = PendingTexts.viewOnly;

  @override
  ConsumerState<LiveChatBody> createState() => _LiveChatBodyState();
}

class _LiveChatBodyState extends ConsumerState<LiveChatBody> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  final _list = LiveChatController();
  final _takeBack = ValueNotifier<PendingSend?>(null);
  late ChatUiState _ui = _newUi();

  ChatUiState _newUi() => ChatUiState()
    ..onLoadSteps = _loadSteps
    ..onLoadPicture = ((k, n) => _sync.loadPicture(k, n))
    ..onLoadWhole = ((ix) => _sync.loadWhole(ix))
    ..onWholeReply = _wholeReply
    ..onOpenLink = _openLink
    ..isOnline = (() => _sync.link.online)
    ..onPress = _menu;

  /// A message was held: its menu.
  void _menu(BuildContext at, ChatPress press) => showMessageMenu(
    context,
    ref,
    widget.chat,
    press,
    ui: ui,
    viewOnly: _viewOnly,
    onOpenLink: _openLink,
    onOpenFile: (path) =>
        unawaited(openChatFile(context, ref, widget.chat, path, flash: (m) => mounted ? ui.showFlash(m) : null)),
    onRetry: _retry,
  );

  ChatUiState get ui => _ui;

  @override
  void didUpdateWidget(LiveChatBody old) {
    super.didUpdateWidget(old);
    if (old.chat != widget.chat) {
      // Another chat in the same place: nothing open or picked carries over.
      final was = _ui;
      _ui = _newUi();
      WidgetsBinding.instance.addPostFrameCallback((_) => was.dispose());
    }
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    _takeBack.dispose();
    _ui.dispose();
    super.dispose();
  }

  ChatSync get _sync => ref.read(chatSyncProvider(widget.chat));

  void _loadSteps(String tool, String agent, {int? tc, bool again = false}) =>
      _sync.loadSteps(tool, agent, tc: tc, again: again);

  SyncTurn? _turn(int ix) {
    final turns = _sync.view.turns;
    final at = turns.isEmpty ? -1 : ix - turns.first.ix;
    return at < 0 || at >= turns.length ? null : turns[at];
  }

  /// Copying a reply that is here only in part brings the rest first.
  Future<String?> _wholeReply(String copyKey, String text) async {
    final ix = copyKey.endsWith(':r') ? int.tryParse(copyKey.substring(0, copyKey.length - 2)) : null;
    if (ix == null || (_turn(ix)?.cut ?? 0) == 0) return text;
    if (!await _sync.loadWhole(ix)) return null;
    final t = _turn(ix);
    return t == null ? null : replyText(t.json);
  }

  /// A link or a path tapped in a message: Playdown's browser, or Files.
  void _openLink(String link) =>
      unawaited(openChatLink(context, ref, widget.chat, link, flash: (m) => mounted ? ui.showFlash(m) : null));

  // Playdown closed on the computer (S-C4): nothing can reach the chat, so
  // the chat reads as view-only until it is back (no send, no Allow).
  bool get _viewOnly {
    final st = ref.read(linkStatusProvider(widget.chat.computer));
    return _sync.link.viewOnly || st.viewOnly || st.playdownClosed;
  }

  ComposerSendMode _sendMode(Json? meta, bool viewOnly, {bool hasContent = false}) {
    return sendModeOf(meta, viewOnly: viewOnly, hasContent: hasContent || _text.text.trim().isNotEmpty);
  }

  /// Cancel on a message that waits for Claude: it goes back to the
  /// composer when nothing else is typed there.
  void _cancelQueued(String cid) {
    for (final s in ref.read(chatViewProvider(widget.chat)).sends) {
      if (s.cid != cid || s.state != SendState.queued) continue;
      _sync.discard(cid);
      _takeBack.value = s;
    }
  }

  bool _send(String text, {List<SendFile> files = const []}) {
    final view = ref.read(chatViewProvider(widget.chat));
    if (_sendMode(view.meta, _viewOnly, hasContent: files.isNotEmpty) != ComposerSendMode.send) return false;
    syncMark('send-tap');
    if (_sync.send(text, files: files, queue: true) == null) return false;
    // Cleared at once; the field keeps the focus (and the keyboard stays).
    _text.clear();
    _list.follow();
    return true;
  }

  void _stop() => _sync.interrupt();

  /// Retry on a message that was not sent: with the computer offline it also
  /// tries to connect now.
  void _retry(String cid) {
    _sync.retry(cid);
    _reconnect();
  }

  void _reconnect() => ref.read(computerActionsProvider).retry(widget.chat.computer);

  /// The composer unit's mode sheet (W3-B; Bypass asks first).
  void _modeSheet() => unawaited(showModeSheet(context, widget.chat));

  /// The composer unit's model + effort sheet (W3-B).
  void _modelSheet() =>
      unawaited(showModelSheet(context, computerId: widget.chat.computer, sessionId: widget.chat.rowId));

  /// The background sheet; a row goes to its card. Closes by itself once
  /// nothing runs in the background any more.
  void _backgroundSheet() {
    unawaited(
      showPdSheet<void>(
        context,
        (sheetContext) => Consumer(
          builder: (context, ref, _) {
            final bg = ChatBackground.of(ref.watch(chatViewProvider(widget.chat).select((v) => v.meta)));
            if (bg.isEmpty) {
              WidgetsBinding.instance.addPostFrameCallback((_) {
                if (sheetContext.mounted) Navigator.of(sheetContext).maybePop();
              });
            }
            return BackgroundSheet(
              background: bg,
              onPick: (id) {
                Navigator.of(sheetContext).pop();
                unawaited(_revealCard(id));
              },
            );
          },
        ),
      ),
    );
  }

  /// Scrolls to the turn holding the card with tool id [id].
  Future<bool> _revealCard(String id) async {
    final turns = ref.read(chatViewProvider(widget.chat)).turns;
    for (var i = turns.length - 1; i >= 0; i--) {
      final rows = turns[i].json['rows'];
      if (rows is List && _hasTool(rows, id)) return _list.revealTurn(turns[i].ix);
    }
    // It may be in a part that was left out.
    for (final t in turns.reversed.where((t) => t.cut > 0)) {
      if (!await _sync.loadWhole(t.ix) || !mounted) return false;
      final rows = _turn(t.ix)?.json['rows'];
      if (rows is! List || !_hasTool(rows, id)) continue;
      await WidgetsBinding.instance.endOfFrame;
      return _list.revealTurn(t.ix);
    }
    return false;
  }

  static bool _hasTool(List rows, String id) {
    for (final r in rows) {
      if (r is! Map) continue;
      if (r['id'] == id) return true;
      if (r['kids'] is List && _hasTool(r['kids'] as List, id)) return true;
    }
    return false;
  }

  List<ChatBlock> _cards(List<Json> pending, bool viewOnly, {String? note}) {
    final out = <ChatBlock>[];
    final reqs = <String>[];
    for (final raw in pending) {
      final p = PendingRequest.of(raw);
      if (p == null) continue;
      reqs.add(p.req);
      out.add(
        LivePendingCard(
          request: p,
          readOnly: viewOnly,
          note: note,
          onAllow: viewOnly
              ? null
              : (req, {bool always = false, String? mode, Map<String, String>? answers}) =>
                    _sync.allow(req, always: always, mode: mode, answers: answers),
          onDeny: viewOnly ? null : (req, {String? message}) => _sync.deny(req, message: message),
        ).block(),
      );
    }
    ui.keepRequests(reqs);
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final chat = widget.chat;
    final view = ref.watch(chatViewProvider(chat));
    final sync = ref.read(chatSyncProvider(chat));
    sync.onTight = _list.letGo;
    final status = ref.watch(linkStatusProvider(chat.computer).select((s) => (s.viewOnly, s.playdownClosed)));
    final lookOnly = status.$1 || sync.link.viewOnly;
    final viewOnly = lookOnly || status.$2;
    final meta = view.meta;
    final centered = widget.centeredWidth;
    final ui = this.ui;

    // Playdown closed: the header already says so; view-only gets the desktop's note.
    // Offline: what it waited for then cannot be answered.
    final offline = ref.watch(offlineComputerProvider(chat.computer));
    final extra = _cards(view.pending, viewOnly || offline != null, note: lookOnly ? LiveChatBody.viewOnlyNote : null);
    final list = centered != null
        ? LiveChatList.centered(
            view: view,
            controller: _list,
            maxWidth: centered,
            extra: extra,
            onLoadOlder: sync.loadOlder,
            onLetGo: (ix) => sync.letGo(keep: LiveChatList.keptTurns, from: ix),
            onRetry: _retry,
            onCancel: _cancelQueued,
            onTapLink: _openLink,
            ui: ui,
          )
        : LiveChatList(
            view: view,
            controller: _list,
            padding: widget.padding,
            extra: extra,
            onLoadOlder: sync.loadOlder,
            onLetGo: (ix) => sync.letGo(keep: LiveChatList.keptTurns, from: ix),
            onRetry: _retry,
            onCancel: _cancelQueued,
            onTapLink: _openLink,
            ui: ui,
          );

    final empty = view.turns.isEmpty && view.sends.isEmpty;
    // On its way to the computer, or waiting for what is new from it.
    final arriving = ref.watch(arrivingComputerProvider(chat.computer));
    final fetching = !empty && offline == null && (view.fetching || arriving);
    Widget? hint;
    if (empty && !view.seen && view.n == null) {
      final label = view.connected || !view.loaded
          ? 'Loading…'
          : offline != null
          ? 'This chat is not saved on this device yet.'
          : 'Waiting for connection';
      // The phone's copy is read in a moment: say "Loading…" only if that
      // takes long, or once it turned out to be empty.
      hint = _Hint(label, delay: view.loaded ? Duration.zero : const Duration(milliseconds: 300));
    } else if (empty && view.seen && view.n == 0 && view.pending.isEmpty) {
      hint = const _Hint('Say something to Claude to begin.');
    }

    final modes = meta?['modes'];
    List<dynamic>? mode;
    if (modes is List) {
      for (final m in modes) {
        if (m is List && m.isNotEmpty && m[0] == meta?['mode']) mode = m;
      }
    }
    final modeLabel = mode != null && mode.length > 1 ? '${mode[1]}' : '${meta?['mode'] ?? 'Mode'}';
    final modelName = meta?['modelName'];
    final modelLabel = modelName is String && modelName.isNotEmpty
        ? modelName
        : (meta?['model'] is String && (meta!['model'] as String).isNotEmpty ? meta['model'] as String : 'Model');
    final bypass = mode != null && mode.length > 3 && mode[3] == true;
    final err = meta?['err'];
    final asking = view.pending.isNotEmpty;
    final reachable = offline == null && !status.$2;
    final bg = ChatBackground.of(meta);
    final custom = ref.watch(liveComposerBuilderProvider);
    // The composer's short messages ("At most 6 attachments.") in the status bar.
    ref.listen<String?>(composerFlashProvider(chat), (_, msg) {
      if (msg != null) ui.showFlash(msg);
    });

    Widget composer(BuildContext context) {
      final send = _sendMode(meta, viewOnly);
      if (custom != null) {
        return custom(
          context,
          LiveComposerInput(
            chat: chat,
            view: view,
            text: _text,
            focus: _focus,
            modeLabel: modeLabel,
            modelLabel: modelLabel,
            bypass: bypass,
            enabled: !viewOnly,
            sendMode: send,
            margin: widget.composerMargin,
            maxWidth: centered,
            send: _send,
            onStop: _stop,
            flash: ui.showFlash,
            onMode: viewOnly ? null : _modeSheet,
            onModel: viewOnly ? null : _modelSheet,
          ),
        );
      }
      // The composer unit's live composer (attachments, @path, sheets, "/",
      // drafts, voice). Its short messages show in the status bar below.
      return LiveComposer(
        chat: chat,
        maxWidth: centered,
        margin: widget.composerMargin,
        onSent: _list.follow,
        takeBack: _takeBack,
        showFlash: false,
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (offline != null)
          PdOfflineBar(
            empty ? offline.line() : offline.line(shown: 'This is what it showed at'),
            onReconnect: _reconnect,
            busy: arriving,
          ),
        Expanded(
          child: PdFetchLine(
            fetching,
            child: Stack(
              children: [
                Positioned.fill(child: list),
                if (hint != null) Positioned.fill(child: hint),
              ],
            ),
          ),
        ),
        if (err is String && err.isNotEmpty) ChatErrorBox(err, maxWidth: centered),
        if (!bg.isEmpty) BackgroundPill(background: bg, onTap: _backgroundSheet),
        ChatStatusBar(
          status: chatStatus(meta, asking: asking, reachable: reachable),
          kind: chatStatusKind(meta, asking: asking, reachable: reachable),
          flash: ui.flash,
          maxWidth: centered,
          fetching: fetching,
        ),
        if (custom != null)
          ListenableBuilder(listenable: _text, builder: (context, _) => composer(context))
        else
          composer(context),
      ],
    );
  }
}

/// A line in the middle of an empty chat ("Loading…"), shown after [delay].
class _Hint extends StatefulWidget {
  const _Hint(this.label, {this.delay = Duration.zero});

  final String label;
  final Duration delay;

  @override
  State<_Hint> createState() => _HintState();
}

class _HintState extends State<_Hint> {
  Timer? _timer;
  late bool _shown = widget.delay == Duration.zero;

  @override
  void initState() {
    super.initState();
    if (!_shown) _timer = Timer(widget.delay, () => setState(() => _shown = true));
  }

  @override
  void didUpdateWidget(_Hint old) {
    super.didUpdateWidget(old);
    if (widget.delay == Duration.zero && !_shown) {
      _timer?.cancel();
      _shown = true;
    }
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => IgnorePointer(
    child: Center(
      child: _shown
          ? Text(widget.label, style: MdStyle.chat.text(size: PdFontSize.s14, color: PdColors.faint))
          : const SizedBox.shrink(),
    ),
  );
}

/// A question from Claude (AskUserQuestion): the permission card look, the
/// question, one button per answer, and Deny.
class QuestionCard extends StatelessWidget {
  const QuestionCard({
    super.key,
    required this.question,
    required this.options,
    this.onPick,
    this.onDeny,
    this.actions = true,
    this.note,
  });

  final String question;
  final List<String> options;
  final ValueChanged<String>? onPick;
  final VoidCallback? onDeny;

  /// false: the question and its answers as text, no buttons, [note] below.
  final bool actions;
  final String? note;

  @override
  Widget build(BuildContext context) {
    final pv = MdStyle.chat.text(size: PdFontSize.s13_5).copyWith(height: PdLineHeight.preview);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(color: PdColors.warnC, borderRadius: BorderRadius.circular(PdRadius.r16)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(question, style: pv),
          const SizedBox(height: 10),
          if (actions) ...[
            for (final o in options) ...[
              ChatButton(label: o, filled: true, onTap: onPick == null ? null : () => onPick!(o)),
              const SizedBox(height: 8),
            ],
            ChatButton(label: 'Deny', onTap: onDeny),
          ] else ...[
            for (final o in options) Text('· $o', style: pv.copyWith(color: PdColors.muted)),
            if (note != null) ...[
              const SizedBox(height: 8),
              Text(note!, style: pv.copyWith(color: PdColors.muted)),
            ],
          ],
        ],
      ),
    );
  }
}
