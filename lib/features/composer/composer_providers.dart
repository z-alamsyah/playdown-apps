// Small shared pieces of the live composer: whether a chat may be written to,
// sending an op for a chat, what was just picked in the sheets, and the
// composer's short messages ("flash").
//
// Owner: W3-B (composer).

import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';

/// True when this device may only look at [chat]: a view-only device, or
/// Playdown closed on the computer (S-C4), as LiveChatBody decides it.
bool watchChatReadOnly(WidgetRef ref, ChatRef chat) {
  final st = ref.watch(linkStatusProvider(chat.computer).select((s) => (s.viewOnly, s.playdownClosed)));
  return st.$1 || st.$2 || ref.read(chatSyncProvider(chat)).link.viewOnly;
}

/// Sends [op] for [chat] (adds its `id`). false when not connected.
bool sendChatOp(WidgetRef ref, ChatRef chat, Map<String, dynamic> op) =>
    ref.read(chatSyncProvider(chat)).link.send({...op, 'id': chat.rowId});

/// What was picked in the Mode / Model sheets and the computer has not said
/// back yet, as `meta` fields (`mode`, `model`, `effort`, `ultra`): the
/// composer shows a pick at once instead of when the computer's next update
/// comes (up to a few seconds in a quiet chat).
///
/// A pick goes once `meta` says the same, or after [ComposerPicks.hold]
/// (refused, lost). The computer never says "default model" back: it names
/// the model Claude last used, so that pick stays until Claude answers with
/// another model or another one is picked.
final composerPicksProvider = NotifierProvider.autoDispose.family<ComposerPicks, Json, ChatRef>(ComposerPicks.new);

class ComposerPicks extends Notifier<Json> {
  ComposerPicks(this.chat);

  final ChatRef chat;
  static const hold = Duration(seconds: 4);
  final Map<String, Timer> _timers = {};
  Object? _nameAtDefault;

  @override
  Json build() {
    ref.onDispose(() {
      for (final t in _timers.values) {
        t.cancel();
      }
    });
    ref.listen(chatViewProvider(chat).select((v) => v.meta), (_, meta) => _settle(meta));
    return const {};
  }

  /// Sends [op]; when it went, [field] shows [value] from now on.
  void pick(Json op, String field, Object? value) {
    if (!ref.read(chatSyncProvider(chat)).link.send({...op, 'id': chat.rowId})) return;
    _timers.remove(field)?.cancel();
    final byDefault = field == 'model' && value == 'default';
    if (byDefault) {
      _nameAtDefault = ref.read(chatViewProvider(chat)).meta?['modelName'];
    } else {
      _timers[field] = Timer(hold, () => _drop(field));
    }
    state = {...state, field: value};
  }

  void _drop(String field) {
    _timers.remove(field)?.cancel();
    if (state.containsKey(field)) state = {...state}..remove(field);
  }

  void _settle(Json? meta) {
    if (meta == null) return;
    for (final e in state.entries.toList()) {
      final done = e.key == 'model' && e.value == 'default'
          ? meta['model'] == '' || meta['modelName'] != _nameAtDefault
          : meta[e.key] == e.value;
      if (done) _drop(e.key);
    }
  }
}

/// [meta] with what was just picked on this device.
Json? watchPickedMeta(WidgetRef ref, ChatRef chat, Json? meta) {
  final picks = ref.watch(composerPicksProvider(chat));
  return meta == null || picks.isEmpty ? meta : {...meta, ...picks};
}

/// A short message from the composer ("At most 6 attachments.", "Use the
/// microphone on your keyboard to dictate."), cleared after
/// [ComposerFlash.shownFor] (PhoneChat.svelte `flash`, 3.5 s). The live
/// composer draws it above itself unless told not to; a status bar may read
/// it instead (W3-A).
final composerFlashProvider = NotifierProvider.autoDispose.family<ComposerFlash, String?, ChatRef>(ComposerFlash.new);

class ComposerFlash extends Notifier<String?> {
  ComposerFlash(this.chat);

  final ChatRef chat;
  static const shownFor = Duration(milliseconds: 3500);
  Timer? _timer;

  @override
  String? build() {
    ref.onDispose(() => _timer?.cancel());
    return null;
  }

  void show(String message) {
    _timer?.cancel();
    state = message;
    _timer = Timer(shownFor, () => state = null);
  }

  void clear() {
    _timer?.cancel();
    state = null;
  }
}
