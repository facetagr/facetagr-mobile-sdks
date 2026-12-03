import SwiftUI
import AVFoundation
import UIKit
import CoreImage

struct ContentView: View {
    @StateObject private var controller = FaceTagrController()
    @State private var isShowingCameraCapture = false
    @State private var isShowingGalleryCapture = false
    @State private var isShowingAnalyzeCamera = false

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 28) {
                heroSection

                sectionCard(
                    title: "Host Provisioning",
                    body: "The host app registers the device, downloads the returned models, and saves them into the SDK. The SDK does not make network requests."
                ) {
                    VStack(spacing: 14) {
                        sampleTextField(
                            placeholder: "Registration API URL",
                            text: $controller.registrationAPIURL
                        )

                        sampleTextField(
                            placeholder: "Client API ID",
                            text: $controller.clientID
                        )

                        sampleSecureField(
                            placeholder: "Client API secret",
                            text: $controller.clientAPISecret
                        )

                        sampleTextField(
                            placeholder: "OTP / access code",
                            text: $controller.accessCode
                        )

                        secondaryButton(
                            title: controller.isHostProvisioningInProgress ? "Registering Device..." : "Register Device",
                            action: controller.registerDevice
                        )
                        .disabled(controller.isHostProvisioningInProgress || controller.isWarmUpInProgress)

                        Text(controller.deviceToken.isEmpty
                             ? "No DeviceToken saved"
                             : "DeviceToken saved for local startup and token refresh")
                            .font(.system(size: 13, weight: .medium))
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                sectionCard(
                    title: "Registration Identity",
                    body: "Use the same person details during registration so match results can return both external ID and external name."
                ) {
                    VStack(spacing: 14) {
                        sampleTextField(
                            placeholder: "External ID (for example EMP001)",
                            text: $controller.externalId
                        )

                        sampleTextField(
                            placeholder: "External Name (for example Sudhakar)",
                            text: $controller.externalName
                        )

                        primaryButton(
                            title: "Register From Camera",
                            action: { isShowingCameraCapture = true }
                        )
                        .disabled(!controller.isSdkReady)

                        secondaryButton(
                            title: "Register From Gallery",
                            action: { isShowingGalleryCapture = true }
                        )
                        .disabled(!controller.isSdkReady)
                    }
                }

                sectionCard(
                    title: "Capture Actions",
                    body: "Open the live camera preview to analyze faces continuously using the on-device engine."
                ) {
                    VStack(spacing: 14) {
                        secondaryButton(
                            title: "Analyze Face",
                            action: { isShowingAnalyzeCamera = true }
                        )
                        .disabled(!controller.isSdkReady)

                        secondaryButton(
                            title: "Delete Face",
                            action: controller.deleteFace
                        )
                        .disabled(!controller.isSdkReady)

                        secondaryButton(
                            title: "Shutdown",
                            action: controller.shutdown
                        )
                    }
                }

                sectionCard(title: "Output", body: nil) {
                    VStack(alignment: .leading, spacing: 14) {
                        HStack(alignment: .top, spacing: 12) {
                            Circle()
                                .fill(statusDotColor)
                                .frame(width: 14, height: 14)
                                .padding(.top, 4)

                            Text(controller.output)
                                .font(.system(size: 17, weight: .semibold))
                                .foregroundStyle(statusTextColor)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }

                        if controller.isWarmUpInProgress {
                            ProgressView(value: controller.warmUpProgress)
                                .progressViewStyle(.linear)
                                .tint(Color.blue)
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.vertical, 16)
                    .background(statusBackgroundColor)
                    .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
                }
            }
            .padding(.horizontal, 24)
            .padding(.vertical, 20)
        }
        .background(Color(red: 0.97, green: 0.96, blue: 0.94).ignoresSafeArea())
        .task {
            controller.startWarmUpIfNeeded()
        }
        .fullScreenCover(isPresented: $isShowingCameraCapture) {
            CameraCaptureView(sourceType: .camera) { imageData in
                guard let imageData else {
                    controller.output = "Camera capture cancelled"
                    return
                }
                controller.registerFace(fromImageData: imageData)
            }
        }
        .fullScreenCover(isPresented: $isShowingGalleryCapture) {
            CameraCaptureView(sourceType: .photoLibrary) { imageData in
                guard let imageData else {
                    controller.output = "Gallery selection cancelled"
                    return
                }
                controller.registerFace(fromImageData: imageData)
            }
        }
        .fullScreenCover(isPresented: $isShowingAnalyzeCamera) {
            LiveCameraAnalyzeView(controller: controller)
        }
    }

    private var heroSection: some View {
        ZStack(alignment: .leading) {
            RoundedRectangle(cornerRadius: 30, style: .continuous)
                .fill(
                    LinearGradient(
                        colors: [
                            Color(red: 0.27, green: 0.42, blue: 0.95),
                            Color(red: 0.17, green: 0.29, blue: 0.75)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                )

            VStack(alignment: .leading, spacing: 18) {
                Text("Fully Local SDK Sample")
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(.white.opacity(0.14))
                    .clipShape(Capsule())

                Text("FaceTagr iOS Demo")
                    .font(.system(size: 30, weight: .bold))
                    .foregroundStyle(.white)

                Text("Bundle ID: \(controller.bundleIdText)")
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(.white.opacity(0.82))
            }
            .padding(26)
        }
        .frame(maxWidth: .infinity)
        .frame(height: 240)
    }

    private var statusBackgroundColor: Color {
        if controller.isWarmUpFailed {
            return Color(red: 0.99, green: 0.90, blue: 0.90)
        }
        return Color(red: 0.88, green: 0.97, blue: 0.92)
    }

    private var statusTextColor: Color {
        controller.isWarmUpFailed
            ? Color(red: 0.77, green: 0.27, blue: 0.27)
            : Color(red: 0.12, green: 0.53, blue: 0.39)
    }

    private var statusDotColor: Color {
        controller.isWarmUpFailed
            ? Color(red: 0.92, green: 0.61, blue: 0.61)
            : Color(red: 0.69, green: 0.90, blue: 0.79)
    }

    @ViewBuilder
    private func sectionCard<Content: View>(
        title: String,
        body: String?,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 18) {
            Text(title)
                .font(.system(size: 19, weight: .bold))
                .foregroundStyle(Color.black.opacity(0.92))

            if let body {
                Text(body)
                    .font(.system(size: 15, weight: .medium))
                    .foregroundStyle(Color.black.opacity(0.52))
                    .fixedSize(horizontal: false, vertical: true)
            }

            content()
        }
        .padding(22)
        .background(Color.white)
        .clipShape(RoundedRectangle(cornerRadius: 28, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 28, style: .continuous)
                .stroke(Color.black.opacity(0.06), lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.03), radius: 14, y: 8)
    }

    private func sampleTextField(
        placeholder: String,
        text: Binding<String>
    ) -> some View {
        TextField(placeholder, text: text)
            .font(.system(size: 17, weight: .medium))
            .padding(.horizontal, 18)
            .frame(height: 62)
            .background(Color(red: 0.96, green: 0.95, blue: 0.93))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.black.opacity(0.06), lineWidth: 1)
            )
    }

    private func sampleSecureField(
        placeholder: String,
        text: Binding<String>
    ) -> some View {
        SecureField(placeholder, text: text)
            .font(.system(size: 17, weight: .medium))
            .padding(.horizontal, 18)
            .frame(height: 62)
            .background(Color(red: 0.96, green: 0.95, blue: 0.93))
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .stroke(Color.black.opacity(0.06), lineWidth: 1)
            )
    }

    private func primaryButton(
        title: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 18, weight: .bold))
                .frame(maxWidth: .infinity)
                .frame(height: 64)
        }
        .buttonStyle(SampleFilledButtonStyle())
    }

    private func secondaryButton(
        title: String,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
                .font(.system(size: 18, weight: .bold))
                .frame(maxWidth: .infinity)
                .frame(height: 64)
        }
        .buttonStyle(SampleOutlineButtonStyle())
    }

}

private struct SampleFilledButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(.white)
            .background(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .fill(
                        LinearGradient(
                            colors: [
                                Color(red: 0.24, green: 0.40, blue: 0.89),
                                Color(red: 0.16, green: 0.31, blue: 0.86)
                            ],
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
            )
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.95 : 1)
    }
}

private struct SampleOutlineButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(Color.black.opacity(0.88))
            .background(Color.white)
            .overlay(
                RoundedRectangle(cornerRadius: 20, style: .continuous)
                    .stroke(Color.black.opacity(0.10), lineWidth: 1)
            )
            .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            .scaleEffect(configuration.isPressed ? 0.985 : 1)
            .opacity(configuration.isPressed ? 0.96 : 1)
    }
}

private struct CameraCaptureView: UIViewControllerRepresentable {
    let sourceType: UIImagePickerController.SourceType
    let onComplete: (Data?) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onComplete: onComplete)
    }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = UIImagePickerController.isSourceTypeAvailable(sourceType) ? sourceType : .photoLibrary
        picker.mediaTypes = ["public.image"]
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        private let onComplete: (Data?) -> Void

        init(onComplete: @escaping (Data?) -> Void) {
            self.onComplete = onComplete
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            picker.dismiss(animated: true)
            onComplete(nil)
        }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            picker.dismiss(animated: true)
            let image = (info[.editedImage] ?? info[.originalImage]) as? UIImage
            onComplete(image?.jpegData(compressionQuality: 0.92))
        }
    }
}

private struct LiveCameraAnalyzeView: View {
    @Environment(\.dismiss) private var dismiss
    @ObservedObject var controller: FaceTagrController
    @StateObject private var runner: LiveCameraRunner

    init(controller: FaceTagrController) {
        self.controller = controller
        _runner = StateObject(wrappedValue: LiveCameraRunner(controller: controller))
    }

    var body: some View {
        ZStack {
            CameraPreviewView(session: runner.session)
                .ignoresSafeArea()
                .background(Color.black)

            VStack(spacing: 0) {
                VStack(alignment: .leading, spacing: 14) {
                    Text("Live Face Analysis")
                        .font(.system(size: 22, weight: .bold))
                        .foregroundStyle(.white)

                    Text(runner.statusText)
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.black.opacity(0.82))
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 18)
                        .background(Color.white)
                        .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                }
                .padding(.horizontal, 20)
                .padding(.top, 18)
                .padding(.bottom, 20)
                .background(Color.black.opacity(0.72))

                Spacer()

                HStack {
                    Text("Analyzing every 500 ms")
                        .font(.system(size: 17, weight: .medium))
                        .foregroundStyle(.white.opacity(0.84))

                    Spacer()

                    Button("Close") {
                        runner.stop()
                        dismiss()
                    }
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 28)
                    .padding(.vertical, 14)
                    .background(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .fill(Color(red: 0.18, green: 0.38, blue: 0.93))
                    )
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 18)
                .background(Color.black.opacity(0.72))
            }
        }
        .alert(
            runner.popupTitle ?? "",
            isPresented: $runner.isShowingPopup
        ) {
            Button("Close Popup") {
                runner.resume()
            }
        } message: {
            Text(runner.popupMessage ?? "")
        }
        .task {
            runner.start()
        }
        .onDisappear {
            runner.stop()
        }
    }
}

private struct CameraPreviewView: UIViewRepresentable {
    let session: AVCaptureSession

    func makeUIView(context: Context) -> PreviewContainerView {
        let view = PreviewContainerView()
        view.previewLayer.session = session
        view.previewLayer.videoGravity = .resizeAspectFill
        return view
    }

    func updateUIView(_ uiView: PreviewContainerView, context: Context) {
        uiView.previewLayer.session = session
    }
}

private final class PreviewContainerView: UIView {
    override class var layerClass: AnyClass {
        AVCaptureVideoPreviewLayer.self
    }

    var previewLayer: AVCaptureVideoPreviewLayer {
        layer as! AVCaptureVideoPreviewLayer
    }
}

private final class LiveCameraRunner: NSObject, ObservableObject, AVCaptureVideoDataOutputSampleBufferDelegate {
    @Published var statusText = "Camera preview is starting..."
    @Published var isShowingPopup = false
    @Published var popupTitle: String?
    @Published var popupMessage: String?

    let session = AVCaptureSession()

    private let controller: FaceTagrController
    private let outputQueue = DispatchQueue(label: "com.facetagr.ios.camera.analysis")
    private let ciContext = CIContext()
    private var lastAnalysisTime = Date.distantPast
    private var isPaused = false
    private var isConfigured = false

    init(controller: FaceTagrController) {
        self.controller = controller
        super.init()
    }

    func start() {
        guard !session.isRunning else { return }
        configureSessionIfNeeded()
        outputQueue.async { [weak self] in
            self?.session.startRunning()
        }
    }

    func stop() {
        outputQueue.async { [weak self] in
            self?.session.stopRunning()
        }
    }

    func resume() {
        isPaused = false
        isShowingPopup = false
        popupTitle = nil
        popupMessage = nil
        statusText = "Analyzing every 500 ms"
    }

    private func configureSessionIfNeeded() {
        guard !isConfigured else { return }
        isConfigured = true

        session.beginConfiguration()
        session.sessionPreset = .high

        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .front),
              let input = try? AVCaptureDeviceInput(device: device),
              session.canAddInput(input) else {
            DispatchQueue.main.async {
                self.statusText = "Front camera is unavailable"
            }
            session.commitConfiguration()
            return
        }
        session.addInput(input)

        let output = AVCaptureVideoDataOutput()
        output.alwaysDiscardsLateVideoFrames = true
        output.videoSettings = [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA
        ]
        output.setSampleBufferDelegate(self, queue: outputQueue)
        guard session.canAddOutput(output) else {
            DispatchQueue.main.async {
                self.statusText = "Unable to start camera output"
            }
            session.commitConfiguration()
            return
        }
        session.addOutput(output)
        if let connection = output.connection(with: .video) {
            if #available(iOS 17.0, *) {
                connection.videoRotationAngle = 90
            } else if connection.isVideoOrientationSupported {
                connection.videoOrientation = .portrait
            }
            if connection.isVideoMirroringSupported {
                connection.isVideoMirrored = true
            }
        }

        session.commitConfiguration()
        DispatchQueue.main.async {
            self.statusText = "Analyzing every 500 ms"
        }
    }

    func captureOutput(
        _ output: AVCaptureOutput,
        didOutput sampleBuffer: CMSampleBuffer,
        from connection: AVCaptureConnection
    ) {
        guard !isPaused else { return }
        let now = Date()
        guard now.timeIntervalSince(lastAnalysisTime) >= 0.5 else { return }
        lastAnalysisTime = now

        guard let imageData = makeJPEGData(from: sampleBuffer) else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let feedback = self.controller.analyzeLiveFrame(fromImageData: imageData)
            self.statusText = feedback.statusText
            if feedback.shouldPause {
                self.isPaused = true
                self.popupTitle = feedback.popupTitle
                self.popupMessage = feedback.popupMessage
                self.isShowingPopup = true
            }
        }
    }

    private func makeJPEGData(from sampleBuffer: CMSampleBuffer) -> Data? {
        guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer) else {
            return nil
        }
        let ciImage = CIImage(cvPixelBuffer: pixelBuffer)
        guard let cgImage = ciContext.createCGImage(ciImage, from: ciImage.extent) else {
            return nil
        }
        let image = UIImage(cgImage: cgImage, scale: 1, orientation: .rightMirrored)
        return image.jpegData(compressionQuality: 0.82)
    }
}
