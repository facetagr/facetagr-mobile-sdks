# Security review of the sample apps (2026-12-11)

**Scope:** a static, read-only review of the source in `samples/` (native Android, native iOS, React Native, Flutter) and the docs in `docs/`, plus a search of git history for committed secrets.

**Not covered:**
- The SDK binaries (`distribution/`, which is not in git).
- The backend at `sdk.facetagr.com`. No live or dynamic testing was done; that needs explicit authorization.
- Runtime testing on a device.

Customers copy these samples, so a weak pattern here tends to end up in production apps.

## Summary

| # | Severity | Finding | Where | Status |
|---|---|---|---|---|
| 1 | High | Client API secret and OTP are saved in plain app storage | all four samples | Fixed |
| 2 | Medium | Device backup is on, so those secrets and the device token leave the device | Java sample, Flutter (Android) | Fixed |
| 3 | Medium | The API URL can be edited and is not checked, so credentials can be sent to any host | all four samples | Fixed |
| 4 | Medium | Downloaded model files have no integrity check and no size limit | `HostDeviceRegistration` (all) | Partly (`https://` now required; no hash check or size limit) |
| 5 | Low | The captured face photo stays in the cache folder after registration | Java sample `MainActivity` | Open |
| 6 | Low | Flutter Android release build is signed with the debug key; minify is off in every Android release build | build files | Open |
| 7 | Low | The request nonce comes from a non-cryptographic random number generator with only 900,000 possible values | `HostDeviceRegistration` (all) | Partly (Flutter now uses `Random.secure()`; Swift was already secure; Java/Kotlin still use `ThreadLocalRandom`) |
| 8 | Low | Bridge methods accept any `file://` URI or directory path from JS or Dart | RN/Flutter native modules | Open |
| 9 | Info | Docs and settings are inconsistent (minSdk 24 against "minSdk 29"; one doc calls the default URL "staging") | builds, `docs/` | Open |

**Checked and fine:**
- No real secrets in git history; the license tokens are placeholders.
- ATS is not weakened on iOS (`NSAllowsArbitraryLoads` is false).
- Model filenames are checked against path traversal on all platforms (canonical path / standardized URL prefix check).
- JSON is built with a JSON library, not string concatenation.
- The FileProvider is not exported.
- Components are exported only for the launcher activity.
- Cleartext HTTP is allowed only in the RN debug manifest.
- No `console.log` or `print` of secrets in JS or Dart.
- The status log lines (`Log.d` of warm-up stage) contain no secrets.

## Findings

### 1. High: client API secret and OTP stored in plain text
- Java: `MainActivity.java:316-322` writes `client_secret` and `access_code` to SharedPreferences.
- RN Android: `FaceTagrSdkModule.kt:105-109`.
- Flutter Android: `FaceTagrFlutterChannelHandler.kt:152-156`.
- iOS: `FaceTagrController.swift:364-369`, RN `FaceTagrReactNativeModule.swift:69-72`, Flutter `FaceTagrFlutterChannelHandler.swift:133-136` all write to `UserDefaults`.
- The RN and Flutter bridges also return the secret to the JS or Dart layer (`getRegistrationConfig`).

**Scenario:** anyone with a backup, a rooted or jailbroken device, or forensic access reads the customer-wide client secret. With it they can register their own devices against the customer's account and get model download URLs. The docs say the secret is "never stored in code", but they don't warn that the samples persist it. Only `docs/react-native/AGENT_INTEGRATION.md:129` mentions this.

**Fix:**
- Preferably, don't keep the client secret on the device at all. Have the customer's backend call `initializedeviceregistration` (or sign the hash) and give the app only the device token.
- If a demo must keep it: store it in the Keychain (`kSecAttrAccessibleWhenUnlockedThisDeviceOnly`) or in Android Keystore-backed encryption, never return it to JS or Dart, and drop the OTP after it has been used.
- Add this to the checklist in every platform guide.

### 2. Medium: backup includes the credentials and the device token
`samples/android_java_aar_app/app/src/main/AndroidManifest.xml:8` has `android:allowBackup="true"`. The Flutter manifest doesn't set it, so it defaults to true. Only the RN sample sets it to false. On iOS, UserDefaults goes into iCloud and device backups.

**Fix:** set `allowBackup="false"`, or add `dataExtractionRules` / `fullBackupContent` rules that exclude the prefs file. On iOS, store these values in the Keychain with a `ThisDeviceOnly` accessibility class.

### 3. Medium: API URL not validated
The URL field is free text and is saved. `HostDeviceRegistration` posts the client ID, OTP, timestamp, nonce and `Hash` to `{url}/initializedeviceregistration` without checking the scheme or host (for example `HostDeviceRegistration.java:258`).

**Scenario:** a user is socially engineered, or a tampered config file changes the URL. The OTP is then sent to an attacker, who can use it in its validity window. The attacker also gets `SHA512(clientId+time+nonce+secret)`, which allows an offline guess of a weak secret. Android blocks cleartext HTTP by default (targetSdk 34) and iOS ATS blocks it too, but any HTTPS host is accepted.

**Fix:** require `https`, keep the host in an allowlist (or fix it at build time), and don't make it editable in release builds. Consider HMAC-SHA512 with the secret as the key instead of a plain hash.

### 4. Medium: model downloads not verified
`downloadModels` / `downloadFile` writes whatever the presigned URL returns, with no hash or signature check and no size limit, then passes it to `saveModelFiles`. Any `http(s)` URL is accepted.

**Scenario:** a compromised or spoofed registration response (see finding 3) delivers tampered models. That can weaken face matching or liveness checks, or trigger parser bugs in the native inference code. An oversized response can also fill the device's storage.

**Fix:** have the API return a SHA-256 (or a signature) for each file and check it before saving. Require `https` and cap the file size. Find out whether `saveModelFiles` in the SDK verifies the models itself; that wasn't checked here.

### 5. Low: face photo left on disk
`MainActivity.java:409` saves the camera capture to `cacheDir/TEMP_CAPTURE_FILE_NAME` and never deletes it after `registerFaceFromBitmap`. A biometric image then stays on the device until the OS clears the cache. **Fix:** delete the file in the `TakePicture` callback, whether it succeeds or fails.

### 6. Low: release build settings
- `flutter_facetagr_app/android/app/build.gradle.kts:34`: the release build uses `signingConfigs.getByName("debug")`.
- `isMinifyEnabled = false` / `minifyEnabled false` in the release builds of all three Android samples.
- The Java sample's ProGuard rule keeps `MainActivity` and the whole SDK package.

Customers who copy this ship unobfuscated, debug-signed builds. **Fix:** add a release signing placeholder, turn on R8, and keep only the SDK API classes.

### 7. Low: weak request nonce
The `RequestID` is `ThreadLocalRandom.nextInt(100000, 1000000)` (Java) and similar on the other platforms. It is predictable, and repeats are likely. If the server uses it to block replays, it is weak. **Fix:** use `SecureRandom` / `SecRandomCopyBytes` or a UUID, and enforce a short timestamp window on the server.

### 8. Low: bridge accepts arbitrary paths
In the RN module, `decodeBitmap` accepts `file://` URIs (`FaceTagrSdkModule.kt:418`). `saveModelFiles` on RN and Flutter accepts any directory path from JS or Dart. The JS or Dart code is part of the app itself, so this matters only if an over-the-air (OTA) update or JS injection compromises that code. **Fix:** limit paths to the app's own cache or model folder.

### 9. Info
- The Java and Flutter samples use `minSdk = 24`, but the README says minSdk 29.
- `docs/react-native/AGENT_INTEGRATION.md:120` calls the default URL "the staging endpoint", while the other docs call it the default.

## Fixes applied (2026-12-11)

**Findings 1 and 2: storage and backup**
- Android (Java, React Native, Flutter): a new `SecureStore` class encrypts values with AES-256-GCM using a non-exportable Android Keystore key and stores the ciphertext in a separate prefs file (`*_secure`).
  - Plaintext values written by older versions are moved over and deleted on first start.
  - A value that can't be decrypted (for example after a device transfer) is dropped, and the app registers again.
- iOS (native, React Native, Flutter): a `SampleKeychain` helper stores values in the Keychain as generic passwords with `kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly`. That keeps them out of iCloud and backups and off new devices.
  - Old UserDefaults values are moved over and deleted.
  - Keychain items survive app deletion; `removeAll` is there for a reset.
- React Native and Flutter bridges: `getRegistrationConfig` no longer returns `clientSecret` or `otp`, only `apiUrl`, `clientId` and `hasSavedCredentials`.
  - React Native: a blank secret or OTP from JS means "use the saved one".
  - Flutter: the request hash is now computed in native code (`signRegistrationRequest`), so the saved secret never enters Dart.
  - The saved OTP is still returned to Dart, because Dart builds the request body.
- Android manifests: `allowBackup="false"` plus `res/xml/data_extraction_rules.xml`, which excludes all app data from cloud backup and device-to-device transfer on Android 12+.

**Finding 3: API URL checks**
- Registration and refresh requests are refused unless the API URL is `https://` and its host is in an allowlist. The allowlist is `sdk.facetagr.com` in:
  - `ALLOWED_API_HOSTS` in the Java and Kotlin code
  - `RegistrationAPIPolicy.allowedHosts` in Swift
  - `_allowedApiHosts` in Dart
- Model download URLs must be `https://`.
- `storeRegistrationConfig` refuses a URL that isn't allowed.

**Not covered by these fixes:** the docs now say production apps should have their backend call the registration API, so the secret never reaches the device. That is a design change for each customer, not something the samples can do.

## Next steps
1. Test the migration and Keystore/Keychain paths on real devices: an upgrade from an older build, a fresh install, and a restore from backup.
2. Static analysis of the `.aar` and `.xcframework`: hardcoded keys, crypto used for templates and models, how licenses are checked, logging.
3. An authorized dynamic test of the registration API: replay, OTP brute force, rate limits, how long the presigned URLs stay valid. Only with written permission from the system owner.
