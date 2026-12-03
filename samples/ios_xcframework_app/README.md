# FaceTagr iOS XCFramework Sample (native iOS, SwiftUI)

Reference app that consumes the packaged `FaceTagrSDK.xcframework` from a native iOS app.
See [`../../docs/ios/INTEGRATION.md`](../../docs/ios/INTEGRATION.md) for the full guide.

## Run

1. Unzip the SDK release zip at the repository root so `distribution/ios/FaceTagrSDK.xcframework` exists.
2. Put your iOS license token in `FaceTagrXCFrameworkSample/FaceTagrController.swift` (`defaultLicenseToken`).
3. Open `FaceTagrXCFrameworkSample.xcodeproj`, select your own team under *Signing & Capabilities*, and set the bundle identifier to the one your license is bound to (the sample uses `com.facetagr.sample`).
4. Run on a physical device (the camera needs real hardware).
5. In **Host Provisioning** enter the API URL (default `https://sdk.facetagr.com/facetyckapi/api/`), Client API ID, Client API secret and OTP, then tap **Register Device**, and then initialize.

## How it works

`HostDeviceRegistration.swift` is host-app code: it calls `{apiUrl}/initializedeviceregistration`, downloads each
`ModelDetails.PresignedURL`, and calls `saveModelFilesFromDirectory:` on the SDK bridge. The returned
`DeviceToken` is stored in `UserDefaults` and passed to `initializeEngineWithLicense:refreshToken:` on every launch.
If startup returns `6001` the host calls `{apiUrl}/refreshdevicetoken`, stores only the new token and retries
with the already-saved models. The SDK itself makes no network requests.

The bridging header `FaceTagrSample-Bridging-Header.h` declares the SDK's Objective-C interface for Swift.
Production apps should supply the Client API secret through secure configuration, not the app UI.
