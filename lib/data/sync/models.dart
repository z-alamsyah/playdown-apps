// Chat sync v2 (docs/CHAT_SYNC.md): the immutable values a chat screen reads.
// The engine (chat_sync.dart) builds a new ChatView only when something a
// screen shows changed, so a no-op event never rebuilds a row.

import 'package:flutter/foundation.dart';

typedef Json = Map<String, dynamic>;

/// One turn of a chat, as the desktop sends it (lib.ts `Turn`), at its
/// absolute place `ix` (0 = first turn of the whole chat). `h` is the desktop's
/// hash of the turn; turns from an old desktop get a local hash instead (prefix
/// `L`), so unchanged turns still keep their identity.
@immutable
class SyncTurn {
  const SyncTurn({required this.ix, required this.h, required this.json});

  final int ix;
  final String h;

  /// The turn object (`k`, `d`, `u`, `rows`, `cid`, …). Do not modify.
  final Json json;

  /// The device's id for the message this turn came from (`ui_send` `cid`).
  String? get cid => json['cid'] is String ? json['cid'] as String : null;

  /// The user's text, for a turn that started with a message.
  String? get userText => json['u'] is String ? json['u'] as String : null;
  bool get isUser => json['u'] is String;
  bool get done => json['d'] == true;

  /// Rows left out at the start of a very long turn ([ChatSync.loadWhole]).
  int get cut => json['cut'] is int ? json['cut'] as int : 0;

  /// Stable key for a list row.
  String get key => 'ix$ix';

  @override
  String toString() => 'SyncTurn($ix, $h)';
}

enum SendState {
  /// On its way; waiting for the turn with its `cid` (or an answer).
  sending,

  /// Not connected: it goes out with the same `cid` once the link is back.
  waiting,

  /// Typed while Claude works: the desktop takes no message mid-turn, so it
  /// stays on the phone and goes out once Claude is done.
  queued,

  /// Not sent (`why` says why): offer Retry, which reuses the `cid`.
  failed,
}

/// A file going with a message. `data` is the base64 payload sent to the
/// computer (kept for a retry); `thumb` is what the bubble shows.
@immutable
class SendFile {
  const SendFile({required this.name, required this.mime, required this.data, this.thumb, this.size = 0});

  final String name;
  final String mime;
  final String data;
  final Uint8List? thumb;
  final int size;

  Json toWire() => {'name': name, 'mime': mime, 'data': data};
}

/// A message typed on this phone that has no turn yet (CHAT_SYNC.md 5,
/// "Instant send").
@immutable
class PendingSend {
  const PendingSend({
    required this.cid,
    required this.text,
    required this.files,
    required this.state,
    required this.baseN,
    required this.created,
    this.why,
    this.queue = false,
    this.progress,
  });

  final String cid;
  final String text;
  final List<SendFile> files;
  final SendState state;

  /// Why it was not sent: `busy`, `starting`, `empty`, `gone`, `readonly`,
  /// `big` (from the computer) or `timeout`, `offline` (from the phone).
  final String? why;

  /// Turns the chat had when it was typed: an old desktop (no `cid` echo)
  /// confirms it with the first user turn at or after this index.
  final int baseN;
  final DateTime created;

  /// Waits for Claude to finish instead of failing with `busy`.
  final bool queue;

  /// How much of it is up (0 to 1) while it is sent in parts.
  final double? progress;

  PendingSend copyWith({SendState? state, String? why, bool clearWhy = false, double? progress}) => PendingSend(
    cid: cid,
    text: text,
    files: files,
    state: state ?? this.state,
    baseN: baseN,
    created: created,
    why: clearWhy ? null : (why ?? this.why),
    queue: queue,
    progress: state == null ? progress ?? this.progress : null,
  );

  @override
  String toString() => 'PendingSend($cid, $state${why == null ? '' : ', $why'})';
}

/// A slash command the session offers (`cmds` `[name, hint]`), e.g.
/// `compact` · "Clear conversation history but keep a summary".
@immutable
class SlashCommand {
  const SlashCommand(this.name, [this.hint = '']);

  /// Without the leading `/`.
  final String name;
  final String hint;

  /// Parses the desktop's `cmds` list (`[[name, hint], …]`; a bare string is
  /// a name without a hint). Names lose a leading `/`; empty ones are dropped.
  static List<SlashCommand> parse(Object? cmds) {
    if (cmds is! List) return const [];
    final out = <SlashCommand>[];
    for (final c in cmds) {
      Object? name, hint;
      if (c is List && c.isNotEmpty) {
        name = c[0];
        hint = c.length > 1 ? c[1] : null;
      } else if (c is String) {
        name = c;
      }
      if (name is! String) continue;
      final n = name.startsWith('/') ? name.substring(1) : name;
      if (n.trim().isEmpty) continue;
      out.add(SlashCommand(n, hint is String ? hint : ''));
    }
    return List.unmodifiable(out);
  }

  @override
  bool operator ==(Object other) => other is SlashCommand && other.name == name && other.hint == hint;

  @override
  int get hashCode => Object.hash(name, hint);

  @override
  String toString() => '/$name';
}

/// Every step of one agent of a workflow (`ui_steps` answer).
@immutable
class ChatSteps {
  const ChatSteps({required this.count, required this.steps, this.tc});

  /// Steps the agent took in all; [steps] are the newest of them (≤ 400).
  final int count;
  final List<String> steps;

  /// The agent's tool count when they were asked for (a running agent that
  /// moved on since asks again).
  final int? tc;

  /// The oldest steps that are not in [steps].
  int get leftOut => count > steps.length ? count - steps.length : 0;
}

/// Where a `ui_steps` request stands (for the text while there is no answer).
@immutable
class StepsAsk {
  const StepsAsk({required this.tries, required this.at, this.tc, this.failed = false});

  /// Requests sent so far (at most [ChatSync.stepsTries]).
  final int tries;
  final DateTime at;
  final int? tc;

  /// Every try went unanswered.
  final bool failed;
}

/// What a chat screen draws. Turns are ascending by `ix` and always contiguous
/// (never a gap); `sends` go below them, `pending` (permission / question
/// cards) above the composer.
@immutable
class ChatView {
  const ChatView({
    required this.chat,
    this.turns = const [],
    this.sends = const [],
    this.meta,
    this.pending = const [],
    this.cmds,
    this.commands = const [],
    this.steps = const {},
    this.stepAsks = const {},
    this.n,
    this.loaded = false,
    this.seen = false,
    this.atTop = false,
    this.olderAvailable = false,
    this.loadingOlder = false,
    this.connected = false,
    this.fetching = false,
    this.legacy = false,
  });

  /// Store key of the chat (computer + Claude session id, or row id until known).
  final String chat;
  final List<SyncTurn> turns;
  final List<PendingSend> sends;
  final Json? meta;
  final List<Json> pending;

  /// Slash commands (`[name, hint]`), the newest list the desktop sent.
  final List<dynamic>? cmds;

  /// [cmds] parsed (kept from the last attach that had them; empty until then).
  final List<SlashCommand> commands;

  /// Every step of a workflow agent, by `"<tool id>:<agent id>"` (asked for
  /// with [ChatSync.loadSteps]).
  final Map<String, ChatSteps> steps;

  /// Step requests without an answer yet, by the same key.
  final Map<String, StepsAsk> stepAsks;

  /// Turns in the whole chat, once known.
  final int? n;

  /// The phone's own copy was read (turns from the store, if any, are in).
  final bool loaded;

  /// The computer answered at least once since the chat was opened.
  final bool seen;

  /// The first turn of the chat is in [turns]: nothing older exists.
  final bool atTop;

  /// Older turns can be loaded (from the store or the computer).
  final bool olderAvailable;
  final bool loadingOlder;
  final bool connected;

  /// Asked the computer for what is new since the link (re)opened, and it has
  /// not answered yet: what shows may be old.
  final bool fetching;

  /// The desktop is an old one (no `ix`/`h`): whole window only, no paging.
  final bool legacy;

  int? get lowestIx => turns.isEmpty ? null : turns.first.ix;
  int? get highestIx => turns.isEmpty ? null : turns.last.ix;

  @override
  String toString() =>
      'ChatView(${turns.isEmpty ? 'empty' : '${turns.first.ix}..${turns.last.ix}'}, sends ${sends.length}, '
      'n $n, atTop $atTop, loadingOlder $loadingOlder, connected $connected)';
}
