# FaceTagr SDK – Native iOS Integration Guide

Add the FaceTagr face SDK (`FaceTagrSDK.xcframework`) to a native iOS app. Reference app:
`samples/ios_xcframework_app` (SwiftUI + Swift). For an AI coding agent, give it
[`AGENT_INTEGRATION.md`](AGENT_INTEGRATION.md) instead.

## 1. How it fits together

- The SDK makes **no network requests**. Your app (the host) calls the FaceTagr API to register
  the device, downloads the model files, passes the download directory to the SDK with
  `saveModelFilesFromDirectory:`, and stores the returned `DeviceToken`.
- On every launch the app initialises the SDK with your **license token** and the stored token:
  `initializeEngineWithLicense:refreshToken:`.
- The SDK is an Objective-C class `FaceTagrEngineBridge`; Swift uses it through a bridging header.
- Sample files to copy: `HostDeviceRegistration.swift` (registration, model download, token
  refresh), `FaceTagrSample-Bridging-Header.h` (the bridge interface), and the calls in
  `FaceTagrController.swift`.

## 2. Requirements

| | Minimum |
|---|---|
| iOS | Deployment target 15.0+ |
| Tools | Xcode 15+, Swift 5 |
| Devices | Physical iPhone/iPad for camera features (simulator builds work for compiling) |

## 3. Quick start: run the sample first

1. Unzip the release zip at the repository root so `distribution/ios/FaceTagrSDK.xcframework` exists.
2. Put your iOS license token in `FaceTagrController.swift` (`defaultLicenseToken`).
3. Open `samples/ios_xcframework_app/FaceTagrXCFrameworkSample.xcodeproj`, choose your team
   under *Signing & Capabilities*, and set the bundle identifier to the one your license is bound to.
4. Run on a device. In **Host Provisioning** enter the API URL (default
   `https://sdk.facetagr.com/facetyckapi/api/`; the app appends `/initializedeviceregistration`
   and `/refreshdevicetoken`), Client API ID, Client API secret and OTP; tap **Register Device**, then initialize.

## 4. Add the SDK to your app

1. Drag `distribution/ios/FaceTagrSDK.xcframework` into the project. In the app target,
   *General > Frameworks, Libraries, and Embedded Content*, set it to **Embed & Sign**.
2. Add a bridging header (or extend yours) with the contents of
   `FaceTagrSample-Bridging-Header.h`, and set *Build Settings > Objective-C Bridging Header*
   to it. The header declares `FaceTagrEngineBridge` itself; the XCFramework provides its implementation.
3. Set the deployment target to 15.0 or higher.
4. **Info.plist**: `NSCameraUsageDescription` and, if you register faces from the gallery,
   `NSPhotoLibraryUsageDescription`.
5. **Bundle identifier** must equal the one in your iOS license (error `4003` otherwise).
6. Copy `HostDeviceRegistration.swift` into your target.

## 5. Start-up sequence (see `FaceTagrController.swift`)

1. Read the stored `DeviceToken` (Keychain in the sample, `SampleKeychain`).
2. No token → provision: POST `{apiUrl}/initializedeviceregistration` with Client API ID,
   secret and OTP, download every `ModelDetails.PresignedURL` into one directory, call
   `saveModelFilesFromDirectory:`, store the returned `DeviceToken`.
3. `initializeEngineWithLicense:refreshToken:` — the result is a string `"<code>|<message>"`;
   `1001|…` means ready.
4. Result `6001|…` (token expired): POST `{apiUrl}/refreshdevicetoken`, store the new token
   (models are **not** downloaded again) and initialise again.
5. Then `detectFacesFromImageData:`, `registerFaceFromImageData:externalId:externalName:`,
   `deleteRegisteredFace:`. Call `shutdownEngine` when done.

Status codes: `1001` ready/valid, `4002` device token invalid (register the device again), `4003` application ID
mismatch, `4004` license expired, `4006` platform mismatch, `6001` refresh token expired,
`2001` matched, `2002` not matched, `1101` face saved, `1102` face already registered,
`5001` generic failure (usually models not provisioned yet).

## 6. Checklist before shipping

- [ ] Your own license token, loaded from secure configuration (the sample ships a placeholder)
- [ ] Bundle identifier matches the license; your own signing team
- [ ] Camera (and photo library) usage strings in Info.plist
- [ ] Registration succeeds; models provisioned on first run; `6001` refresh tested
- [ ] Client API secret is **not** hard-coded (the sample takes it as input for demo purposes only)
- [ ] Client API secret, OTP and `DeviceToken` are stored in the Keychain (`kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`; see `SampleKeychain`), never in UserDefaults
- [ ] The API URL is checked: `https://` only, host in an allowlist (`RegistrationAPIPolicy.allowedHosts`); model URLs must be `https://`
- [ ] Production: prefer your backend calling the registration API, so the client secret never reaches the device
- [ ] Release build tested on a physical device
- [ ] App size reviewed: the XCFramework adds roughly 43 MB plus downloaded models

## 7. Troubleshooting

| Symptom | Likely cause / fix |
|---|---|
| `Cannot find 'FaceTagrEngineBridge' in scope` | Bridging header missing or not set in Build Settings |
| Linker: framework not found | XCFramework not linked, or its location is not in Framework Search Paths |
| App crashes at launch: image not found | XCFramework set to *Do Not Embed*; use **Embed & Sign** |
| `4003` | Bundle ID differs from the license |
| `5001` right after install | Models not provisioned; run Register Device first |
| `6001` | `DeviceToken` expired; refresh then initialise again |
| Simulator on Intel Mac | The sample excludes `x86_64` simulator slices; use an Apple-silicon Mac or a device |

## 8. Support

Contact FaceTagr for license tokens, API credentials and SDK release packages.
