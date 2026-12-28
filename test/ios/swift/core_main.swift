// Host-side checks of the PdIosCore block of ios/Runner/AppDelegate.swift
// (REL-2). run_core_test.sh cuts the block out of the Swift file, compiles it
// with this file for macOS and runs:
//   core_test selftest                -> "ok N checks" or exits 1
//   core_test seal <keyhex> <plain>   -> boxed value (Android sealed format)
//   core_test unseal <keyhex> <boxed> -> plain value, or "<nil>"
import CryptoKit
import Foundation

func keyFromHex(_ hex: String) -> Data {
  var bytes = [UInt8]()
  var i = hex.startIndex
  while i < hex.endIndex {
    let j = hex.index(i, offsetBy: 2)
    bytes.append(UInt8(hex[i..<j], radix: 16)!)
    i = j
  }
  return Data(bytes)
}

var checks = 0
var failures = [String]()

func check(_ ok: Bool, _ what: String) {
  checks += 1
  if !ok { failures.append(what) }
}

func selftest() {
  let key = keyFromHex(String(repeating: "11", count: 32))
  let other = keyFromHex(String(repeating: "22", count: 32))

  // Round trip, including an empty secret and non-ASCII text.
  for plain in ["pdt_0123456789abcdef", "", "tökén ✓ 日本"] {
    let boxed = try! PdSealedBox.seal(plain, key: key)
    check(PdSealedBox.looksSealed(boxed), "looksSealed(\(plain.debugDescription))")
    check(PdSealedBox.unseal(boxed, key: key) == plain, "round trip \(plain.debugDescription)")
    let raw = Data(base64Encoded: boxed)!
    check(raw.count == 12 + plain.utf8.count + 16, "layout nonce12 ‖ ct ‖ tag16 for \(plain.debugDescription)")
    check(PdSealedBox.unseal(boxed, key: other) == nil, "other key → nil for \(plain.debugDescription)")
  }

  // iOS 12's own AES-GCM gives the same bytes as CryptoKit, and each opens the other's.
  for n in [0, 1, 15, 16, 17, 31, 32, 33, 43, 64, 100, 255, 1000] {
    for _ in 0..<20 {
      let k = try! PdGcm.random(32), nonce = try! PdGcm.random(12), plain = n == 0 ? Data() : try! PdGcm.random(n)
      let mine = try! PdGcm.seal(plain, key: k, nonce: nonce)
      let theirs = try! AES.GCM.seal(plain, using: SymmetricKey(data: k), nonce: AES.GCM.Nonce(data: nonce)).combined!
      check(mine == theirs, "GCM of \(n) bytes is CryptoKit's")
      check(PdGcm.open(theirs, key: k) == plain, "GCM opens CryptoKit's \(n) bytes")
      var bad = mine
      bad[Int.random(in: 0..<bad.count)] ^= 1 << UInt8.random(in: 0..<8)
      check(PdGcm.open(bad, key: k) == nil, "GCM: a changed bit in \(n) bytes → nil")
      check(PdGcm.open(mine, key: nonce + nonce + nonce.prefix(8)) == nil, "GCM: another key → nil")
    }
  }
  check(PdGcm.open(Data(count: 27), key: key) == nil, "GCM: too short → nil")

  // A fresh nonce per seal.
  let a = try! PdSealedBox.seal("same", key: key)
  let b = try! PdSealedBox.seal("same", key: key)
  check(a != b, "fresh nonce per seal")

  // Changed data → nil (never a crash, never garbage).
  var raw = Data(base64Encoded: a)!
  raw[raw.count - 1] ^= 0x01
  check(PdSealedBox.unseal(raw.base64EncodedString(), key: key) == nil, "tampered tag → nil")
  var raw2 = Data(base64Encoded: a)!
  raw2[0] ^= 0x01
  check(PdSealedBox.unseal(raw2.base64EncodedString(), key: key) == nil, "tampered nonce → nil")

  // Not ours.
  check(PdSealedBox.unseal("not base64 !!", key: key) == nil, "bad base64 → nil")
  check(!PdSealedBox.looksSealed("not base64 !!"), "bad base64 not sealed")
  check(PdSealedBox.unseal(Data(count: 27).base64EncodedString(), key: key) == nil, "27 bytes → nil")
  check(!PdSealedBox.looksSealed(Data(count: 27).base64EncodedString()), "27 bytes not sealed")
  check(PdSealedBox.looksSealed(Data(count: 28).base64EncodedString()), "28 bytes has the shape")
  check(PdSealedBox.unseal("", key: key) == nil, "empty → nil")

  // Notification permission answers (requestNotify contract: granted | denied | permanentlyDenied).
  check(PdIosPolicy.allowed(PdIosPolicy.statusAuthorized), "authorized allowed")
  check(PdIosPolicy.allowed(PdIosPolicy.statusProvisional), "provisional allowed")
  check(PdIosPolicy.allowed(PdIosPolicy.statusEphemeral), "ephemeral allowed")
  check(!PdIosPolicy.allowed(PdIosPolicy.statusDenied), "denied not allowed")
  check(!PdIosPolicy.allowed(PdIosPolicy.statusNotDetermined), "not determined not allowed")
  check(PdIosPolicy.notifyAnswerBeforeAsking(status: PdIosPolicy.statusAuthorized) == "granted", "authorized → granted")
  check(PdIosPolicy.notifyAnswerBeforeAsking(status: PdIosPolicy.statusDenied) == "permanentlyDenied", "denied → permanentlyDenied")
  check(PdIosPolicy.notifyAnswerBeforeAsking(status: PdIosPolicy.statusNotDetermined) == nil, "not determined → ask")
  check(PdIosPolicy.notifyAnswerAfterAsking(granted: true, failed: false) == "granted", "yes → granted")
  check(PdIosPolicy.notifyAnswerAfterAsking(granted: false, failed: false) == "permanentlyDenied", "no → permanentlyDenied")
  check(PdIosPolicy.notifyAnswerAfterAsking(granted: false, failed: true) == "denied", "error → denied")

  // Fixed answers (D-15 in-app only; REL-2 battery hidden; REL-1 Android only).
  let pd = PdIosPolicy.channel, al = PdIosPolicy.alertsChannel, mig = PdIosPolicy.migrationChannel
  check(PdIosPolicy.fixed("batteryUnrestricted", on: pd) == .bool(true), "batteryUnrestricted → true")
  check(PdIosPolicy.fixed("openBatterySettings", on: pd) == .bool(false), "openBatterySettings → false")
  check(PdIosPolicy.fixed("postAlert", on: al) == .string("unavailable"), "postAlert → unavailable (not posted)")
  check(PdIosPolicy.fixed("cancelAlert", on: al) == .nothing, "cancelAlert → null")
  check(PdIosPolicy.fixed("cancelAllAlerts", on: al) == .nothing, "cancelAllAlerts → null")
  check(PdIosPolicy.fixed("activeAlerts", on: al) == .emptyList, "activeAlerts → []")
  check(PdIosPolicy.fixed("canPostAlerts", on: al) == .bool(false), "canPostAlerts → false")
  check(PdIosPolicy.fixed("takeOpen", on: al) == .nothing, "takeOpen → null")
  check(PdIosPolicy.fixed("serviceRunning", on: al) == .bool(false), "serviceRunning → false")
  check(PdIosPolicy.fixed("postAlert", on: pd) == nil, "postAlert is not a pd/platform method")
  check(PdIosPolicy.fixed("read", on: mig) == .nothing, "pd/migration read → null")
  check(PdIosPolicy.fixed("drop", on: mig) == .emptyList, "pd/migration drop → []")
  check(PdIosPolicy.fixed("read", on: pd) == nil, "read is not a pd/platform method")
  check(PdIosPolicy.fixed("seal", on: pd) == nil, "seal is real work, not fixed")
  check(PdIosPolicy.fixed("somethingNew", on: pd) == nil, "unknown → notImplemented")
  check(PdIosPolicy.fixed("postAlert", on: "pd/other") == nil, "unknown channel → nil")
  check(PdIosPolicy.serviceAnswer(on: true) == false, "service on → false (no service on iOS)")
  check(PdIosPolicy.serviceAnswer(on: false) == true, "service off → true (as asked)")
  check(PdFixedAnswer.nothing.value == nil, "nothing → nil")
  check((PdFixedAnswer.bool(true).value as? Bool) == true, "bool value")
  check((PdFixedAnswer.string("x").value as? String) == "x", "string value")
  check((PdFixedAnswer.emptyList.value as? [String])?.isEmpty == true, "empty list value")
  for (ch, methods) in PdIosPolicy.implemented {
    for m in methods {
      check(PdIosPolicy.fixed(m, on: ch) == nil, "\(ch) \(m) both implemented and fixed")
    }
  }
  check(PdIosPolicy.implemented[al] == ["service", "appVisible"], "pd/alerts real work: service, appVisible")
  check(Set(PdIosPolicy.implemented.keys) == Set(PdIosPolicy.fixedAnswers.keys), "same channels in both tables")

  check(PdIosPolicy.channel == "pd/platform" && al == "pd/alerts" && mig == "pd/migration", "channel names")
}

let args = CommandLine.arguments
switch args.count > 1 ? args[1] : "selftest" {
case "seal":
  print(try! PdSealedBox.seal(args[3], key: keyFromHex(args[2])))
case "unseal":
  print(PdSealedBox.unseal(args[3], key: keyFromHex(args[2])) ?? "<nil>")
default:
  selftest()
  if failures.isEmpty {
    print("ok \(checks) checks")
  } else {
    for f in failures { print("FAIL \(f)") }
    exit(1)
  }
}
