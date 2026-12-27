// "Another folder…" page of the New session sheet (P3b → Another folder…).
// The design draws only the row (D-3). With `list_dir` (S-D6a) it is a
// folder browser on that computer, starting in the computer user's home
// (S-C7) or at "/"; without it, the typed full path of the Tauri app
// ("Folder on the computer", TabletApp.svelte). Both have the typed field:
// Go moves the browser there. "Use <folder>" hands the folder back; the
// sheet opens it on the computer when the session starts.
//
// Owner: W2-B (phone home + new session).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../app/icons.dart';
import '../../../app/theme/tokens.dart';
import '../../../data/mock/fixtures.dart';
import '../../../features/computers/ui/dialogs.dart' show ComputerTextField;
import '../../../features/sessions/ui/phone/home_models.dart';
import '../../../features/sessions/ui/phone/home_port.dart';
import '../../../features/sessions/ui/phone/home_texts.dart';
import '../../../ui/chrome/chrome.dart';
import 'common.dart';

/// The parent of [path] ("/" stays "/").
String parentPath(String path) {
  if (path == '/' || path.isEmpty) return '/';
  final p = path.endsWith('/') ? path.substring(0, path.length - 1) : path;
  final i = p.lastIndexOf('/');
  if (i <= 0) return '/';
  return p.substring(0, i);
}

/// A typed folder made absolute: `~` / `~/x` with the computer's [home];
/// null when it is not a full path (`/…`, `~…` with a known home, or a
/// Windows drive path).
String? absoluteFolder(String typed, {String? home}) {
  var t = typed.trim();
  if (t.isEmpty) return null;
  if (t == '~' || t.startsWith('~/')) {
    if (home == null || home.isEmpty) return null;
    final h = home.endsWith('/') ? home.substring(0, home.length - 1) : home;
    t = t == '~' ? h : '$h${t.substring(1)}';
  }
  final windows = RegExp(r'^[A-Za-z]:[\\/]').hasMatch(t);
  if (!t.startsWith('/') && !windows) return null;
  if (t.length > 1 && (t.endsWith('/') || t.endsWith(r'\')) && !RegExp(r'^[A-Za-z]:[\\/]$').hasMatch(t)) {
    t = t.substring(0, t.length - 1);
  }
  return t;
}

class AnotherFolderPage extends ConsumerStatefulWidget {
  const AnotherFolderPage({
    super.key,
    required this.computerId,
    required this.computerName,
    required this.onUse,
    required this.onCancel,
  });

  final String computerId;
  final String computerName;

  /// The chosen folder (absolute path).
  final ValueChanged<String> onUse;
  final VoidCallback onCancel;

  @override
  ConsumerState<AnotherFolderPage> createState() => _AnotherFolderPageState();
}

class _AnotherFolderPageState extends ConsumerState<AnotherFolderPage> {
  final _field = TextEditingController();

  /// Null until the first `list_dir` answer; false = typed path only.
  bool? _browser;
  String _path = '/';
  List<DirEntry>? _dirs;
  String? _error;
  int _gen = 0;

  /// False while initState runs (no setState before the first build).
  bool _ready = false;

  PhoneSessionsPort get _port => ref.read(phoneSessionsPortProvider);
  String? get _home => _port.home(widget.computerId);

  @override
  void initState() {
    super.initState();
    _field.addListener(() => setState(() {}));
    unawaited(_open(_home ?? '/', first: true));
    _ready = true;
  }

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  Future<void> _open(String path, {bool first = false}) async {
    final gen = ++_gen;
    void reset() {
      _error = null;
      _dirs = null;
    }

    _ready ? setState(reset) : reset();
    try {
      final list = await _port.listDir(widget.computerId, path);
      if (!mounted || gen != _gen) return;
      if (list == null) {
        // An older desktop: no browser, the typed path only.
        setState(() => _browser = false);
        return;
      }
      setState(() {
        _browser = true;
        _path = path;
        _dirs = [...list]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
        _field.text = path;
      });
    } on SessionsActionError catch (e) {
      if (!mounted || gen != _gen) return;
      setState(() {
        _browser ??= !first;
        _error = e.text;
        if (_browser == true) _dirs = const [];
      });
    } catch (e) {
      if (!mounted || gen != _gen) return;
      setState(() {
        _browser ??= false;
        _error = '$e';
      });
    }
  }

  void _go() {
    final abs = absoluteFolder(_field.text, home: _home);
    if (abs == null) {
      setState(() => _error = HomeTexts.fullPathNeeded);
      return;
    }
    if (_browser == true) {
      unawaited(_open(abs));
    } else {
      widget.onUse(abs);
    }
  }

  @override
  Widget build(BuildContext context) {
    final browsing = _browser == true;
    final typed = absoluteFolder(_field.text, home: _home);
    final String? target = browsing ? _path : typed;
    final useLabel = HomeTexts.useFolder(target == null ? '' : folderNameOf(target));

    final rows = <Widget>[];
    if (browsing) {
      if (_path != '/') {
        rows.add(PdRow(title: HomeTexts.up, icon: PdIcons.folder, onTap: () => unawaited(_open(parentPath(_path)))));
      }
      final dirs = _dirs;
      if (dirs == null) {
        rows.add(PdRow(title: HomeTexts.loading, titleColor: PdColors.muted));
      } else if (dirs.isEmpty && _error == null) {
        rows.add(PdRow(title: HomeTexts.noSubfolders, titleColor: PdColors.muted));
      } else {
        for (final d in dirs) {
          rows.add(PdRow(title: d.name, icon: PdIcons.folder, onTap: () => unawaited(_open(d.path))));
        }
      }
    } else if (_browser == null) {
      rows.add(PdRow(title: HomeTexts.loading, titleColor: PdColors.muted));
    }

    return PdSheet(
      title: HomeTexts.anotherFolderTitle,
      subtitle: widget.computerName.isEmpty ? null : widget.computerName,
      action: Mock.cancel,
      onAction: widget.onCancel,
      bottomPadding: phoneASheetBottom(context) + MediaQuery.viewInsetsOf(context).bottom,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(PdSpace.s24, PdSpace.s4, PdSpace.s24, PdSpace.s8),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              Expanded(
                child: ComputerTextField(
                  controller: _field,
                  label: HomeTexts.folderField,
                  hint: HomeTexts.folderHint,
                  mono: true,
                  keyboardType: TextInputType.url,
                  onSubmitted: (_) => _go(),
                ),
              ),
              if (browsing) ...[
                const SizedBox(width: PdSpace.s12),
                PdButton.text(HomeTexts.go, size: PdButtonSize.small, onPressed: _go),
              ],
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(PdSpace.s24, 0, PdSpace.s24, PdSpace.s8),
            child: Text(_error!, style: PdText.small.copyWith(color: PdColors.danger)),
          ),
        if (rows.isNotEmpty)
          Flexible(
            child: ConstrainedBox(
              constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * .45),
              child: SingleChildScrollView(
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: rows),
              ),
            ),
          ),
        PdFullButtons.primary(
          useLabel,
          onPressed: target == null || (browsing && _dirs == null) ? null : () => widget.onUse(target),
        ),
      ],
    );
  }
}
