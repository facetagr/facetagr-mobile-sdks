# FaceTagr Java AAR Sample

This sample shows how to consume `facetagr-sdk-release.aar` from a plain Java Android app.

## Project layout

- `../../distribution/android/aar/facetagr-sdk-release.aar`: SDK artifact from the release zip (unzip `distribution/` at the repository root first)
- `app/src/main/java/com/facetagr/samplejava/MainActivity.java`: simple integration example
- `app/src/main/java/com/facetagr/samplejava/HostDeviceRegistration.java`: host-owned registration, model download, and token refresh

## Run

1. Put your Android license token in `MainActivity.java` (`LICENSE_TOKEN`) and open `samples/android_java_aar_app` in Android Studio (JDK 17).
2. Sync Gradle.
3. Tap **Register Device**, enter the host API credentials, and let the host app register the device, download the complete model directory, and call `FaceTagrClient.shared.saveModelFiles(...)`.
4. The host persists `JsonData.DeviceToken` and passes it to `startOffline(...)` on every launch. If the SDK returns `6001`, the host calls `refreshdevicetoken`, saves only the new token, and retries with the existing model files.
5. After initialization succeeds, tap `Detect Faces` to run on the bundled `dummy.jpg`.

The SDK AAR does not make device-registration, settings, token, or model-download API calls. `saveModelFiles(...)` stores host-provisioned models under the SDK-managed app files directory.

The sample dialog keeps credentials in host-app preferences for demonstration only. Production apps should supply them through secure configuration and should not hard-code them in the APK.

## Refresh the AAR

When a new SDK package is created, replace:

`app/libs/facetagr-sdk-release.aar`

with the latest file from:

`distribution/android/aar/facetagr-sdk-release.aar`
