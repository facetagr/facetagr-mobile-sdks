import CryptoKit
import Foundation
import UIKit

final class HostDeviceRegistration {
  struct Config {
    let apiURL: String
    let clientID: String
    let clientSecret: String
    let otp: String
  }

  struct Result {
    let deviceToken: String
    let modelCount: Int
  }

  static func register(config: Config, engine: FaceTagrSDKWrapper) throws -> Result {
    let data = try requireSuccess(post(config: config, endpoint: registrationEndpoint(config.apiURL), devicePublicKey: engine.devicePublicKey()))
    let token = try parseDeviceToken(data)
    let models = try parseModels(data)
    guard !models.isEmpty else { throw RegistrationError.message("Registration response did not include model URLs") }
    let root = try FileManager.default.url(for: .cachesDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
      .appendingPathComponent("facetagr_rn_model_download_\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    for model in models {
      let destination = try safeDestination(root: root, fileName: model.fileName)
      try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
      try Data(contentsOf: try validatedURL(model.url)).write(to: destination, options: .atomic)
    }
    let saveResult = engine.saveModelFiles(fromDirectory: root.path, fileToken: data["file_token"] as? String)
    guard saveResult.hasPrefix("1001|") else { throw RegistrationError.message(saveResult) }
    if let dataToken = data["data_token"] as? String, !dataToken.isEmpty {
      let tokenResult = engine.saveDataToken(dataToken)
      guard tokenResult.hasPrefix("1001|") else { throw RegistrationError.message(tokenResult) }
    }
    return Result(deviceToken: token, modelCount: models.count)
  }

  static func refresh(config: Config, currentToken: String) throws -> String {
    guard !currentToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
      throw RegistrationError.message("DeviceToken is required")
    }
    let data = try requireSuccess(post(config: config, endpoint: refreshEndpoint(config.apiURL), deviceToken: currentToken))
    return try parseDeviceToken(data)
  }

  private struct Model {
    let fileName: String
    let url: String
  }

  private enum RegistrationError: LocalizedError {
    case message(String)
    var errorDescription: String? {
      if case let .message(value) = self { return value }
      return nil
    }
  }

  private static func post(config: Config, endpoint: String, deviceToken: String? = nil, devicePublicKey: String? = nil) throws -> (Int, [String: Any]) {
    let trimmedURL = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedURL.isEmpty, !config.clientID.isEmpty, !config.clientSecret.isEmpty, !config.otp.isEmpty else {
      throw RegistrationError.message("Registration configuration is incomplete")
    }
    if let reason = RegistrationAPIPolicy.rejectionReason(for: trimmedURL) { throw RegistrationError.message(reason) }
    guard let url = URL(string: trimmedURL) else { throw RegistrationError.message("Invalid registration API URL") }
    let utcDateTime = isoDate()
    let requestID = String(Int.random(in: 100_000..<1_000_000))
    let device = UIDevice.current
    let deviceName = device.name.replacingOccurrences(of: " ", with: "_")
    var payload: [String: Any] = [
      "ClientID": config.clientID,
      "DeviceUUID": device.identifierForVendor?.uuidString ?? UUID().uuidString,
      "DeviceName": deviceName,
      "DeviceType": "iOS",
      "DeviceModel": device.model.replacingOccurrences(of: " ", with: "_"),
      "Email": "",
      "Phone": "",
      "CameraName": "\(deviceName)_cam",
      "AccessCode": config.otp,
      "CameraLocation": "\(deviceName)_cam",
      "AppType": "1",
      "RequestID": requestID,
      "Hash": sha512(config.clientID + utcDateTime + requestID + config.clientSecret),
      "UTCDateTime": utcDateTime,
      "Appversion": Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0",
    ]
    if let deviceToken { payload["DeviceToken"] = deviceToken }
    if let devicePublicKey { payload["DevicePublicKey"] = devicePublicKey }
    var request = URLRequest(url: url)
    request.httpMethod = "POST"
    request.setValue("application/json", forHTTPHeaderField: "Content-Type")
    request.setValue("application/json", forHTTPHeaderField: "Accept")
    request.httpBody = try JSONSerialization.data(withJSONObject: payload)
    let semaphore = DispatchSemaphore(value: 0)
    var responseData = Data()
    var statusCode = 0
    var requestError: Error?
    URLSession.shared.dataTask(with: request) { data, response, error in
      responseData = data ?? Data()
      statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
      requestError = error
      semaphore.signal()
    }.resume()
    semaphore.wait()
    if let requestError { throw requestError }
    guard let object = try JSONSerialization.jsonObject(with: responseData) as? [String: Any] else {
      throw RegistrationError.message("Host API returned invalid JSON")
    }
    return (statusCode, object)
  }

  private static func requireSuccess(_ response: (Int, [String: Any])) throws -> [String: Any] {
    let status = String(describing: response.1["StatusCode"] ?? "")
    guard (200..<300).contains(response.0), status == "1001" else {
      throw RegistrationError.message("\(status.isEmpty ? String(response.0) : status)|\(response.1["StatusMessage"] ?? "Host API request failed")")
    }
    if let data = response.1["JsonData"] as? [String: Any] { return data }
    if let string = response.1["JsonData"] as? String,
       let data = string.data(using: .utf8),
       let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
      return object
    }
    throw RegistrationError.message("Host API response did not include JsonData")
  }

  private static func parseDeviceToken(_ data: [String: Any]) throws -> String {
    let token = ((data["DeviceToken"] as? String) ?? (data["MetaData"] as? String) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
    guard !token.isEmpty else { throw RegistrationError.message("Host API response did not include DeviceToken") }
    return token
  }

  private static func parseModels(_ data: [String: Any]) throws -> [Model] {
    let value: Any?
    if let array = data["ModelDetails"] as? [[String: Any]] {
      value = array
    } else if let string = data["ModelDetails"] as? String, let bytes = string.data(using: .utf8) {
      value = try JSONSerialization.jsonObject(with: bytes)
    } else {
      value = nil
    }
    guard let array = value as? [[String: Any]] else { throw RegistrationError.message("Host API response did not include ModelDetails") }
    return try array.map { item in
      guard let fileName = item["FileName"] as? String, let url = item["PresignedURL"] as? String,
            !fileName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
            !url.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
        throw RegistrationError.message("Invalid model URL entry")
      }
      return Model(fileName: fileName, url: url)
    }
  }

  private static func safeDestination(root: URL, fileName: String) throws -> URL {
    let destination = root.appendingPathComponent(fileName).standardizedFileURL
    let rootPath = root.standardizedFileURL.path.hasSuffix("/") ? root.standardizedFileURL.path : root.standardizedFileURL.path + "/"
    guard destination.path.hasPrefix(rootPath) else { throw RegistrationError.message("Invalid model file path") }
    return destination
  }

  private static func validatedURL(_ value: String) throws -> URL {
    guard let url = URL(string: value), RegistrationAPIPolicy.isAllowedModelURL(url) else {
      throw RegistrationError.message("Invalid model URL")
    }
    return url
  }

  /// Accepts either the full `.../initializedeviceregistration` URL or just the base URL and returns the full endpoint.
  private static func registrationEndpoint(_ apiURL: String) -> String {
    let endpoint = apiURL.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
    if endpoint.isEmpty { return endpoint }
    let lower = endpoint.lowercased()
    if lower.hasSuffix("/initializedeviceregistration") { return endpoint }
    if lower.hasSuffix("/refreshdevicetoken") {
      return String(endpoint.dropLast("/refreshdevicetoken".count)) + "/initializedeviceregistration"
    }
    return endpoint + "/initializedeviceregistration"
  }

  private static func refreshEndpoint(_ apiURL: String) -> String {
    let endpoint = apiURL.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "/+$", with: "", options: .regularExpression)
    let lower = endpoint.lowercased()
    if lower.hasSuffix("/refreshdevicetoken") { return endpoint }
    if lower.hasSuffix("/initializedeviceregistration") {
      return String(endpoint.dropLast("/initializedeviceregistration".count)) + "/refreshdevicetoken"
    }
    return endpoint + "/refreshdevicetoken"
  }

  private static func isoDate() -> String {
    let formatter = DateFormatter()
    formatter.locale = Locale(identifier: "en_US_POSIX")
    formatter.timeZone = TimeZone(secondsFromGMT: 0)
    formatter.dateFormat = "yyyy-MM-dd'T'HH:mm:ss"
    return formatter.string(from: Date())
  }

  private static func sha512(_ value: String) -> String {
    SHA512.hash(data: Data(value.utf8)).map { String(format: "%02X", $0) }.joined()
  }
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
