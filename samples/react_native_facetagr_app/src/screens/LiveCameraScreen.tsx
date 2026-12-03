import React, {useEffect, useRef, useState} from 'react';
import {
  ActivityIndicator,
  Platform,
  Pressable,
  StatusBar,
  StyleSheet,
  Text,
  View,
} from 'react-native';
import {Camera, CameraDevice, PhotoFile, useCameraDevice, useCameraFormat} from 'react-native-vision-camera';
import {FaceTagrModule, normalizeUri} from '../native/FaceTagrModule';

const ANALYZE_INTERVAL_MS = 100;

export function LiveCameraScreen(props: {onClose: () => void}): React.JSX.Element {
  const camera = useRef<Camera>(null);
  const device = useCameraDevice('front');
  const format = useCameraFormat(device, [{photoResolution: {width: 1280, height: 720}}]);
  const [hasPermission, setHasPermission] = useState(false);
  const [statusText, setStatusText] = useState('Requesting camera permission...');
  const [paused, setPaused] = useState(false);
  const [resultNotice, setResultNotice] = useState<{title: string; matched: boolean} | null>(null);
  const [showDetails, setShowDetails] = useState(false);
  const [cameraError, setCameraError] = useState<string | null>(null);
  const inFlightRef = useRef(false);
  const [timingText, setTimingText] = useState('Waiting for first frame timing...');

  useEffect(() => {
    void requestPermission();
  }, []);

  useEffect(() => {
    if (!hasPermission || device == null || paused) {
      return;
    }
    const timer = setInterval(() => {
      void analyzeNextPhoto();
    }, ANALYZE_INTERVAL_MS);
    return () => clearInterval(timer);
  }, [device, hasPermission, paused]);

  async function requestPermission(): Promise<void> {
    const permission = await Camera.requestCameraPermission();
    const granted = permission === 'granted';
    setHasPermission(granted);
    setStatusText(granted ? 'Center your face in the frame' : 'Camera permission is needed to scan');
  }

  async function analyzeNextPhoto(): Promise<void> {
    if (camera.current == null || inFlightRef.current || paused) {
      return;
    }
    inFlightRef.current = true;
    const cycleStartedAt = Date.now();
    let cameraDurationMs = 0;
    try {
      const cameraStartedAt = Date.now();
      const photo: PhotoFile =
        Platform.OS === 'android'
          ? await camera.current.takeSnapshot({quality: 80})
          : await camera.current.takePhoto({flash: 'off'});
      cameraDurationMs = Date.now() - cameraStartedAt;
      const analysisStartedAt = Date.now();
      const result = await FaceTagrModule.analyzeImage({
        imageUri: normalizeUri(photo.path),
      });
      const analysisDurationMs = Date.now() - analysisStartedAt;
      setStatusText(result.statusText);
      setTimingText(
        `Latest cycle ${Date.now() - cycleStartedAt} ms · capture ${cameraDurationMs} ms · SDK ${analysisDurationMs} ms`,
      );

      if (result.shouldPause && result.popupTitle && result.popupMessage) {
        setPaused(true);
        setResultNotice({
          title: result.popupTitle,
          matched: result.popupTitle.toLowerCase().includes('match found'),
        });
      }
    } catch (error) {
      const message =
        typeof error === 'object' && error != null && 'message' in error
          ? String((error as {message?: unknown}).message ?? 'Unexpected error')
          : 'Unexpected error';
      if (message.toLowerCase().includes('camera')) {
        setCameraError(message);
      }
      setStatusText(message);
      setTimingText(`Frame attempt ${Date.now() - cycleStartedAt} ms · camera ${cameraDurationMs} ms`);
    } finally {
      inFlightRef.current = false;
    }
  }

  const liveStatus = getLiveStatus(statusText, cameraError);

  return (
    <View style={styles.container}>
      <StatusBar barStyle="light-content" backgroundColor="transparent" translucent />
      <View style={styles.topBar}>
        <Pressable accessibilityRole="button" accessibilityLabel="Close live camera" onPress={props.onClose} style={styles.closeButton}>
          <Text style={styles.closeIcon}>‹</Text>
        </Pressable>
        <View style={styles.headerCopy}>
          <Text style={styles.headerTitle}>Live face check</Text>
          <Text style={styles.headerSubtitle}>Keep your face inside the frame</Text>
        </View>
        <View style={styles.liveBadge}><View style={styles.liveDot} /><Text style={styles.liveBadgeText}>{paused ? 'PAUSED' : 'LIVE'}</Text></View>
      </View>

      {hasPermission && device != null && cameraError == null ? (
        <Camera
          ref={camera}
          style={styles.preview}
          device={device as CameraDevice}
          format={format}
          isActive
          photo
          photoQualityBalance="speed"
          onError={error => {
            setCameraError(error.message);
            setStatusText('Camera unavailable');
          }}
        />
      ) : (
        <View style={styles.previewFallback}>
          {cameraError == null && hasPermission ? <ActivityIndicator size="large" color="#9fd3c8" /> : null}
          <Text style={styles.fallbackTitle}>{cameraError != null ? 'Camera unavailable' : hasPermission ? 'Starting camera…' : 'Allow camera access'}</Text>
          <Text style={styles.fallbackText}>{cameraError ?? (hasPermission ? (device == null ? 'Waiting for the front camera.' : statusText) : 'FaceTagr needs camera access to run the live check.')}</Text>
          {!hasPermission ? <Pressable accessibilityRole="button" style={styles.retryButton} onPress={() => void requestPermission()}><Text style={styles.retryLabel}>Allow camera access</Text></Pressable> : cameraError != null ? <Pressable accessibilityRole="button" style={styles.retryButton} onPress={() => { setCameraError(null); setStatusText('Starting camera…'); }}><Text style={styles.retryLabel}>Try again</Text></Pressable> : null}
        </View>
      )}

      {hasPermission && device != null && cameraError == null ? <View pointerEvents="none" style={styles.faceGuide}><View style={[styles.guideCorner, styles.topLeft]} /><View style={[styles.guideCorner, styles.topRight]} /><View style={[styles.guideCorner, styles.bottomLeft]} /><View style={[styles.guideCorner, styles.bottomRight]} /></View> : null}

      <View style={styles.bottomArea}>
        <View style={styles.statusCard}>
          <View style={styles.statusHeader}>
            <View style={[styles.statusDot, {backgroundColor: liveStatus.color}]} />
            <Text style={styles.statusTitle}>{liveStatus.title}</Text>
          </View>
          <Text style={styles.statusHint}>{liveStatus.hint}</Text>
          <Pressable accessibilityRole="button" accessibilityLabel={showDetails ? 'Hide technical details' : 'Show technical details'} onPress={() => setShowDetails(!showDetails)} style={styles.detailsToggle}>
            <Text style={styles.detailsToggleText}>{showDetails ? 'Hide details' : 'Technical details'}</Text>
            <Text style={styles.chevron}>{showDetails ? '⌃' : '⌄'}</Text>
          </Pressable>
          {showDetails ? <View style={styles.detailsPanel}><Text style={styles.detailsText}>{timingText}</Text><Text style={styles.detailsText}>{statusText}</Text></View> : null}
        </View>
      </View>

      {resultNotice != null ? (
        <View style={styles.resultScrim}>
          <View style={styles.resultCard}>
            <View style={[styles.resultIcon, {backgroundColor: resultNotice.matched ? '#d8f5e9' : '#fff0d8'}]}><Text style={[styles.resultIconText, {color: resultNotice.matched ? '#147d58' : '#9a5b0b'}]}>{resultNotice.matched ? '✓' : '!'}</Text></View>
            <Text style={styles.resultTitle}>{resultNotice.title}</Text>
            <Text style={styles.resultMessage}>{resultNotice.matched ? 'The live face check passed and the registered face matched.' : 'The face is live, but no registered face matched.'}</Text>
            <Pressable accessibilityRole="button" style={styles.primaryButton} onPress={() => { setResultNotice(null); setPaused(false); setStatusText('Center your face in the frame'); }}><Text style={styles.primaryButtonLabel}>Scan again</Text></Pressable>
            <Pressable accessibilityRole="button" style={styles.secondaryButton} onPress={props.onClose}><Text style={styles.secondaryButtonLabel}>Done</Text></Pressable>
          </View>
        </View>
      ) : null}
    </View>
  );
}

function getLiveStatus(status: string, cameraError: string | null): {title: string; hint: string; color: string} {
  const normalized = status.toLowerCase();
  if (normalized.includes('permission')) return {title: 'Camera access needed', hint: 'Allow camera access to start the face check.', color: '#f5b942'};
  if (cameraError != null || normalized.includes('camera unavailable') || normalized.includes('camera-is-restricted')) return {title: 'Camera unavailable', hint: 'Check your device camera privacy control, then try again.', color: '#ff827d'};
  if (normalized.includes('liveness: passed')) return {title: 'Live face confirmed', hint: 'Face check passed. Review the result above.', color: '#41d39b'};
  if (normalized.includes('liveness: failed')) return {title: 'Try again', hint: 'Keep your face centered and look toward the camera.', color: '#ff827d'};
  if (normalized.includes('no face')) return {title: 'Looking for your face', hint: 'Move closer and keep your face inside the frame.', color: '#f5b942'};
  if (normalized.includes('faces detected')) return {title: 'Face detected', hint: 'Hold still while the live check completes.', color: '#77c9ff'};
  return {title: 'Ready to scan', hint: 'Center your face in the frame to begin.', color: '#77c9ff'};
}

const styles = StyleSheet.create({
  container: {
    flex: 1,
    backgroundColor: '#000000',
  },
  topBar: {
    position: 'absolute',
    top: (StatusBar.currentHeight ?? 0) + 14,
    left: 16,
    right: 16,
    zIndex: 2,
    flexDirection: 'row',
    alignItems: 'center',
    gap: 12,
  },
  closeButton: {
    width: 46,
    height: 46,
    borderRadius: 23,
    alignItems: 'center',
    justifyContent: 'center',
    backgroundColor: 'rgba(10, 18, 28, 0.76)',
  },
  closeIcon: {
    color: '#ffffff',
    fontSize: 38,
    lineHeight: 42,
    marginTop: -5,
  },
  headerCopy: {flex: 1},
  headerSubtitle: {color: '#d7e2ed', fontSize: 12, marginTop: 2},
  liveBadge: {flexDirection: 'row', alignItems: 'center', gap: 6, backgroundColor: 'rgba(10,18,28,0.76)', borderRadius: 999, paddingHorizontal: 11, paddingVertical: 8},
  liveDot: {width: 7, height: 7, borderRadius: 4, backgroundColor: '#41d39b'},
  liveBadgeText: {color: '#fff', fontSize: 11, fontWeight: '800', letterSpacing: 0.6},
  faceGuide: {position: 'absolute', alignSelf: 'center', top: '22%', width: '78%', height: '43%', borderRadius: 160},
  guideCorner: {position: 'absolute', width: 30, height: 30, borderColor: 'rgba(255,255,255,0.88)'},
  topLeft: {top: 0, left: 0, borderTopWidth: 3, borderLeftWidth: 3, borderTopLeftRadius: 20},
  topRight: {top: 0, right: 0, borderTopWidth: 3, borderRightWidth: 3, borderTopRightRadius: 20},
  bottomLeft: {bottom: 0, left: 0, borderBottomWidth: 3, borderLeftWidth: 3, borderBottomLeftRadius: 20},
  bottomRight: {bottom: 0, right: 0, borderBottomWidth: 3, borderRightWidth: 3, borderBottomRightRadius: 20},
  bottomArea: {position: 'absolute', left: 16, right: 16, bottom: 26},
  statusCard: {borderRadius: 22, backgroundColor: 'rgba(8, 15, 24, 0.88)', padding: 18, gap: 8, borderWidth: 1, borderColor: 'rgba(255,255,255,0.10)'},
  statusHeader: {flexDirection: 'row', alignItems: 'center', gap: 9},
  statusDot: {width: 10, height: 10, borderRadius: 5},
  statusTitle: {color: '#fff', fontSize: 17, fontWeight: '700'},
  statusHint: {color: '#d8e0e8', fontSize: 14, lineHeight: 20},
  detailsToggle: {marginTop: 3, minHeight: 40, borderTopWidth: StyleSheet.hairlineWidth, borderTopColor: 'rgba(255,255,255,0.18)', flexDirection: 'row', alignItems: 'center', justifyContent: 'space-between'},
  detailsToggleText: {color: '#9fd3c8', fontSize: 13, fontWeight: '700'},
  chevron: {color: '#9fd3c8', fontSize: 20},
  detailsPanel: {gap: 6, paddingTop: 6},
  detailsText: {color: '#c7d2dc', fontSize: 12, lineHeight: 18},
  resultScrim: {position: 'absolute', top: 0, left: 0, right: 0, bottom: 0, backgroundColor: 'rgba(0,0,0,0.56)', justifyContent: 'center', paddingHorizontal: 24},
  resultCard: {borderRadius: 24, backgroundColor: '#fff', padding: 24, gap: 12},
  resultIcon: {width: 48, height: 48, borderRadius: 24, alignItems: 'center', justifyContent: 'center'},
  resultIconText: {fontSize: 27, fontWeight: '800'},
  resultTitle: {color: '#162536', fontSize: 22, fontWeight: '800'},
  resultMessage: {color: '#4e5d6b', fontSize: 13, lineHeight: 19},
  primaryButton: {backgroundColor: '#126a5b', borderRadius: 14, minHeight: 50, justifyContent: 'center', alignItems: 'center', marginTop: 4},
  primaryButtonLabel: {color: '#fff', fontSize: 15, fontWeight: '800'},
  secondaryButton: {minHeight: 42, justifyContent: 'center', alignItems: 'center'},
  secondaryButtonLabel: {color: '#526273', fontSize: 14, fontWeight: '700'},
  retryButton: {backgroundColor: '#126a5b', paddingHorizontal: 22, paddingVertical: 13, borderRadius: 14, marginTop: 6},
  retryLabel: {color: '#fff', fontWeight: '700'},
  headerTitle: {
    color: '#ffffff',
    fontWeight: '800',
    fontSize: 17,
  },
  preview: {
    flex: 1,
  },
  previewFallback: {
    flex: 1,
    alignItems: 'center',
    justifyContent: 'center',
    gap: 12,
    backgroundColor: '#111923',
    paddingHorizontal: 24,
  },
  fallbackTitle: {color: '#fff', fontSize: 20, fontWeight: '800', textAlign: 'center'},
  fallbackText: {color: '#d7e2ed', fontSize: 14, lineHeight: 21, textAlign: 'center'},
});
