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
    let data = try requireSuccess(post(config: config, endpoint: registrationEndpoint(config.apiURL)))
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
    let saveResult = engine.saveModelFiles(fromDirectory: root.path)
    guard saveResult.hasPrefix("1001|") else { throw RegistrationError.message(saveResult) }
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

  private static func post(config: Config, endpoint: String, deviceToken: String? = nil) throws -> (Int, [String: Any]) {
    let trimmedURL = endpoint.trimmingCharacters(in: .whitespacesAndNewlines)
    guard !trimmedURL.isEmpty, !config.clientID.isEmpty, !config.clientSecret.isEmpty, !config.otp.isEmpty else {
      throw RegistrationError.message("Registration configuration is incomplete")
    }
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
    guard let url = URL(string: value), url.scheme == "https" || url.scheme == "http" else {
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
