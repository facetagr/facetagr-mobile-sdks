# FaceTagr SDK – Flutter Integration Guide

Use this guide to add the FaceTagr face SDK to a Flutter app. The reference app is
`samples/flutter_facetagr_app`. For an AI coding agent, give it
[`AGENT_INTEGRATION.md`](AGENT_INTEGRATION.md) instead.

## 1. How it fits together

```
Dart (lib/main.dart)  --MethodChannel "com.facetagr.sample/sdk"-->  Kotlin / Swift channel handler  -->  FaceTagr SDK (AAR / XCFramework)
```

- The SDK itself makes **no network requests**. Your Flutter app (the host) calls the
  FaceTagr API to register the device, downloads the model files, hands them to the SDK
  with `saveModelFiles`, and stores the returned `DeviceToken`.
- The SDK is initialised with your **license token** plus the stored `DeviceToken`.
- Face capture and matching run on device. The sample uses the `camera` and
  `image_picker` Flutter packages for frames and photos.

Native pieces to copy from the sample:

| Platform | Files |
|---|---|
| Android | `android/app/src/main/kotlin/.../FaceTagrFlutterChannelHandler.kt`, channel registration in `MainActivity.kt` |
| iOS | `ios/Runner/FaceTagrFlutterChannelHandler.swift`, `ios/FaceTagrSDKWrapper.{h,m}`, `ios/FaceTagrSDKBridge.podspec`, registration in `AppDelegate.swift` |
| Dart | the provisioning, initialize and face calls in `lib/main.dart` (`MethodChannel` name must match the native handlers) |

## 2. Requirements

| | Minimum |
|---|---|
| Flutter | 3.35+ / Dart 3.9 (sample resolved with the stable channel) |
| Android | `minSdk 24`, JDK 17, Kotlin 1.9+ |
| iOS | Deployment target 15.0+, Xcode 15+, CocoaPods, Swift 5 |
| Devices | Test on physical devices; the camera features need real hardware |

Dart packages used by the sample: `camera`, `image_picker`, `crypto`.

## 3. Quick start: run the sample first

1. Download the SDK release zip and unzip it at the repository root (see the README),
   so that `distribution/android/aar` and `distribution/ios` exist.
2. Put your license tokens into `samples/flutter_facetagr_app/lib/main.dart`
   (`_androidLicenseToken`, `_iosLicenseToken`).

```bash
cd samples/flutter_facetagr_app
flutter pub get
flutter run            # on a physical device
```

3. In the app, fill the Host Provisioning card (API URL, Client API ID, Client API
   secret, OTP) and tap **Register Device**, then initialize and register a face.
   The default API URL is `https://sdk.facetagr.com/facetyckapi/api/`; the app appends
   `/initializedeviceregistration` and `/refreshdevicetoken`.

iOS only: select your own team under *Runner > Signing & Capabilities* and change the
bundle identifier to the one your license is bound to.

## 4. Android integration

1. **Add the AAR.** Copy `distribution/android/aar/facetagr-sdk-release.aar` to
   `android/app/libs/` and add to `android/app/build.gradle.kts`:

   ```kotlin
   dependencies {
       implementation(files("libs/facetagr-sdk-release.aar"))
   }
   ```

   (The sample points at `../../../../distribution/android/aar/...` instead.)
2. **Application ID.** `applicationId` must equal the one in your Android license (error `4003` otherwise).
3. **Permissions** in `AndroidManifest.xml`:

   ```xml
   <uses-permission android:name="android.permission.CAMERA" />
   <uses-permission android:name="android.permission.INTERNET" />
   ```
4. **Add the handler.** Copy `FaceTagrFlutterChannelHandler.kt` into your package
   (fix the `package` line) and register it in `MainActivity`:

   ```kotlin
   class MainActivity : FlutterActivity() {
       private val sdkChannelHandler by lazy { FaceTagrFlutterChannelHandler(applicationContext) }

       override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
           super.configureFlutterEngine(flutterEngine)
           sdkChannelHandler.register(flutterEngine.dartExecutor.binaryMessenger)
       }

       override fun onDestroy() {
           sdkChannelHandler.shutdownWorker()
           super.onDestroy()
       }
   }
   ```
5. **Release builds.** If you use R8/ProGuard keep the SDK classes
   (`-keep class com.facetagr.** { *; }`) and test a release build on a device.

## 5. iOS integration

1. **Add the XCFramework.** Copy `distribution/ios/FaceTagrSDK.xcframework` into your
   `ios/` folder.
2. **Add the bridge pod files.** Copy `FaceTagrSDKWrapper.h`, `FaceTagrSDKWrapper.m` and
   `FaceTagrSDKBridge.podspec` into `ios/`. In the podspec set `vendored_frameworks`
   to your XCFramework location, and in `pod_target_xcconfig` fix the
   `FRAMEWORK_SEARCH_PATHS` entries to the same location.
3. **Podfile** (inside `target 'Runner'`):

   ```ruby
   use_frameworks!
   flutter_install_all_ios_pods File.dirname(File.realpath(__FILE__))
   pod 'FaceTagrSDKBridge', :path => '.'
   ```

   and in `post_install` set `IPHONEOS_DEPLOYMENT_TARGET = '15.0'` for all targets.
   Then `cd ios && pod install`.
4. **Add the handler.** Copy `FaceTagrFlutterChannelHandler.swift` into the Runner target
   and register it in `AppDelegate.swift`:

   ```swift
   private let sdkChannelHandler = FaceTagrFlutterChannelHandler()
   // in didFinishLaunchingWithOptions, after GeneratedPluginRegistrant.register:
   if let controller = window?.rootViewController as? FlutterViewController {
     sdkChannelHandler.register(binaryMessenger: controller.binaryMessenger)
   }
   ```
5. **Info.plist:** `NSCameraUsageDescription` and `NSPhotoLibraryUsageDescription`.
6. **Bundle identifier and signing:** the bundle ID must equal the one in your iOS
   license; choose your own development team.

## 6. Dart side

### 6.1 Start-up sequence (see `lib/main.dart`)

1. `getStoredDeviceToken` – read the saved `DeviceToken` (null on first run).
2. `initialize` with `licenseToken` and, if present, `refreshToken: <DeviceToken>`.
3. If the result is `6001` (token expired): call `{apiUrl}/refreshdevicetoken`, store the
   new token with `storeDeviceToken`, then call `initialize` again. Models are **not**
   downloaded again.
4. First run / not provisioned: **Register Device** calls
   `{apiUrl}/initializedeviceregistration` with your Client API ID, secret and OTP,
   downloads every presigned URL in `ModelDetails`, passes the download directory to
   `saveModelFiles`, stores the returned `DeviceToken` with `storeDeviceToken`, then
   calls `initialize`.

### 6.2 Channel methods

`initialize`, `deviceInfo`, `getStoredDeviceToken`, `storeDeviceToken`,
`getRegistrationConfig`, `storeRegistrationConfig`, `signRegistrationRequest`, `saveModelFiles`, `analyzeFrame`,
`registerFace`, `deleteFace`, `updateEnrollmentLimit`, `updateSettings`,
`restoreFaceTemplate`, `shutdown`. Call `shutdown` when leaving the camera screen.

The client secret and OTP stay in native secure storage (Android Keystore / iOS Keychain).
`getRegistrationConfig` returns only `apiUrl`, `clientId` and `hasSavedCredentials`.
`signRegistrationRequest` computes the request `Hash` natively and returns it with the
`AccessCode`; pass a blank `clientSecret` / `otp` to use the saved values.

### 6.3 Status codes

`1001` ready/valid, `4003` application ID mismatch, `4004` license expired, `4006`
platform mismatch, `6001` refresh token expired, `2001` matched, `2002` not matched,
`1101` face saved, `1102` face already registered. `5001` is a generic failure; on first
launch it usually means models are not provisioned yet (run **Register Device**).

## 7. Checklist before shipping

- [ ] Your own license tokens, loaded from secure configuration (the sample ships placeholders)
- [ ] Android `applicationId` and iOS bundle identifier match your licenses
- [ ] Camera permission strings (iOS) and manifest permissions (Android) added
- [ ] Device registration succeeds and models are provisioned on first run
- [ ] `6001` refresh path tested
- [ ] Client API secret is **not** hard-coded; the sample takes it as input for demo purposes only
- [ ] The client secret never goes back to Dart: it stays in the Keystore / Keychain and the hash is computed natively
- [ ] Android: `allowBackup="false"` and `dataExtractionRules`; iOS: Keychain with a `ThisDeviceOnly` accessibility class
- [ ] The API URL is checked: `https://` only, host in `_allowedApiHosts` (Dart) and the native allowlists; model URLs must be `https://`
- [ ] Production: prefer your backend calling the registration API, so the client secret never reaches the device
- [ ] Release builds tested on a physical Android and iOS device
- [ ] App size reviewed: roughly 16 MB (AAR) / 43 MB (iOS framework) plus downloaded models

## 8. Troubleshooting

| Symptom | Likely cause / fix |
|---|---|
| `MissingPluginException` | Handler not registered in `MainActivity` / `AppDelegate`, or the channel name differs from Dart |
| `4003` Application ID mismatch | `applicationId` / bundle ID differs from the license |
| `5001` right after install | Models not provisioned; run Register Device first |
| `6001` | `DeviceToken` expired; refresh then initialize again |
| iOS: `Unable to find module dependency: 'FaceTagrSDKBridge'` | Podfile missing `use_frameworks!` or the pod line; rerun `pod install` |
| iOS: unresolved `FaceTagrEngineBridge` | XCFramework path in the podspec is wrong |
| Android: `Daemon compilation failed` | Kotlin daemon problem on the build machine; retry with `-Pkotlin.compiler.execution.strategy=in-process` and JDK 17 |

## 9. Support

Contact FaceTagr for license tokens, API credentials and SDK release packages.
