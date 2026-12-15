# FaceTagr SDK – Flutter Agent Integration Instructions

For an AI coding agent integrating the FaceTagr SDK into a customer's Flutter app.
Human-readable background: [`INTEGRATION.md`](INTEGRATION.md).
Reference implementation: `samples/flutter_facetagr_app`.

## 0. Ground rules

- Never invent license tokens, API credentials or OTPs. Never write real secrets into the repo.
- Do not run git commits, pushes or deletes unless the user asks.
- Use JDK 17 for Gradle. Do not modify the SDK binaries.
- Copy the sample's native handler files; do not rewrite them. Only change package names, paths and the channel registration.

## 1. Collect inputs (STOP and ask if any is missing)

1. Path of the customer Flutter app.
2. Path of `distribution/` (unzipped release; contains `android/aar/facetagr-sdk-release.aar` and `ios/FaceTagrSDK.xcframework`).
3. Android `applicationId` and iOS bundle identifier (must match the license).
4. Android and iOS license tokens (or confirm they will be added later; use placeholders until then).
5. API base URL (default `https://sdk.facetagr.com/facetyckapi/api/`); the Client API ID, secret and OTP are entered by the user at runtime and are never stored in code.

## 2. Inspect the customer app

- Confirm `pubspec.yaml`, `android/app/build.gradle(.kts)`, `ios/Podfile` exist.
- Note the Android package and Kotlin vs Groovy gradle; note the iOS Runner target name.
- Check `minSdk >= 24` and iOS deployment target `>= 15.0`; raise them if lower and tell the user.

## 3. Dart dependencies and files

1. Add to `pubspec.yaml`: `camera`, `image_picker`, `crypto` (versions as in the sample's `pubspec.yaml`). Run `flutter pub get`.
2. Port the provisioning, initialize and face logic from the sample's `lib/main.dart`; keep the `MethodChannel('com.facetagr.sample/sdk')` name identical in Dart, Kotlin and Swift.
3. Put license tokens in one constants location. Use `REPLACE_WITH_ANDROID_LICENSE_TOKEN` / `REPLACE_WITH_IOS_LICENSE_TOKEN` if the user has not supplied them.

## 4. Android

1. Copy the AAR to `android/app/libs/` and add `implementation(files("libs/facetagr-sdk-release.aar"))`.
2. Copy `FaceTagrFlutterChannelHandler.kt` into the app's Kotlin package and fix its `package` line.
3. Register it in `MainActivity` (`configureFlutterEngine` → `register(binaryMessenger)`, `onDestroy` → `shutdownWorker()`), as in the sample.
4. Manifest: `CAMERA` and `INTERNET` permissions.
5. Verify: `cd android && ./gradlew assembleDebug -Pkotlin.compiler.execution.strategy=in-process` (JDK 17).

## 5. iOS

1. Copy `FaceTagrSDK.xcframework` into `ios/`.
2. Copy `FaceTagrSDKWrapper.h`, `FaceTagrSDKWrapper.m`, `FaceTagrSDKBridge.podspec` into `ios/`; set `vendored_frameworks` and the `FRAMEWORK_SEARCH_PATHS` entries to the XCFramework location.
3. Podfile: `use_frameworks!`, `pod 'FaceTagrSDKBridge', :path => '.'`, deployment target 15.0 in `post_install`. Run `pod install`.
4. Copy `FaceTagrFlutterChannelHandler.swift` into the Runner target and register it in `AppDelegate.swift` as in the sample.
5. Info.plist: `NSCameraUsageDescription`, `NSPhotoLibraryUsageDescription`.
6. Bundle identifier = license bundle ID; leave signing team to the user.
7. Verify: `flutter build ios --simulator --debug --no-codesign`.

## 6. App logic

Implement the startup sequence from `INTEGRATION.md` section 6.1: stored token → `initialize` → on `6001` refresh and re-initialize → otherwise Register Device (`/initializedeviceregistration`, download `ModelDetails`, `saveModelFiles`, `storeDeviceToken`, `initialize`). Call `shutdown` when leaving the camera screen.

## 7. Verification checklist (report each item to the user)

- [ ] `flutter pub get` and `flutter analyze` clean
- [ ] Android debug build passes
- [ ] iOS simulator build passes
- [ ] Channel name identical in Dart, Kotlin, Swift
- [ ] No real secrets in the repo
- [ ] Runtime test (needs a physical device, real tokens and credentials): Register Device, initialize, register face. Mark as NOT run if you cannot do it.

## 8. Common errors

| Error | Fix |
|---|---|
| `MissingPluginException` | Handler not registered or channel name mismatch |
| `Unable to find module dependency: 'FaceTagrSDKBridge'` | Add `use_frameworks!` and the pod line; `pod install` |
| `Daemon compilation failed` (Kotlin) | Use `-Pkotlin.compiler.execution.strategy=in-process` and JDK 17 |
| `5006` | No `DeviceToken` was passed: register the device, then start with the returned token |
| `5011` | License rejected: 1.0.4 needs a new license token. Ask the user for one |
| `4003` | Application ID / bundle ID does not match the license |
| `5001` after install | Run Register Device to provision models |

## 9. Final report to the user

List files added or changed, the build results, what was not tested (runtime), and what the user must still supply (license tokens, API credentials, signing team).

Return codes and messages: see "Return codes and messages" in `INTEGRATION.md`. Check codes, not message text.

Device registration: follow "Values to pass from device registration" in `INTEGRATION.md` (send `DevicePublicKey`, pass `file_token` and `data_token` to the SDK).
