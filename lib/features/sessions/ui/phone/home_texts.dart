// Texts and formats of the phone home screens that the mockup does not draw
// (D-3: ported from the Tauri app where it has them, otherwise marked
// INFERRED), plus the formats that turn live data into the mockup's lines:
//   "Allow Bash: `pnpm test`?"                  (P1 preview, simple request)
//   'Asks: "Ship 1.0.1 to the store?"'          (P1 preview, question)
//   "Workflow dg-wave · phase 3 of 7 · 1h 2m"   (P1 preview, workflow)
//   "now", "2m", "3h", "2d"                     (P1 card time)
//   "Yesterday 21:40 · 142 messages"            (P3 resume row)
//   "21:40 · 142 messages · feat/projects"      (P3c detail line)
//
// Owner: W2-B (phone home + new session).

import 'home_models.dart';

abstract final class HomeTexts {
  // P1 (INFERRED; the Tauri phone list says "No sessions in this project." /
  // "Connecting…").
  static const noSessions = 'No sessions.';
  static const noMatches = 'No sessions match.';
  static const connecting = 'Connecting…';
  static String playdownClosed(String computer) => 'Playdown is closed on $computer.';

  // P3 resume list (Tauri Dock.svelte resume picker).
  static const loading = 'Loading…';
  static const noHistory = 'No past chats in this folder.';
  static const untitled = '(untitled)';

  /// A history request with no answer (INFERRED, FEATURE_MAP SESS-5: 10 s).
  static const historyTimeout = 'The computer did not answer.';
  static const tryAgain = 'Try again';

  // P3 start (INFERRED).
  static const starting = 'Starting…';
  static const opening = 'Opening…';
  static const chooseFolder = 'Choose a folder';
  static String notStarted(String computer) => 'No new session showed up on $computer.';
  static String offline(String computer) => '$computer is offline.';
  static String closedOn(String computer) => 'Playdown is closed on $computer.';
  static const viewOnly = 'View only: start sessions on the computer.';

  // "Another folder…" page (D-3: the Tauri app has a typed folder field,
  // TabletApp.svelte; the browser is new with S-D6a list_dir).
  static const anotherFolderTitle = 'Another folder';
  static const folderField = 'Folder on the computer';
  static const folderHint = '/Users/me/project';
  static const go = 'Go';
  static const up = '..';
  static const noSubfolders = 'No folders here.';
  static const fullPathNeeded = 'Type the full path of the folder.';
  static String useFolder(String name) => 'Use $name';

  // P3c (INFERRED).
  static const showOlder = 'Show older sessions';
  static const noResults = 'No sessions match.';
}

/// The P1 preview line of a blocked session (`TR/monitor.rs compose` +
/// `Perm.svelte` wording): a simple request reads "Allow TOOL: `CMD`?",
/// a question 'Asks: "QUESTION"', a plan 'Asks: "Ready to code?"'.
String? pendingPreview(PendingAsk? p) {
  if (p == null) return null;
  final q = p.question;
  if (q != null) return q.isEmpty ? null : 'Asks: "${_oneLine(q, 120)}"';
  if (p.plan) return 'Asks: "Ready to code?"';
  // The tool name first, as the design ("Allow Bash: …") and Tauri's
  // `compose` (`n`, else the verb).
  final label = p.tool.isNotEmpty ? p.tool : p.verb;
  if (label.isEmpty) return null;
  final what = p.cmd.isNotEmpty ? p.cmd : p.detail;
  if (what.isEmpty) return 'Allow ${_oneLine(label, 60)}?';
  // Backticks mark the code span in the preview: keep them out of the text.
  return 'Allow ${_oneLine(label, 60)}: `${_oneLine(what, 120).replaceAll('`', "'")}`?';
}

/// "Workflow dg-wave · phase 3 of 7 · 1h 2m" (parts only when known).
/// [now]: the running time counts on from when the row arrived.
String? workflowPreview(WorkflowProgress? w, {DateTime? now}) {
  if (w == null) return null;
  final el = w.elapsedAt(now);
  final parts = <String>[
    w.name.isEmpty ? 'Workflow' : 'Workflow ${w.name}',
    if (w.total > 0) 'phase ${w.current} of ${w.total}',
    if (el != null) shortDuration(el),
  ];
  return parts.join(' · ');
}

/// "1h 2m", "12m", "40s".
String shortDuration(Duration d) {
  final h = d.inHours;
  final m = d.inMinutes % 60;
  if (h > 0) return '${h}h ${m}m';
  if (d.inMinutes > 0) return '${d.inMinutes}m';
  return '${d.inSeconds < 0 ? 0 : d.inSeconds}s';
}

/// Card time: "now" under a minute, then "2m", "3h", "2d".
String relativeTime(DateTime since, DateTime now) {
  final d = now.difference(since);
  if (d.inSeconds < 60) return 'now';
  if (d.inMinutes < 60) return '${d.inMinutes}m';
  if (d.inHours < 24) return '${d.inHours}h';
  return '${d.inDays}d';
}

/// The preview line a card shows (mock text, else pending, else workflow).
String? sessionPreview(HomeSession s, {DateTime? now}) =>
    s.previewText ?? pendingPreview(s.pending) ?? workflowPreview(s.workflow, now: now);

/// Whether [sessionPreview] is drawn muted (workflow lines are).
bool sessionPreviewMuted(HomeSession s) {
  if (s.previewText != null) return s.previewMuted;
  return pendingPreview(s.pending) == null && s.workflow != null;
}

/// Progress bar value (mock value, else the workflow's phase fraction).
double? sessionProgress(HomeSession s) => s.progressValue ?? s.workflow?.fraction;

/// Card time (mock text, else relative to [HomeSession.since]).
String? sessionTime(HomeSession s, DateTime now) =>
    s.timeText ?? (s.since == null ? null : relativeTime(s.since!, now));

// ------------------------------------------------------------ history lines

/// Rows up to this many days back are named by weekday ("Mon"); older ones
/// by date ("Dec 19"), as in the mockup.
const _weekDays = 6;

const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

/// Group of a history row by its last change: Today, Yesterday, This week
/// (2–5 days back, where a weekday name is not ambiguous), Earlier.
String historyGroup(DateTime? m, DateTime now) {
  if (m == null) return 'Earlier';
  final days = _dayDiff(m, now);
  if (days <= 0) return 'Today';
  if (days == 1) return 'Yesterday';
  if (days < _weekDays) return 'This week';
  return 'Earlier';
}

/// When, as the P3 rows say it: "Today 13:20", "Yesterday 21:40", "Mon",
/// "Dec 19" (another year: "Dec 19 2025").
String historyWhen(DateTime? m, DateTime now) {
  if (m == null) return '';
  final l = m.toLocal();
  final days = _dayDiff(m, now);
  if (days <= 0) return 'Today ${_hm(l)}';
  if (days == 1) return 'Yesterday ${_hm(l)}';
  if (days < _weekDays) return _weekdays[l.weekday - 1];
  return _date(l, now);
}

/// When, inside a P3c group: "21:40" (Today / Yesterday), "Mon", "Dec 19".
String historyWhenInGroup(DateTime? m, DateTime now) {
  if (m == null) return '';
  final l = m.toLocal();
  final days = _dayDiff(m, now);
  if (days <= 1) return _hm(l);
  if (days < _weekDays) return _weekdays[l.weekday - 1];
  return _date(l, now);
}

/// "142 messages" / "1 message".
String messageCount(int n) => n == 1 ? '1 message' : '$n messages';

/// P3 row line: "Yesterday 21:40 · 142 messages".
String historyLine(HistoryEntry e, DateTime now) =>
    e.line ??
    [
      historyWhen(e.modified, now),
      if (e.count != null) messageCount(e.count!),
    ].where((s) => s.isNotEmpty).join(' · ');

/// P3c detail line: "21:40 · 142 messages · feat/projects".
String historyDetail(HistoryEntry e, DateTime now) =>
    e.detail ??
    [
      historyWhenInGroup(e.modified, now),
      if (e.count != null) messageCount(e.count!),
      ?e.branch,
    ].where((s) => s.isNotEmpty).join(' · ');

/// P3c quoted first message: '"bikin modul project baru…"' (the last prompt
/// until S-D3 sends the first one); null when there is none.
String? historyQuote(HistoryEntry e) {
  if (e.quote != null) return e.quote;
  final text = e.firstPrompt ?? e.lastPrompt;
  if (text.trim().isEmpty) return null;
  return '"${_oneLine(text, 80)}"';
}

/// P3c group of a row (mock group, else by date).
String historyGroupOf(HistoryEntry e, DateTime now) => e.group ?? historyGroup(e.modified, now);

/// Title, "(untitled)" when empty.
String historyTitle(HistoryEntry e) => e.title.trim().isEmpty ? HomeTexts.untitled : e.title;

/// Client-side search over title, first and last prompt (S-D3 `find` searches
/// the whole transcript on the computer).
bool historyMatches(HistoryEntry e, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return true;
  return e.title.toLowerCase().contains(q) ||
      e.lastPrompt.toLowerCase().contains(q) ||
      (e.firstPrompt ?? '').toLowerCase().contains(q) ||
      (e.quote ?? '').toLowerCase().contains(q);
}

int _dayDiff(DateTime m, DateTime now) {
  final a = m.toLocal();
  final b = now.toLocal();
  // Rounded: a day across a daylight-saving change is 23 or 25 hours.
  return (DateTime(b.year, b.month, b.day).difference(DateTime(a.year, a.month, a.day)).inHours / 24).round();
}

String _hm(DateTime l) => '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';

String _date(DateTime l, DateTime now) =>
    '${_months[l.month - 1]} ${l.day}${l.year == now.toLocal().year ? '' : ' ${l.year}'}';

String _oneLine(String s, int max) {
  final t = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  return t.length <= max ? t : '${t.substring(0, max - 1)}…';
}
