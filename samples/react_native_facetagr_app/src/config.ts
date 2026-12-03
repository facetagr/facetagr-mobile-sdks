import {Platform} from 'react-native';

// Replace with the license tokens FaceTagr issued for YOUR app.
// A license is bound to your Android applicationId / iOS bundle identifier.
// Never commit real tokens to a public repository; load them from your own
// secure configuration for production builds.
export const SDK_CONFIG = {
  androidLicenseToken: 'REPLACE_WITH_ANDROID_LICENSE_TOKEN',
  iosLicenseToken: 'REPLACE_WITH_IOS_LICENSE_TOKEN',
};

export const licenseToken =
  Platform.OS === 'ios' ? SDK_CONFIG.iosLicenseToken : SDK_CONFIG.androidLicenseToken;
