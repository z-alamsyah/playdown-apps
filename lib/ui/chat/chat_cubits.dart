// What other units read about a live chat, without drawing it:
//
//   ChatCommandsCubit     the session's slash commands (`cmds`, kept from the
//                         last attach that had them), for the composer's
//                         slash list
//   ChatMetaCubit         the session's meta (busy, mode, model, effort,
//                         levels, ultraOk, …), for the model / effort sheet
//
// Actions go through the engine: `context.read<ChatSync>(chat)` →
// `setEffort`, `setModel`, `setMode`, `send`, `allow`, `deny`, `interrupt`.

import '../../app/di/di.dart';
import '../../data/cubits.dart';

class ChatCommandsCubit extends ComputedCubit<List<SlashCommand>> {
  ChatCommandsCubit(Deps deps, ChatRef chat) : super(deps, (deps) => deps.select((ChatViewCubit c) => c.state.commands, chat));
}

class ChatMetaCubit extends ComputedCubit<Json?> {
  ChatMetaCubit(Deps deps, ChatRef chat) : super(deps, (deps) => deps.select((ChatViewCubit c) => c.state.meta, chat));
}

void registerChat(Deps deps) {
  deps.keyed<ChatCommandsCubit, ChatRef>(ChatCommandsCubit.new, temporary: true);
  deps.keyed<ChatMetaCubit, ChatRef>(ChatMetaCubit.new, temporary: true);
}
