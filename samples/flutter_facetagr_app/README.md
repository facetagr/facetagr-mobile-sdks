# FaceTagr Flutter sample

This sample keeps device provisioning in the Flutter host app. The host calls
`initializedeviceregistration`, downloads each presigned URL from `ModelDetails`,
passes the downloaded directory to the native bridge's `saveModelFiles` method,
and stores the returned `DeviceToken`. The FaceTagr SDK itself makes no network
requests.

On startup the sample passes the stored token to the SDK. If the SDK returns
`6001`, the host calls `refreshdevicetoken`, stores the new token, and retries
initialization. The refresh flow only updates the token; it does not download
models again.

Enter the staging or production endpoint, Client API ID, Client API secret, and
OTP in the Host Provisioning card before selecting **Register Device**. Secrets
are intentionally not committed to this sample.

Run the app with:

```shell
flutter pub get
flutter run
```
