import CryptoKit
import FaceTagrSDKBridge
import Flutter
import UIKit

final class FaceTagrFlutterChannelHandler {
  private let channelName: String
  private let workerQueue: DispatchQueue
  private let engine: FaceTagrSDKWrapper

  init(
    channelName: String = "com.facetagr.sample/sdk",
    workerQueue: DispatchQueue = DispatchQueue(label: "com.facetagr.sample.worker", qos: .userInitiated),
    engine: FaceTagrSDKWrapper = FaceTagrSDKWrapper()
  ) {
    self.channelName = channelName
    self.workerQueue = workerQueue
    self.engine = engine
    // Older sample versions kept these values in plaintext UserDefaults.
    SampleKeychain.migrateFromUserDefaults(keys: Self.storedKeys)
  }

  func register(binaryMessenger: FlutterBinaryMessenger) {
    let channel = FlutterMethodChannel(name: channelName, binaryMessenger: binaryMessenger)
    channel.setMethodCallHandler { [weak self] call, result in
      self?.handle(call: call, result: result)
    }
  }

  private func handle(call: FlutterMethodCall, result: @escaping FlutterResult) {
    switch call.method {
    case "initialize":
      initialize(call: call, result: result)
    case "deviceInfo":
      deviceInfo(result: result)
    case "getStoredDeviceToken":
      result(SampleKeychain.string(forKey: Self.deviceTokenKey))
    case "storeDeviceToken":
      storeDeviceToken(call: call, result: result)
    case "getRegistrationConfig":
      // The client secret never crosses the channel: `hasSavedCredentials` says
      // whether the Keychain holds it, and signRegistrationRequest uses it.
      var config: [String: Any] = [:]
      if let value = SampleKeychain.string(forKey: Self.apiURLKey) { config["apiUrl"] = value }
      if let value = SampleKeychain.string(forKey: Self.clientIDKey) { config["clientId"] = value }
      config["hasSavedCredentials"] =
        SampleKeychain.string(forKey: Self.clientSecretKey)?.isEmpty == false &&
        SampleKeychain.string(forKey: Self.otpKey)?.isEmpty == false
      result(config)
    case "signRegistrationRequest":
      signRegistrationRequest(call: call, result: result)
    case "storeRegistrationConfig":
      storeRegistrationConfig(call: call, result: result)
    case "registerFace":
      registerFace(call: call, result: result)
    case "registerFaceAndExportTemplate":
      registerFaceAndExportTemplate(call: call, result: result)
    case "deleteFace":
      deleteFace(call: call, result: result)
    case "updateEnrollmentLimit":
      updateEnrollmentLimit(call: call, result: result)
    case "updateSettings":
      updateSettings(call: call, result: result)
    case "restoreFaceTemplate":
      restoreFaceTemplate(call: call, result: result)
    case "saveModelFiles":
      saveModelFiles(call: call, result: result)
    case "getDevicePublicKey":
      workerQueue.async { [weak self] in
        let key = self?.engine.devicePublicKey()
        DispatchQueue.main.async { result(key) }
      }
    case "saveDataToken":
      let dataToken = (call.arguments as? [String: Any])?["dataToken"] as? String
      workerQueue.async { [weak self] in
        guard let self else { return }
        let output = self.engine.saveDataToken(dataToken)
        DispatchQueue.main.async { result(["success": output.hasPrefix("1001|"), "message": output]) }
      }
    case "shutdown":
      workerQueue.async { [weak self] in
        self?.engine.shutdownEngine()
        DispatchQueue.main.async { result(nil) }
      }
    case "analyzeFrame":
      analyzeFrame(call: call, result: result)
    default:
      result(FlutterMethodNotImplemented)
    }
  }

  private func initialize(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard
      let args = call.arguments as? [String: Any],
      let licenseToken = args["licenseToken"] as? String
    else {
      result(FlutterError(code: "invalid_args", message: "License token is required", details: nil))
      return
    }
    workerQueue.async { [weak self] in
      guard let self else { return }
      let refreshToken = (args["refreshToken"] as? String)?.trimmingCharacters(in: .whitespacesAndNewlines)
      let initResult = self.engine.initializeEngine(withLicense: licenseToken, refreshToken: refreshToken)
      let success = initResult.hasPrefix("1001|")
      DispatchQueue.main.async {
        result([
          "success": success,
          "message": success ? "SDK ready. Setup is complete and ready for reuse." : initResult,
        ])
      }
    }
  }

  private func deviceInfo(result: @escaping FlutterResult) {
    let device = UIDevice.current
    result([
      "deviceUuid": device.identifierForVendor?.uuidString ?? "",
      "deviceName": device.name.replacingOccurrences(of: " ", with: "_"),
      "deviceModel": device.model.replacingOccurrences(of: " ", with: "_"),
      "deviceType": "iOS",
      "appVersion": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "",
    ])
  }

  private func storeDeviceToken(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let token = args["deviceToken"] as? String,
          !token.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      result(FlutterError(code: "invalid_args", message: "DeviceToken is required", details: nil))
      return
    }
    guard SampleKeychain.set(token.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.deviceTokenKey) else {
      result(FlutterError(code: "storage_failed", message: "Unable to save DeviceToken to the Keychain", details: nil))
      return
    }
    result(true)
  }

  private func storeRegistrationConfig(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let apiUrl = args["apiUrl"] as? String,
          let clientId = args["clientId"] as? String,
          let clientSecret = args["clientSecret"] as? String,
          let otp = args["otp"] as? String,
          !apiUrl.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          !clientId.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          !clientSecret.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
          !otp.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      result(FlutterError(code: "invalid_args", message: "Registration configuration is incomplete", details: nil))
      return
    }
    if let reason = RegistrationAPIPolicy.rejectionReason(for: apiUrl) {
      result(FlutterError(code: "invalid_args", message: reason, details: nil))
      return
    }
    let saved = [
      SampleKeychain.set(apiUrl.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.apiURLKey),
      SampleKeychain.set(clientId.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.clientIDKey),
      SampleKeychain.set(clientSecret.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.clientSecretKey),
      SampleKeychain.set(otp.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.otpKey),
    ].allSatisfy { $0 }
    guard saved else {
      result(FlutterError(code: "storage_failed", message: "Unable to save registration settings to the Keychain", details: nil))
      return
    }
    result(true)
  }

  /// Computes the registration `Hash` (SHA-512 of clientId + utcDateTime +
  /// requestId + secret) so Dart never needs the saved secret. A blank
  /// `clientSecret` / `otp` argument means "use the saved value". Returns the
  /// hash and the OTP to put in the request as `AccessCode`.
  private func signRegistrationRequest(call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    func value(_ key: String) -> String {
      (args[key] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    }
    let clientId = value("clientId")
    let utcDateTime = value("utcDateTime")
    let requestId = value("requestId")
    let clientSecret = value("clientSecret").isEmpty ? (SampleKeychain.string(forKey: Self.clientSecretKey) ?? "") : value("clientSecret")
    let otp = value("otp").isEmpty ? (SampleKeychain.string(forKey: Self.otpKey) ?? "") : value("otp")
    guard ![clientId, utcDateTime, requestId, clientSecret, otp].contains(where: \.isEmpty) else {
      result(FlutterError(code: "invalid_args", message: "Client ID, timestamp, request ID, client secret and OTP are required", details: nil))
      return
    }
    let hash = SHA512.hash(data: Data((clientId + utcDateTime + requestId + clientSecret).utf8))
      .map { String(format: "%02X", $0) }
      .joined()
    result(["hash": hash, "accessCode": otp])
  }

  private func registerFace(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard
      let args = call.arguments as? [String: Any],
      let imageBytes = args["imageBytes"] as? FlutterStandardTypedData,
      let externalId = args["externalId"] as? String,
      let externalName = args["externalName"] as? String
    else {
      result(FlutterError(code: "invalid_args", message: "Image bytes and identity values are required", details: nil))
      return
    }

    workerQueue.async { [weak self] in
      guard let self else { return }
      let output = self.engine.registerFace(
        fromImageData: imageBytes.data,
        externalId: externalId.trimmingCharacters(in: .whitespacesAndNewlines),
        externalName: externalName.trimmingCharacters(in: .whitespacesAndNewlines)
      )
      let shouldClear = output.hasPrefix("1101|") || output.hasPrefix("1102|")
      DispatchQueue.main.async {
        result([
          "message": output,
          "clearIdentity": shouldClear,
        ])
      }
    }
  }

  private func registerFaceAndExportTemplate(call: FlutterMethodCall, result: @escaping FlutterResult) {
    let args = call.arguments as? [String: Any] ?? [:]
    let externalId = (args["externalId"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let externalName = (args["externalName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard let imageBytes = args["imageBytes"] as? FlutterStandardTypedData, !externalId.isEmpty, !externalName.isEmpty else {
      result(FlutterError(code: "invalid_args", message: "Image bytes and identity values are required", details: nil))
      return
    }

    workerQueue.async { [weak self] in
      guard let self else { return }
      let output = self.engine.registerFaceAndExportTemplate(
        fromImageData: imageBytes.data,
        externalId: externalId,
        externalName: externalName
      )
      // Success is "1101|message|externalId|base64Template", failure "code|message".
      // The template is the last part; it is never put into "message".
      let parts = output.components(separatedBy: "|")
      let success = parts.first == "1101" && parts.count >= 4
      DispatchQueue.main.async {
        result([
          "success": success,
          "statusCode": Int(parts.first ?? "") ?? 5001,
          "message": parts.count > 1 ? parts[1] : output,
          "externalId": success ? externalId : "",
          "encryptedTemplate": success ? parts[parts.count - 1] : "",
        ])
      }
    }
  }

  private func updateEnrollmentLimit(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any],
          let signedUpdate = args["signedUpdate"] as? String,
          !signedUpdate.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      result(FlutterError(code: "invalid_args", message: "Signed enrollment limit update is required", details: nil))
      return
    }
    workerQueue.async { [weak self] in
      guard let self else { return }
      let output = self.engine.updateEnrollmentLimit(signedUpdate)
      DispatchQueue.main.async {
        let parts = output.split(separator: "|", maxSplits: 1).map(String.init)
        result(["success": parts.first == "1001", "statusCode": Int(parts.first ?? "5001") ?? 5001, "message": parts.dropFirst().first ?? output])
      }
    }
  }

  private func updateSettings(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any] else { result(FlutterError(code: "invalid_args", message: "Settings are required", details: nil)); return }
    workerQueue.async { [weak self] in
      guard let self else { return }
      let output = self.engine.updateSettings(args)
      DispatchQueue.main.async { result(["success": output.hasPrefix("1001|"), "message": output]) }
    }
  }

  private func restoreFaceTemplate(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any], let template = args["encryptedTemplate"] as? String else {
      result(FlutterError(code: "invalid_args", message: "Encrypted template is required", details: nil)); return
    }
    workerQueue.async { [weak self] in
      guard let self else { return }
      let output = self.engine.restoreFaceTemplate(template)
      DispatchQueue.main.async { result(["success": output.hasPrefix("1101|"), "message": output]) }
    }
  }

  private func saveModelFiles(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard let args = call.arguments as? [String: Any], let path = args["sourceDirectoryPath"] as? String else {
      result(FlutterError(code: "invalid_args", message: "Source directory path is required", details: nil)); return
    }
    workerQueue.async { [weak self] in
      guard let self else { return }
      let output = self.engine.saveModelFiles(fromDirectory: path, fileToken: args["fileToken"] as? String)
      DispatchQueue.main.async { result(["success": output.hasPrefix("1001|"), "message": output]) }
    }
  }

  private func deleteFace(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard
      let args = call.arguments as? [String: Any],
      let externalId = args["externalId"] as? String
    else {
      result(FlutterError(code: "invalid_args", message: "External ID is required", details: nil))
      return
    }

    workerQueue.async { [weak self] in
      guard let self else { return }
      let output = self.engine.deleteRegisteredFace(externalId.trimmingCharacters(in: .whitespacesAndNewlines))
      let shouldClear = output.hasPrefix("1110|")
      DispatchQueue.main.async {
        result([
          "message": output,
          "clearIdentity": shouldClear,
        ])
      }
    }
  }

  private func analyzeFrame(call: FlutterMethodCall, result: @escaping FlutterResult) {
    guard
      let args = call.arguments as? [String: Any],
      let format = args["format"] as? String,
      let planes = args["planes"] as? [[String: Any]]
    else {
      result(FlutterError(code: "invalid_args", message: "Frame metadata is incomplete", details: nil))
      return
    }

    workerQueue.async { [weak self] in
      guard let self else { return }
      guard let imageData = self.frameData(format: format, planes: planes) else {
        DispatchQueue.main.async {
          result([
            "statusText": "Unable to decode live frame",
            "shouldPause": false,
          ])
        }
        return
      }

      let faces = self.engine.detectFaces(fromImageData: imageData) as? [[String: Any]] ?? []
      let statusText = self.buildAnalysisSummary(faces: faces)
      let details = faces.first.map(self.faceDetails)
      let shouldPause = details?.livenessPassed == true
      let popupTitle: String? = shouldPause ? (details?.matchMatched == true ? "Face Match Found" : "Face Not Matched") : nil

      DispatchQueue.main.async {
        result([
          "statusText": statusText,
          "popupTitle": popupTitle as Any,
          "popupMessage": popupTitle == nil ? nil : statusText,
          "shouldPause": shouldPause,
        ])
      }
    }
  }

  private func frameData(format: String, planes: [[String: Any]]) -> Data? {
    switch format {
    case "bgra8888":
      return bgraFrameToJpegData(plane: planes.first)
    default:
      return nil
    }
  }

  private func bgraFrameToJpegData(plane: [String: Any]?) -> Data? {
    guard
      let plane,
      let typedBytes = plane["bytes"] as? FlutterStandardTypedData,
      let bytesPerRow = plane["bytesPerRow"] as? Int,
      let width = plane["width"] as? Int,
      let height = plane["height"] as? Int
    else {
      return nil
    }

    let data = typedBytes.data
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    let bitmapInfo = CGBitmapInfo.byteOrder32Little.union(
      CGBitmapInfo(rawValue: CGImageAlphaInfo.premultipliedFirst.rawValue)
    )
    guard
      let provider = CGDataProvider(data: data as CFData),
      let image = CGImage(
        width: width,
        height: height,
        bitsPerComponent: 8,
        bitsPerPixel: 32,
        bytesPerRow: bytesPerRow,
        space: colorSpace,
        bitmapInfo: bitmapInfo,
        provider: provider,
        decode: nil,
        shouldInterpolate: false,
        intent: .defaultIntent
      )
    else {
      return nil
    }

    return UIImage(cgImage: image).jpegData(compressionQuality: 0.92)
  }

  private func buildAnalysisSummary(faces: [[String: Any]]) -> String {
    guard !faces.isEmpty else { return "No face detected" }

    var lines = ["Faces detected: \(faces.count)"]
    for (index, face) in faces.enumerated() {
      let details = faceDetails(face)
      lines.append("")
      lines.append("Face \(index + 1)")
      lines.append("Liveness: \(describeLiveness(statusCode: details.livenessStatus, passed: details.livenessPassed))")
      lines.append("Match: \(describeMatch(matched: details.matchMatched, statusCode: details.matchStatus, externalId: details.externalId, externalName: details.externalName))")
      if let faceBox = face["faceBox"] as? [String: Any],
         let left = faceBox["left"] as? Int,
         let top = faceBox["top"] as? Int,
         let right = faceBox["right"] as? Int,
         let bottom = faceBox["bottom"] as? Int {
        lines.append("Box: \(left),\(top),\(right),\(bottom)")
      }
    }
    return lines.joined(separator: "\n")
  }

  private func faceDetails(_ face: [String: Any]) -> (
    livenessPassed: Bool,
    livenessStatus: Int,
    matchMatched: Bool,
    matchStatus: Int,
    externalId: String?,
    externalName: String?
  ) {
    let liveness = face["liveness"] as? [String: Any]
    let match = face["match"] as? [String: Any]
    let livenessPassed = (face["livenessPassed"] as? Bool) ?? (liveness?["passed"] as? Bool) ?? false
    let livenessStatus = (liveness?["statusCode"] as? Int) ?? (livenessPassed ? 1001 : 1002)
    let matchMatched = (face["matchFound"] as? Bool) ?? (match?["matched"] as? Bool) ?? false
    let matchStatus = (match?["statusCode"] as? Int) ?? 2004
    return (
      livenessPassed,
      livenessStatus,
      matchMatched,
      matchStatus,
      match?["externalId"] as? String,
      match?["externalName"] as? String
    )
  }

  private func describeLiveness(statusCode: Int, passed: Bool) -> String {
    switch statusCode {
    case 1001: return "passed (1001)"
    case 1000: return "waiting for more frames (1000)"
    case 1002: return "failed (1002)"
    default: return passed ? "passed (\(statusCode))" : "unknown (\(statusCode))"
    }
  }

  private func describeMatch(
    matched: Bool,
    statusCode: Int,
    externalId: String?,
    externalName: String?
  ) -> String {
    if matched {
      let identity = [externalId, externalName]
        .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
        .filter { !$0.isEmpty }
        .joined(separator: " / ")
      return identity.isEmpty ? "matched" : "matched: \(identity)"
    }
    return statusCode == 2002 ? "not matched" : "no registered face to compare"
  }

  private static let deviceTokenKey = "facetagr_flutter_device_token"
  private static let apiURLKey = "facetagr_flutter_api_url"
  private static let clientIDKey = "facetagr_flutter_client_id"
  private static let clientSecretKey = "facetagr_flutter_client_secret"
  private static let otpKey = "facetagr_flutter_otp"
  private static let storedKeys = [deviceTokenKey, apiURLKey, clientIDKey, clientSecretKey, otpKey]

}

// MARK: - Sample security helpers

/// Hosts the registration API may be called on. Credentials (client ID, OTP and
/// the request hash) are only ever sent to these hosts over HTTPS. Add the host
/// FaceTagr gave you if it is different.
enum RegistrationAPIPolicy {
  static let allowedHosts: Set<String> = ["sdk.facetagr.com"]

  /// Returns nil when the URL is allowed, otherwise the reason it is refused.
  static func rejectionReason(for apiURL: String) -> String? {
    guard let url = URL(string: apiURL.trimmingCharacters(in: .whitespacesAndNewlines)),
          let host = url.host?.lowercased() else {
      return "API URL is not a valid URL"
    }
    guard url.scheme?.lowercased() == "https" else { return "API URL must use https://" }
    guard allowedHosts.contains(host) else { return "API host \(host) is not in the allowed list" }
    return nil
  }

  /// Model download URLs must use HTTPS.
  static func isAllowedModelURL(_ url: URL) -> Bool {
    url.scheme?.lowercased() == "https"
  }
}

/// Stores the client API secret, OTP, DeviceToken and registration settings in
/// the Keychain with `AfterFirstUnlockThisDeviceOnly`: encrypted at rest, not in
/// iCloud or encrypted backups, and not moved to a new device. Keychain items
/// survive app deletion, so call `removeAll` when the user signs out or resets.
///
/// Production apps should avoid keeping the client API secret on the device at
/// all: let your backend call the registration API and hand the app only the
/// DeviceToken.
enum SampleKeychain {
  private static let service = (Bundle.main.bundleIdentifier ?? "com.facetagr.sample") + ".registration"

  private static func baseQuery(_ key: String) -> [String: Any] {
    [
      kSecClass as String: kSecClassGenericPassword,
      kSecAttrService as String: service,
      kSecAttrAccount as String: key,
    ]
  }

  static func string(forKey key: String) -> String? {
    var query = baseQuery(key)
    query[kSecReturnData as String] = true
    query[kSecMatchLimit as String] = kSecMatchLimitOne
    var item: CFTypeRef?
    guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess, let data = item as? Data else {
      return nil
    }
    return String(data: data, encoding: .utf8)
  }

  @discardableResult
  static func set(_ value: String?, forKey key: String) -> Bool {
    SecItemDelete(baseQuery(key) as CFDictionary)
    guard let value, !value.isEmpty else { return true }
    var item = baseQuery(key)
    item[kSecValueData as String] = Data(value.utf8)
    item[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
    return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
  }

  static func removeAll(keys: [String]) {
    keys.forEach { SecItemDelete(baseQuery($0) as CFDictionary) }
  }

  /// Moves plaintext values written to UserDefaults by older sample versions into the Keychain and deletes them.
  static func migrateFromUserDefaults(keys: [String]) {
    let defaults = UserDefaults.standard
    for key in keys {
      guard let value = defaults.string(forKey: key) else { continue }
      if string(forKey: key) == nil { set(value, forKey: key) }
      defaults.removeObject(forKey: key)
    }
  }
}
