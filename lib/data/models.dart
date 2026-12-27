// Plain data models for phase 1 (UI with mock data). Phase 2 replaces the
// fixtures in lib/data/mock/ with live data behind the same models.

import 'dart:ui' show Color;

/// Session state as shown in the lists and status dots.
enum SessionStatus {
  /// Waiting for an answer (yellow / --warn).
  needsYou,

  /// Running (blue / --primary).
  working,

  /// Stopped and quiet (grey / --faint).
  idle,

  /// Just finished (green / --ok); used by notifications.
  finished,
}

enum SessionKind { agent, terminal }

/// Dot colours used by .d / .st / .sic i in the mockup.
enum Dot { ok, run, ask, off }

class Computer {
  const Computer({
    required this.id,
    required this.name,
    required this.online,
    required this.link,
    required this.access,
    this.statusLine = '',
    this.shortStatus = '',
    this.summary = '',
    this.cpu,
    this.ram,
    this.offlineSince,
    this.companionVersion,
    this.cores,
    this.ramUsed,
    this.cpuState,
    this.ramState,
    this.keepConnected = true,
  });

  final String id;
  final String name;
  final bool online;

  /// 'Tailscale', 'Wi-Fi' or '' when offline.
  final String link;

  /// 'Full access' or 'View only'.
  final String access;

  /// Full line under the name on P6/P7, e.g. 'Connected · Tailscale · Full access'.
  final String statusLine;

  /// Short line on T5, e.g. 'Tailscale · Full access'.
  final String shortStatus;

  /// e.g. '5 sessions · 1 needs you · 3 projects'.
  final String summary;
  final int? cpu;
  final int? ram;
  final String? offlineSince;
  final String? companionVersion;

  /// e.g. '10 cores'.
  final String? cores;

  /// e.g. '25.0 / 32 GiB'.
  final String? ramUsed;

  /// 'Normal' / 'Busy' / 'High' (P7b ring captions).
  final String? cpuState;
  final String? ramState;
  final bool keepConnected;
}

class Folder {
  const Folder({
    required this.id,
    required this.name,
    required this.path,
    required this.computerId,
    this.branch,
    this.sessionCount = 0,
    this.needsYouCount = 0,
    this.open = true,
    this.recent = false,
  });

  final String id;
  final String name;

  /// Home-relative path, e.g. '~/work/web-app'.
  final String path;
  final String computerId;
  final String? branch;
  final int sessionCount;
  final int needsYouCount;

  /// Open on the computer (P7 shows "open"); false + [recent] = "recent".
  final bool open;
  final bool recent;
}

class Session {
  const Session({
    required this.id,
    required this.title,
    required this.kind,
    required this.status,
    required this.computerId,
    required this.folderId,
    this.badge,
    this.preview,
    this.previewMuted = false,
    this.progress,
    this.time,
    this.shortTitle,
  });

  final String id;
  final String title;
  final SessionKind kind;
  final SessionStatus status;
  final String computerId;
  final String folderId;

  /// Small blue label after the title, e.g. 'UI'.
  final String? badge;

  /// Card preview line. May contain `inline code` in backticks.
  final String? preview;

  /// true = preview drawn in --muted (.pv.m).
  final bool previewMuted;

  /// 0..1 progress bar under a working agent card.
  final double? progress;

  /// Right-aligned time on the card ('now', '2m').
  final String? time;

  /// Truncated title used in narrow tablet tabs ('Project module…', 'Project…').
  final String? shortTitle;
}

/// A past agent session that can be resumed (P3 / P3c / T2).
class ResumeEntry {
  const ResumeEntry({
    required this.title,
    required this.subtitle,
    this.firstMessage,
    this.detail,
    this.group,
    this.open = false,
  });

  final String title;

  /// P3 line, e.g. 'Yesterday 21:40 · 142 messages'.
  final String subtitle;

  /// P3c quoted first message, e.g. '"bikin modul project baru sesuai PRD…"'.
  final String? firstMessage;

  /// P3c detail line, e.g. '21:40 · 142 messages · feat/projects'.
  final String? detail;

  /// P3c group header: 'Yesterday', 'This week', 'Earlier'.
  final String? group;

  /// Still open: P3c shows 'open'.
  final bool open;
}

// ---- chat -----------------------------------------------------------------

sealed class ChatItem {
  const ChatItem();
}

/// Right-aligned user bubble (.ububble) with optional time under it (.utime).
class UserMessage extends ChatItem {
  const UserMessage(this.text, {this.time});
  final String text;
  final String? time;
}

/// Tool row (.tool): status dot, bold name, mono detail, optional trailing text.
class ToolCall extends ChatItem {
  const ToolCall({
    required this.name,
    required this.detail,
    this.dot = Dot.ok,
    this.trailing,
  });
  final String name;
  final String detail;
  final Dot dot;

  /// e.g. '12 agents · 1h 2m' (right-aligned, UI font).
  final String? trailing;
}

/// Assistant text as GitHub-flavoured Markdown (tables, bold, italic, code).
class AssistantMarkdown extends ChatItem {
  const AssistantMarkdown(this.markdown);
  final String markdown;
}

/// Footer line under an assistant turn (.meta), e.g. '14:01 · 28s · $0.42 total'.
class MetaLine extends ChatItem {
  const MetaLine(this.text);
  final String text;
}

// ---- files / code -----------------------------------------------------------

enum GitMark { none, modified, untracked }

class FileEntry {
  const FileEntry({
    required this.name,
    this.isDir = false,
    this.depth = 0,
    this.git = GitMark.none,
    this.meta,
    this.selected = false,
    this.editing = false,
  });

  final String name;
  final bool isDir;

  /// Indent level in a tree (--l in the mockup: 18px per level).
  final int depth;
  final GitMark git;

  /// P7c second line: '6 items', '4.1 KB · 14:01'.
  final String? meta;
  final bool selected;

  /// Inline rename/new-file input (T3 tree .inp).
  final bool editing;
}

class OutlineSymbol {
  const OutlineSymbol(this.name, {this.line, this.depth = 0, this.selected = false});
  final String name;
  final int? line;
  final int depth;
  final bool selected;
}

enum CodeTokenKind { plain, keyword, string, function, comment }

class CodeToken {
  const CodeToken(this.text, [this.kind = CodeTokenKind.plain, this.find = FindMark.none]);
  final String text;
  final CodeTokenKind kind;
  final FindMark find;
}

/// Find highlight on a token: [match] = .fm (filled), [current] = .fm2 (outlined).
enum FindMark { none, match, current }

/// Left-edge marker on a code line.
enum LineMark { none, gitModified, gitAdded, annotated, highlighted }

class CodeLine {
  const CodeLine(this.number, this.tokens, {this.mark = LineMark.none, this.note});
  final int? number;
  final List<CodeToken> tokens;
  final LineMark mark;

  /// Annotation shown under the line (.note): (label, text).
  final (String, String)? note;
}

/// A terminal output line: list of (text, colour role).
enum TermRole { plain, ok, danger, faint }

class TermLine {
  const TermLine(this.spans);
  final List<(String, TermRole)> spans;
}

// ---- meters ---------------------------------------------------------------

class SessionMeters {
  const SessionMeters({
    required this.tokens,
    required this.cost,
    required this.running,
    required this.contextUsed,
    required this.agentsLine,
  });
  final String tokens; // '240k'
  final String cost; // '$0.42'
  final String running; // '1h 2m'
  final int contextUsed; // 68
  final String agentsLine; // '9 agents running in the workflow'
}

class ProcessUsage {
  const ProcessUsage(this.name, this.percent);
  final String name;
  final int percent;
}

class ClaudeLimits {
  const ClaudeLimits({
    required this.fiveHour,
    required this.fiveHourResets,
    required this.weekly,
    this.codexLine,
  });
  final int fiveHour; // 72
  final String fiveHourResets; // 'resets in 2h 10m'
  final int weekly; // 41
  final String? codexLine; // 'Codex · not logged in · '
}

/// Colour band for meters: <60 normal (ok), 60–85 busy (warn), >85 high (danger).
enum MeterLevel { normal, busy, high }

MeterLevel meterLevel(int percent) =>
    percent > 85 ? MeterLevel.high : (percent >= 60 ? MeterLevel.busy : MeterLevel.normal);

// ---- composer / modes / models -----------------------------------------------

class ModeOption {
  const ModeOption(this.id, this.label, this.description, this.iconId, {this.danger = false});
  final String id;
  final String label;
  final String description;

  /// Sprite id, resolve with PdIcons.byId.
  final String iconId;
  final bool danger;
}

class ModelOption {
  const ModelOption(this.label, this.description);
  final String label;
  final String description;
}

// ---- notifications ------------------------------------------------------------

class InAppNotification {
  const InAppNotification({
    required this.title,
    required this.where,
    required this.status,
    required this.kind,
    this.preview,
    this.timerProgress,
  });
  final String title; // 'Project module revamp needs you'
  final String where; // 'MacBook Kerja · web-app'
  final SessionStatus status;
  final SessionKind kind;
  final String? preview;

  /// Finished banners: remaining time 0..1 (green line).
  final double? timerProgress;
}

// ---- tablet tabs ----------------------------------------------------------------

enum WorkspaceTabKind { agent, terminal, file, add, folderLabel }

class WorkspaceTab {
  const WorkspaceTab({
    required this.kind,
    this.label = '',
    this.badge,
    this.dot,
    this.ext,
    this.active = false,
    this.dirty = false,
    this.sub,
    this.color,
    this.quiet = false,
  });
  final WorkspaceTabKind kind;
  final String label;
  final String? badge;
  final Dot? dot;

  /// File type label: 'TS', 'MD', 'JSON'.
  final String? ext;
  final bool active;

  /// Unsaved file: ✕ replaced by ●.
  final bool dirty;

  /// Second line (Desk: where it is from), in the computer's [color].
  final String? sub;
  final Color? color;

  /// In front in the panel that is not in use (split).
  final bool quiet;
}

class FolderTab {
  const FolderTab(this.folder, this.computer, {this.count, this.active = false, this.sub, this.id});
  final String folder;
  final String computer;

  /// Yellow needs-you count.
  final int? count;
  final bool active;

  /// Second line where the computer is named elsewhere ("3 sessions").
  final String? sub;

  /// Tells two folders of one name apart (its root).
  final String? id;
}
