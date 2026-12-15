# FaceTagr SDK – Native Android Agent Integration Instructions

For an AI coding agent adding the FaceTagr SDK to a native Android app (Java or Kotlin).
Background: [`INTEGRATION.md`](INTEGRATION.md). Reference: `samples/android_java_aar_app`.

## 0. Ground rules

- Never invent license tokens, API credentials or OTPs; never write real secrets into the repo.
- No git commits, pushes or deletes unless the user asks. Use JDK 17 for Gradle.
- Copy `HostDeviceRegistration.java` from the sample rather than rewriting it; change only the package.

## 1. Collect inputs (STOP and ask if missing)

1. Path of the app. 2. Path of `distribution/` (contains `android/aar/facetagr-sdk-release.aar`).
3. The Android `applicationId` the license is bound to. 4. License token (or use `REPLACE_WITH_ANDROID_LICENSE_TOKEN`).
5. API base URL (default `https://sdk.facetagr.com/facetyckapi/api/`). Client API ID, secret and OTP are entered by the user at runtime, never stored in code.

## 2. Inspect the app

Language (Java/Kotlin), Gradle DSL, `minSdk` (must be ≥ 29), where the launcher activity is, existing CameraX usage.

## 3. Gradle

Copy the AAR to `app/libs/`; add the dependencies listed in `INTEGRATION.md` section 4 (AAR, `kotlin-stdlib:1.9.24`, CameraX 1.4.1, exifinterface). Add the proguard keep rule if minify is on.

## 4. Manifest

`CAMERA` and `INTERNET` permissions; request camera permission at runtime.

## 5. Code

1. Copy `HostDeviceRegistration.java` into the app package.
2. Implement the start-up sequence from `INTEGRATION.md` section 5 in the main activity: stored token → (provision if none) → `FaceTagrClient.shared.startOffline(...)` → on `6001` refresh and start again.
3. Add face operations (`detectFaces`, `registerFace`, `deleteRegisteredFace`) following `MainActivity.java`; call `shutdown` on exit.
4. Run network work off the main thread (the sample uses a single-thread executor).

## 6. Verification checklist (report each item)

- [ ] `./gradlew assembleDebug` passes with JDK 17
- [ ] No real secrets in the repo
- [ ] `applicationId` equals the licensed ID
- [ ] Runtime test (physical device, real token and credentials): Register Device, start, detect/register face. Mark NOT run if you cannot do it.

## 7. Common errors

| Error | Fix |
|---|---|
| `NoClassDefFoundError` Kotlin | Add `kotlin-stdlib:1.9.24` |
| `5006` | No `DeviceToken` was passed: register the device, then start with the returned token |
| `5011` | License rejected: 1.0.4 needs a new license token. Ask the user for one |
| `4003` | `applicationId` / license mismatch |
| `5001` | Run Register Device to provision models |
| Build fails on new JDK | Use JDK 17 |

## 8. Final report

List files changed, build result, what was not tested (runtime), and what the user must supply (license token, API credentials).

Return codes and messages: see "Return codes and messages" in `INTEGRATION.md`. Check codes, not message text.

Device registration: follow "Values to pass from device registration" in `INTEGRATION.md` (send `DevicePublicKey`, pass `file_token` and `data_token` to the SDK).
