// P3c · Resume a session (All)
// Owner: W2-B (phone home + new session). Reference: design/reference/06-P3c.png
// Route screen (/resume?folder=<root>&cid=<computer>, see lib/app/router.dart;
// a mock folder id in `folder` without `cid` for the gallery).
//
// Every earlier agent session in the folder (`ui_history`), grouped Today /
// Yesterday / This week / Earlier by last change (SESS-6). Each row: title,
// first message (the last prompt until S-D3 sends `f`), time · messages ·
// git branch (count and branch with S-D3). Tap = continue that session in
// place of this page; a session that is still open is marked "open" and
// opened, not duplicated. Search filters title and messages here; with S-D3
// `find` the computer searches whole transcripts. "Show older sessions"
// pages past 60 (S-D3 `before`).

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../app/icons.dart';
import '../../app/router.dart';
import '../../app/theme/tokens.dart';
import '../../data/mock/fixtures.dart';
import '../../features/sessions/ui/phone/home_models.dart';
import '../../features/sessions/ui/phone/home_port.dart';
import '../../features/sessions/ui/phone/home_texts.dart';
import '../../ui/chrome/chrome.dart';
import 'widgets/common.dart';

class P3cScreen extends ConsumerStatefulWidget {
  const P3cScreen({super.key, this.folderId = 'web-app', this.computerId, this.clock});

  /// The folder root (with [computerId]), or a mock folder id (gallery).
  final String folderId;

  /// The computer of the folder; null for a mock id or an old link (the
  /// folder is then looked up by root on every computer).
  final String? computerId;

  /// Time source for the groups and times (tests).
  final DateTime Function()? clock;

  @override
  ConsumerState<P3cScreen> createState() => _P3cScreenState();
}

class _P3cScreenState extends ConsumerState<P3cScreen> {
  final _search = TextEditingController();

  List<HistoryEntry>? _entries;
  bool _more = false;
  String? _error;
  int _gen = 0;

  /// Transcript search on the computer (S-D3 `find`): its answer for [_found].
  List<HistoryEntry>? _found;
  String? _foundFor;
  Timer? _debounce;

  /// The row being opened (resume in flight).
  String? _busy;
  String? _actionError;
  bool _loadingOlder = false;

  /// False while initState runs (no setState before the first build).
  bool _ready = false;

  DateTime _now() => widget.clock?.call() ?? DateTime.now();

  void _update(VoidCallback fn) => _ready ? setState(fn) : fn();

  @override
  void initState() {
    super.initState();
    _search.addListener(_onSearch);
    unawaited(_load());
    _ready = true;
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _search.dispose();
    super.dispose();
  }

  /// The folder this page shows (null when it cannot be found).
  HomeFolder? _folder() {
    final folders = ref.read(phoneHomeFoldersProvider);
    final cid = widget.computerId;
    final id = widget.folderId;
    if (cid != null) return folderFor(folders, FolderRef(cid, id), home: ref.read(phoneSessionsPortProvider).home(cid));
    // A mock folder id (gallery, old links).
    for (final f in Mock.folders) {
      if (f.id == id) {
        for (final h in folders) {
          if (h.computerId == f.computerId && h.root == f.path) return h;
        }
      }
    }
    // An old link with a root and no computer: the first computer with it.
    for (final h in folders) {
      if (h.root == id) return h;
    }
    return null;
  }

  Future<void> _load() async {
    final folder = _folder();
    final gen = ++_gen;
    if (folder == null) {
      _update(() => _entries = const []);
      return;
    }
    _update(() {
      _error = null;
      _entries = null;
    });
    try {
      final page = await ref.read(phoneSessionsPortProvider).history(folder);
      if (!mounted || gen != _gen) return;
      setState(() {
        _entries = page.entries;
        _more = page.more;
      });
    } on HistoryTimeout {
      if (mounted && gen == _gen) setState(() => _error = HomeTexts.historyTimeout);
    } on SessionsActionError catch (e) {
      if (mounted && gen == _gen) setState(() => _error = e.text);
    } catch (e) {
      if (mounted && gen == _gen) setState(() => _error = '$e');
    }
  }

  Future<void> _loadOlder() async {
    final folder = _folder();
    final list = _entries;
    if (folder == null || list == null || list.isEmpty || _loadingOlder) return;
    final before = list.last.modified;
    setState(() => _loadingOlder = true);
    try {
      final page = await ref.read(phoneSessionsPortProvider).history(folder, before: before);
      if (!mounted) return;
      final seen = {for (final e in list) e.id};
      setState(() {
        _entries = [
          ...list,
          for (final e in page.entries)
            if (!seen.contains(e.id)) e,
        ];
        _more = page.more && page.entries.isNotEmpty;
        _loadingOlder = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _loadingOlder = false;
        _actionError = e is HistoryTimeout ? HomeTexts.historyTimeout : (e is SessionsActionError ? e.text : '$e');
      });
    }
  }

  void _onSearch() {
    setState(() {});
    final folder = _folder();
    if (folder == null || !ref.read(phoneSessionsPortProvider).canSearchHistory(folder.computerId)) return;
    _debounce?.cancel();
    final q = _search.text.trim();
    if (q.isEmpty) {
      setState(() {
        _found = null;
        _foundFor = null;
      });
      return;
    }
    _debounce = Timer(const Duration(milliseconds: 300), () async {
      try {
        final page = await ref.read(phoneSessionsPortProvider).history(folder, find: q);
        if (!mounted || _search.text.trim() != q) return;
        setState(() {
          _found = page.entries;
          _foundFor = q;
        });
      } catch (_) {
        // The local filter stays.
      }
    });
  }

  Future<void> _open(HistoryEntry e) async {
    final folder = _folder();
    if (folder == null || _busy != null) return;
    final open = e.openId;
    if (open != null) {
      phoneAReplace(context, Routes.sessionOf(folder.computerId, open));
      return;
    }
    final port = ref.read(phoneSessionsPortProvider);
    setState(() {
      _busy = e.id;
      _actionError = null;
    });
    try {
      final ws = folder.open ? folder.ws! : await port.openFolder(folder.computerId, folder.root);
      final sid = await port.resume(folder.computerId, ws, e.id);
      if (!mounted) return;
      if (sid == null) {
        final name = ref.read(phoneHomeComputerProvider(folder.computerId))?.name ?? '';
        _failed(HomeTexts.notStarted(name));
        return;
      }
      port.rememberFolder(folder.computerId, folder.root);
      phoneAReplace(context, Routes.sessionOf(folder.computerId, sid));
    } on SessionsActionError catch (err) {
      _failed(err.text);
    } catch (err) {
      _failed('$err');
    }
  }

  void _failed(String text) {
    if (!mounted) return;
    setState(() {
      _busy = null;
      _actionError = text;
    });
  }

  @override
  Widget build(BuildContext context) {
    final pad = MediaQuery.paddingOf(context);
    ref.watch(phoneHomeFoldersProvider);
    final folder = _folder();
    final computer = folder == null ? null : ref.watch(phoneHomeComputerProvider(folder.computerId));
    final canWrite = computer != null && computer.canStart;
    final now = _now();

    final q = _search.text.trim();
    final source = (_found != null && _foundFor == q) ? _found! : (_entries ?? const <HistoryEntry>[]);
    final entries = [
      for (final e in source)
        if (_found != null && _foundFor == q ? true : historyMatches(e, q)) e,
    ];

    final list = <Widget>[];
    if (_error != null) {
      list.add(
        PdRow(
          title: _error!,
          titleColor: PdColors.muted,
          trailing: Text(HomeTexts.tryAgain, style: PdText.small.copyWith(color: PdColors.primary)),
          onTap: () => unawaited(_load()),
        ),
      );
    } else if (_entries == null) {
      list.add(_note(HomeTexts.loading));
    } else if (_entries!.isEmpty) {
      list.add(_note(HomeTexts.noHistory));
    } else if (entries.isEmpty) {
      list.add(_note(HomeTexts.noResults));
    }

    String? group;
    for (final e in entries) {
      final g = historyGroupOf(e, now);
      if (g != group) {
        group = g;
        list.add(
          PdSectionHeader(g, padding: const EdgeInsets.fromLTRB(18, PdSpace.s14, PdSpace.s6, PdSpace.s8)),
        );
      }
      final busy = _busy == e.id;
      list.add(
        PdRow(
          title: historyTitle(e),
          subtitles: [?historyQuote(e), historyDetail(e, now)],
          icon: PdIcons.chat,
          trailing: busy
              ? Text(HomeTexts.opening, style: PdText.small)
              : (e.open ? Text(Mock.resumeOpenTag, style: PdText.small.copyWith(color: PdColors.primary)) : null),
          // A still-open session can be looked at from a view-only device;
          // resuming a closed one is a write.
          onTap: (e.open || canWrite) && _busy == null ? () => unawaited(_open(e)) : null,
        ),
      );
    }
    if (_more && q.isEmpty) {
      list.add(
        PdRow(
          title: _loadingOlder ? HomeTexts.loading : HomeTexts.showOlder,
          titleColor: PdColors.primary,
          onTap: _loadingOlder ? null : () => unawaited(_loadOlder()),
        ),
      );
    }

    final subtitle = folder == null
        ? Mock.resumeSubtitle
        : '${computer?.name ?? ''} · ${folder.name}';

    return Material(
      color: PdColors.bg,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(height: pad.top),
          PdAppBar(
            title: Mock.resumeTitle,
            onBack: () => phoneABack(context),
            subtitle: [PdIcons.folder, subtitle],
          ),
          PdSearchField(placeholder: Mock.resumeSearch, controller: _search),
          // Above the list, not in it: seen however far it is scrolled.
          if (_actionError != null) Semantics(liveRegion: true, child: _note(_actionError!, danger: true)),
          Expanded(
            child: MediaQuery.removePadding(
              context: context,
              removeTop: true,
              child: ListView(
                padding: EdgeInsets.zero,
                children: list,
              ),
            ),
          ),
          SizedBox(height: pad.bottom),
        ],
      ),
    );
  }

  Widget _note(String text, {bool danger = false}) => Padding(
    padding: const EdgeInsets.fromLTRB(18, PdSpace.s14, 18, PdSpace.s8),
    child: Text(text, style: PdText.small.copyWith(color: danger ? PdColors.danger : null)),
  );
}
