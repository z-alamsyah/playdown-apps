// Pure helpers of the sessions data: paths, names, times. No Flutter, no I/O.
//
// Owner: W2-A (sessions data).

/// The display form of a folder on the computer: the computer user's home
/// becomes `~`. [home] is `hello.home` (S-C7) when the companion sends it;
/// without it `/Users/<x>/…`, `/home/<x>/…` and `C:\Users\<x>\…` are
/// rewritten (INFERRED fallback, FEATURE_MAP SESS-1).
String homeRewrite(String path, {String? home}) {
  if (path.isEmpty) return path;
  final h = home == null ? '' : _trimSlash(home);
  if (h.isNotEmpty && h != '/') {
    if (path == h) return '~';
    if (path.startsWith('$h/') || path.startsWith('$h\\')) return '~${path.substring(h.length)}';
  }
  final m = RegExp(r'^(?:/(?:Users|home)/[^/]+|[A-Za-z]:\\Users\\[^\\]+)(?=[/\\]|$)').firstMatch(path);
  if (m == null) return path;
  return '~${path.substring(m.end)}';
}

/// The last segment of a path ("web-app" for "~/work/web-app").
String folderNameOf(String root) {
  final parts = root.split(RegExp(r'[/\\]')).where((p) => p.isNotEmpty);
  return parts.isEmpty ? root : parts.last;
}

/// [root] without trailing separators (except the root itself), for comparing
/// a `ui_history` `cwd` with a `workspaces` `root`.
String normalizeRoot(String root) {
  final r = root.trim();
  final t = _trimSlash(r);
  return t.isEmpty ? r : t;
}

/// Whether two folder paths name the same folder (trailing separators
/// ignored; case ignored for Windows-style drive paths).
bool sameRoot(String a, String b) {
  final x = normalizeRoot(a), y = normalizeRoot(b);
  if (x == y) return true;
  final win = RegExp(r'^[A-Za-z]:[\\/]');
  return win.hasMatch(x) && win.hasMatch(y) && x.toLowerCase().replaceAll('/', '\\') == y.toLowerCase().replaceAll('/', '\\');
}

String _trimSlash(String s) {
  var e = s.length;
  while (e > 1 && (s[e - 1] == '/' || s[e - 1] == '\\')) {
    e--;
  }
  return s.substring(0, e);
}

/// Most characters a session name may have (desktop `rename`, ≤ 80 after
/// cleaning).
const maxSessionName = 80;

/// A name as the desktop keeps it: control characters and line breaks become
/// spaces, runs of spaces collapse, trimmed, at most [maxSessionName]
/// characters. Empty = "go back to the automatic name".
String cleanSessionName(String name) {
  final flat = name.replaceAll(RegExp(r'[\u0000-\u001f\u007f\u2028\u2029]'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
  final runes = flat.runes.toList();
  if (runes.length <= maxSessionName) return flat;
  return String.fromCharCodes(runes.take(maxSessionName)).trimRight();
}

/// One line of at most [max] characters (line breaks become spaces; a cut
/// ends with "…").
String oneLine(String s, {int max = 120}) {
  final flat = s.replaceAll(RegExp(r'\s+'), ' ').trim();
  final runes = flat.runes.toList();
  if (runes.length <= max) return flat;
  return '${String.fromCharCodes(runes.take(max - 1)).trimRight()}…';
}

/// The card time: "now" under a minute, then "2m", "3h", "4d".
String relativeAge(DateTime since, DateTime now) {
  final d = now.difference(since);
  if (d.inSeconds < 60) return 'now';
  if (d.inMinutes < 60) return '${d.inMinutes}m';
  if (d.inHours < 24) return '${d.inHours}h';
  return '${d.inDays}d';
}

/// A running time: "45s", "12m", "1h 2m" (whole minutes from an hour on).
String formatElapsed(Duration d) {
  if (d.isNegative) return '0s';
  if (d.inSeconds < 60) return '${d.inSeconds}s';
  if (d.inMinutes < 60) return '${d.inMinutes}m';
  final m = d.inMinutes % 60;
  return m == 0 ? '${d.inHours}h' : '${d.inHours}h ${m}m';
}

// ------------------------------------------------------------ history times

const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const _weekdays = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];

/// Groups of the P3c "Resume" list, newest first.
enum HistoryGroup {
  today('Today'),
  yesterday('Yesterday'),
  thisWeek('This week'),
  earlier('Earlier');

  const HistoryGroup(this.label);

  final String label;
}

DateTime _day(DateTime t) => DateTime(t.year, t.month, t.day);

/// Which P3c group [t] falls in, seen at [now]. "This week" is the calendar
/// week that starts on Sunday (the design lists Mon and Sun under "This week"
/// and Dec 19 under "Earlier" on Thu Dec 24).
HistoryGroup historyGroupOf(DateTime t, DateTime now) {
  final l = t.toLocal(), n = now.toLocal();
  final today = _day(n);
  final day = _day(l);
  if (!day.isBefore(today)) return HistoryGroup.today;
  if (day == DateTime(today.year, today.month, today.day - 1)) return HistoryGroup.yesterday;
  final weekStart = DateTime(today.year, today.month, today.day - (today.weekday % 7));
  if (!day.isBefore(weekStart)) return HistoryGroup.thisWeek;
  return HistoryGroup.earlier;
}

String _hm(DateTime l) => '${l.hour.toString().padLeft(2, '0')}:${l.minute.toString().padLeft(2, '0')}';

String _date(DateTime l, DateTime n) =>
    l.year == n.year ? '${_months[l.month - 1]} ${l.day}' : '${_months[l.month - 1]} ${l.day}, ${l.year}';

/// P3 resume row time: "Today 10:12", "Yesterday 21:40", "Mon", "Dec 19".
String historyWhen(DateTime t, DateTime now) {
  final l = t.toLocal(), n = now.toLocal();
  return switch (historyGroupOf(l, n)) {
    HistoryGroup.today => 'Today ${_hm(l)}',
    HistoryGroup.yesterday => 'Yesterday ${_hm(l)}',
    HistoryGroup.thisWeek => _weekdays[l.weekday - 1],
    HistoryGroup.earlier => _date(l, n),
  };
}

/// P3c row time, under its group header: "21:40" (today, yesterday), "Mon"
/// (this week), "Dec 19" (earlier).
String historyWhenInGroup(DateTime t, DateTime now) {
  final l = t.toLocal(), n = now.toLocal();
  return switch (historyGroupOf(l, n)) {
    HistoryGroup.today || HistoryGroup.yesterday => _hm(l),
    HistoryGroup.thisWeek => _weekdays[l.weekday - 1],
    HistoryGroup.earlier => _date(l, n),
  };
}

/// "142 messages", "1 message".
String messageCount(int n) => '$n message${n == 1 ? '' : 's'}';
