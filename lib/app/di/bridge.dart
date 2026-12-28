// While the app moves from Riverpod to BLoC: what moved features need from
// the ones that did not. Shrinks to nothing; then main.dart registers all.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../data/providers.dart';
import 'deps.dart';

/// Riverpod's container still owns these, and closes them.
Deps bridgedDeps(ProviderContainer c) => Deps()..lazy<LinkHub>((_) => c.read(linkHubProvider), dispose: (_) {});
