# FaceTagr React Native Sample

This sample shows a bare React Native TypeScript integration for the FaceTagr SDK.

## What the sample includes

- SDK initialization
- host-owned device registration at `initializedeviceregistration`
- host model download and SDK model saving
- persisted `DeviceToken` with token-only `refreshdevicetoken` retry after `6001`
- optional host-provided `DeviceToken` validation during initialization
- register face from camera
- register face from gallery
- delete registered face
- shutdown
- live camera sample using periodic photo capture and native analysis

## React Native packages used

- `react-native-image-picker`
- `react-native-vision-camera`

## Native bridge pattern

- Android bridge module: `android/app/src/main/java/com/facetagr/reactnativefacetagr/facetagr/FaceTagrSdkModule.kt`
- Android host provisioning helper: `android/app/src/main/java/com/facetagr/reactnativefacetagr/facetagr/HostDeviceRegistration.kt`
- Android package registration: `FaceTagrSdkPackage.kt`
- iOS bridge module: `ios/FaceTagrReactNativeModule.swift`
- iOS host provisioning helper: `ios/HostDeviceRegistration.swift`
- iOS Objective-C export shim: `ios/FaceTagrReactNativeModule.m`
- iOS local SDK podspec: `ios/FaceTagrSDKBridge.podspec`

## Important note about the live camera sample

The live camera screen uses periodic photo capture instead of a React Native frame-processor plugin. This keeps the sample bridge simpler and easier for a host app team to copy.

## Android setup in this sample

1. Keep the AAR at `distribution/android/aar/facetagr-sdk-release.aar`.
2. The sample app includes the AAR using a relative file dependency.
3. `MainApplication.kt` manually registers `FaceTagrSdkPackage`.
4. The sample's Android `applicationId` is `com.facetagr.samplejava` to match the bundled demo license. Set it to the application ID in your own Android license when integrating the SDK.
5. The debug manifest allows cleartext traffic for the local Metro connection; this setting is limited to debug builds.

## iOS setup in this sample

- The included Xcode project references the React Native app delegate, Objective-C exports, Swift module, host registration helper, and bridging header.
- The local `FaceTagrSDKBridge` pod contains the SDK wrapper. The app target links and embeds `distribution/ios/FaceTagrSDK.xcframework`.
- CocoaPods auto-links VisionCamera and Image Picker from `package.json`.
- The app bundle identifier must match the application ID in the iOS license; this sample uses `com.facetagr.sample`.

## Build and iOS project setup

The React Native host app owns network calls. Enter the API URL, Client API ID, Client API secret, and OTP in the Host Provisioning section, then select Register Device. The host downloads model files and saves them into the SDK before offline startup. On app startup, an expired token (`6001`) triggers `refreshdevicetoken`; this refresh updates only the token and does not download models again.

The iOS Xcode project is included. It contains the React Native app delegate, privacy descriptions, and bridge source references; CocoaPods auto-links VisionCamera and Image Picker. The FaceTagr SDK framework is linked and embedded from `distribution/ios/FaceTagrSDK.xcframework`.

To prepare and launch on a physical iPhone:

```text
npm ci
cd ios && pod install
cd ..
npx react-native run-ios --device "<your iPhone name>"
```

In Xcode, choose a development team under the app target’s Signing & Capabilities if automatic signing is not already configured. Keep the bundle identifier `com.facetagr.sample` when using the bundled iOS license. For local JavaScript debugging, start Metro with `npm start` and leave it running while the debug app is open. On a physical iPhone, configure the React Native dev menu’s bundler host to the Mac’s LAN IP and port `8081` (both devices must be on the same network). The AppDelegate also accepts `FACETAGR_METRO_HOST` (`host:port`) in its launch environment for direct `devicectl` launches.
