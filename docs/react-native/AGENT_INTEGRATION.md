# FaceTagr SDK – Agent Integration Instructions

**Audience:** an AI coding agent (Claude Code, Codex, Cursor, etc.) asked to add the FaceTagr SDK to a customer's **React Native** app.
**Human-readable version:** [INTEGRATION.md](INTEGRATION.md). **Reference implementation:** [samples/react_native_facetagr_app](../../samples/react_native_facetagr_app).

Follow the phases in order. Do not skip the verification step of a phase. If a rule says STOP, stop and ask the user.

## 0. Ground rules

1. Work only inside the customer's app repository. This SDK repo is read-only reference material.
2. **Never invent or hard-code secrets.** The license tokens, Client API ID, Client API secret and OTP come from the user. Do not copy tokens from the sample (they are placeholders). Never print secrets back in chat or commit them.
3. The SDK makes no network calls. The host app owns device registration, model download and token refresh. Do not try to make the SDK call a server.
4. Do not modify the binaries (`.aar`, `.xcframework`).
5. Keep the native module name exactly `FaceTagrSdkModule` on both platforms; the JS bridge looks it up by that name.
6. Make minimal changes to the customer's existing code. Copy the bridge files, wire them in, and leave unrelated code alone.
7. Do not commit or push unless the user asks.

## 1. Collect inputs (STOP and ask if any is missing)

| Input | Where it comes from | Used for |
|---|---|---|
| Path to the customer's React Native app | User | Target of all edits |
| Path to this SDK repo with `distribution/` present | User | Source of AAR and XCFramework |
| Android `applicationId` | Customer app (`android/app/build.gradle`) | Must match Android license |
| iOS bundle identifier | Customer app (Xcode project) | Must match iOS license |
| Android license token, iOS license token | User, from FaceTagr | `src/config.ts` |
| Platforms to support (Android, iOS or both) | User | Scope |

Confirm that `distribution/android/aar/facetagr-sdk-release.aar` and `distribution/ios/FaceTagrSDK.xcframework` exist. If `distribution/` is missing, STOP: the user must download the release package from this repo's GitHub Releases page and unzip it at the repo root.

The user does NOT need to give you the Client API ID, secret or OTP; the app collects them at runtime (see 5.3).

## 2. Inspect the customer app

Record these facts before editing:

- React Native version in `package.json` (supported: 0.76.x; if different, warn the user and continue only if they agree).
- Bare workflow with `android/` and `ios/` folders present. If the app is Expo managed without those folders, STOP: it needs a development build or prebuild first.
- Android: `minSdk` (needs 29 or higher), `compileSdk`, language of `MainApplication` (Kotlin or Java), Kotlin plugin present.
- iOS: deployment target (needs 15.0 or higher), Swift in the app target already or not, Podfile uses `use_frameworks!` or not, existing bridging header.
- Package manager (npm, yarn, pnpm) and existing `react-native-vision-camera` / `react-native-image-picker` versions.

If a requirement is not met, fix it only with the user's agreement (raising `minSdk`/deployment target affects their users).

## 3. JavaScript dependencies and files

1. Install the camera and picker libraries if missing, with the app's package manager: `react-native-vision-camera@^4.7.2`, `react-native-image-picker@^8.2.1`. Follow their own native setup (permissions) if they were not present.
2. Copy `samples/react_native_facetagr_app/src/native/FaceTagrModule.ts` to the app (for example `src/native/FaceTagrModule.ts`).
3. Create `src/config.ts` from the sample's version with the user's two license tokens. Prefer reading them from the app's existing secure configuration pattern (env, build config) over literals. Use placeholders if the user did not provide them yet and tell them where to put them.
4. Optional UI: `src/screens/HomeScreen.tsx` and `LiveCameraScreen.tsx` are demo screens. Do not copy them unless the user wants the demo UI. For the real app, reuse the logic (see section 6), not the layout.

Verify: run the app's TypeScript check (`npx tsc --noEmit`) and fix errors introduced by your files.

## 4. Android

Skip if the user does not support Android.

1. Copy `distribution/android/aar/facetagr-sdk-release.aar` to `<app>/android/app/libs/facetagr-sdk-release.aar`.
2. In `android/app/build.gradle` add inside `dependencies { }`:
   `implementation(files("libs/facetagr-sdk-release.aar"))`
   No `jniLibs`, extra repositories or ABI filters are required; the native libraries are inside the AAR (arm64-v8a, armeabi-v7a).
3. Confirm `applicationId` equals the Android license's application ID. If it differs, STOP and ask the user; do not rename the app ID on your own.
4. Ensure `AndroidManifest.xml` has `INTERNET` and `CAMERA` permissions.
5. Copy these files from `samples/react_native_facetagr_app/android/app/src/main/java/com/facetagr/reactnativefacetagr/facetagr/` into the app under its own package path, for example `android/app/src/main/java/<app package>/facetagr/`, and **change the `package` line** at the top of each file:
   - `FaceTagrSdkModule.kt`
   - `FaceTagrSdkPackage.kt`
   - `HostDeviceRegistration.kt`
6. Register the package in `MainApplication`:
   - Kotlin: inside `getPackages()` add `add(FaceTagrSdkPackage())` to the `PackageList(this).packages` list (import it).
   - Java: `packages.add(new FaceTagrSdkPackage());` in `getPackages()`.
   If the app has Kotlin disabled (Java-only), enable the Kotlin Gradle plugin first, or STOP and ask.
7. If R8/ProGuard is enabled for release, the AAR contains consumer rules; do not add custom keep rules unless a release build fails.

Verify: `cd android && ./gradlew assembleDebug`. It must succeed. A common failure is a missing import or wrong `package` line in the copied files.

## 5. iOS

Skip if the user does not support iOS.

### 5.1 Files

1. Copy `distribution/ios/FaceTagrSDK.xcframework` to `<app>/ios/FaceTagrSDK.xcframework`.
2. Copy from `samples/react_native_facetagr_app/ios/` into `<app>/ios/`:
   - `FaceTagrReactNativeModule.swift`
   - `FaceTagrReactNativeModule.m`
   - `HostDeviceRegistration.swift`
   - `FaceTagrSDKWrapper.h`, `FaceTagrSDKWrapper.m`
   - `FaceTagrSDKBridge.podspec`
3. Do not rename the exported module: the Swift class keeps `@objc(FaceTagrSdkModule)`.

### 5.2 Xcode project and Podfile

1. Add the five source files (`.swift`, `.m`, `HostDeviceRegistration.swift`) to the **app target** in the `.xcodeproj` (via Xcode, or by editing `project.pbxproj` carefully, or with the `xcodeproj` Ruby gem). Do not add the podspec or wrapper files to the app target; they belong to the pod.
2. Add `FaceTagrSDK.xcframework` to the app target under *Frameworks, Libraries, and Embedded Content* as **Embed & Sign**. It is a dynamic framework and must be embedded.
3. Ensure a bridging header exists (build setting `SWIFT_OBJC_BRIDGING_HEADER`) that contains these two lines. If the app already has one, append them; do not replace the file.
   ```objc
   #import <React/RCTBridgeModule.h>
   #import <FaceTagrSDKBridge/FaceTagrSDKWrapper.h>
   ```
4. In the `Podfile`, inside the app target add `pod 'FaceTagrSDKBridge', :path => '.'`. Do not change the app's `use_frameworks!` setting: the bridge works with and without it (verified on a fresh React Native 0.76.1 app without it, and on the sample with `use_frameworks! :linkage => :static`). The Swift files must not contain `import FaceTagrSDKBridge`; the wrapper is exposed through the bridging header (step 3).
5. Run `cd ios && pod install`.
6. Set the bundle identifier to the iOS license's bundle ID only with the user's agreement; if it differs, STOP and ask.

### 5.3 Info.plist

Add if missing:

- `NSCameraUsageDescription`
- `NSPhotoLibraryUsageDescription`
- `NSPhotoLibraryAddUsageDescription`

Use wording that fits the customer's app; ask if unsure. `NSLocalNetworkUsageDescription` is only for debug builds that talk to Metro on a physical device.

Verify: `xcodebuild -workspace <App>.xcworkspace -scheme <App> -sdk iphonesimulator -configuration Debug build` (or build from Xcode). Common failures: unresolved `FaceTagrEngineBridge` (XCFramework not linked), "no such module FaceTagrSDKBridge" (pod not installed or pod line missing in the right target), missing bridging header.

## 6. App logic

The JS API is in `src/native/FaceTagrModule.ts`. Implement this flow in the app's own screens or services (mirror `samples/react_native_facetagr_app/src/screens/HomeScreen.tsx`):

1. **First run only: provision the device.** Collect API URL, Client API ID, Client API secret and OTP from the user or the customer's own secure config, then call `FaceTagrModule.registerDevice({apiUrl, clientId, clientSecret, otp})`. This registers the device, downloads the models into the SDK and persists the `DeviceToken` natively. The sample's default API URL is the staging endpoint; use whichever URL the customer gives you.
2. **Every start: initialize offline.**
   ```ts
   const refreshToken = await FaceTagrModule.getStoredDeviceToken();
   const result = await FaceTagrModule.initialize({licenseToken, ...(refreshToken ? {refreshToken} : {})});
   ```
   `result.success` true means ready. Do not call any face API before that.
3. **Token expiry:** if `result.message` contains `6001`, call `refreshDeviceToken({apiUrl, clientId, clientSecret: '', otp: '', deviceToken})` with the stored token (blank secret and OTP use the values saved natively), then call `initialize` again. This does not re-download models.
4. **Face operations** (only after ready): `registerFace`, `deleteFace`, `analyzeImage` (live match, call periodically with captured photos), `shutdown` when done.
5. Do not store the Client API secret in plain app storage or source, and never return it to JS. The sample keeps it in the Keystore / Keychain. For production, prefer a backend that calls the registration API; ask the user how the app should obtain it. If the customer uses a registration host other than `sdk.facetagr.com`, add it to the native allowlists (`ALLOWED_API_HOSTS` in `HostDeviceRegistration.kt`, `RegistrationAPIPolicy.allowedHosts` in `HostDeviceRegistration.swift`).

## 7. Verification checklist (report each item to the user)

- [ ] TypeScript check passes
- [ ] `./gradlew assembleDebug` passes (Android)
- [ ] iOS simulator or device Debug build passes
- [ ] App starts, JS finds `NativeModules.FaceTagrSdkModule` on both platforms (no "not linked" error)
- [ ] License tokens are the user's, not the placeholders, and not committed in plain text if the user has a secure config pattern
- [ ] Permissions added (Android manifest, iOS Info.plist)
- [ ] Runtime test on a physical device, if the user can run it: Register Device succeeds, `initialize` returns success, face registration works

You cannot run the license-dependent steps without valid tokens and API credentials. State clearly which items you verified (builds) and which need the user (runtime with real credentials).

## 8. Common errors

| Symptom | Cause and fix |
|---|---|
| `FaceTagrSdkModule is not linked` | Android: package not added in `MainApplication`. iOS: bridge files not in the app target, or `@objc(FaceTagrSdkModule)` renamed |
| `5006` | No `DeviceToken` was passed: register the device, then start with the returned token |
| `5011` | License rejected: 1.0.4 needs a new license token. Ask the user for one |
| `4003` application ID mismatch | `applicationId` or bundle ID differs from the license. Ask the user; do not change IDs silently |
| `4004` license expired, `4006` platform mismatch | Wrong or expired token, or Android token used on iOS |
| `5001` on first launch | Models not provisioned. Run the device registration step |
| `6001` | Expired `DeviceToken`. Refresh then initialize again |
| iOS: unresolved `FaceTagrEngineBridge` / missing framework at launch | XCFramework not linked and embedded |
| iOS: `no such module` / bridging header errors | Pod not installed in the target, or bridging header missing the React or `FaceTagrSDKWrapper.h` import |
| Android build fails with "2 files found with path 'lib/.../libc++_shared.so'" (duplicate native library) | Apply only if the build reports this exact duplicate; it has not been observed with this AAR. Add `packagingOptions { pickFirst "**/libc++_shared.so" }` inside `android { }`, rebuild, and tell the user. `pickFirst` can select a copy built against a different C++ runtime, so require a runtime test on a physical device (initialize and register a face) before calling it done |

## 9. Final report to the user

List: files added and changed, dependencies installed, what you built successfully, what remains for the user (license tokens, API credentials, device runtime test, any ID mismatch you stopped on). Do not include secrets in the report.

Return codes and messages: see "Return codes and messages" in `INTEGRATION.md`. Check codes, not message text.

Device registration: follow "Values to pass from device registration" in `INTEGRATION.md` (send `DevicePublicKey`, pass `file_token` and `data_token` to the SDK).
