// A Workflow tool card (Workflow.svelte / Agent.svelte, page.html `wfNode()`):
// the design's workflow row ("Workflow · dg-wave · 12 agents · 1h 2m"),
// open by default to
//   - what runs now ("Implement: editing list.ts"),
//   - the phases on one line ("Phase 2 of 7 · Implement · next: Local run",
//     tap for all of them),
//   - the latest agents (older ones on request); an agent opens to its
//     latest steps and, on request, every step it took (`ui_steps`),
//   - a summary line.
// Durations of what still runs tick on the phone.

import 'package:material_ui/material_ui.dart';

import '../../app/theme/tokens.dart';
import '../../data/sync/models.dart';
import 'blocks.dart';
import 'chat_scope.dart';
import 'css_box.dart';
import 'live_format.dart';
import 'markdown.dart';
import 'messages.dart';
import 'tool_card.dart' show ChatLiveColors;

int? _int(Object? v) => v is int ? v : (v is num ? v.round() : null);
String _s(Object? v) => v is String ? v : '';

TextStyle _t(double size, {FontWeight weight = FontWeight.w400, Color color = PdColors.muted}) =>
    MdStyle.chat.text(size: size, weight: weight, color: color).copyWith(height: 1.4);

String _count(int n, String what) => '$n $what${n == 1 ? '' : 's'}';

/// The state dot of a workflow, phase or agent (`run` / `ok` / `err` / none).
class WorkflowDot extends StatelessWidget {
  const WorkflowDot(this.state, {super.key});

  final String state;

  @override
  Widget build(BuildContext context) {
    final color = switch (state) {
      'run' => PdColors.primary,
      'ok' => PdColors.ok,
      'err' => PdColors.danger,
      _ => null,
    };
    return Container(
      width: PdSize.dot,
      height: PdSize.dot,
      decoration: BoxDecoration(
        color: color,
        shape: BoxShape.circle,
        border: color == null ? Border.all(color: PdColors.faint, width: 1.5) : null,
      ),
    );
  }
}

class _Link extends StatelessWidget {
  const _Link(this.label, {required this.onTap, this.padding = const EdgeInsets.fromLTRB(28, 8, 10, 8)});

  final String label;
  final VoidCallback onTap;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    child: Padding(
      padding: padding,
      child: Text(label, style: _t(PdFontSize.s13, color: PdColors.primary)),
    ),
  );
}

const _line = BorderSide(color: PdColors.border);

class WorkflowCard extends StatefulWidget {
  const WorkflowCard({super.key, required this.row, required this.rowKey});

  /// The tool row (`n:"Workflow"`, `wf:{…}`).
  final Json row;
  final String rowKey;

  ChatBlock block() => ChatBlock(this, top: ToolRow.margin, bottom: ToolRow.margin);

  @override
  State<WorkflowCard> createState() => _WorkflowCardState();
}

class _WorkflowCardState extends State<WorkflowCard> {
  ChatUiState? _ui;
  ChatUiState? _own;

  ChatUiState get ui => _ui!;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final u = ChatScope.maybeOf(context) ?? (_own ??= ChatUiState());
    if (u != _ui) {
      _ui?.removeListener(_changed);
      _ui = u..addListener(_changed);
    }
  }

  void _changed() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _ui?.removeListener(_changed);
    _own?.dispose();
    super.dispose();
  }

  Json get _wf => (widget.row['wf'] as Map).cast<String, dynamic>();
  String get _id => _s(widget.row['id']);

  @override
  Widget build(BuildContext context) {
    final running = _wf['st'] == 'running';
    final card = running
        ? ValueListenableBuilder<DateTime>(valueListenable: ui.ticks, builder: (context, now, _) => _card(now))
        : _card(ui.clock.now());
    return card;
  }

  Widget _card(DateTime now) {
    final w = _wf;
    final key = widget.rowKey;
    final st = _s(w['st']);
    final running = st == 'running';
    final ph = <(String, String)>[
      if (w['ph'] is List)
        for (final p in w['ph'] as List)
          if (p is List && p.length >= 2) ('${p[0]}', '${p[1]}'),
    ];
    final ag = <Json>[
      if (w['ag'] is List)
        for (final a in w['ag'] as List)
          if (a is Map) a.cast<String, dynamic>(),
    ];
    final more = _int(w['more']) ?? 0;
    final open = ui.isOpen(key, true);
    final live = [for (final a in ag) if (a['s'] == 'run') a];

    // Header note: "12 agents · 1h 2m · 240k tokens".
    final start = running ? ui.started('w:$_id', _int(w['el'])) : null;
    final note = [
      if (ag.length + more > 0) _count(ag.length + more, 'agent'),
      ?_dur(start, _int(w['ms']), now),
      if ((_int(w['tk']) ?? 0) > 0) '${fmtTok(_int(w['tk'])!)} tokens',
    ].join(' · ');
    final detail = [_s(w['nm']), _s(w['tid'])].where((s) => s.isNotEmpty).join(' · ');

    final nameStyle = MdStyle.chat.text(size: PdFontSize.s13, weight: FontWeight.w600);
    final header = Semantics(
      button: true,
      expanded: open,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () => ui.flip(key, open),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          child: Row(
            children: [
              WorkflowDot(running ? 'run' : st == 'failed' ? 'err' : st == 'completed' ? 'ok' : ''),
              const SizedBox(width: 8),
              CssText.wrap(MdStyle.chat.text(size: PdFontSize.s13), Text('Workflow', style: nameStyle)),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  detail.isEmpty ? 'starting…' : detail,
                  maxLines: 1,
                  softWrap: false,
                  overflow: TextOverflow.ellipsis,
                  style: MdStyle.chat.mono(size: PdFontSize.s12, height: PdLineHeight.chat, color: PdColors.muted),
                ),
              ),
              if (note.isNotEmpty) ...[
                const SizedBox(width: 8),
                Text(note, maxLines: 1, softWrap: false, style: _t(PdFontSize.s12)),
              ],
              const SizedBox(width: 6),
              Icon(open ? Icons.expand_more : Icons.chevron_right, size: 16, color: PdColors.faint),
            ],
          ),
        ),
      ),
    );

    final parts = <Widget>[header];
    if (open) {
      // What runs now: the newest step of the newest running agent that has one.
      var doing = '';
      if (running) {
        for (var i = live.length - 1; i >= 0 && doing.isEmpty; i--) {
          final s = live[i]['st'];
          if (s is List && s.isNotEmpty) doing = '${live[i]['l']}: ${s.last}';
        }
      }
      if (doing.isNotEmpty) parts.add(_section(_doing(doing)));
      if (ph.isNotEmpty) parts.add(_section(_phases(ph, _int(w['cur']) ?? -1, _s(w['nx']))));
      if (ag.isNotEmpty) {
        parts.add(_section(_agents(ag, more, running, live.length, now)));
      } else if (running) {
        parts.add(_section(_doing('Starting agents…')));
      }
      parts.add(_section(_summary(w, ag, st, running, now)));
    }
    return Container(
      key: ValueKey('wf-$_id'),
      decoration: BoxDecoration(
        color: PdColors.elev,
        border: Border.all(color: st == 'failed' ? ChatLiveColors.errBorder : PdColors.border),
        borderRadius: BorderRadius.circular(PdRadius.r10),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: parts),
    );
  }

  static String? _dur(DateTime? start, int? ms, DateTime now) {
    final s = timedText('', start, ms, now);
    return s.isEmpty ? null : s;
  }

  Widget _section(Widget child) =>
      DecoratedBox(decoration: const BoxDecoration(border: Border(top: _line)), child: child);

  Widget _doing(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(28, 7, 10, 7),
    child: Text(text, maxLines: 1, overflow: TextOverflow.ellipsis, style: _t(PdFontSize.s12_5)),
  );

  Widget _phases(List<(String, String)> ph, int cur, String next) {
    final key = 'ph:${widget.rowKey}';
    final open = ui.isOpen(key, false);
    final now = cur >= 0 && cur < ph.length ? ph[cur] : null;
    final ring = now == null
        ? ''
        : now.$2 == 'now'
        ? 'run'
        : now.$2 == 'failed'
        ? 'err'
        : 'ok';
    final head = cur >= 0 ? 'Phase ${cur + 1} of ${ph.length}' : _count(ph.length, 'phase');
    final tail = '${now != null ? ' · ${now.$1}' : ''}${next.isNotEmpty ? ' · next: $next' : ''}';
    String mark(String s) => switch (s) {
      'done' => '✓ ',
      'now' => '● ',
      'failed' => '✕ ',
      'stopped' => '■ ',
      _ => '',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: () => ui.flip(key, open),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: Row(
              children: [
                WorkflowDot(ring),
                const SizedBox(width: 8),
                Expanded(
                  child: Text.rich(
                    TextSpan(
                      children: [
                        TextSpan(text: head, style: _t(PdFontSize.s13, weight: FontWeight.w700, color: PdColors.text)),
                        TextSpan(text: tail),
                      ],
                    ),
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: _t(PdFontSize.s13),
                  ),
                ),
                const SizedBox(width: 8),
                AnimatedRotation(
                  turns: open ? 0.25 : 0,
                  duration: const Duration(milliseconds: 120),
                  child: const Icon(Icons.chevron_right, size: 15, color: PdColors.faint),
                ),
              ],
            ),
          ),
        ),
        if (open)
          Padding(
            padding: const EdgeInsets.fromLTRB(26, 0, 10, 4),
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 4,
              runSpacing: 5,
              children: [
                for (var i = 0; i < ph.length; i++) ...[
                  if (i > 0) Text('→', style: _t(PdFontSize.s12, color: PdColors.faint)),
                  _PhaseChip('${mark(ph[i].$2)}${ph[i].$1}', ph[i].$2),
                ],
              ],
            ),
          ),
      ],
    );
  }

  Widget _agents(List<Json> ag, int more, bool running, int liveCount, DateTime now) {
    final ek = 'ea:${widget.rowKey}';
    final every = ui.isOpen(ek, false) || ag.length <= 4;
    final shown = every ? ag : ag.sublist(ag.length - 3);
    final hidden = ag.length - shown.length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (hidden > 0)
          _Link('Show $hidden earlier agent${hidden == 1 ? '' : 's'}', onTap: () => ui.flip(ek, false))
        else if (every && more > 0)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            child: Text('$more older agent${more == 1 ? '' : 's'} not shown', style: _t(PdFontSize.s12, color: PdColors.faint)),
          ),
        for (var i = 0; i < shown.length; i++) ...[
          if (i > 0) const Divider(height: 1, thickness: 1, color: PdColors.highest),
          AgentRow(
            ui: ui,
            tool: _id,
            cardKey: widget.rowKey,
            agent: shown[i],
            openByDefault: running && shown[i]['s'] == 'run' && liveCount <= 2,
            now: now,
          ),
        ],
      ],
    );
  }

  Widget _summary(Json w, List<Json> ag, String st, bool running, DateTime now) {
    var run = 0, done = 0, bad = 0;
    for (final a in ag) {
      if (a['s'] == 'run') {
        run++;
      } else if (a['s'] == 'err') {
        bad++;
      } else {
        done++;
      }
    }
    final word = running
        ? 'Started in the background'
        : st == 'completed'
        ? 'Completed'
        : st == 'unknown'
        ? 'Not finished in this session'
        : st.isEmpty
        ? ''
        : st[0].toUpperCase() + st.substring(1);
    final bits = [
      if (word.isNotEmpty) word,
      if (run > 0) '$run running',
      if (done > 0) '$done done',
      if (bad > 0) '$bad failed',
      if ((_int(w['tu']) ?? 0) > 0) '${w['tu']} tool uses',
      if ((_int(w['tk']) ?? 0) > 0) '${fmtTok(_int(w['tk'])!)} tokens',
    ];
    final start = running ? ui.started('w:$_id', _int(w['el'])) : null;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      child: Text(timedText(bits.join(' · '), start, _int(w['ms']), now), style: _t(PdFontSize.s12, color: PdColors.faint)),
    );
  }
}

class _PhaseChip extends StatelessWidget {
  const _PhaseChip(this.label, this.state);

  final String label;
  final String state;

  @override
  Widget build(BuildContext context) {
    final (fg, border, bg) = switch (state) {
      'done' => (PdColors.muted, PdColors.border, null),
      'now' => (PdColors.primary, PdColors.primary, ChatLiveColors.nowBg),
      'failed' => (ChatLiveColors.bad, ChatLiveColors.errBorder, null),
      'stopped' => (PdColors.muted, PdColors.border, null),
      _ => (PdColors.faint, PdColors.border, null),
    };
    final chip = Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 2),
      decoration: BoxDecoration(
        color: bg,
        border: Border.all(color: border),
        borderRadius: BorderRadius.circular(11),
      ),
      child: Text(
        label,
        style: _t(PdFontSize.s12, color: fg).copyWith(
          decoration: state == 'skipped' ? TextDecoration.lineThrough : null,
          decorationColor: fg,
        ),
      ),
    );
    return state == 'skipped' ? Opacity(opacity: .7, child: chip) : chip;
  }
}

/// One agent of a workflow: its label, type and numbers; open, its latest
/// steps and, on request, every step it took.
class AgentRow extends StatefulWidget {
  const AgentRow({
    super.key,
    required this.ui,
    required this.tool,
    required this.cardKey,
    required this.agent,
    required this.openByDefault,
    required this.now,
  });

  final ChatUiState ui;

  /// The workflow tool's id (`ui_steps` `tool`).
  final String tool;
  final String cardKey;
  final Json agent;
  final bool openByDefault;
  final DateTime now;

  @override
  State<AgentRow> createState() => _AgentRowState();
}

class _AgentRowState extends State<AgentRow> {
  ChatUiState get ui => widget.ui;

  Json get a => widget.agent;
  String get _aid => _s(a['aid']);
  String get _ak => 'ag:${widget.cardKey}:${_aid.isNotEmpty ? _aid : _s(a['l'])}';
  String get _sk => '${widget.tool}:$_aid';
  String get _lk => 'all:$_sk';

  List<String> get _st => [
    if (a['st'] is List)
      for (final s in a['st'] as List) '$s',
  ];

  bool get _canAll {
    final tc = _int(a['tc']) ?? 0;
    return _aid.isNotEmpty && (tc > _st.length || _st.isEmpty);
  }

  void _ask(ChatStepsScope? scope, {bool again = false}) {
    final load = ui.onLoadSteps;
    if (load == null) return;
    final got = scope?.steps[_sk];
    final tc = _int(a['tc']);
    if (!again && got != null && !(a['s'] == 'run' && got.tc != tc)) return;
    load(widget.tool, _aid, tc: tc, again: again);
  }

  void _toggleAll(bool showing) {
    if (!showing && !ui.isOnline()) {
      ui.showFlash('Not connected to Playdown');
      return;
    }
    ui.flip(_lk, showing);
    if (!showing) _ask(ChatStepsScope.of(context), again: true);
  }

  @override
  Widget build(BuildContext context) {
    final scope = ChatStepsScope.of(context);
    final open = ui.isOpen(_ak, widget.openByDefault);
    final showing = ui.isOpen(_lk, false);
    final running = a['s'] == 'run';
    final bad = a['s'] == 'err';
    final tc = _int(a['tc']) ?? 0;
    final tk = _int(a['tk']) ?? 0;
    final nums = [
      if (tc > 0) '$tc tool${tc == 1 ? '' : 's'}',
      if (tk > 0) '${fmtTok(tk)} tok',
    ].join(' · ');
    final start = running ? ui.started('a:${widget.tool}:${_aid.isNotEmpty ? _aid : _s(a['l'])}', _int(a['el'])) : null;
    final ln = _s(a['ln']);
    final ty = _s(a['ty']);
    final st = _st;

    // An open list asks (again) while it has no steps, or the agent moved on.
    if (open && showing && _canAll) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _ask(scope);
      });
    }

    final head = GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () => ui.flip(_ak, open),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 5),
              child: WorkflowDot(running ? 'run' : bad ? 'err' : 'ok'),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    spacing: 6,
                    children: [
                      Text(_s(a['l']), style: _t(PdFontSize.s13_5, weight: FontWeight.w600, color: PdColors.text)),
                      if (ty.isNotEmpty)
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 4),
                          decoration: BoxDecoration(
                            border: Border.all(color: PdColors.border),
                            borderRadius: BorderRadius.circular(PdRadius.r4),
                          ),
                          child: Text(ty, style: MdStyle.chat.mono(size: PdFontSize.s11, color: PdColors.muted)),
                        ),
                    ],
                  ),
                  if (!open && ln.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 1),
                      child: Text(
                        ln,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: _t(PdFontSize.s12_5, color: bad ? ChatLiveColors.bad : PdColors.muted),
                      ),
                    ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: Text(timedText(nums, start, _int(a['ms']), widget.now), style: _t(PdFontSize.s11_5, color: PdColors.faint)),
            ),
          ],
        ),
      ),
    );
    if (!open) return head;

    final body = <Widget>[
      if (!running && ln.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(bottom: 3),
          child: Text(ln, style: _t(PdFontSize.s12_5, color: bad ? ChatLiveColors.bad : PdColors.muted)),
        ),
      if (st.isNotEmpty)
        for (var i = 0; i < st.length; i++) _Step(st[i], now: i == st.length - 1 && running)
      else if (running)
        const _Step('Starting…'),
      if (_canAll) ...[
        _Link(
          showing ? 'Hide steps' : 'Show all ${tc > 0 ? '$tc ' : ''}steps',
          onTap: () => _toggleAll(showing),
          padding: const EdgeInsets.symmetric(vertical: 5),
        ),
        if (showing) ..._allSteps(scope),
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        head,
        Padding(
          padding: const EdgeInsets.fromLTRB(28, 0, 10, 9),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: body),
        ),
      ],
    );
  }

  List<Widget> _allSteps(ChatStepsScope? scope) {
    final all = scope?.steps[_sk];
    final List<Widget> items;
    var first = 1;
    if (all != null) {
      first = all.count - all.steps.length + 1;
      if (first < 1) first = 1;
      items = all.steps.isEmpty
          ? [_numbered(null, 'No steps recorded.')]
          : [for (var i = 0; i < all.steps.length; i++) _numbered(first + i, all.steps[i])];
    } else {
      final ask = scope?.asks[_sk];
      final text = ask != null && ask.failed && !ui.isOnline()
          ? 'Could not load the steps.'
          : ask != null && ask.failed
          ? 'Could not load the steps. Close the list and open it again.'
          : 'Loading…';
      items = [_numbered(null, text)];
    }
    return [
      Container(
        key: ValueKey('steps-$_sk'),
        margin: const EdgeInsets.only(top: 2),
        constraints: const BoxConstraints(maxHeight: 190),
        decoration: BoxDecoration(
          color: ChatLiveColors.codeBg,
          border: Border.all(color: PdColors.border),
          borderRadius: BorderRadius.circular(7),
        ),
        clipBehavior: Clip.antiAlias,
        child: _StepList(items: items),
      ),
      if (all != null && all.leftOut > 0)
        Padding(
          padding: const EdgeInsets.only(top: 3),
          child: Text('The oldest ${all.leftOut} steps are left out.', style: _t(PdFontSize.s12_5)),
        ),
    ];
  }

  Widget _numbered(int? n, String text) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 1),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 26,
          child: n == null ? null : Text('$n.', textAlign: TextAlign.right, style: _t(PdFontSize.s12)),
        ),
        const SizedBox(width: 6),
        Expanded(child: Text(text, style: _t(PdFontSize.s12))),
      ],
    ),
  );
}

/// The full step list: opens at the newest step (the bottom).
class _StepList extends StatefulWidget {
  const _StepList({required this.items});

  final List<Widget> items;

  @override
  State<_StepList> createState() => _StepListState();
}

class _StepListState extends State<_StepList> {
  final _scroll = ScrollController();
  bool _atBottom = true;

  void _toBottom() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _scroll.hasClients && _atBottom) _scroll.jumpTo(_scroll.position.maxScrollExtent);
    });
  }

  @override
  void initState() {
    super.initState();
    _toBottom();
  }

  @override
  void didUpdateWidget(_StepList old) {
    super.didUpdateWidget(old);
    _toBottom();
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => NotificationListener<ScrollUpdateNotification>(
    onNotification: (n) {
      _atBottom = n.metrics.maxScrollExtent - n.metrics.pixels < 8;
      return false;
    },
    child: SingleChildScrollView(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(4, 5, 8, 5),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: widget.items),
    ),
  );
}

class _Step extends StatelessWidget {
  const _Step(this.text, {this.now = false});

  final String text;
  final bool now;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(left: 2, top: 7, right: 6),
          child: Container(
            width: 4,
            height: 4,
            decoration: BoxDecoration(color: now ? PdColors.primary : PdColors.faint, shape: BoxShape.circle),
          ),
        ),
        Expanded(child: Text(text, style: _t(PdFontSize.s12_5, color: now ? PdColors.text : PdColors.muted))),
      ],
    ),
  );
}
