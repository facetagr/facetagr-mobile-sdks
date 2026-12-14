import CryptoKit
import Foundation
import UIKit

struct HostDeviceRegistrationConfiguration {
    let apiURL: String
    let clientID: String
    let clientAPISecret: String
    let accessCode: String

    static let sample = HostDeviceRegistrationConfiguration(
        apiURL: "https://sdk.facetagr.com/facetyckapi/api/",
        clientID: "",
        clientAPISecret: "",
        accessCode: ""
    )
}

struct HostDeviceRegistrationResult {
    let deviceToken: String
    let modelDirectory: URL?
    let modelFilesSaved: Int
    /// `file_token` and `data_token` from the registration response. Pass them to the SDK.
    var fileToken: String? = nil
    var dataToken: String? = nil
}

enum HostDeviceRegistrationError: LocalizedError {
    case invalidConfiguration(String)
    case api(String, String)
    case invalidResponse(String)
    case modelDownload(String)

    var errorDescription: String? {
        switch self {
        case .invalidConfiguration(let message), .invalidResponse(let message), .modelDownload(let message):
            return message
        case .api(let code, let message):
            return "\(code)|\(message)"
        }
    }
}

/// Host-owned registration and model provisioning for the iOS sample.
/// The SDK bridge is only called after the host has downloaded the files.
enum HostDeviceRegistration {
    private static let appType = "1"

    static func register(
        configuration: HostDeviceRegistrationConfiguration,
        devicePublicKey: String?,
        completion: @escaping (Result<HostDeviceRegistrationResult, Error>) -> Void
    ) {
        postRegistration(configuration: configuration, deviceToken: nil, devicePublicKey: devicePublicKey, completion: completion)
    }

    static func refreshDeviceToken(
        configuration: HostDeviceRegistrationConfiguration,
        currentDeviceToken: String,
        completion: @escaping (Result<HostDeviceRegistrationResult, Error>) -> Void
    ) {
        guard !currentDeviceToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            completion(.failure(HostDeviceRegistrationError.invalidConfiguration("DeviceToken is required")))
            return
        }
        postRegistration(
            configuration: configuration,
            deviceToken: currentDeviceToken,
            completion: completion
        )
    }

    private static func postRegistration(
        configuration: HostDeviceRegistrationConfiguration,
        deviceToken: String?,
        devicePublicKey: String? = nil,
        completion: @escaping (Result<HostDeviceRegistrationResult, Error>) -> Void
    ) {
        do {
            let request = try makeRequest(configuration: configuration, deviceToken: deviceToken, devicePublicKey: devicePublicKey)
            let requestedDeviceToken = deviceToken
            URLSession.shared.dataTask(with: request) { data, response, error in
                if let error {
                    completion(.failure(error))
                    return
                }
                let statusCode = (response as? HTTPURLResponse)?.statusCode ?? 0
                guard let data else {
                    completion(.failure(HostDeviceRegistrationError.invalidResponse("Empty registration response")))
                    return
                }
                do {
                    let json = try JSONSerialization.jsonObject(with: data) as? [String: Any]
                    guard let json else {
                        throw HostDeviceRegistrationError.invalidResponse("Registration response is not JSON")
                    }
                    let apiCode = stringValue(json["StatusCode"])
                    if !(200...299).contains(statusCode) || apiCode != "1001" {
                        let message = stringValue(json["StatusMessage"]) ?? "Device registration failed"
                        throw HostDeviceRegistrationError.api(apiCode ?? String(statusCode), message)
                    }

                    let jsonData = try parseJsonData(json)
                    let deviceToken = stringValue(jsonData["DeviceToken"])
                        ?? stringValue(jsonData["MetaData"])
                    guard let deviceToken, !deviceToken.isEmpty else {
                        throw HostDeviceRegistrationError.invalidResponse("Registration response did not include DeviceToken")
                    }

                    if requestedDeviceToken != nil {
                        completion(.success(HostDeviceRegistrationResult(deviceToken: deviceToken, modelDirectory: nil, modelFilesSaved: 0)))
                        return
                    }
                    let entries = try parseModelEntries(jsonData)
                    try downloadModels(entries: entries) { result in
                        switch result {
                        case .success(let directory):
                            completion(.success(HostDeviceRegistrationResult(
                                deviceToken: deviceToken,
                                modelDirectory: directory,
                                modelFilesSaved: entries.count,
                                fileToken: stringValue(jsonData["file_token"]),
                                dataToken: stringValue(jsonData["data_token"])
                            )))
                        case .failure(let error):
                            completion(.failure(error))
                        }
                    }
                } catch {
                    completion(.failure(error))
                }
            }.resume()
        } catch {
            completion(.failure(error))
        }
    }

    private static func makeRequest(
        configuration: HostDeviceRegistrationConfiguration,
        deviceToken: String?,
        devicePublicKey: String?
    ) throws -> URLRequest {
        let configuredEndpoint = configuration.apiURL.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        let endpoint: String
        if deviceToken == nil {
            if configuredEndpoint.lowercased().hasSuffix("/initializedeviceregistration") {
                endpoint = configuredEndpoint
            } else {
                endpoint = configuredEndpoint + "/initializedeviceregistration"
            }
        } else if configuredEndpoint.lowercased().hasSuffix("/refreshdevicetoken") {
            endpoint = configuredEndpoint
        } else if configuredEndpoint.lowercased().hasSuffix("/initializedeviceregistration") {
            endpoint = String(configuredEndpoint.dropLast("/initializedeviceregistration".count)) + "/refreshdevicetoken"
        } else {
            endpoint = configuredEndpoint + "/refreshdevicetoken"
        }
        guard let url = URL(string: endpoint), !configuration.apiURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw HostDeviceRegistrationError.invalidConfiguration("Registration API URL is required")
        }
        if let reason = RegistrationAPIPolicy.rejectionReason(for: endpoint) {
            throw HostDeviceRegistrationError.invalidConfiguration(reason)
        }
        guard !configuration.clientID.isEmpty else {
            throw HostDeviceRegistrationError.invalidConfiguration("Client API ID is required")
        }
        guard !configuration.clientAPISecret.isEmpty else {
            throw HostDeviceRegistrationError.invalidConfiguration("Client API secret is required")
        }
        guard !configuration.accessCode.isEmpty else {
            throw HostDeviceRegistrationError.invalidConfiguration("OTP / access code is required")
        }

        let utcDateTime = ISO8601DateFormatter.utcTimestamp()
        let requestID = String(Int.random(in: 100_000...999_999))
        let hashInput = configuration.clientID + utcDateTime + requestID + configuration.clientAPISecret
        let hash = SHA512.hash(data: Data(hashInput.utf8)).map { String(format: "%02X", $0) }.joined()
        let deviceName = UIDevice.current.name.replacingOccurrences(of: " ", with: "_")
        let bundle = Bundle.main
        let appVersion = "\(bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "unknown")-\(bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String ?? "unknown")"
        var payload: [String: Any] = [
            "ClientID": configuration.clientID,
            "DeviceUUID": UIDevice.current.identifierForVendor?.uuidString ?? "-1",
            "DeviceName": deviceName.isEmpty ? "iOS" : deviceName,
            "DeviceType": "iOS",
            "DeviceModel": UIDevice.current.model,
            "Email": "",
            "Phone": "",
            "CameraName": "\(deviceName)_cam",
            "AccessCode": configuration.accessCode,
            "CameraLocation": "\(deviceName)_cam",
            "AppType": appType,
            "RequestID": requestID,
            "Hash": hash,
            "UTCDateTime": utcDateTime,
            "Appversion": appVersion
        ]
        if let deviceToken, !deviceToken.isEmpty {
            payload["DeviceToken"] = deviceToken
        }
        if let devicePublicKey, !devicePublicKey.isEmpty {
            payload["DevicePublicKey"] = devicePublicKey
        }
        let data = try JSONSerialization.data(withJSONObject: payload)
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        request.httpBody = data
        request.timeoutInterval = 30
        request.setValue("application/json; charset=utf-8", forHTTPHeaderField: "Content-Type")
        request.setValue("application/json", forHTTPHeaderField: "Accept")
        return request
    }

    private static func parseJsonData(_ response: [String: Any]) throws -> [String: Any] {
        if let value = response["JsonData"] as? [String: Any] {
            return value
        }
        if let value = response["JsonData"] as? String,
           let data = value.data(using: .utf8),
           let object = try JSONSerialization.jsonObject(with: data) as? [String: Any] {
            return object
        }
        throw HostDeviceRegistrationError.invalidResponse("Registration response did not include JsonData")
    }

    private static func parseModelEntries(_ jsonData: [String: Any]) throws -> [(String, URL)] {
        let raw: Any? = jsonData["ModelDetails"]
        let array: [[String: Any]]
        if let value = raw as? [[String: Any]] {
            array = value
        } else if let value = raw as? String,
                  let data = value.data(using: .utf8),
                  let object = try JSONSerialization.jsonObject(with: data) as? [[String: Any]] {
            array = object
        } else {
            throw HostDeviceRegistrationError.invalidResponse("Registration response did not include ModelDetails")
        }
        return try array.map { item in
            guard let fileName = stringValue(item["FileName"]), !fileName.isEmpty,
                  let urlText = stringValue(item["PresignedURL"]),
                  let url = URL(string: urlText), !urlText.isEmpty else {
                throw HostDeviceRegistrationError.invalidResponse("Invalid model URL entry")
            }
            guard RegistrationAPIPolicy.isAllowedModelURL(url) else {
                throw HostDeviceRegistrationError.invalidResponse("Model URL must use https://")
            }
            return (fileName, url)
        }
    }

    private static func downloadModels(
        entries: [(String, URL)],
        completion: @escaping (Result<URL, Error>) -> Void
    ) throws {
        let root = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("facetagr_model_download", isDirectory: true)
        try? FileManager.default.removeItem(at: root)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        downloadNext(entries: entries, index: 0, root: root, completion: completion)
    }

    private static func downloadNext(
        entries: [(String, URL)],
        index: Int,
        root: URL,
        completion: @escaping (Result<URL, Error>) -> Void
    ) {
        guard index < entries.count else {
            completion(.success(root))
            return
        }
        let (fileName, url) = entries[index]
        let destination = root.appendingPathComponent(fileName).standardizedFileURL
        guard destination.path.hasPrefix(root.standardizedFileURL.path + "/") else {
            completion(.failure(HostDeviceRegistrationError.modelDownload("Invalid model file path")))
            return
        }
        do {
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        } catch {
            completion(.failure(error))
            return
        }
        URLSession.shared.dataTask(with: url) { data, response, error in
            if let error {
                completion(.failure(error))
                return
            }
            guard let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode), let data else {
                completion(.failure(HostDeviceRegistrationError.modelDownload("Model download failed for \(fileName)")))
                return
            }
            do {
                try data.write(to: destination, options: .atomic)
                downloadNext(entries: entries, index: index + 1, root: root, completion: completion)
            } catch {
                completion(.failure(error))
            }
        }.resume()
    }

    private static func stringValue(_ value: Any?) -> String? {
        guard let value else { return nil }
        if let string = value as? String { return string.trimmingCharacters(in: .whitespacesAndNewlines) }
        return String(describing: value)
    }

}

private extension ISO8601DateFormatter {
    static func utcTimestamp() -> String {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withDashSeparatorInDate, .withColonSeparatorInTime]
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        return formatter.string(from: Date()).replacingOccurrences(of: "Z", with: "")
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
