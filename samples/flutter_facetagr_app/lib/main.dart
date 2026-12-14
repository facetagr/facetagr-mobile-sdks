import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

const MethodChannel _channel = MethodChannel('com.facetagr.sample/sdk');

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final cameras = await availableCameras();
  runApp(FaceTagrApp(cameras: cameras));
}

class FaceTagrApp extends StatelessWidget {
  const FaceTagrApp({super.key, required this.cameras});

  final List<CameraDescription> cameras;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF0E5CAD),
          brightness: Brightness.light,
        ),
        scaffoldBackgroundColor: const Color(0xFFF4EEDF),
        useMaterial3: true,
      ),
      home: FaceTagrHomePage(cameras: cameras),
    );
  }
}

class FaceTagrHomePage extends StatefulWidget {
  const FaceTagrHomePage({super.key, required this.cameras});

  final List<CameraDescription> cameras;

  @override
  State<FaceTagrHomePage> createState() => _FaceTagrHomePageState();
}

class _FaceTagrHomePageState extends State<FaceTagrHomePage> {
  static const String _registrationApiUrl =
      'https://sdk.facetagr.com/facetyckapi/api/';
  static const String _androidLicenseToken =
      'REPLACE_WITH_ANDROID_LICENSE_TOKEN';
  static const String _iosLicenseToken =
      'REPLACE_WITH_IOS_LICENSE_TOKEN';

  final TextEditingController _externalIdController = TextEditingController();
  final TextEditingController _externalNameController = TextEditingController();
  final TextEditingController _apiUrlController = TextEditingController(
    text: _registrationApiUrl,
  );
  final TextEditingController _clientIdController = TextEditingController();
  final TextEditingController _clientSecretController = TextEditingController();
  final TextEditingController _otpController = TextEditingController();
  final ImagePicker _imagePicker = ImagePicker();

  /// Hosts the registration API may be called on. Credentials (client ID, OTP
  /// and the request hash) are only sent to these hosts over HTTPS. Keep in sync
  /// with the native allowlists; add the host FaceTagr gave you if it differs.
  static const Set<String> _allowedApiHosts = {'sdk.facetagr.com'};

  bool _busy = false;
  bool _sdkReady = false;
  // True when native secure storage holds the client secret and OTP from an
  // earlier registration. They are never read back into Dart.
  bool _hasSavedCredentials = false;
  bool _initializing = true;
  String _statusText = 'SDK is initializing in the background...';

  @override
  void initState() {
    super.initState();
    unawaited(_initializeSdk());
  }

  @override
  void dispose() {
    _externalIdController.dispose();
    _externalNameController.dispose();
    _apiUrlController.dispose();
    _clientIdController.dispose();
    _clientSecretController.dispose();
    _otpController.dispose();
    super.dispose();
  }

  String get _licenseToken =>
      Platform.isIOS ? _iosLicenseToken : _androidLicenseToken;

  Future<void> _initializeSdk() async {
    setState(() {
      _busy = true;
      _initializing = true;
      _statusText = 'Initializing FaceTagr SDK...';
    });

    try {
      await _loadRegistrationConfig();
      final storedToken = await _channel.invokeMethod<String>(
        'getStoredDeviceToken',
      );
      final result = await _channel
          .invokeMapMethod<String, Object?>('initialize', <String, Object?>{
            'licenseToken': _licenseToken,
            if (storedToken != null && storedToken.trim().isNotEmpty)
              'refreshToken': storedToken,
          });
      final success = (result?['success'] as bool?) ?? false;
      final message =
          (result?['message'] as String?) ??
          (success
              ? 'SDK ready. Setup is complete and ready for reuse.'
              : 'Initialization failed');
      if (!mounted) {
        return;
      }
      setState(() {
        _sdkReady = success;
        _statusText = message;
      });
      if (!success && message.contains('6001')) {
        await _refreshDeviceToken(storedToken);
      }
    } on PlatformException catch (error) {
      if (!mounted) {
        return;
      }
      setState(() {
        _sdkReady = false;
        _statusText = error.message ?? error.code;
      });
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
          _initializing = false;
        });
      }
    }
  }

  Future<void> _registerDevice() async {
    final apiUrl = _apiUrlController.text.trim();
    final clientId = _clientIdController.text.trim();
    final clientSecret = _clientSecretController.text.trim();
    final otp = _otpController.text.trim();
    if (apiUrl.isEmpty ||
        clientId.isEmpty ||
        clientSecret.isEmpty ||
        otp.isEmpty) {
      _setStatus('Enter the API URL, Client ID, client secret, and OTP.');
      return;
    }

    await _runBusyAction(() async {
      await _channel.invokeMethod<bool>(
        'storeRegistrationConfig',
        <String, Object?>{
          'apiUrl': apiUrl,
          'clientId': clientId,
          'clientSecret': clientSecret,
          'otp': otp,
        },
      );
      setState(
        () => _statusText = 'Registering device and downloading model files...',
      );
      final deviceInfo =
          await _channel.invokeMapMethod<String, Object?>('deviceInfo') ?? {};
      final registration = await _hostProvision(
        apiUrl: apiUrl,
        clientId: clientId,
        clientSecret: clientSecret,
        otp: otp,
        deviceInfo: deviceInfo,
      );
      final token = registration.deviceToken;
      await _channel.invokeMethod<bool>('storeDeviceToken', <String, Object?>{
        'deviceToken': token,
      });
      final initResult = await _initializeWithToken(token);
      if (initResult['success'] != true) {
        throw StateError(
          (initResult['message'] as String?) ?? 'SDK initialization failed',
        );
      }
      setState(() {
        _sdkReady = true;
        _statusText =
            'Device registered. Saved ${registration.modelCount} model files and initialized SDK.';
      });
    });
  }

  Future<void> _loadRegistrationConfig() async {
    final config = await _channel.invokeMapMethod<String, Object?>(
      'getRegistrationConfig',
    );
    if (config == null) return;
    void setIfBlank(TextEditingController controller, Object? value) {
      if (controller.text.trim().isEmpty &&
          value is String &&
          value.trim().isNotEmpty) {
        controller.text = value;
      }
    }

    final savedApiUrl = config['apiUrl'];
    if (savedApiUrl is String && savedApiUrl.trim().isNotEmpty) {
      _apiUrlController.text = savedApiUrl;
    }
    setIfBlank(_clientIdController, config['clientId']);
    _hasSavedCredentials = config['hasSavedCredentials'] == true;
  }

  Future<void> _refreshDeviceToken(String? currentToken) async {
    if (currentToken == null || currentToken.trim().isEmpty) return;
    try {
      final apiUrl = _apiUrlController.text.trim();
      final clientId = _clientIdController.text.trim();
      // Blank secret / OTP: native code signs with the values saved at registration.
      final clientSecret = _clientSecretController.text.trim();
      final otp = _otpController.text.trim();
      final hasCredentials =
          _hasSavedCredentials || (clientSecret.isNotEmpty && otp.isNotEmpty);
      if (apiUrl.isEmpty || clientId.isEmpty || !hasCredentials) {
        return;
      }
      setState(() => _statusText = 'Device token expired. Refreshing token...');
      final deviceInfo =
          await _channel.invokeMapMethod<String, Object?>('deviceInfo') ?? {};
      final response = await _postRegistration(
        endpoint: _refreshEndpoint(apiUrl),
        clientId: clientId,
        clientSecret: clientSecret,
        otp: otp,
        deviceToken: currentToken,
        deviceInfo: deviceInfo,
      );
      final token = _parseDeviceToken(_parseJsonData(response));
      await _channel.invokeMethod<bool>('storeDeviceToken', <String, Object?>{
        'deviceToken': token,
      });
      final initResult = await _initializeWithToken(token);
      if (initResult['success'] == true && mounted) {
        setState(() {
          _sdkReady = true;
          _statusText = 'Device token refreshed. SDK is ready.';
        });
      }
    } catch (error) {
      if (mounted) setState(() => _statusText = 'Token refresh failed: $error');
    }
  }

  Future<_ProvisionedModels> _hostProvision({
    required String apiUrl,
    required String clientId,
    required String clientSecret,
    required String otp,
    required Map<String, Object?> deviceInfo,
  }) async {
    final response = await _postRegistration(
      endpoint: _registrationEndpoint(apiUrl),
      clientId: clientId,
      clientSecret: clientSecret,
      otp: otp,
      deviceInfo: deviceInfo,
    );
    final data = _parseJsonData(response);
    final token = _parseDeviceToken(data);
    final models = _parseModelDetails(data);
    if (models.isEmpty) {
      throw StateError('Registration response did not include model URLs.');
    }

    final downloadRoot = await Directory.systemTemp.createTemp(
      'facetagr_models_',
    );
    try {
      for (final model in models) {
        final destination = _safeModelPath(downloadRoot, model.fileName);
        await destination.parent.create(recursive: true);
        final client = HttpClient();
        try {
          final modelUri = Uri.parse(model.url);
          if (modelUri.scheme.toLowerCase() != 'https') {
            throw StateError('Model URL must use https://.');
          }
          final request = await client.getUrl(modelUri);
          final downloaded = await request.close();
          if (downloaded.statusCode < 200 || downloaded.statusCode > 299) {
            throw StateError(
              'Model download failed with HTTP ${downloaded.statusCode}.',
            );
          }
          await downloaded.pipe(destination.openWrite());
        } finally {
          client.close(force: true);
        }
      }
      final saveResult = await _channel.invokeMapMethod<String, Object?>(
        'saveModelFiles',
        <String, Object?>{
          'sourceDirectoryPath': downloadRoot.path,
          'fileToken': data['file_token']?.toString(),
        },
      );
      if ((saveResult?['success'] as bool?) != true) {
        throw StateError(
          (saveResult?['message'] as String?) ?? 'Model save failed.',
        );
      }
      final dataToken = data['data_token']?.toString() ?? '';
      if (dataToken.isNotEmpty) {
        final tokenResult = await _channel.invokeMapMethod<String, Object?>(
          'saveDataToken',
          <String, Object?>{'dataToken': dataToken},
        );
        if ((tokenResult?['success'] as bool?) != true) {
          throw StateError(
            (tokenResult?['message'] as String?) ?? 'Data save failed.',
          );
        }
      }
    } finally {
      await downloadRoot.delete(recursive: true);
    }
    return _ProvisionedModels(deviceToken: token, modelCount: models.length);
  }

  Future<Map<String, Object?>> _postRegistration({
    required String endpoint,
    required String clientId,
    required String clientSecret,
    required String otp,
    required Map<String, Object?> deviceInfo,
    String? deviceToken,
  }) async {
    _requireAllowedApiUrl(endpoint);
    final utcDateTime = _utcDateTime();
    final requestId = (100000 + Random.secure().nextInt(900000)).toString();
    // The hash is computed natively so a saved client secret never enters Dart.
    // Blank clientSecret / otp tell native code to use the saved values.
    final signed = await _channel.invokeMapMethod<String, Object?>(
      'signRegistrationRequest',
      <String, Object?>{
        'clientId': clientId,
        'utcDateTime': utcDateTime,
        'requestId': requestId,
        'clientSecret': clientSecret,
        'otp': otp,
      },
    );
    final hash = signed?['hash'] as String?;
    final accessCode = signed?['accessCode'] as String?;
    if (hash == null || hash.isEmpty || accessCode == null || accessCode.isEmpty) {
      throw StateError('Unable to sign the registration request.');
    }
    final devicePublicKey = await _channel.invokeMethod<String>(
      'getDevicePublicKey',
    );
    final payload = <String, Object?>{
      if (devicePublicKey != null) 'DevicePublicKey': devicePublicKey,
      'ClientID': clientId,
      'DeviceUUID': deviceInfo['deviceUuid'] ?? '',
      'DeviceName': deviceInfo['deviceName'] ?? 'Flutter',
      'DeviceType':
          deviceInfo['deviceType'] ?? (Platform.isIOS ? 'iOS' : 'Android'),
      'DeviceModel': deviceInfo['deviceModel'] ?? 'Flutter',
      'Email': '',
      'Phone': '',
      'CameraName': '${deviceInfo['deviceName'] ?? 'Flutter'}_cam',
      'AccessCode': accessCode,
      'CameraLocation': '${deviceInfo['deviceName'] ?? 'Flutter'}_cam',
      'AppType': '1',
      'RequestID': requestId,
      'Hash': hash,
      'UTCDateTime': utcDateTime,
      'Appversion': deviceInfo['appVersion'] ?? '1.0.0',
      if (deviceToken != null) 'DeviceToken': deviceToken,
    };
    final client = HttpClient();
    try {
      final request = await client.postUrl(Uri.parse(endpoint));
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.acceptHeader, 'application/json');
      request.write(jsonEncode(payload));
      final response = await request.close();
      final body = await utf8.decoder.bind(response).join();
      final decoded = jsonDecode(body);
      if (response.statusCode < 200 ||
          response.statusCode > 299 ||
          decoded['StatusCode']?.toString() != '1001') {
        throw StateError(
          '${decoded['StatusCode'] ?? response.statusCode}|${decoded['StatusMessage'] ?? 'Host API request failed'}',
        );
      }
      return Map<String, Object?>.from(decoded as Map);
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, Object?>> _initializeWithToken(String token) async {
    return await _channel.invokeMapMethod<String, Object?>(
          'initialize',
          <String, Object?>{
            'licenseToken': _licenseToken,
            'refreshToken': token,
          },
        ) ??
        <String, Object?>{
          'success': false,
          'message': 'Initialization returned no result',
        };
  }

  Future<void> _registerFromCamera() async {
    final identityError = _validateIdentity();
    if (identityError != null) {
      _setStatus(identityError);
      return;
    }

    final camera = _preferredFrontCamera();
    if (camera == null) {
      _setStatus('No front camera is available on this device.');
      return;
    }

    final imageBytes = await Navigator.of(context).push<Uint8List>(
      MaterialPageRoute(
        builder: (_) => FaceCapturePage(camera: camera),
        fullscreenDialog: true,
      ),
    );
    if (imageBytes == null) {
      _setStatus('Camera capture cancelled');
      return;
    }
    await _registerFace(imageBytes);
  }

  Future<void> _registerFromGallery() async {
    final identityError = _validateIdentity();
    if (identityError != null) {
      _setStatus(identityError);
      return;
    }

    final pickedFile = await _imagePicker.pickImage(
      source: ImageSource.gallery,
    );
    if (pickedFile == null) {
      _setStatus('Gallery selection cancelled');
      return;
    }
    await _registerFace(await pickedFile.readAsBytes());
  }

  Future<void> _registerFace(Uint8List imageBytes) async {
    await _runBusyAction(() async {
      final result = await _channel
          .invokeMapMethod<String, Object?>('registerFace', <String, Object?>{
            'imageBytes': imageBytes,
            'externalId': _externalIdController.text.trim(),
            'externalName': _externalNameController.text.trim(),
          });
      final message = (result?['message'] as String?) ?? 'Registration failed';
      final clearIdentity = (result?['clearIdentity'] as bool?) ?? false;
      setState(() {
        _statusText = message;
        if (clearIdentity) {
          _externalIdController.clear();
          _externalNameController.clear();
        }
      });
    });
  }

  Future<void> _deleteFace() async {
    final externalId = _externalIdController.text.trim();
    if (externalId.isEmpty) {
      _setStatus('Enter an external ID before deleting a face.');
      return;
    }

    await _runBusyAction(() async {
      final result = await _channel.invokeMapMethod<String, Object?>(
        'deleteFace',
        <String, Object?>{'externalId': externalId},
      );
      final message = (result?['message'] as String?) ?? 'Delete failed';
      final clearIdentity = (result?['clearIdentity'] as bool?) ?? false;
      setState(() {
        _statusText = message;
        if (clearIdentity) {
          _externalIdController.clear();
          _externalNameController.clear();
        }
      });
    });
  }

  Future<void> _shutdown() async {
    await _runBusyAction(() async {
      await _channel.invokeMethod<void>('shutdown');
      setState(() {
        _sdkReady = false;
        _statusText = 'Shutdown complete';
      });
    });
  }

  Future<void> _openLiveAnalyze() async {
    if (!_sdkReady) {
      _setStatus('Wait until the SDK is ready before analyzing live frames.');
      return;
    }
    final camera = _preferredFrontCamera();
    if (camera == null) {
      _setStatus('No front camera is available on this device.');
      return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(
        builder: (_) => LiveAnalyzePage(camera: camera),
        fullscreenDialog: true,
      ),
    );
  }

  Future<void> _runBusyAction(Future<void> Function() action) async {
    setState(() {
      _busy = true;
    });
    try {
      await action();
    } on PlatformException catch (error) {
      setState(() {
        _statusText = error.message ?? error.code;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _statusText = error.toString().replaceFirst('Bad state: ', '');
        });
      }
    } finally {
      if (mounted) {
        setState(() {
          _busy = false;
        });
      }
    }
  }

  String? _validateIdentity() {
    if (_externalIdController.text.trim().isEmpty) {
      return 'Enter an external ID before continuing.';
    }
    if (_externalNameController.text.trim().isEmpty) {
      return 'Enter an external name before continuing.';
    }
    return null;
  }

  CameraDescription? _preferredFrontCamera() {
    for (final camera in widget.cameras) {
      if (camera.lensDirection == CameraLensDirection.front) {
        return camera;
      }
    }
    return widget.cameras.isEmpty ? null : widget.cameras.first;
  }

  void _setStatus(String message) {
    setState(() {
      _statusText = message;
    });
  }

  String _utcDateTime() {
    final now = DateTime.now().toUtc();
    String two(int value) => value.toString().padLeft(2, '0');
    return '${now.year.toString().padLeft(4, '0')}-${two(now.month)}-${two(now.day)}T${two(now.hour)}:${two(now.minute)}:${two(now.second)}';
  }

  Map<String, Object?> _parseJsonData(Map<String, Object?> response) {
    final value = response['JsonData'];
    if (value is Map) return Map<String, Object?>.from(value);
    if (value is String && value.trim().isNotEmpty) {
      return Map<String, Object?>.from(jsonDecode(value) as Map);
    }
    throw StateError('Host API response did not include JsonData.');
  }

  String _parseDeviceToken(Map<String, Object?> data) {
    final token =
        (data['DeviceToken'] ?? data['MetaData'])?.toString().trim() ?? '';
    if (token.isEmpty) {
      throw StateError('Host API response did not include DeviceToken.');
    }
    return token;
  }

  List<_ModelEntry> _parseModelDetails(Map<String, Object?> data) {
    final value = data['ModelDetails'];
    final decoded = value is String ? jsonDecode(value) : value;
    if (decoded is! List) {
      throw StateError('Registration response did not include ModelDetails.');
    }
    return decoded.map((item) {
      final map = Map<String, Object?>.from(item as Map);
      final fileName = map['FileName']?.toString().trim() ?? '';
      final url = map['PresignedURL']?.toString().trim() ?? '';
      if (fileName.isEmpty || url.isEmpty) {
        throw StateError('Invalid model URL entry.');
      }
      return _ModelEntry(fileName: fileName, url: url);
    }).toList();
  }

  File _safeModelPath(Directory root, String fileName) {
    final rootPath = root.absolute.path.endsWith(Platform.pathSeparator)
        ? root.absolute.path
        : '${root.absolute.path}${Platform.pathSeparator}';
    final destination = File(
      '${root.absolute.path}${Platform.pathSeparator}$fileName',
    ).absolute;
    if (!destination.path.startsWith(rootPath)) {
      throw StateError('Invalid model file path.');
    }
    return destination;
  }

  /// Throws unless [apiUrl] is HTTPS and its host is in [_allowedApiHosts].
  void _requireAllowedApiUrl(String apiUrl) {
    final uri = Uri.tryParse(apiUrl.trim());
    if (uri == null || uri.host.isEmpty) {
      throw StateError('API URL is not a valid URL.');
    }
    if (uri.scheme.toLowerCase() != 'https') {
      throw StateError('API URL must use https://.');
    }
    final host = uri.host.toLowerCase();
    if (!_allowedApiHosts.contains(host)) {
      throw StateError('API host $host is not in the allowed list.');
    }
  }

  String _registrationEndpoint(String apiUrl) {
    final endpoint = apiUrl.replaceFirst(RegExp(r'/+$'), '');
    if (endpoint.toLowerCase().endsWith('/initializedeviceregistration')) {
      return endpoint;
    }
    return '$endpoint/initializedeviceregistration';
  }

  String _refreshEndpoint(String apiUrl) {
    final endpoint = apiUrl.replaceFirst(RegExp(r'/+$'), '');
    final lower = endpoint.toLowerCase();
    if (lower.endsWith('/refreshdevicetoken')) return endpoint;
    if (lower.endsWith('/initializedeviceregistration')) {
      return '${endpoint.substring(0, endpoint.length - '/initializedeviceregistration'.length)}/refreshdevicetoken';
    }
    return '$endpoint/refreshdevicetoken';
  }

  @override
  Widget build(BuildContext context) {
    final canUseSdk = _sdkReady && !_busy;
    return Scaffold(
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _HeroHeader(initializing: _initializing, sdkReady: _sdkReady),
              const SizedBox(height: 22),
              _SectionCard(
                title: 'Host Provisioning',
                subtitle:
                    'The Flutter host app registers the device, downloads the returned model files, and saves them into the SDK. The SDK does not make network requests.',
                child: Column(
                  children: [
                    _SampleTextField(
                      controller: _apiUrlController,
                      hintText: 'initializedeviceregistration URL',
                    ),
                    const SizedBox(height: 10),
                    _SampleTextField(
                      controller: _clientIdController,
                      hintText: 'Client API ID',
                    ),
                    const SizedBox(height: 10),
                    _SampleTextField(
                      controller: _clientSecretController,
                      hintText: 'Client API secret',
                      obscureText: true,
                    ),
                    const SizedBox(height: 10),
                    _SampleTextField(
                      controller: _otpController,
                      hintText: 'OTP / access code',
                    ),
                    const SizedBox(height: 16),
                    _ActionButton(
                      title: 'Register Device',
                      filled: true,
                      enabled: !_busy,
                      onPressed: _registerDevice,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              _SectionCard(
                title: 'Registration Identity',
                subtitle:
                    'Use the same identity values during registration so match results can resolve both the external ID and external name.',
                child: Column(
                  children: [
                    _SampleTextField(
                      controller: _externalIdController,
                      hintText: 'External ID (for example EMP001)',
                    ),
                    const SizedBox(height: 12),
                    _SampleTextField(
                      controller: _externalNameController,
                      hintText: 'External Name (for example Sudhakar)',
                    ),
                    const SizedBox(height: 16),
                    _ActionButton(
                      title: 'Register From Camera',
                      filled: true,
                      enabled: canUseSdk,
                      onPressed: _registerFromCamera,
                    ),
                    const SizedBox(height: 12),
                    _ActionButton(
                      title: 'Register From Gallery',
                      filled: false,
                      enabled: canUseSdk,
                      onPressed: _registerFromGallery,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              _SectionCard(
                title: 'Capture Actions',
                subtitle:
                    'Preview through Flutter, then stream frames into the native FaceTagr engine for liveness and match decisions.',
                child: Column(
                  children: [
                    _ActionButton(
                      title: 'Analyze Face',
                      filled: false,
                      enabled: canUseSdk,
                      onPressed: _openLiveAnalyze,
                    ),
                    const SizedBox(height: 12),
                    _ActionButton(
                      title: 'Delete Face',
                      filled: false,
                      enabled: canUseSdk,
                      onPressed: _deleteFace,
                    ),
                    const SizedBox(height: 12),
                    _ActionButton(
                      title: 'Shutdown',
                      filled: false,
                      enabled: !_busy,
                      onPressed: _shutdown,
                    ),
                    const SizedBox(height: 12),
                    _ActionButton(
                      title: 'Reinitialize',
                      filled: false,
                      enabled: !_busy,
                      onPressed: _initializeSdk,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 18),
              _SectionCard(
                title: 'Output',
                subtitle:
                    'Hardcoded Dart config is in this file and sent to the native bridge at startup.',
                child: _OutputPanel(
                  message: _statusText,
                  busy: _busy || _initializing,
                  success: _sdkReady,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ModelEntry {
  const _ModelEntry({required this.fileName, required this.url});

  final String fileName;
  final String url;
}

class _ProvisionedModels {
  const _ProvisionedModels({
    required this.deviceToken,
    required this.modelCount,
  });

  final String deviceToken;
  final int modelCount;
}

class LiveAnalyzePage extends StatefulWidget {
  const LiveAnalyzePage({super.key, required this.camera});

  final CameraDescription camera;

  @override
  State<LiveAnalyzePage> createState() => _LiveAnalyzePageState();
}

class _LiveAnalyzePageState extends State<LiveAnalyzePage>
    with WidgetsBindingObserver {
  static const Duration _analysisInterval = Duration(milliseconds: 650);

  CameraController? _controller;
  String _statusText = 'Starting camera preview...';
  bool _streaming = false;
  bool _analysisPaused = false;
  bool _analysisInFlight = false;
  DateTime _lastAnalysisAt = DateTime.fromMillisecondsSinceEpoch(0);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_startCamera());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    unawaited(_controller?.dispose());
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized) {
      return;
    }
    if (state == AppLifecycleState.inactive) {
      unawaited(controller.dispose());
      _controller = null;
    } else if (state == AppLifecycleState.resumed) {
      unawaited(_startCamera());
    }
  }

  Future<void> _startCamera() async {
    final controller = CameraController(
      widget.camera,
      ResolutionPreset.medium,
      enableAudio: false,
      imageFormatGroup: Platform.isIOS
          ? ImageFormatGroup.bgra8888
          : ImageFormatGroup.yuv420,
    );
    await controller.initialize();
    await controller.startImageStream(_handleCameraImage);
    if (!mounted) {
      await controller.dispose();
      return;
    }
    setState(() {
      _controller = controller;
      _streaming = true;
      _statusText = 'Scanning live frames...';
    });
  }

  Future<void> _handleCameraImage(CameraImage image) async {
    if (_analysisPaused || _analysisInFlight) {
      return;
    }
    final now = DateTime.now();
    if (now.difference(_lastAnalysisAt) < _analysisInterval) {
      return;
    }
    _lastAnalysisAt = now;
    _analysisInFlight = true;

    try {
      final result = await _channel.invokeMapMethod<String, Object?>(
        'analyzeFrame',
        <String, Object?>{
          'width': image.width,
          'height': image.height,
          'format': image.format.group.name,
          'sensorOrientation': widget.camera.sensorOrientation,
          'lensDirection': widget.camera.lensDirection.name,
          'planes': image.planes
              .map(
                (plane) => <String, Object?>{
                  'bytes': plane.bytes,
                  'bytesPerRow': plane.bytesPerRow,
                  'bytesPerPixel': plane.bytesPerPixel,
                  'height': plane.height,
                  'width': plane.width,
                },
              )
              .toList(),
        },
      );
      if (!mounted || result == null) {
        return;
      }
      final statusText =
          (result['statusText'] as String?) ?? 'Waiting for frames...';
      final shouldPause = (result['shouldPause'] as bool?) ?? false;
      final popupTitle = result['popupTitle'] as String?;
      final popupMessage = result['popupMessage'] as String?;
      setState(() {
        _statusText = statusText;
      });
      if (shouldPause && popupTitle != null && popupMessage != null) {
        _analysisPaused = true;
        await showDialog<void>(
          context: context,
          barrierDismissible: false,
          builder: (context) => AlertDialog(
            title: Text(popupTitle),
            content: Text(popupMessage),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('Continue'),
              ),
            ],
          ),
        );
        _analysisPaused = false;
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() {
          _statusText = error.message ?? error.code;
        });
      }
    } finally {
      _analysisInFlight = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: controller != null && controller.value.isInitialized
                  ? CameraPreview(controller)
                  : const Center(child: CircularProgressIndicator()),
            ),
            Positioned(
              top: 16,
              left: 16,
              right: 16,
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.62),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: Colors.white24),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Expanded(
                          child: Text(
                            'Live Analyze',
                            style: TextStyle(
                              color: Colors.white,
                              fontSize: 20,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          color: Colors.white,
                          icon: const Icon(Icons.close),
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      _statusText,
                      style: const TextStyle(
                        color: Colors.white70,
                        height: 1.4,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        _StatusChip(
                          label: _streaming ? 'Streaming' : 'Stopped',
                          active: _streaming,
                        ),
                        const SizedBox(width: 8),
                        _StatusChip(
                          label: _analysisPaused ? 'Popup Active' : 'Scanning',
                          active: !_analysisPaused,
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class FaceCapturePage extends StatefulWidget {
  const FaceCapturePage({super.key, required this.camera});

  final CameraDescription camera;

  @override
  State<FaceCapturePage> createState() => _FaceCapturePageState();
}

class _FaceCapturePageState extends State<FaceCapturePage> {
  CameraController? _controller;
  bool _capturing = false;

  @override
  void initState() {
    super.initState();
    unawaited(_initialize());
  }

  @override
  void dispose() {
    unawaited(_controller?.dispose());
    super.dispose();
  }

  Future<void> _initialize() async {
    final controller = CameraController(
      widget.camera,
      ResolutionPreset.high,
      enableAudio: false,
    );
    await controller.initialize();
    if (!mounted) {
      await controller.dispose();
      return;
    }
    setState(() {
      _controller = controller;
    });
  }

  Future<void> _capture() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || _capturing) {
      return;
    }
    setState(() {
      _capturing = true;
    });
    try {
      final file = await controller.takePicture();
      if (!mounted) {
        return;
      }
      Navigator.of(context).pop(await file.readAsBytes());
    } finally {
      if (mounted) {
        setState(() {
          _capturing = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final controller = _controller;
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Stack(
          children: [
            Positioned.fill(
              child: controller != null && controller.value.isInitialized
                  ? CameraPreview(controller)
                  : const Center(child: CircularProgressIndicator()),
            ),
            Positioned(
              top: 18,
              left: 18,
              child: IconButton(
                onPressed: () => Navigator.of(context).pop(),
                color: Colors.white,
                icon: const Icon(Icons.arrow_back_ios_new),
              ),
            ),
            Positioned(
              bottom: 30,
              left: 0,
              right: 0,
              child: Center(
                child: FilledButton(
                  onPressed: _capturing ? null : _capture,
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(0xFFFF7E36),
                    foregroundColor: Colors.white,
                    minimumSize: const Size(210, 62),
                  ),
                  child: Text(_capturing ? 'Capturing...' : 'Capture Face'),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _HeroHeader extends StatelessWidget {
  const _HeroHeader({required this.initializing, required this.sdkReady});

  final bool initializing;
  final bool sdkReady;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(24),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [Color(0xFF1457A6), Color(0xFF061B3C)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(30),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.14),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              initializing
                  ? 'Warming up native SDK'
                  : 'Flutter camera + native face engine',
              style: const TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
          const SizedBox(height: 20),
          const Text(
            'FaceTagr Flutter Sample',
            style: TextStyle(
              color: Colors.white,
              fontSize: 30,
              fontWeight: FontWeight.w800,
              height: 1.1,
            ),
          ),
          const SizedBox(height: 12),
          Text(
            sdkReady
                ? 'Ready for registration and live matching'
                : 'Booting the packaged Android AAR and iOS XCFramework flows',
            style: const TextStyle(color: Colors.white70, height: 1.5),
          ),
        ],
      ),
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.title,
    required this.subtitle,
    required this.child,
  });

  final String title;
  final String subtitle;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(28),
        border: Border.all(color: const Color(0x14000000)),
        boxShadow: const [
          BoxShadow(
            color: Color(0x12000000),
            blurRadius: 18,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          Text(
            subtitle,
            style: const TextStyle(color: Color(0x8A000000), height: 1.45),
          ),
          const SizedBox(height: 18),
          child,
        ],
      ),
    );
  }
}

class _SampleTextField extends StatelessWidget {
  const _SampleTextField({
    required this.controller,
    required this.hintText,
    this.obscureText = false,
  });

  final TextEditingController controller;
  final String hintText;
  final bool obscureText;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      obscureText: obscureText,
      decoration: InputDecoration(
        hintText: hintText,
        filled: true,
        fillColor: const Color(0xFFF4F0E5),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: BorderSide.none,
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0x14000000)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(18),
          borderSide: const BorderSide(color: Color(0xFF1457A6), width: 1.4),
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.title,
    required this.filled,
    required this.enabled,
    required this.onPressed,
  });

  final String title;
  final bool filled;
  final bool enabled;
  final Future<void> Function() onPressed;

  @override
  Widget build(BuildContext context) {
    final child = SizedBox(
      width: double.infinity,
      height: 58,
      child: Center(
        child: Text(
          title,
          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
        ),
      ),
    );
    if (filled) {
      return FilledButton(
        onPressed: enabled ? onPressed : null,
        style: FilledButton.styleFrom(
          backgroundColor: const Color(0xFFFF7E36),
          foregroundColor: Colors.white,
          disabledBackgroundColor: const Color(0xFFDDC1AD),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(18),
          ),
        ),
        child: child,
      );
    }
    return OutlinedButton(
      onPressed: enabled ? onPressed : null,
      style: OutlinedButton.styleFrom(
        foregroundColor: const Color(0xFF112A45),
        side: const BorderSide(color: Color(0x22000000)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18)),
      ),
      child: child,
    );
  }
}

class _OutputPanel extends StatelessWidget {
  const _OutputPanel({
    required this.message,
    required this.busy,
    required this.success,
  });

  final String message;
  final bool busy;
  final bool success;

  @override
  Widget build(BuildContext context) {
    final accent = success ? const Color(0xFF1C8A5E) : const Color(0xFF1457A6);
    final background = success
        ? const Color(0xFFE6F7EE)
        : const Color(0xFFE8F0FB);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 14,
                height: 14,
                margin: const EdgeInsets.only(top: 4),
                decoration: BoxDecoration(
                  color: accent,
                  shape: BoxShape.circle,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(
                    color: accent,
                    fontWeight: FontWeight.w700,
                    height: 1.45,
                  ),
                ),
              ),
            ],
          ),
          if (busy) ...[
            const SizedBox(height: 14),
            const LinearProgressIndicator(minHeight: 5),
          ],
        ],
      ),
    );
  }
}

class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.label, required this.active});

  final String label;
  final bool active;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
      decoration: BoxDecoration(
        color: active ? const Color(0xFF1F8A60) : Colors.white12,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}
