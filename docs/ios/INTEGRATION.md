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

### Flow chart

Purple steps are done by your app and use the network. Green steps run in the SDK on the device.

```mermaid
flowchart TD
    A["Get license and credentials"] --> B{"DeviceToken saved?"}
    B -- No --> C["Register device<br/>API returns DeviceToken"]
    C --> D["Download SDK files<br/>From the returned URLs"]
    D --> E["Save SDK files<br/>SDK stores them"]
    E --> F["Initialize SDK<br/>License and DeviceToken"]
    B -- Yes --> F
    F -- Code 6001 --> G["Refresh token"]
    G --> F
    F --> H["SDK ready<br/>Runs fully on device"]
    H --> I["Face to template<br/>Register or export"]
    H --> J["Analyze frame<br/>Liveness and match"]
    H --> K["Delete face<br/>By external ID"]
    H --> L["Restore face<br/>From a template"]
    J --> M["Shutdown when done"]

    classDef app fill:#EEEDFE,stroke:#534AB7,color:#26215C
    classDef sdk fill:#E1F5EE,stroke:#0F6E56,color:#04342C
    class C,D,G app
    class E,F,H,I,J,K,L sdk
```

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

### Face template export and restore

Normal registration does not return the face template. To get it, use the export call,
which registers the face and also returns an encrypted template. The restore call loads an
exported template back into the SDK.

```swift
// FaceTagrEngineBridge
let exported = engine.registerFaceAndExportTemplate(
    fromImageData: imageData, externalId: externalId, externalName: externalName) as String
let restored = engine.restoreFaceTemplate(encryptedTemplate) as String  // "1101|..." on success
```

On success the export call returns `1101|message|externalId|encryptedTemplate`; otherwise
`code|message`. The template is the last part: do not log or display the whole string.
The sample app does not call the export method.

If your app keeps an exported template, treat it as biometric data even though it is
encrypted: send it only over HTTPS, never log it, and delete it when the person's
registration is deleted.

### Enrollment limit

The number of faces a device can register is changed with a **signed update**:

```swift
let result = engine.updateEnrollmentLimit(signedUpdate) as String  // FaceTagrEngineBridge, "code|message"
```

The SDK makes no network calls, so your app or backend must obtain the signed string and
pass it in unchanged. The sample apps do not fetch one. Contact FaceTagr to find out how
signed updates are issued for your account and when to apply them.

### Values to pass from device registration (SDK 1.0.4)

**Upgrading to 1.0.4:** you need a **new license token** (licenses made for 1.0.3 or earlier are
rejected), and every phone must **register again** to get a new `DeviceToken`.

**Required from 1.0.4:** pass the `DeviceToken` every time you initialise the SDK. Without it,
initialisation returns `5006` (Device is not set up). Save it securely after registration, and
refresh it when the SDK returns `6001`.

**Required from 1.0.3:** without `file_token` the SDK cannot save or open the SDK files and returns
`5012`. When you update an app, any phone that was registered without `file_token` must register
again.

Your app already calls the registration API. Add these steps:

1. Put the SDK's device public key in the request as `DevicePublicKey`.
2. From `JsonData` in the response, pass `file_token` to the SDK when you save the SDK files.
3. Pass `data_token` to the SDK. Face template export and restore need it.

Treat both values as opaque: pass them on unchanged, and do not log them. They only work on the
phone that sent the public key, so register each phone separately.

```swift
payload["DevicePublicKey"] = engine.devicePublicKey()

// after downloading the SDK files
let saved = engine.saveModelFiles(fromDirectory: path, fileToken: jsonData["file_token"] as? String) as String
let token = engine.saveDataToken(jsonData["data_token"] as? String) as String
```

Add `devicePublicKey`, `saveModelFilesFromDirectory:fileToken:` and `saveDataToken:` to your
bridging header, as in the sample.

### Return codes and messages (SDK 1.0.4)

Each result has a code and a message, the same on Android and iOS.

| Code | Message |
|---|---|
| `1001` | License valid / SDK files saved successfully / Settings updated successfully / Enrollment limit updated successfully |
| `1101` | Save success |
| `1102` | Face already registered, followed by the existing ID |
| `1110` | Delete success |
| `2110` | Invalid ID |
| `2111` | Record not found |
| `2112`, `2114` | Oops something went wrong |
| `2113` | No face detected |
| `2115` | Image conversion failed |
| `2116` | Invalid name |
| `2117` | Registration limit exceeded |
| `4002` | Data validation failed / Invalid refresh token / Refresh token date is missing / Invalid settings / enrollment limit errors |
| `4003` | Application ID mismatch |
| `4004` | License expired |
| `4005` | License not active yet |
| `4006` | Platform mismatch |
| `4007` | Mode not allowed |
| `4008`, `5012`, `5013`, `5014` | Invalid settings, Register the device again |
| `5001` | SDK not initialized / SDK files folder not found / No valid SDK files found / Unable to save SDK files / Unable to open secure storage / Oops something went wrong |
| `5006` | Device is not set up. Register the device and initialize the SDK |
| `5011` | License verification failed |
| `5006` | Device is not set up. Register the device and initialize the SDK |
| `6001` | Refresh token is expired |

Face analysis returns numbers only: liveness `1000` waiting for more frames, `1001` passed, `1002`
failed; match `2001` matched, `2002` not matched, `2004` not run.

Registering or deleting a face before the SDK is started returns `5001|SDK not initialized`
instead of throwing an error, and face detection returns an empty list. Start the SDK first.
Check the code in your app, not the message text.

### Check a license without starting the SDK

```swift
let response = engine.checkLicense(licenseToken) as String   // "1001|License valid|..."
```

Read the fields by position and ignore any extra ones; newer SDKs may add fields at the end.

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
