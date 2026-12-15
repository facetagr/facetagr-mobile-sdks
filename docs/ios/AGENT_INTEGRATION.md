# FaceTagr SDK – Native iOS Agent Integration Instructions

For an AI coding agent adding the FaceTagr SDK to a native iOS app (Swift/SwiftUI/UIKit).
Background: [`INTEGRATION.md`](INTEGRATION.md). Reference: `samples/ios_xcframework_app`.

## 0. Ground rules

- Never invent license tokens, API credentials or OTPs; never write real secrets into the repo.
- No git commits, pushes or deletes unless the user asks. Do not set a development team for the user.
- Copy `HostDeviceRegistration.swift` and the bridging header from the sample; do not rewrite them.

## 1. Collect inputs (STOP and ask if missing)

1. Path of the Xcode project/workspace and target name. 2. Path of `distribution/` (contains `ios/FaceTagrSDK.xcframework`).
3. The bundle identifier the license is bound to. 4. iOS license token (or use `REPLACE_WITH_IOS_LICENSE_TOKEN`).
5. API base URL (default `https://sdk.facetagr.com/facetyckapi/api/`). Client API ID, secret and OTP are entered by the user at runtime, never stored in code.

## 2. Inspect the app

Swift vs Objective-C, existing bridging header, deployment target (must be ≥ 15.0), CocoaPods/SPM usage, where the main flow starts.

## 3. Project changes

1. Add `FaceTagrSDK.xcframework` to the target as **Embed & Sign**.
2. Add or extend the bridging header with `FaceTagrSample-Bridging-Header.h` content; set `SWIFT_OBJC_BRIDGING_HEADER`.
3. Info.plist: `NSCameraUsageDescription` (+ `NSPhotoLibraryUsageDescription` for gallery registration).
4. Bundle identifier = licensed ID.

## 4. Code

1. Copy `HostDeviceRegistration.swift`.
2. Implement the start-up sequence from `INTEGRATION.md` section 5 (stored token → provision if none → `initializeEngineWithLicense:refreshToken:` → on `6001|` refresh and re-initialise). Results are `"<code>|<message>"` strings.
3. Add face operations (`detectFacesFromImageData:`, `registerFaceFromImageData:externalId:externalName:`, `deleteRegisteredFace:`); call `shutdownEngine` on exit.
4. Run SDK calls off the main thread.

## 5. Verification checklist (report each item)

- [ ] Simulator build passes: `xcodebuild -project <app>.xcodeproj -scheme <scheme> -sdk iphonesimulator -configuration Debug CODE_SIGNING_ALLOWED=NO build`
- [ ] No real secrets in the repo
- [ ] Bundle ID equals the licensed ID
- [ ] Runtime test (physical device, real token and credentials): Register Device, initialise, detect/register face. Mark NOT run if you cannot do it.

## 6. Common errors

| Error | Fix |
|---|---|
| `Cannot find 'FaceTagrEngineBridge'` | Bridging header not configured |
| Missing framework at runtime | Set XCFramework to Embed & Sign |
| `5006` | No `DeviceToken` was passed: register the device, then start with the returned token |
| `5011` | License rejected: 1.0.4 needs a new license token. Ask the user for one |
| `4003` | Bundle ID / license mismatch |
| `5001` | Run Register Device to provision models |

## 7. Final report

List files changed, build result, what was not tested (runtime), and what the user must supply (license token, API credentials, signing team).

Return codes and messages: see "Return codes and messages" in `INTEGRATION.md`. Check codes, not message text.

Device registration: follow "Values to pass from device registration" in `INTEGRATION.md` (send `DevicePublicKey`, pass `file_token` and `data_token` to the SDK).
