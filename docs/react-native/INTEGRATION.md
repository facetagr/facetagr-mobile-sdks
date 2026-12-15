# FaceTagr SDK – React Native Integration Guide

This guide shows how to add the FaceTagr on-device face SDK (detection, liveness,
embedding, local registration and local matching) to your own React Native app on
**Android** and **iOS**. The sample app in
[`samples/react_native_facetagr_app`](../../samples/react_native_facetagr_app) is a working
reference; every step below points at the file to copy from.

## 1. How it fits together

```
React Native (TypeScript)         src/native/FaceTagrModule.ts   -> NativeModules.FaceTagrSdkModule
        |
  ┌─────┴───────────────────────────────┐
Android bridge (Kotlin)            iOS bridge (Swift + ObjC)
FaceTagrSdkModule.kt               FaceTagrReactNativeModule.swift/.m
        |                                  |
facetagr-sdk-release.aar           FaceTagrSDK.xcframework
```

- The SDK runs **fully on the device**. It makes **no network calls**.
- **Your app (host)** owns all server communication: it registers the device with
  FaceTagr (`initializedeviceregistration`), downloads the model files, stores the
  `DeviceToken`, and hands everything to the SDK. The sample's
  `HostDeviceRegistration.kt` / `HostDeviceRegistration.swift` show this.
- The SDK validates a signed license offline before any biometric call.

### What FaceTagr gives you

| Item | Notes |
|---|---|
| `distribution/android/aar/facetagr-sdk-release.aar` | Android SDK (arm64-v8a, armeabi-v7a native libs bundled inside) |
| `distribution/ios/FaceTagrSDK.xcframework` | iOS SDK (device + simulator slices, self-contained) |
| License token – Android | Bound to your Android `applicationId` |
| License token – iOS | Bound to your iOS bundle identifier |
| API URL, Client API ID, Client API secret | For the host `initializedeviceregistration` call |
| OTP | Used when registering a device |

> The `distribution/` folder is excluded from Git history (see `.gitignore`). Download
> the release package from this repository's **GitHub Releases** page and unzip it so
> that `distribution/` sits at the repository root, next to `samples/`.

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
| React Native | 0.76.x (sample uses 0.76.1, bare workflow, not Expo Go) |
| Node | 18+ |
| Android | `minSdk 24`, `compileSdk/targetSdk 35`, JDK 17, Android Gradle Plugin 8.6, Kotlin 2.0 |
| iOS | Deployment target 15.0+, Xcode 15+, CocoaPods, Swift 5 |
| Devices | Test on physical devices; the camera features need real hardware |

Companion JS packages used by the sample (install them in your app too):

```bash
npm install react-native-vision-camera react-native-image-picker
```

## 3. Quick start: run the sample first

```bash
cd samples/react_native_facetagr_app
npm ci
# put your license tokens in src/config.ts
npm start                    # Metro bundler, leave running
```

Android: `npm run android` (applicationId must match your license, see 4.2).
iOS: `cd ios && pod install && cd ..`, open `ios/FaceTagrReactNativeSample.xcworkspace`,
choose your signing team, set the bundle identifier to the one in your license, run on device.

Inside the app: enter API URL, Client API ID, Client API secret and OTP under *Host
Provisioning* → **Register Device**. After that the SDK shows ready and the face
registration / live camera screens work.

## 4. Android integration

### 4.1 Add the AAR

1. Copy `facetagr-sdk-release.aar` into your app, for example
   `android/app/libs/facetagr-sdk-release.aar`.
2. In `android/app/build.gradle`:

```gradle
dependencies {
    implementation("com.facebook.react:react-android")
    implementation(files("libs/facetagr-sdk-release.aar"))   // FaceTagr SDK
}
```

(The sample uses a relative path to `distribution/android/aar/`; either works.)
The AAR contains all native `.so` libraries; no extra `jniLibs` setup is needed.

### 4.2 Application ID

Set `applicationId` in `android/app/build.gradle` to the ID in your Android license
(the sample ships with `com.facetagr.samplejava`). A mismatch returns status `4003`
*Application ID mismatch*.

### 4.3 Permissions (`AndroidManifest.xml`)

```xml
<uses-permission android:name="android.permission.INTERNET" />
<uses-permission android:name="android.permission.CAMERA" />
```

### 4.4 Add the bridge

Copy these files from
`samples/react_native_facetagr_app/android/app/src/main/java/com/facetagr/reactnativefacetagr/facetagr/`
into your app's package (change the `package` line to your own):

- `FaceTagrSdkModule.kt` – exposes the SDK to JavaScript
- `FaceTagrSdkPackage.kt` – registers the module
- `HostDeviceRegistration.kt` – host-side device registration, model download, token refresh

### 4.5 Register the package

In `MainApplication.kt`:

```kotlin
override fun getPackages(): List<ReactPackage> =
    PackageList(this).packages.apply {
        add(FaceTagrSdkPackage())
    }
```

### 4.6 Release builds

`proguard-rules.pro` in the sample is empty; the AAR ships its own consumer rules
(`proguard.txt`). If you enable minification, run a release build and verify
initialization still succeeds.

## 5. iOS integration

### 5.1 Add the XCFramework

1. Copy `FaceTagrSDK.xcframework` into your repo, for example `ios/FaceTagrSDK.xcframework`.
2. In Xcode, select your app target → **General** → *Frameworks, Libraries, and
   Embedded Content* → add `FaceTagrSDK.xcframework` and set it to **Embed & Sign**.
   (The framework is dynamic; it must be embedded.)

### 5.2 Add the bridge files

Copy from `samples/react_native_facetagr_app/ios/` into your `ios/` folder and add them
to the app target in Xcode:

- `FaceTagrReactNativeModule.swift`
- `FaceTagrReactNativeModule.m` (exports the Swift module to React Native)
- `HostDeviceRegistration.swift`
- `FaceTagrSDKWrapper.h` / `FaceTagrSDKWrapper.m`
- `FaceTagrSDKBridge.podspec`

If your project has no Swift bridging header yet, let Xcode create one when prompted
(or copy `FaceTagrReactNativeSample-Bridging-Header.h`) and make sure it contains:

```objc
#import <React/RCTBridgeModule.h>
#import <FaceTagrSDKBridge/FaceTagrSDKWrapper.h>
```

The Swift files do not `import FaceTagrSDKBridge`; the wrapper is exposed through this header.

### 5.3 Podfile

Add the local pod inside your app target. It works with or without `use_frameworks!`; keep
your app's existing setting:

```ruby
target 'YourApp' do
  config = use_native_modules!
  use_react_native!(...)

  pod 'FaceTagrSDKBridge', :path => '.'
end
```

Then run `cd ios && pod install`.

### 5.4 Info.plist

```xml
<key>NSCameraUsageDescription</key>
<string>Used to verify a live face and register a face.</string>
<key>NSPhotoLibraryUsageDescription</key>
<string>Used to register a face from a selected photo.</string>
<key>NSPhotoLibraryAddUsageDescription</key>
<string>Used to save captured photos when requested.</string>
```

`NSLocalNetworkUsageDescription` is only needed for debug builds that reach Metro over
the local network.

### 5.5 Bundle identifier and signing

Set the bundle identifier to the one in your iOS license (the sample uses
`com.facetagr.sample`) and choose your own development team under *Signing &
Capabilities*. A mismatch returns `4003`.

## 6. JavaScript side

Copy `src/native/FaceTagrModule.ts` and `src/config.ts`. Put your two license tokens in
`src/config.ts` (or better, load them from your own secure config).

### 6.1 Start-up sequence (see `src/screens/HomeScreen.tsx`)

```ts
import {licenseToken} from './config';
import {FaceTagrModule} from './native/FaceTagrModule';

// 1. First run only: host registers the device, downloads models, saves them
//    into the SDK, and persists the DeviceToken.
await FaceTagrModule.registerDevice({apiUrl, clientId, clientSecret, otp});

// 2. Every app start: initialize the SDK offline with the stored DeviceToken.
const refreshToken = await FaceTagrModule.getStoredDeviceToken();
const result = await FaceTagrModule.initialize({
  licenseToken,
  ...(refreshToken ? {refreshToken} : {}),
});
// result.success === true  -> SDK ready

// 3. If result.message contains "6001" the token expired:
//    refresh it (token only, models are not downloaded again) and initialize again.
// Pass clientSecret / otp as '' to use the values saved natively at registration.
await FaceTagrModule.refreshDeviceToken({apiUrl, clientId, clientSecret: '', otp: '', deviceToken});
```

The client secret and OTP stay in native secure storage (Android Keystore / iOS Keychain).
`getRegistrationConfig()` returns only `apiUrl`, `clientId` and `hasSavedCredentials`.

**API URL.** The native helpers accept either the full `.../initializedeviceregistration`
URL or just the base URL and append `/initializedeviceregistration` for registration and
`/refreshdevicetoken` for token refresh. The production base URL is
`https://sdk.facetagr.com/facetyckapi/api/`, which the sample uses as its default.
If FaceTagr gives you a different base URL, enter that, including any path prefix.

### 6.2 Face operations

| Call | Purpose |
|---|---|
| `registerFace({imageUri, externalId, externalName})` | Detect, liveness-check and store a face locally |
| `deleteFace(externalId)` | Remove a registered face |
| `analyzeImage({imageUri})` | Detect + liveness + match a frame; returns status text/popup info (used by the live camera screen) |
| `registerFaceAndExportTemplate(...)` / `restoreFaceTemplate(...)` | Export/import an encrypted face template |
| `updateSettings({...})` | Adjust detection / match / liveness thresholds |
| `updateEnrollmentLimit(signedUpdate)` | Apply a signed enrollment-limit update |
| `shutdown()` | Release SDK resources |

The live camera sample (`LiveCameraScreen.tsx`) captures photos periodically with
`react-native-vision-camera` and calls `analyzeImage`; this avoids writing a native frame
processor and is the simplest pattern to copy.

### Face template export and restore

Normal registration does not return the face template. To get it, use the export call,
which registers the face and also returns an encrypted template. The restore call loads an
exported template back into the SDK.

```ts
const exported = await FaceTagrModule.registerFaceAndExportTemplate({imageUri, externalId, externalName});
// {success, statusCode, message, externalId, encryptedTemplate}

const restored = await FaceTagrModule.restoreFaceTemplate(encryptedTemplate);
```

If your app keeps an exported template, treat it as biometric data even though it is
encrypted: send it only over HTTPS, never log it, and delete it when the person's
registration is deleted.

### Enrollment limit

The number of faces a device can register is changed with a **signed update**:

```ts
const result = await FaceTagrModule.updateEnrollmentLimit(signedUpdate); // {success, statusCode, message}
```

The SDK makes no network calls, so your app or backend must obtain the signed string and
pass it in unchanged. The sample apps do not fetch one. Contact FaceTagr to find out how
signed updates are issued for your account and when to apply them.

### 6.3 Status codes

Common results: `1001` ready/valid, `4003` application ID mismatch, `4004` license
expired, `4006` platform mismatch, `6001` refresh token expired, `2001` matched, `2002`
not matched, `1101` face saved, `1102` face already registered. `5001` is a normalized
generic failure ("Oops something went wrong"); on first launch it usually means models
have not been provisioned yet (run **Register Device**).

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

The sample does this natively, so your JavaScript does not change: see
`HostDeviceRegistration.kt` (Android) and `HostDeviceRegistration.swift` with
`FaceTagrSDKWrapper` (iOS). Copy those changes into your bridge.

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

## 7. Checklist before shipping

- [ ] Your own license tokens in `src/config.ts` (the sample ships only placeholders)
- [ ] Android `applicationId` and iOS bundle identifier match your licenses
- [ ] Camera permission strings (iOS) and manifest permissions (Android) added
- [ ] Device registration succeeds and models are provisioned on first run
- [ ] `6001` refresh path tested (expired `DeviceToken`)
- [ ] Client API secret is **not** hard-coded in the app; the sample takes it as input
- [ ] The client secret, OTP and `DeviceToken` are stored natively in the Keystore / Keychain; the secret is never returned to JS
- [ ] Android: `allowBackup="false"` and `dataExtractionRules`; iOS: Keychain with a `ThisDeviceOnly` accessibility class
- [ ] The API URL is checked natively: `https://` only, host in the allowlist; model URLs must be `https://`
- [ ] Production: prefer your backend calling the registration API, so the client secret never reaches the device
      for demo purposes only. Store/fetch it securely in production
- [ ] Release builds tested on a physical Android and iOS device
- [ ] App size reviewed: the SDK adds roughly 16 MB (Android AAR) / 43 MB (iOS framework)
      plus downloaded model files

## 8. Troubleshooting

| Symptom | Likely cause / fix |
|---|---|
| `FaceTagrSdkModule is not linked` | Android: `FaceTagrSdkPackage` not added in `MainApplication`. iOS: Swift/ObjC bridge files not in the app target, or module name changed (must be `FaceTagrSdkModule`) |
| `4003` Application ID mismatch | `applicationId` / bundle ID differs from the license |
| `5001` right after install | Models not provisioned; run Register Device first |
| `6001` | DeviceToken expired; call `refreshDeviceToken` then `initialize` again |
| iOS: unresolved `FaceTagrEngineBridge` | XCFramework not linked/embedded in the app target |
| iOS device can't reach Metro | Same Wi-Fi as the Mac; allow the Local Network prompt |
| Android cleartext error in debug | Debug manifest enables cleartext for Metro only; keep release HTTPS |

## 9. Support

Contact FaceTagr for license tokens, API credentials and SDK release packages.
