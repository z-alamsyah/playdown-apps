// The composer of a live chat (CHAT-4): text, attachments, "@path", the Mode
// and Model / Effort sheets, the "/" list, drafts and voice, over the chat's
// sync engine. LiveChatBody puts it under the transcript (phone P4 and the
// tablet's agent tabs).
//
//   +      P4b "Add to message": Photos / Camera / Device file (chips above
//          the text, uploaded with it) and Project file (a picker over this
//          project's folder on the computer that inserts `@path`)
//   Mode   P4c sheet (`ui_mode`; Bypass asks first; red line while on)
//   Model  P4d sheet (`ui_model`, `ui_effort`, Auto, Ultracode)
//   mic    P4e voice (`speech_to_text`), or the keyboard-mic hint
//   send   `ui_send {text, files}` with a `cid` (ChatSync.send); ■ Stop while
//          Claude works and nothing is to be sent (`ui_interrupt`)
//   "/"    the desktop's commands (`cmds`) while a "/" word is typed
//   drafts what is typed stays per chat (DraftStore), and what is attached
//          (UnsentFiles), across restarts
//
// Owner: W3-B (composer).

import 'dart:async';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';
import 'package:flutter/scheduler.dart';

import '../../app/di/di.dart';
import '../../app/icons.dart';
import '../../app/theme/tokens.dart';
import '../../data/cubits.dart';
import '../../screens/phone_b/composer_sheets.dart' show AddChoice, AddSheet;
import '../../ui/chat/composer.dart';
import '../../ui/chat/pictures.dart' show showPictureViewer;
import '../../ui/chrome/chrome.dart';
import '../prefs/prefs_store.dart';
import '../session/data/cubits.dart' show ChatAgentCubit;
import 'attachments.dart';
import 'composer_cubits.dart';
import 'composer_texts.dart';
import 'drafts.dart';
import 'file_sheet.dart';
import 'live_meta.dart';
import 'mode_sheet.dart';
import 'model_sheet.dart';
import 'project_files.dart';
import 'slash.dart';
import 'unsent_files.dart';
import 'voice.dart';

class LiveComposer extends StatefulWidget {
  const LiveComposer({
    super.key,
    required this.chat,
    this.maxWidth,
    this.margin = Composer.defaultMargin,
    this.focusNode,
    this.onSent,
    this.takeBack,
    this.showFlash = true,
    this.root,
  });

  final ChatRef chat;

  /// Tablet single panel: centred at most this wide (740 / 800).
  final double? maxWidth;
  final EdgeInsets margin;
  final FocusNode? focusNode;

  /// A message went out (the list follows the bottom).
  final VoidCallback? onSent;

  /// Draw [ComposerFlashCubit]'s message above the composer. Turn off when
  /// a status bar shows it instead.
  final bool showFlash;

  /// A queued message that was cancelled: it comes back here when nothing else
  /// is typed.
  final ValueListenable<PendingSend?>? takeBack;

  /// The project folder for "@path" when the chat's `meta.cwd` is not known yet.
  final String? root;

  /// Longest message the desktop takes (`ui_send` text).
  static const maxText = 64000;
  static const draftDelay = Duration(milliseconds: 400);

  @override
  State<LiveComposer> createState() => _LiveComposerState();
}

class _LiveComposerState extends State<LiveComposer> {
  late final TextEditingController _text;
  FocusNode? _ownFocus;
  late DraftStore _drafts;
  late UnsentFiles _unsent;
  List<SendFile> _files = const [];
  ComposerOpen _open = ComposerOpen.none;
  VoiceSession? _voice;
  Timer? _draftTimer;
  String _savedDraft = '';
  bool _picking = false;

  FocusNode get _focus => widget.focusNode ?? (_ownFocus ??= FocusNode());
  ChatRef get _chat => widget.chat;

  @override
  void initState() {
    super.initState();
    _drafts = context.read<DraftStore>();
    _savedDraft = _drafts.read(draftKey(_chat)) ?? '';
    _text = TextEditingController(text: _savedDraft);
    _text.addListener(_onText);
    _unsent = context.read<UnsentFiles>()..addListener(_onUnsent);
    _loadFiles();
    widget.takeBack?.addListener(_onTakeBack);
  }

  // ------------------------------------------------------------ what is attached
  /// The files kept for this chat, and those of a picker that was open when
  /// Android ended the app.
  void _loadFiles() {
    final chat = _chat, key = draftKey(chat);
    _files = _unsent.peek(key) ?? const [];
    unawaited(() async {
      final kept = await _unsent.read(key);
      if (mounted && chat == _chat && !identical(kept, _files)) setState(() => _files = kept);
      if (!mounted || chat != _chat || !await _unsent.wasPicking(key) || !mounted) return;
      await _keepPicked(chat, await context.read<AttachmentSource>().lost());
    }());
  }

  void _onUnsent() {
    final now = _unsent.peek(draftKey(_chat));
    if (now == null || identical(now, _files)) return;
    _files = now;
    _rebuild();
  }

  void _setFiles(List<SendFile> files) => unawaited(_unsent.write(draftKey(_chat), files));

  /// Adds what was picked for [chat], also when its screen is gone by now.
  Future<void> _keepPicked(ChatRef chat, List<PickedMedia> picked) async {
    if (picked.isEmpty) return;
    final key = draftKey(chat);
    final (files, msg) = addAttachments(await _unsent.read(key), picked);
    unawaited(_unsent.write(key, files));
    if (msg != null && mounted && chat == _chat) _flash(msg);
  }

  void _openPicture(SendFile f) =>
      unawaited(showPictureViewer(context, thumb: f.thumb, load: () async => f.thumb!));

  void _onTakeBack() {
    final p = widget.takeBack?.value;
    if (p == null || _text.text.trim().isNotEmpty || _files.isNotEmpty) return;
    _setFiles(p.files);
    _setText(p.text);
    _rebuild();
  }

  @override
  void didUpdateWidget(LiveComposer old) {
    super.didUpdateWidget(old);
    if (old.takeBack != widget.takeBack) {
      old.takeBack?.removeListener(_onTakeBack);
      widget.takeBack?.addListener(_onTakeBack);
    }
    if (old.chat != widget.chat) {
      _saveDraftNow(old.chat);
      _endVoice(cancel: true);
      _unsent.forget(draftKey(old.chat));
      _loadFiles();
      _savedDraft = _drafts.read(draftKey(_chat)) ?? '';
      _text.value = TextEditingValue(text: _savedDraft, selection: TextSelection.collapsed(offset: _savedDraft.length));
    }
  }

  @override
  void dispose() {
    _saveDraftNow(_chat);
    _draftTimer?.cancel();
    _unsent
      ..removeListener(_onUnsent)
      ..forget(draftKey(_chat));
    widget.takeBack?.removeListener(_onTakeBack);
    _voice?.dispose();
    _text.removeListener(_onText);
    _text.dispose();
    _ownFocus?.dispose();
    super.dispose();
  }

  // ------------------------------------------------------------ drafts
  void _onText() {
    _draftTimer?.cancel();
    _draftTimer = Timer(LiveComposer.draftDelay, () => _saveDraftNow(_chat));
    _rebuild();
  }

  /// setState, except while this widget is being built anyway (a new chat
  /// in didUpdateWidget changes the text).
  void _rebuild() {
    if (!mounted || SchedulerBinding.instance.schedulerPhase == SchedulerPhase.persistentCallbacks) return;
    setState(() {});
  }

  void _saveDraftNow(ChatRef chat) {
    _draftTimer?.cancel();
    final t = _text.text;
    if (chat == _chat && t == _savedDraft) return;
    _savedDraft = t;
    unawaited(_drafts.write(draftKey(chat), t));
  }

  // ------------------------------------------------------------ helpers
  void _flash(String message) => context.read<ComposerFlashCubit>(_chat).show(message);

  void _setText(String t) => _text.value = TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));

  bool get _readOnly {
    final st = context.read<LinkStatusCubit>(_chat.computer).state;
    return st.viewOnly || st.playdownClosed || context.read<ChatSync>(_chat).link.viewOnly;
  }

  Json? get _meta => context.read<ChatViewCubit>(_chat).state.meta;

  // ------------------------------------------------------------ send / stop
  void _send(String typed) {
    var text = typed;
    final recording = _voice != null;
    if (recording) {
      text = _voice!.finish();
      _endVoice();
    }
    final hasContent = text.trim().isNotEmpty || _files.isNotEmpty;
    final mode = sendModeOf(_meta, viewOnly: _readOnly, hasContent: hasContent);
    if (mode == ComposerSendMode.stop) {
      _stop();
      return;
    }
    if (mode != ComposerSendMode.send || !hasContent || text.length > LiveComposer.maxText) {
      if (text.length > LiveComposer.maxText) _flash(ComposerTexts.tooLong);
      if (recording) _setText(text);
      return;
    }
    final sent = context.read<ChatSync>(_chat).send(text, files: _files, queue: true);
    if (sent == null) {
      if (recording) _setText(text);
      return;
    }
    // Cleared at once; the field keeps the focus (and the keyboard stays).
    if (_files.isNotEmpty) _setFiles(const []);
    _text.clear();
    _saveDraftNow(_chat);
    widget.onSent?.call();
  }

  void _stop() => sendChatOp(context, _chat, {'op': 'ui_interrupt'});

  // ------------------------------------------------------------ sheets
  Future<void> _sheet(ComposerOpen which, Future<void> Function() open) async {
    if (_open != ComposerOpen.none) return;
    setState(() => _open = which);
    try {
      await open();
    } finally {
      if (mounted) setState(() => _open = ComposerOpen.none);
    }
  }

  void _openMode() {
    final meta = _meta;
    if (meta == null || modeChoices(meta).isEmpty) return;
    _sheet(ComposerOpen.mode, () => showModeSheet(context, _chat));
  }

  void _openModel() {
    if (_meta == null) return;
    _sheet(ComposerOpen.model, () => showModelSheet(context, computerId: _chat.computer, sessionId: _chat.rowId));
  }

  void _openAdd() {
    AddChoice? picked;
    _sheet(ComposerOpen.attach, () async {
      await showPdSheet<void>(context, (_) => AddSheet(onPick: (c) => picked = c));
      final c = picked;
      if (c == null || !mounted) return;
      switch (c) {
        case AddChoice.photos:
          await _addPhotos();
        case AddChoice.camera:
          await _addCamera();
        case AddChoice.projectFile:
          await _addMention();
        case AddChoice.deviceFile:
          await _addDeviceFiles();
      }
    });
  }

  // ------------------------------------------------------------ attachments
  Future<void> _addPhotos() async {
    final left = AttachLimits.maxFiles - _files.length;
    if (left <= 0) {
      _flash(ComposerTexts.tooMany(AttachLimits.maxFiles));
      return;
    }
    await _pick(() => context.read<AttachmentSource>().photos(limit: left));
  }

  Future<void> _addDeviceFiles() async {
    final left = AttachLimits.maxFiles - _files.length;
    if (left <= 0) {
      _flash(ComposerTexts.tooMany(AttachLimits.maxFiles));
      return;
    }
    await _pick(() => context.read<AttachmentSource>().files(limit: left), what: 'the file');
  }

  Future<void> _addCamera() async {
    if (_files.length >= AttachLimits.maxFiles) {
      _flash(ComposerTexts.tooMany(AttachLimits.maxFiles));
      return;
    }
    await _pick(() async {
      final one = await context.read<AttachmentSource>().camera();
      return one == null ? const <PickedMedia>[] : [one];
    });
  }

  Future<void> _pick(Future<List<PickedMedia>> Function() pick, {String what = 'the photo'}) async {
    if (_picking) return;
    _picking = true;
    final chat = _chat;
    try {
      await _unsent.picking(draftKey(chat));
      await _keepPicked(chat, await pick());
    } on AttachmentDenied catch (e) {
      if (mounted) _flash(e.text);
    } catch (_) {
      if (mounted) _flash(ComposerTexts.cannotRead(what));
    } finally {
      _picking = false;
      unawaited(_unsent.picking(null));
    }
  }

  Future<void> _addMention() async {
    final cwd = _meta?['cwd'];
    final root = cwd is String && cwd.isNotEmpty ? cwd : widget.root;
    final rel = await showProjectFileSheet(context, computer: _chat.computer, root: root);
    if (rel == null || !mounted) return;
    _text.value = insertMention(_text.value, rel);
    _focus.requestFocus();
  }

  // ------------------------------------------------------------ voice
  Future<void> _startVoice() async {
    if (_voice != null) return;
    final session = VoiceSession(
      engine: context.read<VoiceEngine>(),
      before: _text.text,
      language:
          context.read<PrefsStore>().get(voiceLanguagePref) ??
          voiceLanguageGuess(PlatformDispatcher.instance.locales, DateTime.now().timeZoneName),
      onLanguage: _nextLanguage,
      onEnded: _voiceEnded,
    );
    session.addListener(_onVoice);
    final ok = await session.start();
    if (!mounted) {
      session.dispose();
      return;
    }
    if (!ok) {
      session.dispose();
      _flash(ComposerTexts.useKeyboardMic);
      _focus.requestFocus();
      return;
    }
    setState(() => _voice = session);
  }

  void _onVoice() => _rebuild();

  void _nextLanguage() {
    final v = _voice;
    if (v == null) return;
    v.setLanguage(v.language.next);
    unawaited(context.read<PrefsStore>().set(voiceLanguagePref, v.language.id));
  }

  /// The recognizer stopped by itself: keep the text (as ■).
  void _voiceEnded(VoiceEnd end) {
    if (!mounted) return;
    _endVoice();
    _setText(end.text);
    if (end.error != null) _flash(end.error!);
  }

  void _stopVoice() {
    final v = _voice;
    if (v == null) return;
    final t = v.stop();
    _endVoice();
    _setText(t);
  }

  void _cancelVoice() => _endVoice(cancel: true);

  void _endVoice({bool cancel = false}) {
    final v = _voice;
    if (v == null) return;
    if (cancel) v.cancel();
    v.removeListener(_onVoice);
    _voice = null;
    // Dispose after the frame: a callback of this session may be on the stack.
    WidgetsBinding.instance.addPostFrameCallback((_) => v.dispose());
    WidgetsBinding.instance.ensureVisualUpdate();
    _rebuild();
  }

  // ------------------------------------------------------------ "/" list
  void _pickCommand(SlashCommand c) {
    _text.value = pickCommand(_text.value, c.name);
    _focus.requestFocus();
  }

  @override
  Widget build(BuildContext context) {
    final view = context.watch<ChatViewCubit>(_chat).state;
    final meta = watchPickedMeta(context, _chat, view.meta);
    final readOnly = watchChatReadOnly(context, _chat);
    final flash = context.watch<ComposerFlashCubit>(_chat).state;
    final voice = _voice;
    final hasContent = _text.text.trim().isNotEmpty || _files.isNotEmpty;

    final matches = voice != null || readOnly
        ? const <SlashCommand>[]
        : matchCommands(view.commands, _text.text, _text.selection.isValid ? _text.selection.baseOffset : -1);

    Widget fit(Widget child) {
      final w = widget.maxWidth;
      if (w == null) return child;
      return Align(
        alignment: Alignment.bottomCenter,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: w),
          child: SizedBox(width: double.infinity, child: child),
        ),
      );
    }

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (matches.isNotEmpty)
          fit(
            SlashList(
              commands: matches,
              onPick: _pickCommand,
              margin: EdgeInsets.fromLTRB(widget.margin.left, 0, widget.margin.right, 6),
            ),
          ),
        if (widget.showFlash && flash != null)
          fit(
            Padding(
              key: const ValueKey('composer-flash'),
              padding: EdgeInsets.fromLTRB(widget.margin.left + 14, 0, widget.margin.right + 14, 6),
              child: Text(flash, maxLines: 2, overflow: TextOverflow.ellipsis, style: PdText.small),
            ),
          ),
        Composer(
          placeholder: ComposerTexts.message(context.watch<ChatAgentCubit>(_chat).state),
          modeLabel: modePillLabel(meta),
          modeIcon: modeIcon(currentMode(meta)?.id ?? ''),
          modelLabel: modelPillLabel(meta),
          controller: _text,
          focusNode: _focus,
          maxWidth: widget.maxWidth,
          margin: widget.margin,
          open: _open,
          bypass: bypassOn(meta),
          voice: voice?.view,
          enabled: !readOnly,
          sendMode: sendModeOf(meta, viewOnly: readOnly, hasContent: hasContent),
          attachments: [
            for (var i = 0; i < _files.length; i++)
              ComposerAttachment(
                label: _files[i].name,
                icon: _files[i].thumb != null ? PdIcons.photo : PdIcons.file,
                thumb: _files[i].thumb,
                onRemove: () => _setFiles([..._files]..removeAt(i)),
                onOpen: _files[i].thumb == null ? null : () => _openPicture(_files[i]),
              ),
          ],
          onAttach: readOnly ? null : _openAdd,
          onMode: readOnly ? null : _openMode,
          onModel: readOnly ? null : _openModel,
          onMic: readOnly ? null : _startVoice,
          onSend: _send,
          onStop: _stop,
          onVoiceCancel: _cancelVoice,
          onVoiceStop: _stopVoice,
        ),
      ],
    );
  }
}

/// The "/" list above the composer (companion page `#cmdMenu`, drawn as a v5
/// menu surface): "/name" and its hint, best match first. Taps keep the
/// keyboard up.
class SlashList extends StatelessWidget {
  const SlashList({super.key, required this.commands, required this.onPick, this.margin = EdgeInsets.zero});

  final List<SlashCommand> commands;
  final ValueChanged<SlashCommand> onPick;
  final EdgeInsets margin;

  static const maxHeight = 232.0;

  @override
  Widget build(BuildContext context) {
    final name = TextStyle(
      fontFamily: PdFonts.mono,
      fontFamilyFallback: PdFonts.monoFallback,
      fontSize: PdFontSize.s13_5,
      fontWeight: FontWeight.w600,
      color: PdColors.text,
      letterSpacing: 0,
    );
    return TextFieldTapRegion(
      child: Container(
        margin: margin,
        constraints: const BoxConstraints(maxHeight: maxHeight),
        decoration: BoxDecoration(
          color: PdColors.high,
          border: Border.all(color: PdColors.border),
          borderRadius: BorderRadius.circular(PdRadius.r16),
        ),
        clipBehavior: Clip.antiAlias,
        child: Material(
          type: MaterialType.transparency,
          child: ListView.builder(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 4),
            itemCount: commands.length,
            itemBuilder: (context, i) {
              final c = commands[i];
              return InkWell(
                key: ValueKey('slash-${c.name}'),
                canRequestFocus: false,
                onTap: () => onPick(c),
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
                  child: Row(
                    children: [
                      Text('/${c.name}', style: name),
                      if (c.hint.isNotEmpty) ...[
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(c.hint, maxLines: 1, overflow: TextOverflow.ellipsis, style: PdText.small),
                        ),
                      ],
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ),
    );
  }
}
