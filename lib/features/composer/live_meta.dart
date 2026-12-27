// What the composer reads from a chat's `meta` (desktop remote.ts
// `simpleMeta`): modes, models, effort levels, Ultracode, busy.
//
//   mode, modes [[id, label, hint, danger]]
//   model, modelName, models [{v, t, s?, e?}]   (e = an earlier version)
//   effort (null = Auto), levels [[id, label]], ultra, ultraOk
//   busy, starting, cwd
//
// Every field may be missing (older desktops): the composer then hides what
// it cannot offer.
//
// Owner: W3-B (composer).

import 'package:flutter/widgets.dart';

import '../../app/icons.dart';
import '../../data/sync/models.dart' show Json;
import '../../ui/chat/composer.dart' show ComposerSendMode;
import 'composer_texts.dart';

@immutable
class ModeChoice {
  const ModeChoice(this.id, this.label, this.hint, {this.danger = false, this.icon});

  final String id;
  final String label;
  final String hint;
  final bool danger;

  /// The row icon (P4c); [modeIcon] of the id when null.
  final IconData? icon;
}

@immutable
class ModelChoice {
  const ModelChoice(this.value, this.title, {this.sub = '', this.earlier = false});

  final String value;
  final String title;
  final String sub;
  final bool earlier;
}

@immutable
class EffortLevel {
  const EffortLevel(this.id, this.label);

  final String id;
  final String label;
}

String? _str(Object? v) => v is String && v.isNotEmpty ? v : null;

List<ModeChoice> modeChoices(Json? meta) {
  final modes = meta?['modes'];
  if (modes is! List) return const [];
  return [
    for (final m in modes)
      if (m is List && m.length >= 2 && m[0] is String)
        ModeChoice(
          m[0] as String,
          '${m[1]}',
          m.length > 2 && m[2] is String ? m[2] as String : '',
          danger: m.length > 3 && m[3] == true,
        ),
  ];
}

ModeChoice? currentMode(Json? meta) {
  final now = meta?['mode'];
  for (final m in modeChoices(meta)) {
    if (m.id == now) return m;
  }
  return null;
}

/// The name of the mode in use: the mode's label, or its id, or "Mode".
String modePillLabel(Json? meta) => currentMode(meta)?.label ?? _str(meta?['mode']) ?? ComposerTexts.modeFallback;

/// Bypass permissions is on: the composer gets a red line.
bool bypassOn(Json? meta) => currentMode(meta)?.danger ?? meta?['mode'] == 'bypassPermissions';

/// Mode icons as in P4c (Manual shield, Accept edits pencil, Plan list,
/// Auto spark, Bypass shield).
IconData modeIcon(String id) => switch (id) {
  'acceptEdits' => PdIcons.edit,
  'plan' => PdIcons.list,
  'auto' => PdIcons.spark,
  _ => PdIcons.shield,
};

List<ModelChoice> modelChoices(Json? meta) {
  final models = meta?['models'];
  if (models is! List) return const [];
  return [
    for (final m in models)
      if (m is Map && m['v'] is String)
        ModelChoice(
          m['v'] as String,
          _str(m['t']) ?? m['v'] as String,
          sub: _str(m['s']) ?? '',
          earlier: m['e'] == true,
        ),
  ];
}

/// The model in use: `meta.model`, or "default" when it is empty.
bool isCurrentModel(Json? meta, String value) {
  final now = _str(meta?['model']);
  return now == null ? value == 'default' : now == value;
}

List<EffortLevel> effortLevels(Json? meta) {
  final levels = meta?['levels'];
  if (levels is! List) return const [];
  return [
    for (final l in levels)
      if (l is List && l.isNotEmpty && l[0] is String)
        EffortLevel(l[0] as String, l.length > 1 && l[1] is String ? l[1] as String : _cap(l[0] as String)),
  ];
}

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

/// The effort set for the session (`meta.effort`); null = Auto.
String? effortOf(Json? meta) => _str(meta?['effort']);

bool ultraOn(Json? meta) => meta?['ultra'] == true;
bool ultraOffered(Json? meta) => meta?['ultraOk'] == true;
bool isBusy(Json? meta) => meta?['busy'] == true;

/// "High" for `xhigh` → its level label ("Extra high"), else the id with a capital.
String effortLabel(Json? meta, String id) {
  for (final l in effortLevels(meta)) {
    if (l.id == id) return l.label;
  }
  return _cap(id);
}

final _modelId = RegExp(r'claude-(\w+)-(\d+)-(\d+)');

/// The name of the model in use. `modelName` is the model Claude last
/// answered with: after a switch it stays the old one until the next turn,
/// while `model` is the pick itself, so the pick's name in the list comes
/// first (as the desktop's own pill does).
String? modelNameOf(Json? meta) {
  final model = _str(meta?['model']);
  if (model != null) {
    for (final m in modelChoices(meta)) {
      // "Default (recommended)" → "Default"
      if (m.value == model) return m.title.replaceFirst(RegExp(r'\s*\(.*\)$'), '');
    }
    final id = _modelId.firstMatch(model);
    if (id != null) return '${_cap(id[1]!)} ${id[2]}.${id[3]}';
  }
  return _str(meta?['modelName']) ?? model;
}

/// The model pill (PhoneChat.svelte `modelBtn`): the model name, then the
/// effort when one is set ("Sonnet 5.5 · High", "Opus 5.5 · Ultracode").
String modelPillLabel(Json? meta) {
  if (meta == null) return ComposerTexts.modelFallback;
  final name = modelNameOf(meta) ?? ComposerTexts.modelFallback;
  final effort = ultraOn(meta) ? ComposerTexts.ultracode : (effortOf(meta) == null ? null : effortLabel(meta, effortOf(meta)!));
  return effort == null ? name : '$name · $effort';
}

/// What the round button does (PhoneChat.svelte `sendBtn`, remote.ts
/// `canSend`): a device that may only look cannot send; while Claude works
/// it is ■ Stop with nothing to send, else Send: the message waits on the
/// phone and goes out when Claude is done (`SendState.queued`).
ComposerSendMode sendModeOf(Json? meta, {required bool viewOnly, required bool hasContent}) {
  if (viewOnly) return ComposerSendMode.disabled;
  return meta?['busy'] == true && !hasContent ? ComposerSendMode.stop : ComposerSendMode.send;
}
