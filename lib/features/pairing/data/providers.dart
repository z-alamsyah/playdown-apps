// Riverpod entry points of the pairing core (W1-A). Screens start pairing
// through [pairStarterProvider]; tests override it with a fake starter.

import 'package:flutter_riverpod/flutter_riverpod.dart';

import 'pairing.dart';

/// Starts a pairing run; same parameters as [startPairing].
typedef PairStarter =
    PairSession Function({
      required List<String> addrs,
      required String code,
      required String deviceName,
      required String platform,
    });

/// The real pairing ([startPairing]). Override in tests:
/// `pairStarterProvider.overrideWithValue(({required addrs, …}) => FakeSession())`.
final pairStarterProvider = Provider<PairStarter>((ref) => startPairing);
