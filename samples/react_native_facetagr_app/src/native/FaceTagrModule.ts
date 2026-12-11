import {NativeModules, Platform} from 'react-native';

export type InitializeArgs = {
  licenseToken: string;
  refreshToken?: string;
};

export type InitializeResult = {
  success: boolean;
  message: string;
};

export type FaceOperationResult = {
  message: string;
  clearIdentity: boolean;
};

export type AnalyzeResult = {
  statusText: string;
  popupTitle?: string | null;
  popupMessage?: string | null;
  shouldPause: boolean;
};

type NativeFaceTagrSdkModule = {
  initialize(args: InitializeArgs): Promise<InitializeResult>;
  getStoredDeviceToken(): Promise<string | null>;
  storeDeviceToken(token: string): Promise<boolean>;
  /** The client secret and OTP stay in native secure storage; only whether they exist is returned. */
  getRegistrationConfig(): Promise<{apiUrl?: string; clientId?: string; hasSavedCredentials?: boolean}>;
  storeRegistrationConfig(args: RegistrationConfig): Promise<boolean>;
  registerDevice(args: RegistrationConfig): Promise<{deviceToken: string; modelCount: number}>;
  refreshDeviceToken(args: RegistrationConfig & {deviceToken: string}): Promise<{deviceToken: string}>;
  registerFace(args: {imageUri: string; externalId: string; externalName: string}): Promise<FaceOperationResult>;
  deleteFace(externalId: string): Promise<FaceOperationResult>;
  updateEnrollmentLimit(signedUpdate: string): Promise<{success: boolean; statusCode: number; message: string}>;
  updateSettings(args: {detectionThreshold?: number; minFaceSize?: number; matchThreshold?: number; livenessThreshold?: number}): Promise<{success: boolean; statusCode: number; message: string}>;
  restoreFaceTemplate(encryptedTemplate: string): Promise<{success: boolean; statusCode: number; message: string}>;
  registerFaceAndExportTemplate(args: {imageUri: string; externalId: string; externalName: string}): Promise<{success: boolean; statusCode: number; message: string; externalId?: string; encryptedTemplate?: string}>;
  saveModelFiles(sourceDirectoryPath: string): Promise<{success: boolean; statusCode: number; message: string; modelRootPath?: string}>;
  shutdown(): Promise<void>;
  analyzeImage(args: {imageUri: string}): Promise<AnalyzeResult>;
};

export type RegistrationConfig = {
  apiUrl: string;
  clientId: string;
  /** Leave blank to use the secret saved in native secure storage. */
  clientSecret: string;
  /** Leave blank to use the OTP saved in native secure storage. */
  otp: string;
};

const nativeModule = NativeModules.FaceTagrSdkModule as NativeFaceTagrSdkModule | undefined;

if (nativeModule == null) {
  throw new Error(
    `FaceTagrSdkModule is not linked on ${Platform.OS}. Add the native package before running the sample.`,
  );
}

export const FaceTagrModule = nativeModule;

export function normalizeUri(uri: string): string {
  if (uri.startsWith('file://') || uri.startsWith('content://')) {
    return uri;
  }
  return `file://${uri}`;
}
