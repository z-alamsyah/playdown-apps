// What other units read about a live chat, without drawing it:
//
//   chatCommandsProvider  the session's slash commands (`cmds`, kept from the
//                         last attach that had them), for the composer's
//                         slash list
//   chatMetaProvider      the session's meta (busy, mode, model, effort,
//                         levels, ultraOk, …), for the model / effort sheet
//
// Actions go through the engine: `ref.read(chatSyncProvider(chat))` →
// `setEffort`, `setModel`, `setMode`, `send`, `allow`, `deny`, `interrupt`.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';

final chatCommandsProvider = Provider.autoDispose.family<List<SlashCommand>, ChatRef>(
  (ref, chat) => ref.watch(chatViewProvider(chat).select((v) => v.commands)),
);

final chatMetaProvider = Provider.autoDispose.family<Json?, ChatRef>(
  (ref, chat) => ref.watch(chatViewProvider(chat).select((v) => v.meta)),
);
