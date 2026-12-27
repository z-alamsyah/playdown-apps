// Debug connect screen (/dev, debug builds only): connect to a companion by
// address + token (or a pasted ws:// URL), list its chat sessions from the
// `sessions` event, and open one in the real session screen (phone P4) or
// the tablet folder workspace, with the live data layer behind it.
//
// Pairing and saved computers are not built yet; this is the way in until
// they are. Mock mode stays the default everywhere else.
//
//   adb shell am start -n com.zico.playdown.mobile.dev/com.zico.playdown.mobile.MainActivity --es route /dev
//   flutter run --route /dev --dart-define=PD_DEV_WS='ws://10.0.2.2:PORT/ws?token=TOKEN'

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/icons.dart';
import '../../app/shell/adaptive.dart';
import '../../app/theme/tokens.dart';
import '../../data/providers.dart';
import '../../data/sync/debug.dart';
import '../../ui/chrome/chrome.dart';
import '../phone_b/p4.dart';
import '../tablet_b/mock_extra.dart';
import '../tablet_b/t3.dart';

/// Pre-filled address (`--dart-define=PD_DEV_WS=ws://host:port/ws?token=…`).
const _defaultWs = String.fromEnvironment('PD_DEV_WS');

/// Reads `ws://host:port/ws?token=…` (or `?dt=` for a paired app's key), or
/// `host:port` with the token given apart.
LinkTarget? parseDevTarget(String addr, String token) {
  final a = addr.trim();
  if (a.isEmpty) return null;
  if (a.startsWith('ws://') || a.startsWith('http://')) {
    final u = Uri.tryParse(a);
    if (u == null || u.host.isEmpty) return null;
    final dt = u.queryParameters['dt'];
    final t = token.trim().isNotEmpty ? token.trim() : (u.queryParameters['token'] ?? dt ?? '');
    if (t.isEmpty) return null;
    return LinkTarget(
      host: u.host,
      port: u.hasPort ? u.port : 7423,
      token: t,
      paired: dt != null && token.trim().isEmpty,
    );
  }
  if (token.trim().isEmpty) return null;
  return LinkTarget.parse(a, token);
}

/// Opens a chat screen once the phone's copy of the chat is read, so the
/// screen's first frame already shows it (no "Loading…" for a kept chat).
Future<void> openLiveChat(
  BuildContext context,
  WidgetRef ref, {
  required ChatRef chat,
  required String title,
  String? computerName,
  String? folder,
}) async {
  syncMark('tap');
  syncLog(() => 'tap ${chat.rowId}');
  final hub = ref.read(chatSyncHubProvider);
  final sync = hub.acquire(chat);
  try {
    if (!sync.view.loaded) {
      await sync.views
          .firstWhere((v) => v.loaded)
          .timeout(const Duration(milliseconds: 400), onTimeout: () => sync.view)
          .catchError((Object _) => sync.view);
    }
    if (!context.mounted) return;
    final tablet = isTabletLayout(context);
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => tablet
            ? T3Screen(folderId: folder ?? 'live', liveTabs: [WsTab.live(chat, title)])
            : P4Screen(sessionId: chat.rowId, chat: chat, title: title, computerName: computerName),
      ),
    );
  } finally {
    hub.release(chat);
  }
}

class DevConnectScreen extends ConsumerStatefulWidget {
  const DevConnectScreen({super.key});

  @override
  ConsumerState<DevConnectScreen> createState() => _DevConnectScreenState();
}

class _DevConnectScreenState extends ConsumerState<DevConnectScreen> {
  final _addr = TextEditingController(text: _defaultWs);
  final _token = TextEditingController();
  String? _computer;
  String? _error;

  @override
  void initState() {
    super.initState();
    if (_defaultWs.isNotEmpty) WidgetsBinding.instance.addPostFrameCallback((_) => _connect());
  }

  @override
  void dispose() {
    _addr.dispose();
    _token.dispose();
    super.dispose();
  }

  void _connect() {
    final t = parseDevTarget(_addr.text, _token.text);
    if (t == null) {
      setState(() => _error = 'Give ws://host:port/ws?token=… or host:port and a token.');
      return;
    }
    final hub = ref.read(linkHubProvider);
    final old = _computer;
    if (old != null && old != t.addr) hub.disconnect(old);
    hub.connect(t.addr, t);
    setState(() {
      _computer = t.addr;
      _error = null;
    });
  }

  void _disconnect() {
    final c = _computer;
    if (c != null) ref.read(linkHubProvider).disconnect(c);
    setState(() => _computer = null);
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    final computer = _computer;
    final status = computer == null ? null : ref.watch(linkStatusProvider(computer));
    final chats = [
      for (final s in status?.sessions ?? const <Json>[])
        if (s['kind'] == 'claude-ui' && s['id'] is String) s,
    ];
    final label = _DevText.label;
    return Scaffold(
      backgroundColor: PdColors.bg,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: pad.top),
          PdAppBar(title: 'Connect (debug)', onBack: () => Navigator.of(context).maybePop()),
          Expanded(
            child: ListView(
              padding: EdgeInsets.fromLTRB(16, 8, 16, 16 + pad.bottom),
              children: [
                Text('ADDRESS', style: label),
                // Hidden: the address carries the token (screenshots, screen sharing).
                _Field(controller: _addr, hint: 'ws://host:port/ws?token=…  or  host:port', secret: true),
                const SizedBox(height: 12),
                Text('TOKEN', style: label),
                _Field(controller: _token, hint: 'only with host:port', secret: true),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Expanded(
                      child: PdButton.fill('Connect', size: PdButtonSize.large, expand: true, onPressed: _connect),
                    ),
                    if (computer != null) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: PdButton('Disconnect', size: PdButtonSize.large, expand: true, onPressed: _disconnect),
                      ),
                    ],
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 12),
                  Text(_error!, style: _DevText.body.copyWith(color: PdColors.danger)),
                ],
                if (status != null) ...[
                  const SizedBox(height: 16),
                  Text(_statusLine(status), style: _DevText.body.copyWith(color: PdColors.muted)),
                  const SizedBox(height: 16),
                  Text('CHAT SESSIONS · ${chats.length}', style: label),
                  const SizedBox(height: 8),
                  for (final s in chats)
                    _SessionRow(
                      title: '${s['title'] ?? s['label'] ?? s['id']}',
                      sub: [s['status'], s['ws']].where((x) => x is String && x.isNotEmpty).join(' · '),
                      onTap: () => openLiveChat(
                        context,
                        ref,
                        chat: ChatRef(computer!, s['id'] as String),
                        title: '${s['title'] ?? s['label'] ?? 'Claude'}',
                        computerName: computer,
                        folder: s['ws'] is String ? s['ws'] as String : null,
                      ),
                    ),
                  if (chats.isEmpty && status.online)
                    Text('No chat sessions on this computer.', style: _DevText.body.copyWith(color: PdColors.faint)),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  static String _statusLine(LinkStatus s) {
    final parts = <String>[
      s.state.name,
      if (s.addr.isNotEmpty) s.addr,
      if (s.version.isNotEmpty) 'companion ${s.version}',
      if (s.proto > 0) 'proto ${s.proto}',
      if (s.viewOnly) 'view only',
      if (s.error.isNotEmpty) s.error,
    ];
    return parts.join(' · ');
  }
}

/// Text styles of this screen (from the theme tokens).
abstract final class _DevText {
  static TextStyle get body => TextStyle(fontFamily: PdFonts.sans, fontSize: PdFontSize.s14, color: PdColors.text);
  static TextStyle get label => TextStyle(
    fontFamily: PdFonts.sans,
    fontSize: PdFontSize.s12,
    fontWeight: FontWeight.w600,
    color: PdColors.muted,
    letterSpacing: .6,
  );
}

class _Field extends StatelessWidget {
  const _Field({required this.controller, required this.hint, this.secret = false});

  final TextEditingController controller;
  final String hint;
  final bool secret;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    obscureText: secret,
    autocorrect: false,
    enableSuggestions: false,
    style: _DevText.body.copyWith(fontFamily: PdFonts.mono),
    cursorColor: PdColors.primary,
    decoration: InputDecoration(
      isDense: true,
      hintText: hint,
      hintStyle: _DevText.body.copyWith(color: PdColors.faint),
      enabledBorder: const UnderlineInputBorder(borderSide: BorderSide(color: PdColors.outline)),
      focusedBorder: const UnderlineInputBorder(borderSide: BorderSide(color: PdColors.primary)),
    ),
  );
}

class _SessionRow extends StatelessWidget {
  const _SessionRow({required this.title, required this.sub, this.onTap});

  final String title;
  final String sub;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Material(
      color: PdColors.elev,
      borderRadius: BorderRadius.circular(PdRadius.r16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              const Icon(PdIcons.chat, size: 20, color: PdColors.muted),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: _DevText.body),
                    if (sub.isNotEmpty)
                      Text(
                        sub,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _DevText.label.copyWith(fontWeight: FontWeight.w400, letterSpacing: 0),
                      ),
                  ],
                ),
              ),
              const Icon(PdIcons.right, size: 20, color: PdColors.faint),
            ],
          ),
        ),
      ),
    ),
  );
}
