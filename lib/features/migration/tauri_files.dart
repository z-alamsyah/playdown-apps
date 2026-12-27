// Parsers for the Tauri app's files (REL-1).
//
// computers.json (TR/store.rs `Computer`, serde, no renames):
//   [{"id","name","addrs":[{"addr","kind"}],"token","access","added"(Unix s)}]
//   token = "sealed:<base64(iv12 ‖ AES-GCM)>" (Keystore alias playdown-tokens),
//           or a plain token in files written before sealing existed.
//
// prefs.json (TR/alerts.rs `Prefs`, `#[serde(default)]`, snake_case):
//   {"keep_connected":false,"notify_blocked":true,"notify_done":true,
//    "show_text_on_lock":false,"muted":["/abs/root", …]}
//   Missing fields take the Tauri defaults above. `muted` roots applied to
//   every computer (TR/alerts.rs:103 matches the root only).
//
// Owner: W7-A.

import 'dart:convert';

import '../computers/data/computer.dart';

/// One computer from the Tauri file, with its token as stored there.
class TauriComputer {
  const TauriComputer(this.computer, this.storedToken);

  final SavedComputer computer;

  /// `sealed:…` or a plain token (older Tauri file). Never logged.
  final String storedToken;

  @override
  String toString() => 'TauriComputer(${computer.id}, ${computer.name})';
}

/// What [parseTauriComputers] found.
class TauriComputersFile {
  const TauriComputersFile({required this.readable, this.entries = const [], this.invalid = 0});

  /// False when the text is not a JSON list (the Tauri app would have read
  /// it as empty, TR/store.rs `unwrap_or_default`).
  final bool readable;

  /// Usable entries, in file order, one per id (the last one wins, as the
  /// Flutter store does on load).
  final List<TauriComputer> entries;

  /// Entries skipped: no id / name / address / token.
  final int invalid;
}

TauriComputersFile parseTauriComputers(String? text) {
  if (text == null || text.trim().isEmpty) return const TauriComputersFile(readable: false);
  final Object? j;
  try {
    j = jsonDecode(text);
  } on FormatException {
    return const TauriComputersFile(readable: false);
  }
  if (j is! List) return const TauriComputersFile(readable: false);
  final out = <TauriComputer>[];
  var invalid = 0;
  for (final item in j) {
    final c = SavedComputer.fromJson(item);
    final tok = item is Map ? item['token'] : null;
    if (c == null || tok is! String || tok.trim().isEmpty) {
      invalid++;
      continue;
    }
    final at = out.indexWhere((e) => e.computer.id == c.id);
    if (at >= 0) {
      out.removeAt(at);
      invalid++;
    }
    out.add(TauriComputer(c, tok.trim()));
  }
  return TauriComputersFile(readable: true, entries: List.unmodifiable(out), invalid: invalid);
}

/// The Tauri app's alert prefs.
class TauriPrefs {
  const TauriPrefs({
    this.keepConnected = false,
    this.notifyBlocked = true,
    this.notifyDone = true,
    this.showTextOnLock = false,
    this.muted = const [],
  });

  final bool keepConnected;
  final bool notifyBlocked;
  final bool notifyDone;
  final bool showTextOnLock;

  /// Muted project roots (any computer).
  final List<String> muted;

  /// Null when [text] is not a JSON object (Tauri then used its defaults;
  /// nothing worth carrying over).
  static TauriPrefs? parse(String? text) {
    if (text == null || text.trim().isEmpty) return null;
    final Object? j;
    try {
      j = jsonDecode(text);
    } on FormatException {
      return null;
    }
    if (j is! Map) return null;
    final Map<Object?, Object?> o = j;
    const d = TauriPrefs();
    bool flag(String k, bool fallback) => o[k] is bool ? o[k] as bool : fallback;
    final m = o['muted'];
    return TauriPrefs(
      keepConnected: flag('keep_connected', d.keepConnected),
      notifyBlocked: flag('notify_blocked', d.notifyBlocked),
      notifyDone: flag('notify_done', d.notifyDone),
      showTextOnLock: flag('show_text_on_lock', d.showTextOnLock),
      muted: List.unmodifiable(<String>{
        if (m is List)
          for (final x in m.take(200))
            if (x is String && x.isNotEmpty && x.length <= 4096) x,
      }),
    );
  }
}
