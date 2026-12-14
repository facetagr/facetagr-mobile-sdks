import Foundation
import Dispatch

@MainActor
final class FaceTagrController: ObservableObject {
    private static let defaultLicenseToken =
        "REPLACE_WITH_IOS_LICENSE_TOKEN"

    @Published var licenseToken: String = FaceTagrController.defaultLicenseToken
    @Published var externalId: String = ""
    @Published var externalName: String = ""
    @Published var output: String = "SDK is initializing in the background..."
    @Published var warmUpProgress: Double = 0
    @Published var isWarmUpInProgress: Bool = false
    @Published var isWarmUpFailed: Bool = false
    @Published var isSdkReady: Bool = false
    @Published var isHostProvisioningInProgress: Bool = false
    @Published var deviceToken: String = FaceTagrController.savedValue(FaceTagrController.deviceTokenKey) ?? ""
    @Published var registrationAPIURL: String = FaceTagrController.savedValue(FaceTagrController.apiURLKey) ?? "https://sdk.facetagr.com/facetyckapi/api/"
    @Published var clientID: String = FaceTagrController.savedValue(FaceTagrController.clientIDKey) ?? ""
    @Published var clientAPISecret: String = FaceTagrController.savedValue(FaceTagrController.clientSecretKey) ?? ""
    @Published var accessCode: String = FaceTagrController.savedValue(FaceTagrController.accessCodeKey) ?? ""

    private let engine = FaceTagrEngineBridge()
    private var hasStartedWarmUp = false
    private static let totalModelFiles = 8
    nonisolated private static let deviceTokenKey = "facetagr_host_device_token"
    nonisolated private static let apiURLKey = "facetagr_registration_api_url"
    nonisolated private static let clientIDKey = "facetagr_registration_client_id"
    nonisolated private static let clientSecretKey = "facetagr_registration_client_secret"
    nonisolated private static let accessCodeKey = "facetagr_registration_access_code"

    /// Older sample versions kept these values in plaintext UserDefaults; they move to the Keychain once.
    nonisolated private static let migrateLegacyStorage: Void = SampleKeychain.migrateFromUserDefaults(
        keys: [deviceTokenKey, apiURLKey, clientIDKey, clientSecretKey, accessCodeKey]
    )

    nonisolated private static func savedValue(_ key: String) -> String? {
        _ = migrateLegacyStorage
        return SampleKeychain.string(forKey: key)
    }

    struct LiveAnalysisFeedback: Equatable {
        let statusText: String
        let popupTitle: String?
        let popupMessage: String?
        let shouldPause: Bool
    }

    var bundleIdText: String {
        Bundle.main.bundleIdentifier ?? "unknown"
    }

    func startWarmUpIfNeeded() {
        guard !hasStartedWarmUp else {
            return
        }
        hasStartedWarmUp = true
        initialize()
    }

    func checkLicense() {
        let token = licenseToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            output = "License token is empty"
            return
        }
        output = engine.checkLicense(token) as String
    }

    func initialize() {
        let token = licenseToken.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty else {
            output = "License token is empty"
            isWarmUpFailed = true
            isSdkReady = false
            return
        }
        guard !isWarmUpInProgress else {
            return
        }

        isWarmUpInProgress = true
        isWarmUpFailed = false
        isSdkReady = false
        updateWarmUpStatus(message: "Checking license...", progress: 0.1)
        let savedDeviceToken = deviceToken.trimmingCharacters(in: .whitespacesAndNewlines)
        let savedRegistrationConfiguration = registrationConfiguration

        let progressReporter = WarmUpProgressReporter(
            modelRootURL: modelsRootDirectory(),
            totalFiles: Self.totalModelFiles
        ) { [weak self] message, progress in
            Task { @MainActor in
                self?.updateWarmUpStatus(message: message, progress: progress)
            }
        }
        progressReporter.start()
        DispatchQueue.global(qos: .userInitiated).async { [weak self, engine] in
            var initResult = savedDeviceToken.isEmpty
                ? engine.initializeEngine(withLicense: token) as String
                : engine.initializeEngine(withLicense: token, refreshToken: savedDeviceToken) as String
            if initResult.hasPrefix("6001|") && !savedDeviceToken.isEmpty {
                self?.refreshDeviceTokenSynchronously(
                    currentToken: savedDeviceToken,
                    configuration: savedRegistrationConfiguration
                )
                let refreshedToken = Self.savedValue(Self.deviceTokenKey) ?? ""
                if !refreshedToken.isEmpty {
                    initResult = engine.initializeEngine(withLicense: token, refreshToken: refreshedToken) as String
                }
            }
            progressReporter.finish()
            let initSuccess = initResult.hasPrefix("1001|")
            Task { @MainActor [weak self] in
                guard let self else { return }
                self.output = initSuccess
                    ? "SDK ready. Setup is complete and ready for reuse."
                    : self.warmUpFailureMessage(initResult)
                self.warmUpProgress = initSuccess ? 1.0 : 0
                self.isWarmUpFailed = !initSuccess
                self.isWarmUpInProgress = false
                self.isSdkReady = initSuccess
            }
        }
    }

    func registerDevice() {
        guard !isHostProvisioningInProgress else { return }
        guard let configuration = registrationConfiguration else {
            output = "Enter the API URL, Client API ID, Client API secret, and OTP"
            isWarmUpFailed = true
            return
        }
        isHostProvisioningInProgress = true
        isWarmUpFailed = false
        output = "Registering device and downloading model files in the host app..."
        HostDeviceRegistration.register(configuration: configuration, devicePublicKey: engine.devicePublicKey()) { [weak self] result in
            DispatchQueue.main.async {
                guard let self else { return }
                defer { self.isHostProvisioningInProgress = false }
                switch result {
                case .failure(let error):
                    self.isWarmUpFailed = true
                    self.output = "Device registration failed: \(error.localizedDescription)"
                case .success(let registration):
                    guard let modelDirectory = registration.modelDirectory else {
                        self.isWarmUpFailed = true
                        self.output = "Device registration did not return model files"
                        return
                    }
                    let saveResult = self.engine.saveModelFiles(fromDirectory: modelDirectory.path, fileToken: registration.fileToken) as String
                    try? FileManager.default.removeItem(at: modelDirectory)
                    guard saveResult.hasPrefix("1001|") else {
                        self.isWarmUpFailed = true
                        self.output = saveResult
                        return
                    }
                    if let dataToken = registration.dataToken, !dataToken.isEmpty {
                        let tokenResult = self.engine.saveDataToken(dataToken) as String
                        guard tokenResult.hasPrefix("1001|") else {
                            self.isWarmUpFailed = true
                            self.output = tokenResult
                            return
                        }
                    }
                    self.deviceToken = registration.deviceToken
                    SampleKeychain.set(registration.deviceToken, forKey: Self.deviceTokenKey)
                    self.persistRegistrationConfiguration(configuration)
                    self.output = "Models saved. Initializing SDK..."
                    self.initialize()
                }
            }
        }
    }

    func registerFace(fromImageData imageData: Data) {
        let externalIdValue = externalId.trimmingCharacters(in: .whitespacesAndNewlines)
        let externalNameValue = externalName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !externalIdValue.isEmpty else {
            output = "External ID is empty"
            return
        }
        guard !externalNameValue.isEmpty else {
            output = "External Name is empty"
            return
        }

        let result = engine.registerFace(fromImageData: imageData, externalId: externalIdValue, externalName: externalNameValue) as String
        output = result
        if result.hasPrefix("1101|") || result.hasPrefix("1102|") {
            externalId = ""
            externalName = ""
        }
    }

    func deleteFace() {
        let value = externalId.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !value.isEmpty else {
            output = "External ID is empty"
            return
        }
        output = engine.deleteRegisteredFace(value) as String
    }

    func analyzeFace(fromImageData imageData: Data) {
        output = describeAnalysis(for: imageData)
    }

    func analyzeLiveFrame(fromImageData imageData: Data) -> LiveAnalysisFeedback {
        let faces = engine.detectFaces(fromImageData: imageData) as? [[String: Any]] ?? []
        guard let face = faces.first else {
            return LiveAnalysisFeedback(
                statusText: "No face detected",
                popupTitle: nil,
                popupMessage: nil,
                shouldPause: false
            )
        }

        let summary = buildAnalysisSummary(faces: faces)
        let details = faceDetails(from: face)

        if !details.livenessPassed {
            return LiveAnalysisFeedback(
                statusText: summary,
                popupTitle: nil,
                popupMessage: nil,
                shouldPause: false
            )
        }

        let popupTitle = details.matchMatched ? "Face Match Found" : "Face Not Matched"
        return LiveAnalysisFeedback(
            statusText: summary,
            popupTitle: popupTitle,
            popupMessage: summary,
            shouldPause: true
        )
    }

    func shutdown() {
        engine.shutdownEngine()
        output = "Shutdown complete"
        warmUpProgress = 0
        isWarmUpInProgress = false
        isWarmUpFailed = false
        isSdkReady = false
        hasStartedWarmUp = false
    }

    private func buildString(_ lines: [String]) -> String {
        lines.joined(separator: "\n")
    }

    private func describeAnalysis(for imageData: Data) -> String {
        let faces = engine.detectFaces(fromImageData: imageData) as? [[String: Any]] ?? []
        return buildAnalysisSummary(faces: faces)
    }

    private func buildAnalysisSummary(faces: [[String: Any]]) -> String {
        guard !faces.isEmpty else {
            return "No face detected"
        }

        var lines = ["Faces detected: \(faces.count)"]
        for (index, face) in faces.enumerated() {
            let details = faceDetails(from: face)
            let boxText = faceBoxText(from: face)
            lines.append("")
            lines.append("Face \(index + 1)")
            lines.append("Liveness: \(describeLiveness(statusCode: details.livenessStatus, passed: details.livenessPassed))")
            lines.append("Match: \(describeMatch(matched: details.matchMatched, statusCode: details.matchStatus, externalId: details.matchedExternalId, externalName: details.matchedExternalName))")
            if let boxText {
                lines.append(boxText)
            }
        }
        return buildString(lines)
    }

    private func faceDetails(from face: [String: Any]) -> (
        livenessPassed: Bool,
        livenessStatus: Int,
        matchMatched: Bool,
        matchStatus: Int,
        matchedExternalId: String?,
        matchedExternalName: String?
    ) {
        let liveness = face["liveness"] as? [String: Any]
        let match = face["match"] as? [String: Any]
        let livenessPassed = (face["livenessPassed"] as? Bool) ?? ((liveness?["passed"] as? Bool) ?? false)
        let livenessStatus = (liveness?["statusCode"] as? Int) ?? (livenessPassed ? 1001 : 1002)
        let matchMatched = (face["matchFound"] as? Bool) ?? ((match?["matched"] as? Bool) ?? false)
        let matchStatus = (match?["statusCode"] as? Int) ?? 2004
        let matchedExternalId = match?["externalId"] as? String
        let matchedExternalName = match?["externalName"] as? String
        return (
            livenessPassed,
            livenessStatus,
            matchMatched,
            matchStatus,
            matchedExternalId,
            matchedExternalName
        )
    }

    private func faceBoxText(from face: [String: Any]) -> String? {
        guard let faceBox = face["faceBox"] as? [String: Any] else {
            return nil
        }
        guard
            let left = faceBox["left"] as? Int,
            let top = faceBox["top"] as? Int,
            let right = faceBox["right"] as? Int,
            let bottom = faceBox["bottom"] as? Int
        else {
            return nil
        }
        return "Box: \(left),\(top),\(right),\(bottom)"
    }

    private func describeLiveness(statusCode: Int, passed: Bool) -> String {
        switch statusCode {
        case 1001:
            return "passed (1001)"
        case 1000:
            return "waiting for more frames (1000)"
        case 1002:
            return "failed (1002)"
        default:
            return passed ? "passed (\(statusCode))" : "unknown (\(statusCode))"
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
        switch statusCode {
        case 2002:
            return "not matched"
        default:
            return "no registered face to compare"
        }
    }

    private func updateWarmUpStatus(message: String, progress: Double) {
        guard isWarmUpInProgress else {
            return
        }
        output = message
        warmUpProgress = min(max(progress, 0), 0.95)
    }

    private func warmUpFailureMessage(_ result: String) -> String {
        if result.hasPrefix("6001|") {
            return "Refresh token expired. Tap Register Device to obtain a new token."
        }
        if result.hasPrefix("4002|") {
            return "Refresh token invalid or missing date. Tap Register Device to provision again."
        }
        return result
    }

    private var registrationConfiguration: HostDeviceRegistrationConfiguration? {
        let values = [registrationAPIURL, clientID, clientAPISecret, accessCode]
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard values.allSatisfy({ !$0.isEmpty }) else { return nil }
        return HostDeviceRegistrationConfiguration(
            apiURL: values[0],
            clientID: values[1],
            clientAPISecret: values[2],
            accessCode: values[3]
        )
    }

    private func persistRegistrationConfiguration(_ configuration: HostDeviceRegistrationConfiguration) {
        SampleKeychain.set(configuration.apiURL, forKey: Self.apiURLKey)
        SampleKeychain.set(configuration.clientID, forKey: Self.clientIDKey)
        SampleKeychain.set(configuration.clientAPISecret, forKey: Self.clientSecretKey)
        SampleKeychain.set(configuration.accessCode, forKey: Self.accessCodeKey)
    }

    private func modelsRootDirectory() -> URL {
        FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("facetagr/models", isDirectory: true)
    }

    private func refreshDeviceTokenSynchronously(
        currentToken: String,
        configuration: HostDeviceRegistrationConfiguration?
    ) {
        guard let configuration else { return }
        let semaphore = DispatchSemaphore(value: 0)
        HostDeviceRegistration.refreshDeviceToken(configuration: configuration, currentDeviceToken: currentToken) { result in
            if case .success(let registration) = result {
                SampleKeychain.set(registration.deviceToken, forKey: Self.deviceTokenKey)
            }
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 30)
    }

    private final class WarmUpProgressReporter: @unchecked Sendable {
        private let modelRootURL: URL
        private let totalFiles: Int
        private let statusHandler: (String, Double) -> Void
        private let lock = NSLock()
        private var isRunning = false
        private var worker: DispatchWorkItem?

        init(modelRootURL: URL, totalFiles: Int, statusHandler: @escaping (String, Double) -> Void) {
            self.modelRootURL = modelRootURL
            self.totalFiles = totalFiles
            self.statusHandler = statusHandler
        }

        func start() {
            lock.lock()
            guard !isRunning else {
                lock.unlock()
                return
            }
            isRunning = true
            lock.unlock()

            let workItem = DispatchWorkItem { [weak self] in
                guard let self else { return }
                self.statusHandler("Checking license...", 0.1)
                Thread.sleep(forTimeInterval: 0.35)
                while self.shouldContinueRunning() {
                    let count = self.countDownloadedModelFiles()
                    if count >= self.totalFiles {
                        self.statusHandler("Initializing on-device engine...", 0.9)
                    } else if count > 0 {
                        let progress = 0.25 + (Double(count) / Double(max(self.totalFiles, 1))) * 0.55
                        self.statusHandler("Preparing SDK assets... (\(count)/\(self.totalFiles))", progress)
                    } else {
                        self.statusHandler("Preparing SDK assets...", 0.25)
                    }
                    Thread.sleep(forTimeInterval: 0.35)
                }
            }

            worker = workItem
            DispatchQueue.global(qos: .utility).async(execute: workItem)
        }

        func finish() {
            lock.lock()
            isRunning = false
            lock.unlock()
            worker?.cancel()
            worker = nil
        }

        private func shouldContinueRunning() -> Bool {
            lock.lock()
            defer { lock.unlock() }
            return isRunning
        }

        private func countDownloadedModelFiles() -> Int {
            guard let enumerator = FileManager.default.enumerator(
                at: modelRootURL,
                includingPropertiesForKeys: [.isRegularFileKey],
                options: [.skipsHiddenFiles]
            ) else {
                return 0
            }

            var count = 0
            for case let fileURL as URL in enumerator {
                let ext = fileURL.pathExtension.lowercased()
                if ["bin", "param", "json", "mnn"].contains(ext) {
                    count += 1
                }
            }
            return count
        }
    }
}
