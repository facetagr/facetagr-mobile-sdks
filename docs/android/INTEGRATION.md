# FaceTagr SDK – Native Android Integration Guide

Add the FaceTagr face SDK (an AAR) to a native Android app. The reference app is
`samples/android_java_aar_app` (Java); the same API is used from Kotlin. For an AI coding
agent, give it [`AGENT_INTEGRATION.md`](AGENT_INTEGRATION.md) instead.

## 1. How it fits together

- The SDK makes **no network requests**. Your app (the host) calls the FaceTagr API to
  register the device, downloads the model files, hands the download directory to the
  SDK with `saveModelFiles`, and stores the returned `DeviceToken`.
- On every launch the app starts the SDK with your **license token** plus the stored
  `DeviceToken`: `FaceTagrClient.shared.startOffline(context, licenseToken, deviceToken, callback)`.
- Face operations: `detectFaces`, `registerFace`, `deleteRegisteredFace`; call `shutdown` when done.
- Host provisioning code to copy: `HostDeviceRegistration.java` (registration, model
  download, token refresh). Sample screens: `MainActivity.java`, `CameraAnalyzeActivity.java`.

## 2. Requirements

| | Minimum |
|---|---|
| Android | `minSdk 24`, `compileSdk/targetSdk 34`, JDK 17, Android Gradle Plugin 8.x |
| Kotlin runtime | `org.jetbrains.kotlin:kotlin-stdlib:1.9.24` (the AAR is written in Kotlin; Java apps must add it) |
| Libraries | AndroidX camera 1.4.1 (`camera-camera2`, `-core`, `-lifecycle`, `-view`), `exifinterface`, `appcompat` |
| Devices | Physical devices recommended; camera features need real hardware |

## 3. Quick start: run the sample first

1. Unzip the release zip at the repository root so `distribution/android/aar/facetagr-sdk-release.aar` exists.
2. Put your Android license token in `MainActivity.java` (`LICENSE_TOKEN`).
3. Open `samples/android_java_aar_app` in Android Studio (JDK 17), run on a device.
4. Tap **Register Device**, enter API URL (default `https://sdk.facetagr.com/facetyckapi/api/`;
   the app appends `/initializedeviceregistration` and `/refreshdevicetoken`), Client API ID,
   Client API secret and OTP. After success, run **Detect Faces**.

## 4. Add the SDK to your app

1. Copy `distribution/android/aar/facetagr-sdk-release.aar` to `app/libs/`.
2. `app/build.gradle.kts`:

   ```kotlin
   dependencies {
       implementation(files("libs/facetagr-sdk-release.aar"))
       implementation("org.jetbrains.kotlin:kotlin-stdlib:1.9.24")
       implementation("androidx.camera:camera-camera2:1.4.1")
       implementation("androidx.camera:camera-core:1.4.1")
       implementation("androidx.camera:camera-lifecycle:1.4.1")
       implementation("androidx.camera:camera-view:1.4.1")
       implementation("androidx.exifinterface:exifinterface:1.3.7")
   }
   ```
3. `applicationId` must equal the one in your license (error `4003` otherwise).
4. `AndroidManifest.xml`: `CAMERA` and `INTERNET` permissions.
5. Release builds: keep the SDK classes (`-keep class com.facetagr.sdk.engine.** { *; }`).
6. Copy `HostDeviceRegistration.java` (change the package) for the host-owned provisioning.

## 5. Start-up sequence (see `MainActivity.java`)

1. Read the stored `DeviceToken` (Keystore-encrypted storage in the sample, `SecureStore`).
2. No token → run provisioning: POST `{apiUrl}/initializedeviceregistration` with Client API
   ID, secret and OTP, download every URL in `ModelDetails` into one directory, call
   `FaceTagrClient.shared.saveModelFiles(...)`, store the returned `DeviceToken`.
3. `startOffline(context, licenseToken, deviceToken, callback)`.
4. Result `6001` (token expired): POST `{apiUrl}/refreshdevicetoken`, store the new token
   (models are **not** downloaded again) and call `startOffline` again.
5. After `1001`, call `detectFaces`, `registerFace`, `deleteRegisteredFace`. Call `shutdown` on exit.

Status codes: `1001` ready/valid, `4002` device token invalid (register the device again), `4003` application ID
mismatch, `4004` license expired, `4006` platform mismatch, `6001` refresh token expired,
`2001` matched, `2002` not matched, `1101` face saved, `1102` face already registered,
`5001` generic failure (usually models not provisioned yet).

## 6. Using it from Kotlin

The API is the same (`FaceTagrClient.shared.startOffline(...)` etc.). Kotlin apps need no
extra setup beyond section 4. Port `HostDeviceRegistration.java` or call it from Kotlin as is.

## 7. Checklist before shipping

- [ ] Your own license token, loaded from secure configuration (the sample ships a placeholder)
- [ ] `applicationId` matches the license
- [ ] Camera permission requested at runtime
- [ ] Device registration succeeds; models provisioned on first run; `6001` refresh tested
- [ ] Client API secret is **not** hard-coded (the sample takes it as input for demo purposes only)
- [ ] Client API secret, OTP and `DeviceToken` are stored encrypted (Android Keystore; see `SecureStore` in the sample), never in plain SharedPreferences
- [ ] `android:allowBackup="false"` and `dataExtractionRules` keep these values out of backups and device transfer
- [ ] The API URL is checked: `https://` only, host in an allowlist (`ALLOWED_API_HOSTS`); model URLs must be `https://`
- [ ] Production: prefer your backend calling the registration API, so the client secret never reaches the device
- [ ] Release build tested on a physical device; keep rule added
- [ ] App size reviewed: the AAR adds roughly 16 MB plus downloaded models

## 8. Troubleshooting

| Symptom | Likely cause / fix |
|---|---|
| `NoClassDefFoundError` for Kotlin classes | Add `kotlin-stdlib` |
| `4003` | `applicationId` differs from the license |
| `5001` right after install | Models not provisioned; run Register Device |
| `6001` | Refresh the `DeviceToken` then start again |
| Gradle needs JDK 17 | Newer JDKs (e.g. 22) fail; set `JAVA_HOME` to JDK 17 |

## 9. Support

Contact FaceTagr for license tokens, API credentials and SDK release packages.
