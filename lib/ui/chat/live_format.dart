// Pure helpers of the live chat (no widgets): what the Tauri phone chat
// computes in lib.ts / Turn.svelte / Perm.svelte / PhoneChat.svelte, ported
// so the texts are the same:
//
//   dayBreak        "Today" / "Yesterday" / "Mon, 22 Dec" between turns
//   chatStatus      the status bar ("Working…", "web-app · 12.3k tokens · $0.42")
//   ChatBackground  meta.bg / meta.wfs and the pill label ("2 agents running")
//   PendingRequest  a permission / plan / question card from `pending`
//   diffLine, fmtTok, timedText, safePicBytes

import 'dart:convert';
import 'dart:typed_data';

import '../../data/sync/models.dart';
import 'turns.dart' show shortDuration;

int? _int(Object? v) => v is int ? v : (v is num ? v.round() : null);
String? _str(Object? v) => v is String ? v : null;

// ------------------------------------------------------------ day dividers

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

/// When a turn happened for the day dividers: when you sent it, else when
/// Claude finished it (Turn.svelte `t.ts ?? t.te`).
int? turnTime(Json t) => _int(t['ts']) ?? _int(t['te']);

/// The divider before a turn at [ms] (tools.ts `dayBreak`): null when it is
/// on the same day as the turn before ([prev]); the first turn ([prev] null)
/// gets one only when it is not today. "Today", "Yesterday", else
/// "Mon, 22 Dec" (with the year when it is not this year).
String? dayBreak(int? prev, int? ms, {DateTime? now}) {
  if (ms == null) return null;
  final n = now ?? DateTime.now();
  final today = _day(n);
  final at = DateTime.fromMillisecondsSinceEpoch(ms);
  final day = _day(at);
  if (prev == null ? day == today : _day(DateTime.fromMillisecondsSinceEpoch(prev)) == day) return null;
  if (day == today) return 'Today';
  // Calendar yesterday (a day is not always 24 h).
  if (day == DateTime(today.year, today.month, today.day - 1)) return 'Yesterday';
  final label = '${_weekdays[at.weekday - 1]}, ${at.day} ${_months[at.month - 1]}';
  return at.year == n.year ? label : '$label ${at.year}';
}

// ------------------------------------------------------------ numbers

/// lib.ts `fmtTok`: 950, 12k, 1.2M.
String fmtTok(num n) => n >= 1e6
    ? '${(n / 1e6).toStringAsFixed(1)}M'
    : n >= 1000
    ? '${(n / 1000).round()}k'
    : '${n.round()}';

/// lib.ts `timedText`: [pre] plus a duration that ticks while it runs
/// ([start] = when it started on this phone's clock), else the final [ms].
String timedText(String pre, DateTime? start, int? ms, DateTime now) {
  String add(int v) => '$pre${pre.isEmpty ? '' : ' · '}${shortDuration(v)}';
  if (start != null) {
    final d = now.difference(start).inMilliseconds;
    return add(d < 0 ? 0 : d);
  }
  return (ms ?? 0) >= 1000 ? add(ms!) : pre;
}

String _count(int n, String what) => '$n $what${n == 1 ? '' : 's'}';

// ------------------------------------------------------------ status bar

/// What a chat does now; the picture beside the status text follows it.
enum ChatStatusKind { idle, starting, working, asking }

/// [asking]: Claude waits for an answer (a question, a plan, a permission).
/// [reachable] false: the computer is away, so what it did then is not what
/// it does now.
ChatStatusKind chatStatusKind(Json? m, {bool asking = false, bool reachable = true}) {
  if (m == null || !reachable) return ChatStatusKind.idle;
  if (asking) return ChatStatusKind.asking;
  if (m['starting'] == true) return ChatStatusKind.starting;
  return m['busy'] == true ? ChatStatusKind.working : ChatStatusKind.idle;
}

/// The line above the composer (PhoneChat.svelte `status`): "Starting
/// Claude…", "Working…", "Waiting for your answer", or the session's
/// folder · tokens · cost.
String chatStatus(Json? m, {String agent = 'Claude', bool asking = false, bool reachable = true}) {
  if (m == null) return '';
  switch (chatStatusKind(m, asking: asking, reachable: reachable)) {
    case ChatStatusKind.starting:
      return 'Starting $agent…';
    case ChatStatusKind.working:
      return 'Working…';
    case ChatStatusKind.asking:
      return 'Waiting for your answer';
    case ChatStatusKind.idle:
  }
  final sub = <String>[];
  final cwd = _str(m['cwd']);
  if (cwd != null && cwd.isNotEmpty) {
    final parts = cwd.split('/').where((p) => p.isNotEmpty);
    sub.add(parts.isEmpty ? cwd : parts.last);
  }
  final tok = m['tok'];
  if (tok is num && tok > 0) sub.add('${tok >= 1000 ? '${(tok / 1000).toStringAsFixed(1)}k' : tok.round()} tokens');
  final cost = m['cost'];
  if (cost is num && cost > 0) sub.add('\$${cost.toStringAsFixed(2)}');
  return sub.join(' · ');
}

// ------------------------------------------------------------ background

/// One agent or command running in the background (`meta.bg`).
class ChatBackgroundTask {
  const ChatBackgroundTask({required this.id, required this.agent, required this.name, this.type, this.line, this.elapsed});

  /// The id of its tool card (`tool.id`).
  final String id;

  /// An agent (spinner), else a command.
  final bool agent;
  final String name;
  final String? type;
  final String? line;
  final int? elapsed;

  /// "Explore · reading files" (the type unless it is the default one).
  String get detail => [if (type != null && type != 'general-purpose') type!, ?line].where((s) => s.isNotEmpty).join(' · ');
}

/// A workflow running in the background (`meta.wfs`): its agents as
/// `(label, step)`.
class ChatBackgroundWorkflow {
  const ChatBackgroundWorkflow({required this.id, required this.name, required this.agents});

  final String id;
  final String name;
  final List<(String, String)> agents;
}

/// What works in the background of a chat (desktop AgentsPill).
class ChatBackground {
  const ChatBackground({this.workflows = const [], this.agents = const [], this.commands = const []});

  factory ChatBackground.of(Json? meta) {
    final wfs = <ChatBackgroundWorkflow>[];
    final rawW = meta?['wfs'];
    if (rawW is List) {
      for (final w in rawW) {
        if (w is! Map || w['id'] is! String) continue;
        final ag = <(String, String)>[];
        if (w['ag'] is List) {
          for (final a in w['ag'] as List) {
            if (a is List && a.isNotEmpty) ag.add(('${a[0]}', a.length > 1 ? '${a[1]}' : ''));
          }
        }
        wfs.add(ChatBackgroundWorkflow(id: w['id'] as String, name: '${w['nm'] ?? ''}', agents: ag));
      }
    }
    final agents = <ChatBackgroundTask>[], cmds = <ChatBackgroundTask>[];
    final rawB = meta?['bg'];
    if (rawB is List) {
      for (final r in rawB) {
        if (r is! Map || r['id'] is! String) continue;
        final t = ChatBackgroundTask(
          id: r['id'] as String,
          agent: r['k'] == 'agent',
          name: '${r['nm'] ?? ''}',
          type: _str(r['ty']),
          line: _str(r['ln']),
          elapsed: _int(r['el']),
        );
        if (r['k'] == 'agent') {
          agents.add(t);
        } else if (r['k'] == 'cmd') {
          cmds.add(t);
        }
      }
    }
    return ChatBackground(workflows: wfs, agents: agents, commands: cmds);
  }

  final List<ChatBackgroundWorkflow> workflows;
  final List<ChatBackgroundTask> agents;
  final List<ChatBackgroundTask> commands;

  int get total => workflows.length + agents.length + commands.length;
  bool get isEmpty => total == 0;

  /// Something that thinks runs (spinner), not only commands (green dot).
  bool get spinning => workflows.isNotEmpty || agents.isNotEmpty;

  /// The pill: "1 workflow running (3 agents) · 2 agents running · 1 command".
  String get label {
    final active = workflows.fold<int>(0, (n, w) => n + w.agents.length);
    return [
      if (workflows.isNotEmpty) '${_count(workflows.length, 'workflow')} running (${_count(active, 'agent')})',
      if (agents.isNotEmpty) '${_count(agents.length, 'agent')} running',
      if (commands.isNotEmpty)
        _count(commands.length, 'command') + (workflows.isNotEmpty || agents.isNotEmpty ? '' : ' in background'),
    ].join(' · ');
  }
}

// ------------------------------------------------------------ pending

/// One question of an AskUserQuestion request.
class PendingQuestion {
  const PendingQuestion({required this.question, this.header = '', this.multi = false, this.options = const []});

  final String question;
  final String header;
  final bool multi;

  /// `(label, description)`.
  final List<(String, String)> options;
}

enum PendingKind { question, plan, permission }

/// A request Claude waits on (`pending[]` of a `ui` event).
class PendingRequest {
  const PendingRequest({
    required this.req,
    required this.kind,
    this.name = '',
    this.verb,
    this.detail,
    this.cmd,
    this.diff = const [],
    this.always,
    this.questions = const [],
    this.plan,
  });

  /// Null when the entry has no request id.
  static PendingRequest? of(Json p) {
    final req = p['r'];
    if (req is! String || req.isEmpty) return null;
    final qs = <PendingQuestion>[];
    if (p['q'] is List) {
      for (final q in p['q'] as List) {
        if (q is! Map) continue;
        final opts = <(String, String)>[];
        if (q['o'] is List) {
          for (final o in q['o'] as List) {
            if (o is Map) opts.add(('${o['l'] ?? ''}', '${o['d'] ?? ''}'));
          }
        }
        qs.add(PendingQuestion(question: '${q['q'] ?? ''}', header: '${q['h'] ?? ''}', multi: q['m'] == true, options: opts));
      }
    }
    final diff = <(String, String)>[];
    if (p['diff'] is List) {
      for (final l in p['diff'] as List) {
        if (l is List && l.length >= 2) diff.add(('${l[0]}', '${l[1]}'));
      }
    }
    final always = _str(p['always']);
    return PendingRequest(
      req: req,
      kind: qs.isNotEmpty
          ? PendingKind.question
          : p['plan'] != null
          ? PendingKind.plan
          : PendingKind.permission,
      name: '${p['n'] ?? ''}',
      verb: _str(p['v']),
      detail: _str(p['d']),
      cmd: _str(p['cmd']),
      diff: diff,
      always: always != null && always.isNotEmpty ? always : null,
      questions: qs,
      plan: p['plan'] == null ? null : '${p['plan']}',
    );
  }

  final String req;
  final PendingKind kind;

  /// Tool name (`n`) and the desktop's verb for it (`v`).
  final String name;
  final String? verb;
  final String? detail;
  final String? cmd;
  final List<(String, String)> diff;

  /// What "Yes, always" allows (e.g. "don't ask again for git commands").
  final String? always;
  final List<PendingQuestion> questions;
  final String? plan;

  /// "Allow Bash?" (Perm.svelte).
  String get title => 'Allow ${verb != null && verb!.isNotEmpty ? verb : name}?';

  /// "Yes, `always`", cut to 90 characters.
  String? get alwaysLabel {
    final a = always;
    if (a == null) return null;
    final l = 'Yes, $a';
    return l.length > 90 ? '${l.substring(0, 89)}…' : l;
  }

  /// The answers to send: each question → its picks joined with ", ".
  /// Null until every question has at least one pick.
  Map<String, String>? answers(List<String> Function(int q) picks) {
    final out = <String, String>{};
    for (var i = 0; i < questions.length; i++) {
      final p = picks(i);
      if (p.isEmpty) return null;
      out[questions[i].question] = p.join(', ');
    }
    return out;
  }
}

// ------------------------------------------------------------ diff, pictures

/// One diff line (`[sign, text]`) as page.html `diffBlock()` shows it:
/// the kind (`a` added, `d` removed, `h` hunk, `c` context) and the text.
(String, String) diffLine(String sign, String text) => (
  sign == '+'
      ? 'a'
      : sign == '-'
      ? 'd'
      : sign == '@'
      ? 'h'
      : 'c',
  '${sign == '@' ? '' : sign == ' ' ? '  ' : '$sign '}$text',
);

final _picUrl = RegExp(r'^data:image/(jpeg|png|gif|webp);base64,');
final _picCache = <String, Uint8List>{};

/// The bytes of a thumbnail (`ims[n]`): only an image data URL is accepted
/// (a web address would make the phone fetch it). Null for anything else,
/// and for `""` (not ready yet). Decoded once (the newest 64 are kept).
Uint8List? safePicBytes(Object? url) {
  if (url is! String) return null;
  final m = _picUrl.firstMatch(url);
  if (m == null) return null;
  final hit = _picCache.remove(url);
  if (hit != null) return _picCache[url] = hit;
  try {
    final b = base64Decode(url.substring(m.end));
    _picCache[url] = b;
    if (_picCache.length > 64) _picCache.remove(_picCache.keys.first);
    return b;
  } catch (_) {
    return null;
  }
}
