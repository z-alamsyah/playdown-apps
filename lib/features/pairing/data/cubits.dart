// Entry point of the pairing core (W1-A). Screens start pairing through
// [PairStart]; tests put a fake starter in.

import '../../../app/di/di.dart';
import 'pairing.dart';

/// Starts a pairing run; same parameters as [startPairing].
typedef PairStarter =
    PairSession Function({
      required List<String> addrs,
      required String code,
      required String deviceName,
      required String platform,
    });

/// The real pairing ([startPairing]). In tests:
/// `put(PairStart(({required addrs, …}) => FakeSession()))`.
class PairStart extends Held<PairStarter> {
  const PairStart(super.it);
}

void registerPairingData(Deps deps) {
  deps.lazy<PairStart>((deps) => PairStart(startPairing));
}
