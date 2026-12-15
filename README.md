# FaceTagr Mobile SDKs

On-device face biometrics for mobile apps: face detection, liveness, embedding extraction, local registration and local matching. The SDK runs fully on the device and makes no network calls. Your app handles device registration and model download.

## Pick your platform

Open the folder for your app type. Each has a step-by-step **guide** for developers and an **agent guide** (the same steps as ordered, verifiable instructions to hand to an AI coding agent), plus a working sample.

| Your app | Guide | Agent guide | Sample |
|---|---|---|---|
| React Native | [`docs/react-native/INTEGRATION.md`](docs/react-native/INTEGRATION.md) | [`docs/react-native/AGENT_INTEGRATION.md`](docs/react-native/AGENT_INTEGRATION.md) | `samples/react_native_facetagr_app` |
| Flutter | [`docs/flutter/INTEGRATION.md`](docs/flutter/INTEGRATION.md) | [`docs/flutter/AGENT_INTEGRATION.md`](docs/flutter/AGENT_INTEGRATION.md) | `samples/flutter_facetagr_app` |
| Native Android (Java/Kotlin) | [`docs/android/INTEGRATION.md`](docs/android/INTEGRATION.md) | [`docs/android/AGENT_INTEGRATION.md`](docs/android/AGENT_INTEGRATION.md) | `samples/android_java_aar_app` |
| Native iOS (Swift) | [`docs/ios/INTEGRATION.md`](docs/ios/INTEGRATION.md) | [`docs/ios/AGENT_INTEGRATION.md`](docs/ios/AGENT_INTEGRATION.md) | `samples/ios_xcframework_app` |

SDK binaries (not stored in Git; see the next section): `distribution/android/aar/facetagr-sdk-release.aar` (Android) and `distribution/ios/FaceTagrSDK.xcframework` (iOS, device and simulator).

## Download the SDK binaries

`distribution/` is not stored in Git history. Download `facetagr-sdk-distribution-1.0.5.zip` from this repository's **Releases** page (right-hand sidebar on GitHub, or `https://github.com/facetagr/facetagr-mobile-sdks/releases/tag/v1.0.5`) and unzip it at the repository root, next to `samples/`:

```bash
unzip facetagr-sdk-distribution-1.0.5.zip     # creates distribution/android and distribution/ios
shasum -a 256 facetagr-sdk-distribution-1.0.5.zip
# expected: 642fbed464dd0f7fe37ab504ecb5df3dfbce7c8eb56b96034683bc7a7209608b
```

## Getting started

1. Get your license tokens (Android and iOS) and API credentials from FaceTagr. Each license is bound to your Android `applicationId` or iOS bundle identifier.
2. Download the release package and place `distribution/` at the repository root.
3. Follow the guide for your platform (table above) to add the SDK to your app, or run the sample first. For example, React Native:

```bash
cd samples/react_native_facetagr_app
npm ci
# put your license tokens in src/config.ts
npm start
npm run android            # or: cd ios && pod install, then open the .xcworkspace in Xcode
```

## Requirements

- React Native 0.76.x (bare workflow), Node 18+
- Android: minSdk 29, JDK 17
- iOS: 15.0+, Xcode 15+, CocoaPods

## Support

Contact FaceTagr for license tokens, API credentials and SDK release packages.
