import CryptoKit
import Flutter
import UIKit
import UserNotifications
import XCTest

@testable import Runner

/// REL-2: the iOS side of the `pd/platform` and `pd/migration` channels
/// (ios/Runner/AppDelegate.swift, the PdIosCore block). The same checks run
/// on the Mac without a simulator: test/ios/swift/run_core_test.sh.
class RunnerTests: XCTestCase {
  private let key = SymmetricKey(data: Data(repeating: 0x11, count: 32))
  private let other = SymmetricKey(data: Data(repeating: 0x22, count: 32))

  func testSealedBoxRoundTripAndLayout() throws {
    for plain in ["pdt_0123456789abcdef", "", "tökén ✓"] {
      let boxed = try PdSealedBox.seal(plain, key: key)
      XCTAssertTrue(PdSealedBox.looksSealed(boxed))
      XCTAssertEqual(PdSealedBox.unseal(boxed, key: key), plain)
      // Android's layout: nonce12 ‖ ciphertext ‖ tag16.
      XCTAssertEqual(Data(base64Encoded: boxed)?.count, 12 + plain.utf8.count + 16)
      XCTAssertNil(PdSealedBox.unseal(boxed, key: other))
    }
  }

  func testSealedBoxRejectsWhatIsNotOurs() throws {
    let boxed = try PdSealedBox.seal("same", key: key)
    XCTAssertNotEqual(boxed, try PdSealedBox.seal("same", key: key), "fresh nonce per seal")
    var raw = Data(base64Encoded: boxed)!
    raw[raw.count - 1] ^= 0x01
    XCTAssertNil(PdSealedBox.unseal(raw.base64EncodedString(), key: key))
    XCTAssertNil(PdSealedBox.unseal("not base64 !!", key: key))
    XCTAssertNil(PdSealedBox.unseal(Data(count: 27).base64EncodedString(), key: key))
    XCTAssertNil(PdSealedBox.unseal("", key: key))
  }

  func testNotifyAnswers() {
    XCTAssertEqual(PdIosPolicy.notifyAnswerBeforeAsking(status: UNAuthorizationStatus.authorized.rawValue), "granted")
    XCTAssertEqual(PdIosPolicy.notifyAnswerBeforeAsking(status: UNAuthorizationStatus.provisional.rawValue), "granted")
    XCTAssertEqual(PdIosPolicy.notifyAnswerBeforeAsking(status: UNAuthorizationStatus.denied.rawValue), "permanentlyDenied")
    XCTAssertNil(PdIosPolicy.notifyAnswerBeforeAsking(status: UNAuthorizationStatus.notDetermined.rawValue))
    XCTAssertEqual(PdIosPolicy.notifyAnswerAfterAsking(granted: true, failed: false), "granted")
    XCTAssertEqual(PdIosPolicy.notifyAnswerAfterAsking(granted: false, failed: false), "permanentlyDenied")
    XCTAssertEqual(PdIosPolicy.notifyAnswerAfterAsking(granted: false, failed: true), "denied")
    // The raw values the core mirrors.
    XCTAssertEqual(PdIosPolicy.statusNotDetermined, UNAuthorizationStatus.notDetermined.rawValue)
    XCTAssertEqual(PdIosPolicy.statusDenied, UNAuthorizationStatus.denied.rawValue)
    XCTAssertEqual(PdIosPolicy.statusAuthorized, UNAuthorizationStatus.authorized.rawValue)
    XCTAssertEqual(PdIosPolicy.statusProvisional, UNAuthorizationStatus.provisional.rawValue)
    XCTAssertEqual(PdIosPolicy.statusEphemeral, UNAuthorizationStatus.ephemeral.rawValue)
  }

  func testFixedAnswersInAppOnly() {
    let pd = PdIosPolicy.channel, al = PdIosPolicy.alertsChannel, mig = PdIosPolicy.migrationChannel
    XCTAssertEqual(PdIosPolicy.fixed("batteryUnrestricted", on: pd), .bool(true))
    XCTAssertEqual(PdIosPolicy.fixed("openBatterySettings", on: pd), .bool(false))
    XCTAssertEqual(PdIosPolicy.fixed("postAlert", on: al), .string("unavailable"))
    XCTAssertEqual(PdIosPolicy.fixed("cancelAlert", on: al), .nothing)
    XCTAssertEqual(PdIosPolicy.fixed("activeAlerts", on: al), .emptyList)
    XCTAssertEqual(PdIosPolicy.fixed("canPostAlerts", on: al), .bool(false))
    XCTAssertEqual(PdIosPolicy.fixed("takeOpen", on: al), .nothing)
    XCTAssertEqual(PdIosPolicy.fixed("serviceRunning", on: al), .bool(false))
    XCTAssertEqual(PdIosPolicy.fixed("read", on: mig), .nothing)
    XCTAssertEqual(PdIosPolicy.fixed("drop", on: mig), .emptyList)
    XCTAssertNil(PdIosPolicy.fixed("somethingNew", on: pd))
    XCTAssertFalse(PdIosPolicy.serviceAnswer(on: true))
    XCTAssertTrue(PdIosPolicy.serviceAnswer(on: false))
  }

  /// The plugin over a real channel: in-app only answers reach Dart as values.
  func testAlertsChannelAnswersWithoutPosting() {
    let plugin = PdPlatformPlugin()
    let done = expectation(description: "answers")
    done.expectedFulfillmentCount = 3
    plugin.handleAlerts(FlutterMethodCall(methodName: "service", arguments: ["on": true, "text": "x", "count": 1])) {
      XCTAssertEqual($0 as? Bool, false)
      done.fulfill()
    }
    plugin.handleAlerts(FlutterMethodCall(methodName: "service", arguments: ["on": false, "text": "", "count": 0])) {
      XCTAssertEqual($0 as? Bool, true)
      done.fulfill()
    }
    plugin.handleAlerts(FlutterMethodCall(methodName: "postAlert", arguments: ["key": "c/s"])) {
      XCTAssertEqual($0 as? String, "unavailable")
      done.fulfill()
    }
    wait(for: [done], timeout: 2)
  }
}
