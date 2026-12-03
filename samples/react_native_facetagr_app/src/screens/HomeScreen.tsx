import React, {useEffect, useMemo, useState} from 'react';
import {
  Alert,
  Pressable,
  ScrollView,
  StyleSheet,
  StatusBar,
  Text,
  TextInput,
  View,
} from 'react-native';
import {
  Asset,
  ImageLibraryOptions,
  launchCamera,
  launchImageLibrary,
} from 'react-native-image-picker';
import {licenseToken} from '../config';
import {FaceTagrModule, normalizeUri, RegistrationConfig} from '../native/FaceTagrModule';
import {LiveCameraScreen} from './LiveCameraScreen';

export function HomeScreen(): React.JSX.Element {
  const [apiUrl, setApiUrl] = useState('https://sdk.facetagr.com/facetyckapi/api/');
  const [clientId, setClientId] = useState('');
  const [clientSecret, setClientSecret] = useState('');
  const [otp, setOtp] = useState('');
  const [externalId, setExternalId] = useState('');
  const [externalName, setExternalName] = useState('');
  const [busy, setBusy] = useState(false);
  const [sdkReady, setSdkReady] = useState(false);
  const [statusText, setStatusText] = useState('SDK is initializing in the background...');
  const [showLiveCamera, setShowLiveCamera] = useState(false);

  const buttonDisabled = useMemo(() => busy, [busy]);

  useEffect(() => {
    void initializeSdk();
  }, []);

  async function initializeSdk(): Promise<void> {
    setBusy(true);
    setStatusText('Initializing FaceTagr SDK...');
    try {
      const savedConfig = await FaceTagrModule.getRegistrationConfig();
      const savedApiUrl = savedConfig.apiUrl ?? apiUrl;
      const savedClientId = savedConfig.clientId ?? clientId;
      const savedClientSecret = savedConfig.clientSecret ?? clientSecret;
      const savedOtp = savedConfig.otp ?? otp;
      setApiUrl(savedApiUrl);
      setClientId(savedClientId);
      setClientSecret(savedClientSecret);
      setOtp(savedOtp);
      const storedToken = await FaceTagrModule.getStoredDeviceToken();
      const result = await FaceTagrModule.initialize({
        licenseToken,
        ...(storedToken != null && storedToken.length > 0 ? {refreshToken: storedToken} : {}),
      });
      setSdkReady(result.success);
      setStatusText(describeInitializationResult(result.success, result.message));
      if (!result.success && result.message.includes('6001')) {
        const savedValues = {apiUrl: savedApiUrl, clientId: savedClientId, clientSecret: savedClientSecret, otp: savedOtp};
        const savedRegistrationConfig = Object.values(savedValues).every(value => value.trim().length > 0)
          ? savedValues
          : null;
        await refreshToken(storedToken, savedRegistrationConfig);
      }
    } catch (error) {
      setSdkReady(false);
      setStatusText(resolveErrorMessage(error));
    } finally {
      setBusy(false);
    }
  }

  function currentRegistrationConfig(): RegistrationConfig | null {
    const config = {
      apiUrl: apiUrl.trim(),
      clientId: clientId.trim(),
      clientSecret: clientSecret.trim(),
      otp: otp.trim(),
    };
    if (Object.values(config).some(value => value.length === 0)) {
      setStatusText('Enter the API URL, Client ID, client secret, and OTP.');
      return null;
    }
    return config;
  }

  async function registerDevice(): Promise<void> {
    const config = currentRegistrationConfig();
    if (config == null) return;
    setBusy(true);
    setStatusText('Registering device, downloading models, and saving them into the SDK...');
    try {
      await FaceTagrModule.storeRegistrationConfig(config);
      const registration = await FaceTagrModule.registerDevice(config);
      await FaceTagrModule.storeDeviceToken(registration.deviceToken);
      const result = await FaceTagrModule.initialize({licenseToken, refreshToken: registration.deviceToken});
      setSdkReady(result.success);
      setStatusText(
        result.success
          ? `Device registered. Saved ${registration.modelCount} model files and initialized SDK.`
          : result.message,
      );
    } catch (error) {
      setStatusText(resolveErrorMessage(error));
    } finally {
      setBusy(false);
    }
  }

  async function refreshToken(currentToken: string | null, savedConfig?: RegistrationConfig | null): Promise<void> {
    if (currentToken == null || currentToken.length === 0) return;
    const config = savedConfig ?? currentRegistrationConfig();
    if (config == null) return;
    try {
      setStatusText('Device token expired. Refreshing token...');
      const refreshed = await FaceTagrModule.refreshDeviceToken({...config, deviceToken: currentToken});
      await FaceTagrModule.storeDeviceToken(refreshed.deviceToken);
      const result = await FaceTagrModule.initialize({licenseToken, refreshToken: refreshed.deviceToken});
      setSdkReady(result.success);
      setStatusText(result.success ? 'Device token refreshed. SDK is ready.' : result.message);
    } catch (error) {
      setStatusText(`Token refresh failed: ${resolveErrorMessage(error)}`);
    }
  }

  function validateIdentity(): string | null {
    if (externalId.trim().length === 0) {
      return 'Enter an external ID before registration.';
    }
    if (externalName.trim().length === 0) {
      return 'Enter an external name before registration.';
    }
    return null;
  }

  async function registerFromCamera(): Promise<void> {
    const identityError = validateIdentity();
    if (identityError != null) {
      setStatusText(identityError);
      return;
    }
    const result = await launchCamera({
      mediaType: 'photo',
      saveToPhotos: false,
      includeBase64: false,
    });
    const asset = result.assets?.[0];
    if (asset?.uri == null) {
      setStatusText('Camera capture cancelled');
      return;
    }
    await registerFace(asset);
  }

  async function registerFromGallery(): Promise<void> {
    const identityError = validateIdentity();
    if (identityError != null) {
      setStatusText(identityError);
      return;
    }
    const result = await launchImageLibrary({
      mediaType: 'photo',
      selectionLimit: 1,
      includeBase64: false,
    } as ImageLibraryOptions);
    const asset = result.assets?.[0];
    if (asset?.uri == null) {
      setStatusText('Gallery selection cancelled');
      return;
    }
    await registerFace(asset);
  }

  async function registerFace(asset: Asset): Promise<void> {
    if (asset.uri == null) {
      setStatusText('Selected image is missing a file path.');
      return;
    }
    setBusy(true);
    try {
      const result = await FaceTagrModule.registerFace({
        imageUri: normalizeUri(asset.uri),
        externalId: externalId.trim(),
        externalName: externalName.trim(),
      });
      setStatusText(result.message);
      if (result.clearIdentity) {
        setExternalId('');
        setExternalName('');
      }
    } catch (error) {
      setStatusText(resolveErrorMessage(error));
    } finally {
      setBusy(false);
    }
  }

  async function deleteFace(): Promise<void> {
    if (externalId.trim().length === 0) {
      setStatusText('Enter an external ID before deleting a face.');
      return;
    }
    setBusy(true);
    try {
      const result = await FaceTagrModule.deleteFace(externalId.trim());
      setStatusText(result.message);
      if (result.clearIdentity) {
        setExternalId('');
        setExternalName('');
      }
    } catch (error) {
      setStatusText(resolveErrorMessage(error));
    } finally {
      setBusy(false);
    }
  }

  async function shutdownSdk(): Promise<void> {
    setBusy(true);
    try {
      await FaceTagrModule.shutdown();
      setSdkReady(false);
      setStatusText('Shutdown complete');
    } catch (error) {
      setStatusText(resolveErrorMessage(error));
    } finally {
      setBusy(false);
    }
  }

  function openLiveCamera(): void {
    if (!sdkReady) {
      Alert.alert('SDK not ready', 'Wait until initialization succeeds before starting live analysis.');
      return;
    }
    setShowLiveCamera(true);
  }

  if (showLiveCamera) {
    return (
      <LiveCameraScreen
        onClose={() => setShowLiveCamera(false)}
      />
    );
  }

  return (
    <ScrollView style={styles.screen} contentContainerStyle={styles.content} keyboardShouldPersistTaps="handled">
      <StatusBar barStyle="dark-content" backgroundColor="#f2f6f9" />
      <View style={styles.heroCard}>
        <Text style={styles.badge}>React Native Sample</Text>
        <Text style={styles.title}>FaceTagr SDK</Text>
        <Text style={styles.subtitle}>
          Initialize the SDK, register a face from camera or gallery, delete a face, and run a live camera sample.
        </Text>
      </View>

      <View style={styles.quickCard}>
        <View style={styles.quickStatusRow}>
          <View style={[styles.quickStatusDot, {backgroundColor: busy ? '#e5a53b' : sdkReady ? '#15966b' : '#c27a1a'}]} />
          <Text style={styles.quickStatusTitle}>{busy ? 'Getting FaceTagr ready' : sdkReady ? 'Ready to scan' : 'Setup needed'}</Text>
        </View>
        <Text style={styles.quickStatusText}>{statusText}</Text>
        <ButtonRow
          label={busy ? 'Please wait…' : 'Start live face check'}
          disabled={buttonDisabled || !sdkReady}
          primary
          onPress={openLiveCamera}
        />
        {!sdkReady && !busy ? <Text style={styles.quickHint}>Register the device below, then come back here to start.</Text> : null}
      </View>

      <View style={styles.card}>
        <Text style={styles.stepLabel}>STEP 1</Text>
        <Text style={styles.sectionTitle}>Connect this device</Text>
        <Text style={styles.helpText}>
          The React Native host registers the device, downloads model files, and saves them into the SDK. The SDK does not make network requests.
        </Text>
        <TextInput style={styles.input} value={apiUrl} onChangeText={setApiUrl} placeholder="initializedeviceregistration URL" placeholderTextColor="#536579" autoCapitalize="none" />
        <TextInput style={styles.input} value={clientId} onChangeText={setClientId} placeholder="Client API ID" placeholderTextColor="#536579" autoCapitalize="none" />
        <TextInput style={styles.input} value={clientSecret} onChangeText={setClientSecret} placeholder="Client API secret" placeholderTextColor="#536579" secureTextEntry autoCapitalize="none" />
        <TextInput style={styles.input} value={otp} onChangeText={setOtp} placeholder="OTP / access code" placeholderTextColor="#536579" />
        <ButtonRow label="Register Device" disabled={buttonDisabled} onPress={() => void registerDevice()} />
      </View>

      <View style={styles.card}>
        <Text style={styles.stepLabel}>STEP 2</Text>
        <Text style={styles.sectionTitle}>Manage a face</Text>
        <TextInput
          style={styles.input}
          value={externalId}
          onChangeText={setExternalId}
          placeholder="External ID"
          placeholderTextColor="#536579"
          autoCapitalize="none"
        />
        <TextInput
          style={styles.input}
          value={externalName}
          onChangeText={setExternalName}
          placeholder="External Name"
          placeholderTextColor="#536579"
        />
        <ButtonRow
          label="Register From Camera"
          disabled={buttonDisabled || !sdkReady}
          onPress={() => void registerFromCamera()}
        />
        <ButtonRow
          label="Register From Gallery"
          disabled={buttonDisabled || !sdkReady}
          onPress={() => void registerFromGallery()}
        />
        <ButtonRow
          label="Delete Face"
          disabled={buttonDisabled || !sdkReady}
          onPress={() => void deleteFace()}
        />
      </View>

      <View style={styles.card}>
        <Text style={styles.stepLabel}>SDK TOOLS</Text>
        <Text style={styles.sectionTitle}>Other actions</Text>
        <ButtonRow
          label="Initialize SDK"
          disabled={buttonDisabled}
          onPress={() => void initializeSdk()}
        />
        <ButtonRow
          label="Shutdown"
          disabled={buttonDisabled}
          onPress={() => void shutdownSdk()}
        />
      </View>

    </ScrollView>
  );
}

function ButtonRow(props: {
  label: string;
  disabled: boolean;
  primary?: boolean;
  onPress: () => void;
}): React.JSX.Element {
  return (
    <Pressable
      accessibilityRole="button"
      accessibilityState={{disabled: props.disabled}}
      disabled={props.disabled}
      onPress={props.onPress}
      style={[styles.button, props.primary ? styles.primaryButton : null, props.disabled ? styles.buttonDisabled : null]}>
      <Text style={styles.buttonLabel}>{props.label}</Text>
    </Pressable>
  );
}

function resolveErrorMessage(error: unknown): string {
  if (typeof error === 'object' && error != null && 'message' in error) {
    const message = (error as {message?: unknown}).message;
    if (typeof message === 'string') {
      return message;
    }
  }
  return 'Unexpected error';
}

function describeInitializationResult(success: boolean, message: string): string {
  if (!success && message.includes('5001') && message.toLowerCase().includes('oops something went wrong')) {
    return 'Face models are missing or could not be loaded. Enter the client API ID, secret, and OTP below, then tap Register Device.';
  }
  return message;
}

const styles = StyleSheet.create({
  screen: {flex: 1, backgroundColor: '#f2f6f9'},
  content: {
    paddingHorizontal: 20,
    paddingTop: (StatusBar.currentHeight ?? 0) + 20,
    paddingBottom: 20,
    gap: 16,
  },
  heroCard: {
    backgroundColor: '#0e5cad',
    borderRadius: 24,
    padding: 20,
    gap: 10,
  },
  quickCard: {backgroundColor: '#ffffff', borderRadius: 22, borderWidth: 1, borderColor: '#dce6ee', padding: 18, gap: 10},
  quickStatusRow: {flexDirection: 'row', alignItems: 'center', gap: 9},
  quickStatusDot: {width: 10, height: 10, borderRadius: 5},
  quickStatusTitle: {color: '#17324d', fontSize: 17, fontWeight: '800'},
  quickStatusText: {color: '#536579', fontSize: 14, lineHeight: 20},
  quickHint: {color: '#6a7885', fontSize: 12, lineHeight: 17},
  badge: {
    alignSelf: 'flex-start',
    backgroundColor: '#f4eedf',
    color: '#0e5cad',
    borderRadius: 999,
    overflow: 'hidden',
    paddingHorizontal: 12,
    paddingVertical: 6,
    fontSize: 12,
    fontWeight: '700',
  },
  title: {
    color: '#ffffff',
    fontSize: 28,
    fontWeight: '800',
  },
  subtitle: {
    color: '#dce7f5',
    fontSize: 15,
    lineHeight: 22,
  },
  card: {
    backgroundColor: '#ffffff',
    borderRadius: 18,
    padding: 18,
    gap: 12,
  },
  sectionTitle: {
    color: '#17324d',
    fontSize: 18,
    fontWeight: '700',
  },
  stepLabel: {color: '#16836b', fontSize: 11, fontWeight: '800', letterSpacing: 0.8},
  input: {
    borderWidth: 1,
    borderColor: '#c8d2df',
    borderRadius: 14,
    paddingHorizontal: 14,
    paddingVertical: 12,
    fontSize: 15,
    color: '#17324d',
    backgroundColor: '#fbfdff',
  },
  button: {
    backgroundColor: '#17324d',
    borderRadius: 14,
    paddingVertical: 16,
    minHeight: 52,
    alignItems: 'center',
  },
  primaryButton: {backgroundColor: '#147d62'},
  buttonDisabled: {
    opacity: 0.45,
  },
  buttonLabel: {
    color: '#ffffff',
    fontWeight: '700',
    fontSize: 15,
  },
  helpText: {
    color: '#536579',
    fontSize: 14,
    lineHeight: 20,
  },
});
