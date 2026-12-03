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
      result(UserDefaults.standard.string(forKey: Self.deviceTokenKey))
    case "storeDeviceToken":
      storeDeviceToken(call: call, result: result)
    case "getRegistrationConfig":
      var config: [String: String] = [:]
      for (key, defaultsKey) in [
        ("apiUrl", "facetagr_flutter_api_url"),
        ("clientId", "facetagr_flutter_client_id"),
        ("clientSecret", "facetagr_flutter_client_secret"),
        ("otp", "facetagr_flutter_otp"),
      ] {
        if let value = UserDefaults.standard.string(forKey: defaultsKey) {
          config[key] = value
        }
      }
      result(config)
    case "storeRegistrationConfig":
      storeRegistrationConfig(call: call, result: result)
    case "registerFace":
      registerFace(call: call, result: result)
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
    UserDefaults.standard.set(token.trimmingCharacters(in: .whitespacesAndNewlines), forKey: Self.deviceTokenKey)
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
    UserDefaults.standard.set(apiUrl, forKey: "facetagr_flutter_api_url")
    UserDefaults.standard.set(clientId, forKey: "facetagr_flutter_client_id")
    UserDefaults.standard.set(clientSecret, forKey: "facetagr_flutter_client_secret")
    UserDefaults.standard.set(otp, forKey: "facetagr_flutter_otp")
    result(true)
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
      let output = self.engine.saveModelFiles(fromDirectory: path)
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

}
