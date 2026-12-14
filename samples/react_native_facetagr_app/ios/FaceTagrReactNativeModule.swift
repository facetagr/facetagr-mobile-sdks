import Foundation
import UIKit

@objc(FaceTagrSdkModule)
final class FaceTagrReactNativeModule: NSObject {
  private let workerQueue = DispatchQueue(label: "com.facetagr.reactnative.sample.worker", qos: .userInitiated)
  private let engine = FaceTagrSDKWrapper()

  override init() {
    super.init()
    // Older sample versions kept these values in plaintext UserDefaults.
    SampleKeychain.migrateFromUserDefaults(keys: Self.storedKeys)
  }

  @objc
  func initialize(
    _ args: NSDictionary,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) {
    guard let licenseToken = args["licenseToken"] as? String else {
      reject("invalid_args", "License token is required", nil)
      return
    }
    let refreshToken = args["refreshToken"] as? String
    workerQueue.async { [weak self] in
      guard let self else { return }
      let initResult = refreshToken?.isEmpty == false
        ? self.engine.initializeEngine(withLicense: licenseToken, refreshToken: refreshToken)
        : self.engine.initializeEngine(withLicense: licenseToken)
      let success = initResult.hasPrefix("1001|")
      resolve([
        "success": success,
        "message": success ? "SDK ready. Setup is complete and ready for reuse." : initResult,
      ])
    }
  }

  @objc
  func getStoredDeviceToken(_ resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) {
    resolve(SampleKeychain.string(forKey: Self.deviceTokenKey))
  }

  @objc
  func storeDeviceToken(_ token: String, resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) {
    let value = token.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty else {
      reject("invalid_args", "DeviceToken is required", nil)
      return
    }
    guard SampleKeychain.set(value, forKey: Self.deviceTokenKey) else {
      reject("storage_failed", "Unable to save DeviceToken to the Keychain", nil)
      return
    }
    resolve(true)
  }

  /// Returns the saved API URL and client ID. The client secret and OTP never
  /// cross the bridge: `hasSavedCredentials` says whether the Keychain holds them,
  /// and registerDevice / refreshDeviceToken use them when JS passes them blank.
  @objc
  func getRegistrationConfig(_ resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) {
    var config: [String: Any] = [:]
    if let value = SampleKeychain.string(forKey: Self.apiURLKey) { config["apiUrl"] = value }
    if let value = SampleKeychain.string(forKey: Self.clientIDKey) { config["clientId"] = value }
    config["hasSavedCredentials"] =
      SampleKeychain.string(forKey: Self.clientSecretKey)?.isEmpty == false &&
      SampleKeychain.string(forKey: Self.otpKey)?.isEmpty == false
    resolve(config)
  }

  @objc
  func storeRegistrationConfig(_ args: NSDictionary, resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) {
    guard let config = registrationConfig(args) else {
      reject("invalid_args", "Registration configuration is incomplete", nil)
      return
    }
    if let reason = RegistrationAPIPolicy.rejectionReason(for: config.apiURL) {
      reject("invalid_args", reason, nil)
      return
    }
    let saved = [
      SampleKeychain.set(config.apiURL, forKey: Self.apiURLKey),
      SampleKeychain.set(config.clientID, forKey: Self.clientIDKey),
      SampleKeychain.set(config.clientSecret, forKey: Self.clientSecretKey),
      SampleKeychain.set(config.otp, forKey: Self.otpKey),
    ].allSatisfy { $0 }
    guard saved else {
      reject("storage_failed", "Unable to save registration settings to the Keychain", nil)
      return
    }
    resolve(true)
  }

  @objc
  func registerDevice(_ args: NSDictionary, resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) {
    guard let config = registrationConfig(args) else {
      reject("invalid_args", "Registration configuration is incomplete", nil)
      return
    }
    workerQueue.async { [weak self] in
      guard let self else { return }
      do {
        let result = try HostDeviceRegistration.register(config: config, engine: self.engine)
        resolve(["deviceToken": result.deviceToken, "modelCount": result.modelCount])
      } catch {
        reject("device_registration_failed", error.localizedDescription, error)
      }
    }
  }

  @objc
  func refreshDeviceToken(_ args: NSDictionary, resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) {
    guard let config = registrationConfig(args),
          let currentToken = args["deviceToken"] as? String,
          !currentToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      reject("invalid_args", "Registration configuration and DeviceToken are required", nil)
      return
    }
    workerQueue.async {
      do {
        let token = try HostDeviceRegistration.refresh(config: config, currentToken: currentToken)
        resolve(["deviceToken": token])
      } catch {
        reject("device_token_refresh_failed", error.localizedDescription, error)
      }
    }
  }

  @objc
  func registerFace(
    _ args: NSDictionary,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) {
    guard
      let imageUri = args["imageUri"] as? String,
      let externalId = args["externalId"] as? String,
      let externalName = args["externalName"] as? String
    else {
      reject("invalid_args", "Image URI and identity values are required", nil)
      return
    }

    workerQueue.async { [weak self] in
      guard let self else { return }
      guard let imageData = self.readImageData(from: imageUri) else {
        resolve([
          "message": "Unable to decode selected image",
          "clearIdentity": false,
        ])
        return
      }

      let output = self.engine.registerFace(
        fromImageData: imageData,
        externalId: externalId.trimmingCharacters(in: .whitespacesAndNewlines),
        externalName: externalName.trimmingCharacters(in: .whitespacesAndNewlines)
      )
      let shouldClear = output.hasPrefix("1101|") || output.hasPrefix("1102|")
      resolve([
        "message": output,
        "clearIdentity": shouldClear,
      ])
    }
  }

  @objc
  func registerFaceAndExportTemplate(
    _ args: NSDictionary,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) {
    let externalId = (args["externalId"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    let externalName = (args["externalName"] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard let imageUri = args["imageUri"] as? String, !externalId.isEmpty, !externalName.isEmpty else {
      reject("invalid_args", "Image URI and identity values are required", nil)
      return
    }

    workerQueue.async { [weak self] in
      guard let self else { return }
      guard let imageData = self.readImageData(from: imageUri) else {
        resolve(["success": false, "message": "Unable to decode image"])
        return
      }
      let output = self.engine.registerFaceAndExportTemplate(
        fromImageData: imageData,
        externalId: externalId,
        externalName: externalName
      )
      // Success is "1101|message|externalId|base64Template", failure "code|message".
      // The template is the last part; it is never put into "message".
      let parts = output.components(separatedBy: "|")
      let success = parts.first == "1101" && parts.count >= 4
      resolve([
        "success": success,
        "statusCode": Int(parts.first ?? "") ?? 5001,
        "message": parts.count > 1 ? parts[1] : output,
        "externalId": success ? externalId : "",
        "encryptedTemplate": success ? parts[parts.count - 1] : "",
      ])
    }
  }

  @objc
  func deleteFace(
    _ externalId: String,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) {
    let trimmed = externalId.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmed.isEmpty else {
      reject("invalid_args", "External ID is required", nil)
      return
    }

    workerQueue.async { [weak self] in
      guard let self else { return }
      let output = self.engine.deleteRegisteredFace(trimmed)
      let shouldClear = output.hasPrefix("1110|")
      resolve([
        "message": output,
        "clearIdentity": shouldClear,
      ])
    }
  }

  @objc
  func updateEnrollmentLimit(
    _ signedUpdate: String,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) {
    let value = signedUpdate.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !value.isEmpty else {
      reject("invalid_args", "Signed enrollment limit update is required", nil)
      return
    }
    workerQueue.async { [weak self] in
      guard let self else { return }
      let output = self.engine.updateEnrollmentLimit(value)
      let parts = output.split(separator: "|", maxSplits: 1).map(String.init)
      resolve(["success": parts.first == "1001", "statusCode": Int(parts.first ?? "5001") ?? 5001, "message": parts.dropFirst().first ?? output])
    }
  }

  @objc
  func updateSettings(_ settings: NSDictionary, resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) {
    workerQueue.async { [weak self] in
      guard let self else { return }
      let output = self.engine.updateSettings((settings as? [AnyHashable: Any]) ?? [:])
      resolve(["success": output.hasPrefix("1001|"), "message": output])
    }
  }

  @objc
  func restoreFaceTemplate(_ encryptedTemplate: String, resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) {
    workerQueue.async { [weak self] in
      guard let self else { return }
      let output = self.engine.restoreFaceTemplate(encryptedTemplate)
      resolve(["success": output.hasPrefix("1101|"), "message": output])
    }
  }

  @objc
  func saveModelFiles(_ sourceDirectoryPath: String, resolve: @escaping RCTPromiseResolveBlock, reject: @escaping RCTPromiseRejectBlock) {
    workerQueue.async { [weak self] in
      guard let self else { return }
      let output = self.engine.saveModelFiles(fromDirectory: sourceDirectoryPath)
      resolve(["success": output.hasPrefix("1001|"), "message": output])
    }
  }

  @objc
  func shutdown(
    _ resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) {
    workerQueue.async { [weak self] in
      self?.engine.shutdownEngine()
      resolve(nil)
    }
  }

  @objc
  func analyzeImage(
    _ args: NSDictionary,
    resolve: @escaping RCTPromiseResolveBlock,
    reject: @escaping RCTPromiseRejectBlock
  ) {
    guard let imageUri = args["imageUri"] as? String else {
      reject("invalid_args", "Image URI is required", nil)
      return
    }

    workerQueue.async { [weak self] in
      guard let self else { return }
      guard let imageData = self.readImageData(from: imageUri) else {
        resolve([
          "statusText": "Unable to decode live frame",
          "shouldPause": false,
        ])
        return
      }

      let faces = self.engine.detectFaces(fromImageData: imageData) as? [[String: Any]] ?? []
      let statusText = self.buildAnalysisSummary(faces: faces)
      let details = faces.first.map(self.faceDetails)
      let shouldPause = details?.livenessPassed == true
      let popupTitle: String? = shouldPause ? (details?.matchMatched == true ? "Face Match Found" : "Face Not Matched") : nil

      resolve([
        "statusText": statusText,
        "popupTitle": popupTitle as Any,
        "popupMessage": popupTitle == nil ? nil : statusText,
        "shouldPause": shouldPause,
      ])
    }
  }

  private func readImageData(from rawUri: String) -> Data? {
    let normalized = rawUri.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !normalized.isEmpty else {
      return nil
    }

    if normalized.hasPrefix("content://") {
      return nil
    }

    let url: URL
    if normalized.hasPrefix("file://") {
      guard let fileUrl = URL(string: normalized) else {
        return nil
      }
      url = fileUrl
    } else {
      url = URL(fileURLWithPath: normalized)
    }

    return try? Data(contentsOf: url)
  }

  private func registrationConfig(_ args: NSDictionary) -> HostDeviceRegistration.Config? {
    guard let apiURL = args["apiUrl"] as? String,
          let clientID = args["clientId"] as? String else { return nil }
    // Blank secret / OTP from JS means "use the values saved in the Keychain".
    func valueOrSaved(_ key: String, _ savedKey: String) -> String {
      let given = (args[key] as? String ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
      return given.isEmpty ? (SampleKeychain.string(forKey: savedKey) ?? "") : given
    }
    let clientSecret = valueOrSaved("clientSecret", Self.clientSecretKey)
    let otp = valueOrSaved("otp", Self.otpKey)
    let values = [apiURL, clientID, clientSecret, otp].map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
    guard values.allSatisfy({ !$0.isEmpty }) else { return nil }
    return HostDeviceRegistration.Config(apiURL: values[0], clientID: values[1], clientSecret: values[2], otp: values[3])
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
    case 1000: return "waiting for more frames"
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

  private static let deviceTokenKey = "facetagr_react_native_device_token"
  private static let apiURLKey = "facetagr_react_native_api_url"
  private static let clientIDKey = "facetagr_react_native_client_id"
  private static let clientSecretKey = "facetagr_react_native_client_secret"
  private static let otpKey = "facetagr_react_native_otp"
  private static let storedKeys = [deviceTokenKey, apiURLKey, clientIDKey, clientSecretKey, otpKey]

}
