// The cubits of the meters (MET-1…3). Screens read the view models
// below; each cubit holds its lease on the computer's [ComputerMeters]
// while it is watched (temporary), so readings run only while a screen
// shows them.
//
//   ComputerSysCubit(cid)           CPU / RAM rings (P7b, P5b card, T4, cards)
//   ComputerProcessesCubit(cid)     top processes + sort (P7b, T4)
//   ComputerLimitsCubit(cid)        Claude limits + Codex line (P5b, P7b, T4)
//   SessionMeterViewCubit(key)         "This session" (P5b, T4)
//   MeteredComputerViewsCubit       ComputerViewsCubit + CPU / RAM (P6, T5)
//   ComputerMeters(cid)             the engine, for actions (kill, sort,
//                                   login): see meter_actions.dart
//
// Live or mock: while the computers are not wired ([MetersLive]
// false: goldens, the gallery, widget tests of other groups) every view
// model comes from the design's fixtures (Mock.*), so the screens draw the
// mockup. Golden tests may also stub any cubit here.
//
// Owner: W5-A (meters).

import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener, AppLifecycleState, WidgetsBinding;

import '../../../app/di/di.dart';
import '../../../data/mock/fixtures.dart';
import '../../../data/models.dart' show Computer, ProcessUsage, SessionMeters, ClaudeLimits;
import '../../../data/offline/offline_store.dart';
import '../../../data/sync/chat_sync.dart' show ChatRef;
import '../../../data/sync/clock.dart';
import '../../../data/sync/models.dart' show Json;
import '../../../ui/chat/chat_cubits.dart';
import '../../computers/ui/computer_view.dart';
import '../../computers/ui/cubits.dart';
import '../../computers/ui/wiring.dart' show ComputerLinks;
import '../../computers/ui/wiring.dart';
import '../../prefs/prefs_store.dart';
import '../../sessions/data/cubits.dart';
import '../../sessions/data/models.dart' show LiveSession, SessionKey, WorkflowProgress;
import '../meter_texts.dart';
import 'meter_engine.dart';
import 'meter_format.dart';
import 'meter_format.dart' as fmt show agentsLine;
import 'meter_wire.dart';

// ------------------------------------------------------------------ seams

/// True when the meters read live computers (the computers store is wired).
class MetersLive extends Held<bool> {
  const MetersLive(super.it);
}

/// [MeterPort] over the app's links (the computers UI's [ComputerLinks]).
class MetersLinkPort implements MeterPort {
  MetersLinkPort(this.links);

  final ComputerLinks links;

  @override
  bool online(String computer) => links.status(computer).online;

  @override
  Stream<bool> onlineChanges(String computer) => links.changes(computer).map((s) => s.online).distinct();

  @override
  Future<Object?> rpc(
    String computer,
    String cmd,
    Map<String, Object?> args, {
    Duration timeout = const Duration(seconds: 30),
  }) => links.rpc(computer, cmd, args, timeout: timeout);

  @override
  bool playdownClosed(String computer) => links.status(computer).playdownClosed;

  @override
  Stream<bool> playdownClosedChanges(String computer) =>
      links.changes(computer).map((s) => s.playdownClosed).distinct();

  @override
  List<String> terminalIds(String computer) => [
    for (final r in links.status(computer).sessions)
      if (r['kind'] != 'claude-ui' && r['id'] is String && (r['id'] as String).isNotEmpty) r['id'] as String,
  ];
}

/// The app is in front (readings pause in the background).
class MeterVisible extends Held<ValueListenable<bool>> {
  const MeterVisible(super.it);
}

/// Preferences of the meters (PrefsStore keys `meters.*`).
abstract final class MeterPrefs {
  /// The "CPU ▾" picker: 'cpu' or 'mem' (desktop `settings.procsBy`).
  static final procsBy = PrefKeys.text('meters.procsBy', fallback: 'cpu');
}

// ----------------------------------------------------------------- leases

enum MeterLeaseKind { sys, glance, procs, agents }

/// Holds a lease of one kind on a computer's engine while watched; its value
/// changes every time the engine has news.
class MeterLeaseCubit extends AppCubit<int> {
  MeterLeaseCubit(Deps deps, this.arg) : super(0) {
    final m = deps.read<ComputerMeters>(arg.$1);
    final releases = switch (arg.$2) {
      MeterLeaseKind.sys => [m.acquireSys()],
      MeterLeaseKind.glance => [m.acquireGlance()],
      // The process bars need the core count and the RAM size.
      MeterLeaseKind.procs => [m.acquireProcs(), m.acquireSys()],
      MeterLeaseKind.agents => [m.acquireAgents()],
    };
    void changed() => emit(state + 1);
    m.addListener(changed);
    onClose(() {
      m.removeListener(changed);
      for (final r in releases) {
        r();
      }
    });
  }

  final (String, MeterLeaseKind) arg;
}

// ------------------------------------------------------------ view models

Computer? _mockComputer(String id) {
  for (final c in Mock.computers) {
    if (c.id == id) return c;
  }
  return null;
}

/// CPU / RAM of one computer as the rings and cards draw them.
@immutable
class SysView {
  const SysView({
    required this.online,
    this.cpu,
    this.ram,
    this.cores = '',
    this.ramUsed = '',
    this.cpuWord = '',
    this.ramWord = '',
    this.supported = true,
    this.playdownClosed = false,
    this.fetching = false,
    this.at,
  });

  factory SysView.of(ComputerMeters m) {
    final s = m.sys;
    // Playdown closed: no number (the last one would freeze), a note instead.
    if (m.playdownClosed) return SysView(online: true, supported: m.sysSupported, playdownClosed: true);
    if (!m.online) return _view(m.last.sys, online: false, at: m.last.at);
    // Those of before until the first reading is here.
    if (s == null && m.waiting && m.last.sys != null) return _view(m.last.sys, online: true, fetching: true);
    if (s == null) return SysView(online: true, supported: m.sysSupported);
    return _view(s, online: true, supported: m.sysSupported);
  }

  static SysView _view(SysSample? s, {required bool online, bool supported = true, bool fetching = false, DateTime? at}) {
    if (s == null) return SysView(online: online, supported: supported);
    final cpu = s.cpuBusy == null ? null : sharePercent(s.cpuBusy!);
    final share = s.memShare;
    final ram = share == null ? null : sharePercent(share);
    return SysView(
      online: online,
      at: at,
      cpu: cpu,
      ram: ram,
      cores: coresLine(s.cores),
      ramUsed: ramLine(s.memUsed, s.memTotal),
      cpuWord: cpu == null ? '' : levelWord(cpu),
      ramWord: ram == null ? '' : levelWord(ram),
      supported: supported,
      fetching: fetching,
    );
  }

  /// The design's numbers for a fixture computer (P7b 23 % / 78 %).
  factory SysView.fromMock(Computer? c) => c == null || !c.online
      ? const SysView(online: false)
      : SysView(
          online: true,
          cpu: c.cpu,
          ram: c.ram,
          cores: c.cores ?? '',
          ramUsed: c.ramUsed ?? '',
          cpuWord: c.cpuState ?? '',
          ramWord: c.ramState ?? '',
        );

  final bool online;

  /// 0..100; null until known (the first CPU reading is null).
  final int? cpu;
  final int? ram;

  /// "10 cores".
  final String cores;

  /// "25.0 / 32 GiB".
  final String ramUsed;

  /// "Normal" / "Busy" / "High".
  final String cpuWord;
  final String ramWord;

  /// False when the computer refuses `sys_sample` to this device.
  final bool supported;

  /// Connected, but Playdown is not running there (no reading, W5V-1).
  final bool playdownClosed;

  /// Readings of before, while the first new one is on its way.
  final bool fetching;

  /// Offline: when these last readings were taken.
  final DateTime? at;

  /// Offline with nothing kept: no rings.
  bool get nothing => !online && cpu == null && ram == null;

  /// Both rings have a number.
  bool get known => cpu != null && ram != null;

  @override
  bool operator ==(Object other) =>
      other is SysView &&
      other.online == online &&
      other.cpu == cpu &&
      other.ram == ram &&
      other.cores == cores &&
      other.ramUsed == ramUsed &&
      other.cpuWord == cpuWord &&
      other.ramWord == ramWord &&
      other.supported == supported &&
      other.playdownClosed == playdownClosed &&
      other.fetching == fetching &&
      other.at == at;

  @override
  int get hashCode => Object.hash(online, cpu, ram, cores, ramUsed, cpuWord, ramWord, supported, playdownClosed, fetching, at);
}

/// One row of the top processes.
@immutable
class ProcView {
  const ProcView({required this.key, required this.name, this.percent, this.row});

  factory ProcView.fromMock(ProcessUsage p) => ProcView(key: p.name, name: p.name, percent: p.percent);

  final String key;

  /// "node · pnpm dev".
  final String name;

  /// 0..100 (bar and value); null on the first reading.
  final int? percent;

  /// The process (live only): what a stop needs.
  final ProcRow? row;

  /// A stop may be offered (live, and not Playdown itself).
  bool get stoppable => row != null && !row!.own;
}

/// The top processes card.
@immutable
class ProcessesView {
  const ProcessesView({
    required this.online,
    this.supported = true,
    this.loading = false,
    this.by = 'cpu',
    this.rows = const [],
    this.error,
    this.playdownClosed = false,
  });

  factory ProcessesView.of(ComputerMeters m) {
    final p = m.procs;
    if (!m.online) {
      // The last ones, without what a stop needs.
      final was = m.last.procs;
      return ProcessesView(
        online: false,
        by: m.procsBy,
        supported: was?.supported ?? true,
        rows: [
          for (final r in was?.rows ?? const <ProcRow>[])
            ProcView(key: r.key, name: r.label, percent: processPercent(r, m.procsBy, m.last.sys)),
        ],
      );
    }
    if (m.playdownClosed) return ProcessesView(online: true, by: m.procsBy, playdownClosed: true);
    final before = p == null && m.procsError == null ? m.last.procs : null;
    if (before != null && before.rows.isNotEmpty) {
      // Those of before until the first answer is here.
      return ProcessesView(
        online: true,
        by: m.procsBy,
        rows: [
          for (final r in sortProcs(before.rows, m.procsBy))
            ProcView(key: r.key, name: r.label, percent: processPercent(r, m.procsBy, m.sys ?? m.last.sys)),
        ],
      );
    }
    if (p == null) return ProcessesView(online: true, loading: true, by: m.procsBy, error: m.procsError);
    return ProcessesView(
      online: true,
      supported: p.supported,
      by: m.procsBy,
      rows: [
        for (final r in p.rows)
          ProcView(key: r.key, name: r.label, percent: processPercent(r, m.procsBy, m.sys), row: r),
      ],
      error: m.procsError,
    );
  }

  factory ProcessesView.fromMock() =>
      ProcessesView(online: true, rows: [for (final p in Mock.processes) ProcView.fromMock(p)]);

  final bool online;

  /// False off macOS ("macOS only for now.").
  final bool supported;

  /// No answer yet ("Reading…").
  final bool loading;

  /// 'cpu' or 'mem'.
  final String by;
  final List<ProcView> rows;

  /// The last read failed with this text (rows kept from before).
  final String? error;

  /// Connected, but Playdown is not running there (no rows, W5V-1).
  final bool playdownClosed;
}

/// One limit window line + bar.
@immutable
class LimitLine {
  const LimitLine({required this.percent, this.resetsAt, this.fixedResets});

  factory LimitLine.of(LimitWindow w) => LimitLine(percent: w.percent, resetsAt: w.resetsAt);

  /// 0..100.
  final int percent;
  final DateTime? resetsAt;

  /// Mock only: the fixture's "resets in 2h 10m".
  final String? fixedResets;

  /// "resets in 2h 10m" at [now]; null without a reset time.
  String? resets(DateTime now) => fixedResets ?? resetsIn(resetsAt, now);
}

/// The Codex line under Claude's limits (S-D11).
@immutable
class CodexView {
  const CodexView({required this.loggedIn, this.fiveHour, this.weekly, this.prefix});

  /// False: "Codex · not logged in · Log in".
  final bool loggedIn;
  final LimitLine? fiveHour;
  final LimitLine? weekly;

  /// Mock only: the fixture's "Codex · not logged in · ".
  final String? prefix;

  /// The text before the "Log in" action (not logged in), or the whole line.
  String get text {
    if (prefix != null) return prefix!;
    if (!loggedIn) return '${MeterTexts.codex} · ${MeterTexts.notLoggedIn} · ';
    final parts = [
      MeterTexts.codex,
      if (fiveHour != null) '${Mock.fiveHourLabel} ${fiveHour!.percent}%',
      if (weekly != null) '${Mock.weeklyLabel.toLowerCase()} ${weekly!.percent}%',
    ];
    return parts.join(' · ');
  }
}

/// Claude's limits card.
@immutable
class LimitsView {
  const LimitsView({this.fiveHour, this.weekly, this.codex, this.note, this.loginSupported = true});

  factory LimitsView.of(ComputerMeters m) {
    final l = m.online ? m.limits : m.last.limits;
    LimitLine? five, week;
    if (l != null && l.hasClaude) {
      five = l.claudeFiveHour == null ? null : LimitLine.of(l.claudeFiveHour!);
      week = l.claudeSevenDay == null ? null : LimitLine.of(l.claudeSevenDay!);
    } else {
      final t = m.claudeFromTerminals;
      five = t?.fiveHour == null ? null : LimitLine.of(t!.fiveHour!);
      week = t?.sevenDay == null ? null : LimitLine.of(t!.sevenDay!);
    }
    final cx = l?.codex;
    final codex = cx == null || cx.loggedIn == null
        ? null
        : CodexView(
            loggedIn: cx.loggedIn!,
            fiveHour: cx.fiveHour == null ? null : LimitLine.of(cx.fiveHour!),
            weekly: cx.sevenDay == null ? null : LimitLine.of(cx.sevenDay!),
          );
    final note = five != null || week != null
        ? null
        : !m.online
        ? MeterTexts.nothingKept
        : m.claudeConnected == false
        ? MeterTexts.limitsNotConnected
        : MeterTexts.limitsWaiting;
    return LimitsView(fiveHour: five, weekly: week, codex: codex, note: note, loginSupported: m.online && m.loginSupported);
  }

  factory LimitsView.fromMock([ClaudeLimits l = Mock.claudeLimits]) => LimitsView(
    fiveHour: LimitLine(percent: l.fiveHour, fixedResets: l.fiveHourResets),
    weekly: LimitLine(percent: l.weekly),
    codex: l.codexLine == null ? null : CodexView(loggedIn: false, prefix: l.codexLine),
  );

  final LimitLine? fiveHour;
  final LimitLine? weekly;

  /// Null hides the Codex line (no S-D11, or Codex not tracked).
  final CodexView? codex;

  /// Shown instead of the bars when there is no reading.
  final String? note;

  /// The computer can start a login (S-D12); false → "log in on the
  /// computer".
  final bool loginSupported;
}

/// "This session" (P5b card, T4 card).
@immutable
class SessionMeterView {
  const SessionMeterView({
    this.listed = true,
    this.tokens = meterNa,
    this.cost = meterNa,
    this.startedAt,
    this.fixedRunning,
    this.contextPercent,
    this.agentsLine,
  });

  /// The chat's `meta`: `tok` (current context), `cost`, `ctx` / `t0`
  /// (S-D10, when present), `wfs` / `bg` agents; without `t0` the running
  /// workflow's time stands in (FEATURE_MAP MET-2 default).
  factory SessionMeterView.chat(Json? meta, {WorkflowProgress? workflow, DateTime? now}) {
    final tok = meta?['tok'];
    final cost = meta?['cost'];
    final ctx = meta?['ctx'];
    int? context;
    if (tok is num && ctx is num && ctx > 0) context = sharePercent(tok / ctx);
    var started = epochTime(meta?['t0']);
    if (started == null && workflow != null) {
      started = (workflow.asOf ?? now ?? DateTime.now()).subtract(workflow.elapsed);
    }
    return SessionMeterView(
      tokens: tok is num ? formatTokens(tok) : meterNa,
      cost: cost is num ? formatCost(cost) : meterNa,
      startedAt: started,
      contextPercent: context,
      agentsLine: fmt.agentsLine(meta),
    );
  }

  /// A terminal running Claude Code: its status line (`agent_meters`).
  factory SessionMeterView.terminal(TermMeter? m, {WorkflowProgress? workflow, DateTime? now}) {
    final used = m?.contextUsed, size = m?.contextSize;
    return SessionMeterView(
      tokens: formatTokens(used),
      cost: formatCost(m?.costUsd),
      startedAt: workflow == null ? null : (workflow.asOf ?? now ?? DateTime.now()).subtract(workflow.elapsed),
      contextPercent: used != null && size != null && size > 0 ? sharePercent(used / size) : null,
    );
  }

  factory SessionMeterView.fromMock([SessionMeters m = Mock.sessionMeters]) => SessionMeterView(
    tokens: m.tokens,
    cost: m.cost,
    fixedRunning: m.running,
    contextPercent: m.contextUsed,
    agentsLine: m.agentsLine,
  );

  static const gone = SessionMeterView(listed: false);

  /// False when the session is not listed (closed, or the computer offline).
  final bool listed;

  /// "240k".
  final String tokens;

  /// "$0.42".
  final String cost;
  final DateTime? startedAt;

  /// Mock only: "1h 2m".
  final String? fixedRunning;

  /// 0..100; null hides the context bar (no `ctx` yet, S-D10).
  final int? contextPercent;

  /// "9 agents running in the workflow"; null when none runs.
  final String? agentsLine;

  /// "1h 2m" at [now].
  String running(DateTime now) =>
      fixedRunning ?? (startedAt == null ? meterNa : formatRunning(now.difference(startedAt!)));

  /// T4: "240k · $0.42".
  String get shortLine => '$tokens · $cost';
}

// -------------------------------------------------------------- cubits

/// CPU / RAM of computer [id] (reads `sys_sample` while watched).
class ComputerSysCubit extends ComputedCubit<SysView> {
  ComputerSysCubit(Deps deps, String id)
    : super(deps, (deps) {
        if (!deps.read<MetersLive>().it) return SysView.fromMock(_mockComputer(id));
        deps.watch<MeterLeaseCubit>((id, MeterLeaseKind.sys));
        return SysView.of(deps.read<ComputerMeters>(id));
      });
}

/// The same for a computer that is only one of a list: read every 10 s.
class ComputerGlanceCubit extends ComputedCubit<SysView> {
  ComputerGlanceCubit(Deps deps, String id)
    : super(deps, (deps) {
        if (!deps.read<MetersLive>().it) return SysView.fromMock(_mockComputer(id));
        deps.watch<MeterLeaseCubit>((id, MeterLeaseKind.glance));
        return SysView.of(deps.read<ComputerMeters>(id));
      });
}

/// Top processes of computer [id] (reads `top_processes` while watched).
class ComputerProcessesCubit extends ComputedCubit<ProcessesView> {
  ComputerProcessesCubit(Deps deps, String id)
    : super(deps, (deps) {
        if (!deps.read<MetersLive>().it) return ProcessesView.fromMock();
        deps.watch<MeterLeaseCubit>((id, MeterLeaseKind.procs));
        return ProcessesView.of(deps.read<ComputerMeters>(id));
      });
}

/// Claude's limits (and the Codex line) of computer [id].
class ComputerLimitsCubit extends ComputedCubit<LimitsView> {
  ComputerLimitsCubit(Deps deps, String id)
    : super(deps, (deps) {
        if (!deps.read<MetersLive>().it) return LimitsView.fromMock();
        deps.watch<MeterLeaseCubit>((id, MeterLeaseKind.agents));
        return LimitsView.of(deps.read<ComputerMeters>(id));
      });
}

/// The chat's `meta` for the session meters. Holding it attaches the chat
/// (session meters come only while attached, MET-2); tests override it.
class SessionMetaCubit extends ComputedCubit<Json?> {
  SessionMetaCubit(Deps deps, SessionKey key) : super(deps, (deps) => deps.watch<ChatMetaCubit>(ChatRef(key.computer, key.id)).state);
}

/// "This session" for session [key].
class SessionMeterViewCubit extends ComputedCubit<SessionMeterView> {
  SessionMeterViewCubit(Deps deps, SessionKey key)
    : super(deps, (deps) {
        if (!deps.read<MetersLive>().it) return SessionMeterView.fromMock();
        final LiveSession? s = deps.watch<LiveSessionCubit>(key).state;
        if (s == null) return SessionMeterView.gone;
        final now = deps.read<SyncClock>().now();
        if (s.cached) {
          // Offline: the last numbers, the running time as of when it was heard.
          final m = deps.read<ComputerMeters>(key.computer);
          final last = deps.select((ComputerLinkStatusCubit c) => c.state.lastOnline, key.computer) ??
              deps.watch<OfflineComputerCubit>(key.computer).state?.last;
          final v = s.chat
              ? SessionMeterView.chat(deps.watch<SessionMetaCubit>(key).state)
              : SessionMeterView.terminal(m.termMeter(key.id));
          if (!s.chat) deps.watch<MeterLeaseCubit>((key.computer, MeterLeaseKind.agents));
          final from = v.startedAt;
          return SessionMeterView(
            tokens: v.tokens,
            cost: v.cost,
            contextPercent: v.contextPercent,
            fixedRunning: from == null || last == null || last.isBefore(from) ? meterNa : formatRunning(last.difference(from)),
          );
        }
        if (s.chat) return SessionMeterView.chat(deps.watch<SessionMetaCubit>(key).state, workflow: s.workflow, now: now);
        deps.watch<MeterLeaseCubit>((key.computer, MeterLeaseKind.agents));
        return SessionMeterView.terminal(
          deps.read<ComputerMeters>(key.computer).termMeter(key.id),
          workflow: s.workflow,
          now: now,
        );
      });
}

/// [view] with the CPU / RAM of [sys] (the P6 / T5 cards and T5 Meters
/// tab read [ComputerView.cpu] / [ComputerView.ram]).
ComputerView withMeters(ComputerView view, SysView sys) => ComputerView(
  id: view.id,
  name: view.name,
  computerName: view.computerName,
  phase: view.phase,
  viewOnly: view.viewOnly,
  statusLine: view.statusLine,
  shortStatus: view.shortStatus,
  detailLine: view.detailLine,
  color: view.color,
  kind: view.kind,
  summary: view.summary,
  sessions: view.sessions,
  needsYou: view.needsYou,
  projects: view.projects,
  version: view.version,
  keepConnected: view.keepConnected,
  wifiIsChoice: view.wifiIsChoice,
  wifiToo: view.wifiToo,
  addr: view.addr,
  via: view.via,
  groupStatus: view.groupStatus,
  cpu: sys.known ? sys.cpu : null,
  ram: sys.known ? sys.ram : null,
  cores: sys.known ? sys.cores : null,
  ramUsed: sys.known ? sys.ramUsed : null,
  cpuState: sys.known ? sys.cpuWord : null,
  ramState: sys.known ? sys.ramWord : null,
);

/// [ComputerViewsCubit] with live CPU / RAM on every online computer, the
/// last reading on the others
/// (P6, T5). Reads `sys_sample` of those computers while watched.
class MeteredComputerViewsCubit extends ComputedCubit<List<ComputerView>> {
  MeteredComputerViewsCubit(Deps deps)
    : super(deps, (deps) {
        final views = deps.watch<ComputerViewsCubit>().state;
        if (!deps.read<MetersLive>().it) return views;
        // Offline ones carry their last reading.
        return [for (final v in views) v.removed ? v : withMeters(v, deps.watch<ComputerSysCubit>(v.id).state)];
      });
}

void registerMetersDataMeter(Deps deps) {
  deps.lazy<MetersLive>((deps) => MetersLive(deps.read<ComputersLive>().it));
  deps.lazy<MeterPort>((deps) => MetersLinkPort(deps.read<ComputerLinks>()));
  deps.lazy<SyncClock>((deps) => const SyncClock());
  deps.lazy<MeterVisible>((deps) {
    final state = WidgetsBinding.instance.lifecycleState;
    final v = ValueNotifier<bool>(state == null || state == AppLifecycleState.resumed || state == AppLifecycleState.inactive);
    final life = AppLifecycleListener(
      onStateChange: (s) => v.value = s == AppLifecycleState.resumed || s == AppLifecycleState.inactive,
    );
    deps.onClose(() {
      life.dispose();
      v.dispose();
    });
    return MeterVisible(v);
  });
  // One engine per computer; idle (no timer) while no lease is held.
  deps.keyed<ComputerMeters, String>((deps, id) {
    final m = ComputerMeters(
      computer: id,
      port: deps.read<MeterPort>(),
      clock: deps.read<SyncClock>(),
      visible: deps.read<MeterVisible>().it,
      kept: deps.read<OfflineStore>(),
      procsBy: deps.read<PrefsStore>().get(MeterPrefs.procsBy),
    );
    deps.onClose(m.dispose);
    return m;
  });
  deps.keyed<MeterLeaseCubit, (String, MeterLeaseKind)>(MeterLeaseCubit.new, temporary: true);
  deps.keyed<ComputerSysCubit, String>(ComputerSysCubit.new, temporary: true);
  deps.keyed<ComputerGlanceCubit, String>(ComputerGlanceCubit.new, temporary: true);
  deps.keyed<ComputerProcessesCubit, String>(ComputerProcessesCubit.new, temporary: true);
  deps.keyed<ComputerLimitsCubit, String>(ComputerLimitsCubit.new, temporary: true);
  deps.keyed<SessionMetaCubit, SessionKey>(SessionMetaCubit.new, temporary: true);
  deps.keyed<SessionMeterViewCubit, SessionKey>(SessionMeterViewCubit.new, temporary: true);
  deps.lazy<MeteredComputerViewsCubit>(MeteredComputerViewsCubit.new, temporary: true);
}
