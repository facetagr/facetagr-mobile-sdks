# FaceTagr Mobile SDKs

On-device face biometrics for mobile apps: face detection, liveness, embedding extraction, local registration and local matching. The SDK runs fully on the device and makes no network calls. Your app handles device registration and model download.

## Contents

| Path | Description |
|---|---|
| [`INTEGRATION.md`](INTEGRATION.md) | Step-by-step guide to add the SDK to your React Native app (Android and iOS) |
| [`AGENT_INTEGRATION.md`](AGENT_INTEGRATION.md) | Same integration as ordered, verifiable instructions for an AI coding agent. Give this file to your agent |
| `samples/react_native_facetagr_app` | Working React Native reference app, including the native bridge code to copy |
| [`INTEGRATION_FLUTTER.md`](INTEGRATION_FLUTTER.md) / [`AGENT_INTEGRATION_FLUTTER.md`](AGENT_INTEGRATION_FLUTTER.md) | Flutter integration guide, and the same as agent instructions |
| `samples/flutter_facetagr_app` | Working Flutter reference app, including the native channel handlers to copy |
| [`INTEGRATION_ANDROID.md`](INTEGRATION_ANDROID.md) / [`AGENT_INTEGRATION_ANDROID.md`](AGENT_INTEGRATION_ANDROID.md) | Native Android (AAR) integration guide, and the same as agent instructions |
| `samples/android_java_aar_app` | Working native Android reference app (Java) that consumes the AAR |
| [`INTEGRATION_IOS.md`](INTEGRATION_IOS.md) / [`AGENT_INTEGRATION_IOS.md`](AGENT_INTEGRATION_IOS.md) | Native iOS (XCFramework) integration guide, and the same as agent instructions |
| `samples/ios_xcframework_app` | Working native iOS reference app (SwiftUI) that consumes the XCFramework |
| `distribution/android/aar/facetagr-sdk-release.aar` | Android SDK |
| `distribution/ios/FaceTagrSDK.xcframework` | iOS SDK (device and simulator) |

## Download the SDK binaries

`distribution/` is not stored in Git history. Download `facetagr-sdk-distribution-1.0.0.zip` from this repository's **Releases** page (right-hand sidebar on GitHub, or `https://github.com/facetagr/facetagr-mobile-sdks/releases/tag/v1.0.0`) and unzip it at the repository root, next to `samples/`:

```bash
unzip facetagr-sdk-distribution-1.0.0.zip     # creates distribution/android and distribution/ios
shasum -a 256 facetagr-sdk-distribution-1.0.0.zip
# expected: 5f4d72223452cd129d45343b8ce770f0eea2ffb1b96264c6a997ba61639f776a
```

## Getting started

1. Get your license tokens (Android and iOS) and API credentials from FaceTagr. Each license is bound to your Android `applicationId` or iOS bundle identifier.
2. Download the release package and place `distribution/` at the repository root.
3. Follow [`INTEGRATION.md`](INTEGRATION.md) to add the SDK to your app, or run the sample first:

```bash
cd samples/react_native_facetagr_app
npm ci
# put your license tokens in src/config.ts
npm start
npm run android            # or: cd ios && pod install, then open the .xcworkspace in Xcode
```

## Requirements

- React Native 0.76.x (bare workflow), Node 18+
- Android: minSdk 24, JDK 17
- iOS: 15.0+, Xcode 15+, CocoaPods

## Support

Contact FaceTagr for license tokens, API credentials and SDK release packages.
