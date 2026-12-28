import CommonCrypto
import CryptoKit
import Flutter
import Network
import Security
import UIKit
import UserNotifications
import WebKit

@main
@objc class AppDelegate: FlutterAppDelegate {
  override func application(
    _ application: UIApplication,
    didFinishLaunchingWithOptions launchOptions: [UIApplication.LaunchOptionsKey: Any]?
  ) -> Bool {
    GeneratedPluginRegistrant.register(with: self)
    if let r = registrar(forPlugin: "PdPlatformPlugin") {
      PdPlatformPlugin.register(with: r)
    }
    return super.application(application, didFinishLaunchingWithOptions: launchOptions)
  }
}

/// The iOS side of the app's platform channels. Kept in this file so the
/// Xcode project needs no new source entry.
///
/// iOS answers every method the Android side answers, so Dart never meets a
/// missing method (REL-2 parity; test/ios/ios_channel_parity_test.dart
/// checks it against lib/ and the Kotlin):
/// - `pd/platform` (W1-B, W5-B; lib/platform/platform.dart,
///   settings_platform.dart): tokens at rest, device name, notification
///   permission = real work, same formats as Android; battery = fixed answers.
/// - `pd/alerts` (W6-B; lib/features/alerts/platform/alerts_channel.dart):
///   system notifications and the foreground service. D-15: alerts on iOS
///   are in-app only (banners and toasts) until the APNs relay (phase 6), so
///   nothing is posted and no service runs; no `UIBackgroundModes`. Dart
///   already uses NoAlertsPlatform on iOS; these answers match it.
/// - `pd/migration` (W7-A; lib/features/migration/tauri_source.dart): the
///   Tauri app never shipped on iOS, so there is nothing to import.
///
/// - `pd/browser` (lib/features/browser/data/browser_platform.dart): the proxy
///   the browser's pages load through (iOS 17), and clearing their data.
/// - `pd/files` (lib/features/downloads/data/file_saver.dart): files copied
///   from a computer, handed on through the share sheet.
/// - `pd/housekeeping` (lib/features/housekeeping/device.dart): memory and
///   free space, and clearing the web pages' cache.
///
/// Background: iOS suspends the app a few seconds after it leaves the screen;
/// the sockets then die without a close. The plugin holds one background task
/// ("grace") from the moment the app is backgrounded so Dart can finish what
/// is in flight (an Allow sent just before switching apps) and close its links
/// cleanly; Dart may end it early with `pd/platform endBackgroundGrace`, iOS
/// ends it at its limit (about 30 s). Back in front the links reconnect
/// (LinkHub.resumed, W6-C policy).
final class PdPlatformPlugin: NSObject, FlutterPlugin {
  private let queue = DispatchQueue(label: "pd.platform.keychain")
  private let filesQueue = DispatchQueue(label: "pd.files")
  private let downloads = PdDownloads()
  private var graceTask: UIBackgroundTaskIdentifier = .invalid
  private var channels: [FlutterMethodChannel] = []

  static func register(with registrar: FlutterPluginRegistrar) {
    let plugin = PdPlatformPlugin()
    let platform = FlutterMethodChannel(name: PdIosPolicy.channel, binaryMessenger: registrar.messenger())
    registrar.addMethodCallDelegate(plugin, channel: platform)
    let alerts = FlutterMethodChannel(name: PdIosPolicy.alertsChannel, binaryMessenger: registrar.messenger())
    alerts.setMethodCallHandler { [weak plugin] call, result in
      guard let plugin = plugin else { return result(FlutterMethodNotImplemented) }
      plugin.handleAlerts(call, result: result)
    }
    let migration = FlutterMethodChannel(name: PdIosPolicy.migrationChannel, binaryMessenger: registrar.messenger())
    migration.setMethodCallHandler { call, result in
      PdPlatformPlugin.answerFixed(call.method, on: PdIosPolicy.migrationChannel, result)
    }
    let browser = FlutterMethodChannel(name: PdIosPolicy.browserChannel, binaryMessenger: registrar.messenger())
    browser.setMethodCallHandler { [weak plugin] call, result in
      guard let plugin = plugin else { return result(FlutterMethodNotImplemented) }
      plugin.handleBrowser(call, result: result)
    }
    let files = FlutterMethodChannel(name: PdIosPolicy.filesChannel, binaryMessenger: registrar.messenger())
    files.setMethodCallHandler { [weak plugin] call, result in
      guard let plugin = plugin else { return result(FlutterMethodNotImplemented) }
      plugin.handleFiles(call, result: result)
    }
    let housekeeping = FlutterMethodChannel(name: PdIosPolicy.housekeepingChannel, binaryMessenger: registrar.messenger())
    housekeeping.setMethodCallHandler { [weak plugin] call, result in
      guard let plugin = plugin else { return result(FlutterMethodNotImplemented) }
      plugin.handleHousekeeping(call, result: result)
    }
    plugin.channels = [alerts, migration, browser, files, housekeeping]
    plugin.observeLifecycle()
  }

  deinit {
    NotificationCenter.default.removeObserver(self)
  }

  func handle(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    let v = args?["v"] as? String ?? ""
    switch call.method {
    case "seal":
      offMain(result) { try PdVault.seal(v) }
    case "unseal":
      offMain(result) { try PdVault.unseal(v) }
    case "deviceName":
      result(Self.deviceName())
    case "platformName":
      result("\(UIDevice.current.systemName) \(UIDevice.current.systemVersion)")
    case "canNotify":
      UNUserNotificationCenter.current().getNotificationSettings { s in
        let ok = PdIosPolicy.allowed(s.authorizationStatus.rawValue)
        DispatchQueue.main.async { result(ok) }
      }
    case "requestNotify":
      requestNotify(result)
    case "openNotificationSettings":
      openNotificationSettings()
      result(nil)
    case "endBackgroundGrace":
      endGrace()
      result(nil)
    default:
      Self.answerFixed(call.method, on: PdIosPolicy.channel, result)
    }
  }

  /// `pd/alerts` (W6-B contract). Nothing is posted on iOS (D-15).
  func handleAlerts(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "service":
      // NOTIF-4 foreground service: none on iOS. "As asked" only when asked
      // to stop (W6-C BackgroundService.set; NoAlertsPlatform answers !on).
      result(PdIosPolicy.serviceAnswer(on: args?["on"] as? Bool ?? false))
    case "appVisible":
      result(UIApplication.shared.applicationState != .background)
    default:
      Self.answerFixed(call.method, on: PdIosPolicy.alertsChannel, result)
    }
  }

  /// `pd/browser`: the WebViews of the app share the default data store.
  func handleBrowser(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    switch call.method {
    case "setProxy":
      guard #available(iOS 17.0, *),
            let port = (args?["port"] as? Int).flatMap({ NWEndpoint.Port(rawValue: UInt16(clamping: $0)) }), port.rawValue > 0
      else { return result(false) }
      var proxy = ProxyConfiguration(httpCONNECTProxy: .hostPort(host: "127.0.0.1", port: port))
      proxy.applyCredential(username: args?["user"] as? String ?? "", password: args?["password"] as? String ?? "")
      // Without the proxy a page fails instead of going out directly.
      proxy.allowFailover = false
      WKWebsiteDataStore.default().proxyConfigurations = [proxy]
      result(true)
    case "clearData":
      WKWebsiteDataStore.default().removeData(
        ofTypes: WKWebsiteDataStore.allWebsiteDataTypes(), modifiedSince: .distantPast
      ) { result(nil) }
    default:
      Self.answerFixed(call.method, on: PdIosPolicy.browserChannel, result)
    }
  }

  /// `pd/housekeeping`: bytes; nil = not known.
  func handleHousekeeping(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "ram":
      result(Int(ProcessInfo.processInfo.physicalMemory))
    case "used":
      result(Self.memoryFootprint())
    case "usage":
      // iOS counts network traffic per device, not per app: no rx / tx.
      var use = rusage()
      guard getrusage(RUSAGE_SELF, &use) == 0 else { return result(nil) }
      let ms = (Int(use.ru_utime.tv_sec) + Int(use.ru_stime.tv_sec)) * 1000
        + (Int(use.ru_utime.tv_usec) + Int(use.ru_stime.tv_usec)) / 1000
      var m: [String: Int] = ["cpu": ms]
      if let n = Self.memoryFootprint() { m["mem"] = n }
      result(m)
    case "free":
      let home = URL(fileURLWithPath: NSHomeDirectory())
      let v = try? home.resourceValues(forKeys: [.volumeAvailableCapacityKey])
      result(v?.volumeAvailableCapacity)
    case "clearWebCache":
      // Cookies and storage stay.
      WKWebsiteDataStore.default().removeData(
        ofTypes: [WKWebsiteDataTypeDiskCache, WKWebsiteDataTypeMemoryCache], modifiedSince: .distantPast
      ) { result(true) }
    default:
      Self.answerFixed(call.method, on: PdIosPolicy.housekeepingChannel, result)
    }
  }

  /// What iOS counts against the app (web pages run in processes of their own).
  private static func memoryFootprint() -> Int? {
    var info = task_vm_info_data_t()
    var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
    let kr = withUnsafeMutablePointer(to: &info) {
      $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
        task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count)
      }
    }
    return kr == KERN_SUCCESS ? Int(info.phys_footprint) : nil
  }

  /// `pd/files`: a downloaded file waits in the app's caches until the person
  /// says where to keep it (Files, Photos, another app) in the share sheet.
  func handleFiles(_ call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any]
    let id = args?["id"] as? Int ?? 0
    let uri = args?["uri"] as? String ?? ""
    switch call.method {
    case "create":
      let name = args?["name"] as? String ?? "file"
      onFiles(result) { try $0.create(name) }
    case "write":
      let bytes = (args?["bytes"] as? FlutterStandardTypedData)?.data ?? Data()
      onFiles(result) { try $0.write(id, bytes); return nil }
    case "finish":
      onFiles(result) { try $0.finish(id) }
    case "discard":
      onFiles(result) { $0.discard(id); return nil }
    case "open", "share":
      result(shareFile(uri))
    default:
      Self.answerFixed(call.method, on: PdIosPolicy.filesChannel, result)
    }
  }

  private func onFiles(_ result: @escaping FlutterResult, _ work: @escaping (PdDownloads) throws -> Any?) {
    filesQueue.async { [downloads] in
      do {
        let v = try work(downloads)
        DispatchQueue.main.async { result(v) }
      } catch {
        let e = error as NSError
        let under = e.userInfo[NSUnderlyingErrorKey] as? NSError
        let full = e.code == NSFileWriteOutOfSpaceError || e.code == Int(ENOSPC) || under?.code == Int(ENOSPC)
        DispatchQueue.main.async { result(FlutterError(code: full ? "full" : "failed", message: nil, details: nil)) }
      }
    }
  }

  private func shareFile(_ path: String) -> Bool {
    // No scenes: those began with iOS 13.
    let windows = UIApplication.shared.windows
    guard FileManager.default.fileExists(atPath: path),
          var top = (windows.first { $0.isKeyWindow } ?? windows.first)?.rootViewController
    else { return false }
    while let next = top.presentedViewController { top = next }
    let sheet = UIActivityViewController(activityItems: [URL(fileURLWithPath: path)], applicationActivities: nil)
    // iPad shows it as a popover, which needs a place.
    sheet.popoverPresentationController?.sourceView = top.view
    sheet.popoverPresentationController?.sourceRect = CGRect(x: top.view.bounds.maxX - 200, y: top.view.bounds.maxY - 80, width: 1, height: 1)
    top.present(sheet, animated: true)
    return true
  }

  private static func answerFixed(_ method: String, on channel: String, _ result: FlutterResult) {
    if let answer = PdIosPolicy.fixed(method, on: channel) {
      result(answer.value)
    } else {
      result(FlutterMethodNotImplemented)
    }
  }

  private func offMain(_ result: @escaping FlutterResult, _ work: @escaping () throws -> String?) {
    queue.async {
      do {
        let v = try work()
        DispatchQueue.main.async { result(v) }
      } catch let e as PdUnavailable {
        DispatchQueue.main.async { result(FlutterError(code: "unavailable", message: e.why, details: nil)) }
      } catch {
        DispatchQueue.main.async { result(FlutterError(code: "unavailable", message: "\(error)", details: nil)) }
      }
    }
  }

  // MARK: device

  /// iOS 16+ gives "iPhone" / "iPad" without a special entitlement; older
  /// versions give the name the user chose. Never empty (Android: the model).
  private static func deviceName() -> String {
    let n = UIDevice.current.name.trimmingCharacters(in: .whitespacesAndNewlines)
    if !n.isEmpty { return n }
    return UIDevice.current.userInterfaceIdiom == .pad ? "iPad" : "iPhone"
  }

  // MARK: notifications (permission only; nothing is posted on iOS, D-15)

  private func requestNotify(_ result: @escaping FlutterResult) {
    let center = UNUserNotificationCenter.current()
    center.getNotificationSettings { s in
      let status = s.authorizationStatus.rawValue
      if let now = PdIosPolicy.notifyAnswerBeforeAsking(status: status) {
        DispatchQueue.main.async { result(now) }
        return
      }
      center.requestAuthorization(options: [.alert, .sound, .badge]) { ok, err in
        let answer = PdIosPolicy.notifyAnswerAfterAsking(granted: ok, failed: err != nil)
        DispatchQueue.main.async { result(answer) }
      }
    }
  }

  private func openNotificationSettings() {
    var s = UIApplication.openSettingsURLString
    if #available(iOS 16.0, *) { s = UIApplication.openNotificationSettingsURLString }
    if let url = URL(string: s) { UIApplication.shared.open(url) }
  }

  // MARK: background grace (D-15: in-app only, no background modes)

  private func observeLifecycle() {
    let nc = NotificationCenter.default
    nc.addObserver(self, selector: #selector(didEnterBackground),
                   name: UIApplication.didEnterBackgroundNotification, object: nil)
    nc.addObserver(self, selector: #selector(willEnterForeground),
                   name: UIApplication.willEnterForegroundNotification, object: nil)
  }

  @objc private func didEnterBackground() {
    guard graceTask == .invalid else { return }
    graceTask = UIApplication.shared.beginBackgroundTask(withName: "pd.link.grace") { [weak self] in
      self?.endGrace()
    }
  }

  @objc private func willEnterForeground() {
    endGrace()
  }

  private func endGrace() {
    guard graceTask != .invalid else { return }
    UIApplication.shared.endBackgroundTask(graceTask)
    graceTask = .invalid
  }
}

/// Tokens at rest. Sealed format = Android's (PdPlatformChannel.kt):
/// base64(nonce12 ‖ ciphertext ‖ tag16), AES-256-GCM, so the Dart store and a
/// sealed value look the same on both. The key is a random 256-bit key in the
/// Keychain (service `playdown-tokens`, this device only, readable after the
/// first unlock): a backup restored to another phone cannot unseal, as on
/// Android, and the computer has to be paired again.
enum PdVault {
  private static let keyService = "playdown-tokens"
  private static let keyAccount = "aes-gcm-key"

  private static func keyQuery() -> [String: Any] {
    return [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: keyService,
      kSecAttrAccount as String: keyAccount,
    ]
  }

  /// The stored key; nil when there is none. Throws when the Keychain cannot
  /// be read now (for example before the first unlock after a restart).
  private static func existingKey() throws -> Data? {
    var q = keyQuery()
    q[kSecReturnData as String] = true
    q[kSecMatchLimit as String] = kSecMatchLimitOne
    var out: CFTypeRef?
    let st = SecItemCopyMatching(q as CFDictionary, &out)
    if st == errSecItemNotFound { return nil }
    guard st == errSecSuccess, let data = out as? Data, data.count == 32 else {
      throw PdUnavailable(why: "keychain read \(st)")
    }
    return data
  }

  private static func newKey() throws -> Data {
    let key = try PdGcm.random(32)
    var q = keyQuery()
    q[kSecValueData as String] = key
    q[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    let st = SecItemAdd(q as CFDictionary, nil)
    if st == errSecDuplicateItem, let k = try existingKey() { return k }
    guard st == errSecSuccess else { throw PdUnavailable(why: "keychain add \(st)") }
    return key
  }

  static func seal(_ plain: String) throws -> String {
    let key = try existingKey() ?? newKey()
    return try PdSealedBox.seal(plain, key: key)
  }

  /// nil when it can never be unsealed (no key, or not sealed with this key).
  static func unseal(_ boxed: String) throws -> String? {
    guard PdSealedBox.looksSealed(boxed) else { return nil }
    guard let key = try existingKey() else { return nil }
    return PdSealedBox.unseal(boxed, key: key)
  }
}

/// Files on their way from a computer (`pd/files`), used on one queue. Each is
/// in a folder of its own in the caches, so it keeps its name.
final class PdDownloads {
  private var open: [Int: (url: URL, fd: Int32)] = [:]
  private var ids = 0
  private let home = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
    .appendingPathComponent("Downloads", isDirectory: true)

  func create(_ name: String) throws -> Int {
    clearOld()
    let dir = home.appendingPathComponent(UUID().uuidString, isDirectory: true)
    try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    let url = dir.appendingPathComponent(name.replacingOccurrences(of: "/", with: "_"))
    let fd = Darwin.open(url.path, O_WRONLY | O_CREAT | O_TRUNC, 0o644)
    if fd < 0 { throw Self.failure() }
    ids += 1
    open[ids] = (url, fd)
    return ids
  }

  func write(_ id: Int, _ bytes: Data) throws {
    guard let file = open[id] else { throw CocoaError(.fileNoSuchFile) }
    // Not FileHandle: before iOS 13.4 a full disk ends the app there.
    try bytes.withUnsafeBytes { (b: UnsafeRawBufferPointer) in
      var done = 0
      while done < b.count {
        let n = Darwin.write(file.fd, b.baseAddress! + done, b.count - done)
        if n < 0 {
          if errno == EINTR { continue }
          throw Self.failure()
        }
        done += n
      }
    }
  }

  private static func failure() -> NSError {
    return NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
  }

  func finish(_ id: Int) throws -> [String: String] {
    guard let file = open.removeValue(forKey: id) else { throw CocoaError(.fileNoSuchFile) }
    if close(file.fd) != 0 { throw Self.failure() }
    return ["uri": file.url.path, "name": file.url.lastPathComponent]
  }

  func discard(_ id: Int) {
    guard let file = open.removeValue(forKey: id) else { return }
    close(file.fd)
    try? FileManager.default.removeItem(at: file.url.deletingLastPathComponent())
  }

  /// Copies nobody will ask for any more: the person kept them, or did not.
  private func clearOld() {
    let busy = Set(open.values.map { $0.url.deletingLastPathComponent().lastPathComponent })
    let key = URLResourceKey.contentModificationDateKey
    let all = (try? FileManager.default.contentsOfDirectory(at: home, includingPropertiesForKeys: [key])) ?? []
    for dir in all where !busy.contains(dir.lastPathComponent) {
      let made = (try? dir.resourceValues(forKeys: [key]))?.contentModificationDate ?? .distantPast
      if made < Date(timeIntervalSinceNow: -24 * 3600) { try? FileManager.default.removeItem(at: dir) }
    }
  }
}

// MARK: - BEGIN PdIosCore
// Pure Swift + CryptoKit / CommonCrypto, no Flutter / UIKit: test/ios/swift/run_core_test.sh
// compiles this block on the Mac and checks it, RunnerTests checks it in Xcode.

struct PdUnavailable: Error {
  let why: String
}

/// The AES-256-GCM box shared with Android: base64(nonce12 ‖ ciphertext ‖ tag16).
enum PdSealedBox {
  static let nonceBytes = 12
  static let tagBytes = 16

  static func seal(_ plain: String, key: Data) throws -> String {
    guard #available(iOS 13.0, macOS 10.15, *) else {
      return try PdGcm.seal(Data(plain.utf8), key: key, nonce: PdGcm.random(nonceBytes)).base64EncodedString()
    }
    do {
      let box = try AES.GCM.seal(Data(plain.utf8), using: SymmetricKey(data: key))
      guard let combined = box.combined else { throw PdUnavailable(why: "seal") }
      return combined.base64EncodedString()
    } catch let e as PdUnavailable {
      throw e
    } catch {
      throw PdUnavailable(why: "seal \(error)")
    }
  }

  /// True when [boxed] has the shape of a sealed value (base64, room for the
  /// nonce and the tag). An empty secret seals to exactly nonce + tag.
  static func looksSealed(_ boxed: String) -> Bool {
    guard let raw = Data(base64Encoded: boxed) else { return false }
    return raw.count >= nonceBytes + tagBytes
  }

  /// nil when it is not ours: bad base64, too short, or another key / changed data.
  static func unseal(_ boxed: String, key: Data) -> String? {
    guard let raw = Data(base64Encoded: boxed), raw.count >= nonceBytes + tagBytes else { return nil }
    guard #available(iOS 13.0, macOS 10.15, *) else {
      return PdGcm.open(raw, key: key).flatMap { String(data: $0, encoding: .utf8) }
    }
    do {
      let box = try AES.GCM.SealedBox(combined: raw)
      let plain = try AES.GCM.open(box, using: SymmetricKey(data: key))
      return String(data: plain, encoding: .utf8)
    } catch {
      return nil
    }
  }
}

/// AES-256-GCM for iOS 12, which has no CryptoKit: the system's AES
/// (CommonCrypto) for the blocks, and the counter mode and the tag of NIST
/// SP 800-38D here. No extra data, 12-byte nonce, 16-byte tag. For tokens of
/// a few bytes only: the tag is worked out bit by bit.
/// test/ios/swift checks it against CryptoKit and Android's javax.crypto.
enum PdGcm {
  static func random(_ n: Int) throws -> Data {
    var d = Data(count: n)
    let st = d.withUnsafeMutableBytes { SecRandomCopyBytes(kSecRandomDefault, n, $0.baseAddress!) }
    guard st == errSecSuccess else { throw PdUnavailable(why: "random \(st)") }
    return d
  }

  /// nonce ‖ ciphertext ‖ tag.
  static func seal(_ plain: Data, key: Data, nonce: Data) throws -> Data {
    guard let out = crypt([UInt8](plain), key: key, nonce: [UInt8](nonce)),
          let t = tag(out, key: key, nonce: [UInt8](nonce))
    else { throw PdUnavailable(why: "seal") }
    return nonce + Data(out) + Data(t)
  }

  /// nil when the tag does not fit: another key, or changed.
  static func open(_ box: Data, key: Data) -> Data? {
    let b = [UInt8](box)
    guard b.count >= 28 else { return nil }
    let nonce = Array(b[0..<12]), ct = Array(b[12..<(b.count - 16)]), had = b[(b.count - 16)...]
    guard let t = tag(ct, key: key, nonce: nonce) else { return nil }
    // Every byte is looked at, whichever is wrong.
    var diff: UInt8 = 0
    for (x, y) in zip(t, had) { diff |= x ^ y }
    guard diff == 0, let plain = crypt(ct, key: key, nonce: nonce) else { return nil }
    return Data(plain)
  }

  /// One or more whole blocks through AES.
  private static func aes(_ blocks: [UInt8], key: Data) -> [UInt8]? {
    guard key.count == kCCKeySizeAES256 else { return nil }
    var out = [UInt8](repeating: 0, count: blocks.count)
    var n = 0
    let k = [UInt8](key)
    let st = CCCrypt(CCOperation(kCCEncrypt), CCAlgorithm(kCCAlgorithmAES), CCOptions(kCCOptionECBMode),
                     k, k.count, nil, blocks, blocks.count, &out, out.count, &n)
    return st == kCCSuccess && n == blocks.count ? out : nil
  }

  private static func counter(_ nonce: [UInt8], _ i: UInt32) -> [UInt8] {
    return nonce + [UInt8(truncatingIfNeeded: i >> 24), UInt8(truncatingIfNeeded: i >> 16),
                    UInt8(truncatingIfNeeded: i >> 8), UInt8(truncatingIfNeeded: i)]
  }

  /// Counter mode from 2 on (1 is the tag's).
  private static func crypt(_ data: [UInt8], key: Data, nonce: [UInt8]) -> [UInt8]? {
    if data.isEmpty { return [] }
    var blocks = [UInt8]()
    for i in 0..<((data.count + 15) / 16) { blocks += counter(nonce, UInt32(i) + 2) }
    guard let pad = aes(blocks, key: key) else { return nil }
    return zip(data, pad).map { $0 ^ $1 }
  }

  private static func tag(_ ct: [UInt8], key: Data, nonce: [UInt8]) -> [UInt8]? {
    guard let h = aes([UInt8](repeating: 0, count: 16), key: key), let last = aes(counter(nonce, 1), key: key)
    else { return nil }
    var data = ct + [UInt8](repeating: 0, count: (16 - ct.count % 16) % 16)
    data += [UInt8](repeating: 0, count: 8) // no extra data
    let bits = UInt64(ct.count) * 8
    for s in stride(from: 56, through: 0, by: -8) { data.append(UInt8(truncatingIfNeeded: bits >> UInt64(s))) }
    let hh = (word(h, 0), word(h, 8))
    var y: (UInt64, UInt64) = (0, 0)
    for i in stride(from: 0, to: data.count, by: 16) {
      y = times((y.0 ^ word(data, i), y.1 ^ word(data, i + 8)), hh)
    }
    var out = [UInt8]()
    for w in [y.0, y.1] { for s in stride(from: 56, through: 0, by: -8) { out.append(UInt8(truncatingIfNeeded: w >> UInt64(s))) } }
    return zip(out, last).map { $0 ^ $1 }
  }

  private static func word(_ b: [UInt8], _ at: Int) -> UInt64 {
    return b[at..<(at + 8)].reduce(0) { $0 << 8 | UInt64($1) }
  }

  /// The product in GF(2^128), without branches on secret bits.
  private static func times(_ x: (UInt64, UInt64), _ y: (UInt64, UInt64)) -> (UInt64, UInt64) {
    var z: (UInt64, UInt64) = (0, 0), v = y
    for i in 0..<128 {
      let bit = (i < 64 ? x.0 >> UInt64(63 - i) : x.1 >> UInt64(127 - i)) & 1
      let take = 0 &- bit
      z = (z.0 ^ (v.0 & take), z.1 ^ (v.1 & take))
      let carry = 0 &- (v.1 & 1)
      v = ((v.0 >> 1) ^ (carry & 0xE100_0000_0000_0000), v.1 >> 1 | v.0 << 63)
    }
    return z
  }
}

/// A fixed answer to a method iOS does not implement for real.
enum PdFixedAnswer: Equatable {
  case nothing
  case bool(Bool)
  case string(String)
  case emptyList

  /// The value handed to Flutter (`nil` → Dart `null`).
  var value: Any? {
    switch self {
    case .nothing: return nil
    case .bool(let b): return b
    case .string(let t): return t
    case .emptyList: return [String]()
    }
  }
}

/// What iOS answers beyond the real work. One place, so the parity test can
/// read it and a new Android method is one line here.
enum PdIosPolicy {
  static let channel = "pd/platform"
  static let alertsChannel = "pd/alerts"
  static let migrationChannel = "pd/migration"
  static let browserChannel = "pd/browser"
  static let filesChannel = "pd/files"
  static let housekeepingChannel = "pd/housekeeping"

  /// Methods with real work on iOS, per channel (the cases of `handle` for
  /// pd/platform, `handleAlerts` for pd/alerts, `handleBrowser` for pd/browser).
  static let implemented: [String: [String]] = [
    channel: [
      "seal", "unseal", "deviceName", "platformName",
      "canNotify", "requestNotify", "openNotificationSettings",
      "endBackgroundGrace",
    ],
    alertsChannel: ["service", "appVisible"],
    migrationChannel: [],
    browserChannel: ["setProxy", "clearData"],
    filesChannel: ["create", "write", "finish", "discard", "open", "share"],
    housekeepingChannel: ["ram", "used", "usage", "free", "clearWebCache"],
  ]

  /// Android-only methods and their iOS answer, per channel.
  static let fixedAnswers: [String: [String: PdFixedAnswer]] = [
    channel: [
      // SET-2 battery (W5-B settings_platform.dart): iOS has no per-app
      // battery exemption, and links do not run in the background (D-15),
      // so nothing is "restricted" and there is no page to open.
      "batteryUnrestricted": .bool(true),
      "openBatterySettings": .bool(false),
      // Quick button (quick_bar.dart): the system back gesture is Android's.
      "gestureExclusion": .nothing,
    ],
    alertsChannel: [
      // NOTIF-3 system notifications: in-app only on iOS (D-15). Never
      // posted ("unavailable" → PostOutcome.unavailable, as NoAlertsPlatform),
      // so nothing to take back, nothing showing, nothing tapped.
      "postAlert": .string("unavailable"),
      "cancelAlert": .nothing,
      "cancelAllAlerts": .nothing,
      "activeAlerts": .emptyList,
      "canPostAlerts": .bool(false),
      "takeOpen": .nothing,
      // NOTIF-4: no foreground service on iOS.
      "serviceRunning": .bool(false),
    ],
    migrationChannel: [
      // REL-1 (W7-A tauri_source.dart): nothing to import, nothing dropped.
      "read": .nothing,
      "drop": .emptyList,
    ],
    browserChannel: [
      // The plugin tells itself when a page's process ended (page.dart).
      "guard": .bool(false),
    ],
    filesChannel: [:],
    housekeepingChannel: [:],
  ]

  static func fixed(_ method: String, on channel: String) -> PdFixedAnswer? {
    return fixedAnswers[channel]?[method]
  }

  /// `service {on}`: true when the phone is now as asked. There is no
  /// service on iOS, so "off" is always true and "on" always false.
  static func serviceAnswer(on: Bool) -> Bool {
    return !on
  }

  // UNAuthorizationStatus raw values (stable since iOS 10/12/14).
  static let statusNotDetermined = 0
  static let statusDenied = 1
  static let statusAuthorized = 2
  static let statusProvisional = 3
  static let statusEphemeral = 4

  /// True when a notification posted now would show (the `canNotify` answer).
  static func allowed(_ status: Int) -> Bool {
    return status == statusAuthorized || status == statusProvisional || status == statusEphemeral
  }

  /// The `requestNotify` answer without showing the dialog; nil = ask now.
  /// iOS shows the dialog once per install: after a refusal only Settings
  /// can turn notifications on.
  static func notifyAnswerBeforeAsking(status: Int) -> String? {
    if allowed(status) { return "granted" }
    if status == statusDenied { return "permanentlyDenied" }
    return nil
  }

  /// The answer after the dialog: a refusal is final on iOS; a failure to show
  /// it is a plain refusal (may be asked again).
  static func notifyAnswerAfterAsking(granted: Bool, failed: Bool) -> String {
    if granted { return "granted" }
    return failed ? "denied" : "permanentlyDenied"
  }
}
// MARK: - END PdIosCore
