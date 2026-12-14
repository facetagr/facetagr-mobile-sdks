package com.facetagr.samplejava;

import android.Manifest;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.net.Uri;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Matrix;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.text.InputType;
import android.view.View;
import android.widget.Button;
import android.widget.EditText;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.appcompat.app.AlertDialog;

import androidx.activity.result.ActivityResultLauncher;
import androidx.activity.result.contract.ActivityResultContracts;
import androidx.annotation.NonNull;
import androidx.appcompat.app.AppCompatActivity;
import androidx.core.content.ContextCompat;
import androidx.core.content.FileProvider;
import androidx.exifinterface.media.ExifInterface;

import com.facetagr.sdk.engine.DetectedFace;
import com.facetagr.sdk.engine.FaceBox;
import com.facetagr.sdk.engine.FaceTagrClient;
import com.facetagr.sdk.engine.InitResult;
import com.facetagr.sdk.engine.OperationResult;
import com.facetagr.sdk.engine.WarmUpStatus;

import java.io.File;
import java.io.InputStream;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

import kotlin.Unit;
import kotlin.jvm.functions.Function1;

public class MainActivity extends AppCompatActivity {
    private static final String TEMP_CAPTURE_FILE_NAME = "facetagr_capture.jpg";
    private static final String REGISTRATION_API_URL = "https://sdk.facetagr.com/facetyckapi/api/";
    // Older sample versions kept these values in plaintext under this name; they are migrated on start.
    private static final String LEGACY_REGISTRATION_PREFS = "facetagr_host_registration";
    private static final String SECURE_REGISTRATION_PREFS = "facetagr_host_registration_secure";
    private static final String API_URL_KEY = "api_url";
    private static final String DEVICE_TOKEN_KEY = "device_token";
    private static final String CLIENT_ID_KEY = "client_id";
    private static final String CLIENT_SECRET_KEY = "client_secret";
    private static final String ACCESS_CODE_KEY = "access_code";
    private static final String LICENSE_TOKEN = "REPLACE_WITH_ANDROID_LICENSE_TOKEN";

    private final ExecutorService worker = Executors.newSingleThreadExecutor();
    private final Handler mainHandler = new Handler(Looper.getMainLooper());
    private SecureStore secureStore;

    private TextView statusView;
    private View statusDot;
    private LinearLayout statusContainer;
    private View warmupProgressBar;
    private TextView configNoteView;
    private EditText externalIdInput;
    private EditText externalNameInput;
    private Button registerFaceButton;
    private Button registerGalleryButton;
    private Button analyzeFaceButton;
    private Button deleteFaceButton;
    private Button detectSampleButton;
    private Button registerDeviceButton;
    private PendingCameraAction pendingCameraAction = PendingCameraAction.ANALYZE;
    private Uri pendingCaptureUri;
    private ActivityResultLauncher<String> cameraPermissionLauncher;
    private ActivityResultLauncher<Intent> analyzeFaceLauncher;
    private ActivityResultLauncher<Uri> capturePhotoLauncher;
    private ActivityResultLauncher<String> pickGalleryImageLauncher;

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_main);
        secureStore = new SecureStore(this, SECURE_REGISTRATION_PREFS);

        analyzeFaceLauncher =
            registerForActivityResult(new ActivityResultContracts.StartActivityForResult(), result -> {
                if (result.getData() == null) {
                    return;
                }
                String message = result.getData().getStringExtra(CameraAnalyzeActivity.EXTRA_ANALYZE_RESULT);
                if (message != null && !message.isBlank()) {
                    setStatusState(StatusStyle.SUCCESS, message, false);
                }
            });
        capturePhotoLauncher =
            registerForActivityResult(new ActivityResultContracts.TakePicture(), captured -> {
                if (!captured) {
                    deleteCaptureFile();
                    setStatusState(StatusStyle.ERROR, getString(R.string.camera_capture_cancelled), false);
                    pendingCaptureUri = null;
                    return;
                }

                Bitmap bitmap = loadCapturedBitmap();
                deleteCaptureFile(); // The face photo is only needed in memory.
                if (bitmap == null) {
                    setStatusState(StatusStyle.ERROR, getString(R.string.camera_capture_load_failed), false);
                    pendingCaptureUri = null;
                    return;
                }

                String externalId = externalIdInput.getText().toString().trim();
                String externalName = externalNameInput.getText().toString().trim();
                setStatusState(StatusStyle.SUCCESS, registerFaceFromBitmap(externalId, externalName, bitmap), false);
                pendingCaptureUri = null;
            });
        pickGalleryImageLauncher =
            registerForActivityResult(new ActivityResultContracts.GetContent(), uri -> {
                if (uri == null) {
                    setStatusState(StatusStyle.ERROR, getString(R.string.gallery_selection_cancelled), false);
                    return;
                }

                Bitmap bitmap = loadBitmapFromUri(uri);
                if (bitmap == null) {
                    setStatusState(StatusStyle.ERROR, getString(R.string.gallery_image_load_failed), false);
                    return;
                }

                String externalId = externalIdInput.getText().toString().trim();
                String externalName = externalNameInput.getText().toString().trim();
                setStatusState(StatusStyle.SUCCESS, registerFaceFromBitmap(externalId, externalName, bitmap), false);
            });
        statusView = findViewById(R.id.statusView);
        statusDot = findViewById(R.id.statusDot);
        statusContainer = findViewById(R.id.statusContainer);
        warmupProgressBar = findViewById(R.id.warmupProgressBar);
        configNoteView = findViewById(R.id.configNoteView);
        externalIdInput = findViewById(R.id.externalIdInput);
        externalNameInput = findViewById(R.id.externalNameInput);
        registerFaceButton = findViewById(R.id.registerFaceButton);
        registerGalleryButton = findViewById(R.id.registerGalleryButton);
        analyzeFaceButton = findViewById(R.id.analyzeFaceButton);
        deleteFaceButton = findViewById(R.id.deleteFaceButton);
        detectSampleButton = findViewById(R.id.detectSampleButton);
        registerDeviceButton = findViewById(R.id.registerDeviceButton);
        cameraPermissionLauncher = registerForActivityResult(
            new ActivityResultContracts.RequestPermission(),
            granted -> {
                if (granted) {
                    if (pendingCameraAction == PendingCameraAction.ANALYZE) {
                        analyzeFaceLauncher.launch(new Intent(this, CameraAnalyzeActivity.class));
                    } else {
                        launchCameraInternal();
                    }
                } else {
                    setStatusState(StatusStyle.ERROR, getString(R.string.camera_permission_denied), false);
                }
            }
        );

        detectSampleButton.setEnabled(false);
        configNoteView.setText(getString(R.string.config_host_note));
        setStatusState(StatusStyle.INFO, getString(R.string.status_starting), true);

        registerFaceButton.setOnClickListener(view -> {
            if (validateRegistrationIdentity(getString(R.string.action_capture_face))) {
                launchRegisterCamera();
            }
        });
        registerGalleryButton.setOnClickListener(view -> {
            if (validateRegistrationIdentity(getString(R.string.action_select_gallery))) {
                pickGalleryImageLauncher.launch("image/*");
            }
        });
        analyzeFaceButton.setOnClickListener(view -> ensureCameraPermissionAndOpen());
        deleteFaceButton.setOnClickListener(view -> deleteFace());
        detectSampleButton.setOnClickListener(view -> detectFaces());
        registerDeviceButton.setOnClickListener(view -> showRegisterDeviceDialog());
        startSdk();
    }

    private void startSdk() {
        setBusyState(true);
        setStatusState(StatusStyle.INFO, getString(R.string.status_starting), true);
        worker.execute(() -> {
            try {
                secureStore.migrateLegacyPlaintext(
                    getApplicationContext(), LEGACY_REGISTRATION_PREFS,
                    DEVICE_TOKEN_KEY, CLIENT_ID_KEY, CLIENT_SECRET_KEY, ACCESS_CODE_KEY, API_URL_KEY
                );
                HostDeviceRegistration.Config config = loadRegistrationConfig();
                String storedToken = secureStore.getString(DEVICE_TOKEN_KEY);
                String deviceToken = storedToken == null ? "" : storedToken;
                InitResult result = initializeSdk(deviceToken);
                if (!result.isSuccess() && "6001".equals(result.getCode()) && config != null && !deviceToken.isBlank()) {
                    mainHandler.post(() -> setStatusState(
                        StatusStyle.INFO,
                        getString(R.string.status_refreshing_token),
                        true
                    ));
                    HostDeviceRegistration.Result refreshed = HostDeviceRegistration.refreshDeviceToken(
                        getApplicationContext(), config, deviceToken
                    );
                    secureStore.putString(DEVICE_TOKEN_KEY, refreshed.deviceToken);
                    result = initializeSdk(refreshed.deviceToken);
                }

                InitResult finalResult = result;
                mainHandler.post(() -> {
                    setBusyState(false);
                    detectSampleButton.setEnabled(finalResult.isSuccess());
                    setStatusState(
                        finalResult.isSuccess() ? StatusStyle.SUCCESS : StatusStyle.ERROR,
                        finalResult.isSuccess()
                            ? getString(R.string.status_sdk_ready)
                            : warmupFailureMessage(finalResult),
                        false
                    );
                });
            } catch (Exception exception) {
                showError(exception);
            }
        });
    }

    private InitResult initializeSdk(String deviceToken) {
        Function1<WarmUpStatus, Unit> callback = new Function1<WarmUpStatus, Unit>() {
            @Override
            public Unit invoke(WarmUpStatus status) {
                postWarmupStatus(status);
                return Unit.INSTANCE;
            }
        };
        if (deviceToken == null || deviceToken.trim().isEmpty()) {
            return FaceTagrClient.shared.startOffline(getApplicationContext(), LICENSE_TOKEN, callback);
        }
        return FaceTagrClient.shared.startOffline(
            getApplicationContext(), LICENSE_TOKEN, deviceToken, callback
        );
    }

    private String warmupFailureMessage(InitResult result) {
        if ("6001".equals(result.getCode())) {
            return getString(R.string.status_token_expired);
        }
        if ("4002".equals(result.getCode())) {
            return getString(R.string.status_token_invalid);
        }
        return getString(R.string.status_sdk_failed) + " " + result.getCode() + " " + result.getMessage();
    }

    private void showRegisterDeviceDialog() {
        HostDeviceRegistration.Config saved = loadRegistrationConfig();
        LinearLayout form = new LinearLayout(this);
        form.setOrientation(LinearLayout.VERTICAL);
        int padding = (int) (24 * getResources().getDisplayMetrics().density);
        form.setPadding(padding, 0, padding, 0);

        EditText apiUrlInput = registrationInput("API URL", REGISTRATION_API_URL, false);
        apiUrlInput.setText(saved == null ? REGISTRATION_API_URL : saved.apiUrl);
        EditText clientIdInput = registrationInput("Client API ID", "Client API ID", false);
        if (saved != null) clientIdInput.setText(saved.clientId);
        EditText clientSecretInput = registrationInput("Client API secret", "Client API secret", true);
        if (saved != null) clientSecretInput.setText(saved.clientApiSecret);
        EditText accessCodeInput = registrationInput("OTP / access code", "OTP / access code", false);
        if (saved != null) accessCodeInput.setText(saved.accessCode);
        form.addView(apiUrlInput);
        form.addView(clientIdInput);
        form.addView(clientSecretInput);
        form.addView(accessCodeInput);

        AlertDialog dialog = new AlertDialog.Builder(this)
            .setTitle(getString(R.string.register_device_title))
            .setMessage(getString(R.string.register_device_body))
            .setView(form)
            .setNegativeButton(android.R.string.cancel, null)
            .setPositiveButton(getString(R.string.register_device), null)
            .create();
        dialog.setOnShowListener(ignored -> dialog.getButton(AlertDialog.BUTTON_POSITIVE).setOnClickListener(view -> {
            HostDeviceRegistration.Config config = new HostDeviceRegistration.Config(
                apiUrlInput.getText().toString().trim(),
                clientIdInput.getText().toString().trim(),
                clientSecretInput.getText().toString().trim(),
                accessCodeInput.getText().toString().trim()
            );
            if (config.apiUrl.isEmpty() || config.clientId.isEmpty() ||
                config.clientApiSecret.isEmpty() || config.accessCode.isEmpty()) {
                setStatusState(StatusStyle.ERROR, getString(R.string.register_device_missing_config), false);
                return;
            }
            dialog.dismiss();
            registerDeviceFromHost(config);
        }));
        dialog.show();
    }

    private EditText registrationInput(String label, String hint, boolean password) {
        EditText input = new EditText(this);
        input.setHint(hint);
        input.setContentDescription(label);
        input.setSingleLine(true);
        input.setInputType(password
            ? InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_PASSWORD
            : InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_VARIATION_NORMAL);
        return input;
    }

    private void registerDeviceFromHost(HostDeviceRegistration.Config config) {
        setBusyState(true);
        setStatusState(StatusStyle.INFO, getString(R.string.status_registering_device), true);
        worker.execute(() -> {
            try {
                HostDeviceRegistration.Result registration = HostDeviceRegistration.register(
                    getApplicationContext(), config
                );
                HostDeviceRegistration.saveModels(getApplicationContext(), registration);
                HostDeviceRegistration.deleteRecursivelyForSample(registration.modelDirectory);
                secureStore.putString(DEVICE_TOKEN_KEY, registration.deviceToken);
                secureStore.putString(CLIENT_ID_KEY, config.clientId);
                secureStore.putString(CLIENT_SECRET_KEY, config.clientApiSecret);
                secureStore.putString(ACCESS_CODE_KEY, config.accessCode);
                secureStore.putString(API_URL_KEY, config.apiUrl);
                InitResult result = initializeSdk(registration.deviceToken);
                mainHandler.post(() -> {
                    setBusyState(false);
                    detectSampleButton.setEnabled(result.isSuccess());
                    setStatusState(
                        result.isSuccess() ? StatusStyle.SUCCESS : StatusStyle.ERROR,
                        result.isSuccess()
                            ? getString(R.string.status_sdk_ready)
                            : warmupFailureMessage(result),
                        false
                    );
                });
            } catch (Exception exception) {
                showError(exception);
            }
        });
    }

    private HostDeviceRegistration.Config loadRegistrationConfig() {
        String clientId = secureStore.getString(CLIENT_ID_KEY);
        String clientSecret = secureStore.getString(CLIENT_SECRET_KEY);
        String accessCode = secureStore.getString(ACCESS_CODE_KEY);
        String apiUrl = secureStore.getString(API_URL_KEY);
        if (clientId == null || clientSecret == null || accessCode == null
            || clientId.isBlank() || clientSecret.isBlank() || accessCode.isBlank()) return null;
        return new HostDeviceRegistration.Config(
            apiUrl == null ? REGISTRATION_API_URL : apiUrl,
            clientId,
            clientSecret,
            accessCode
        );
    }

    private void detectFaces() {
        setBusyState(true);
        setStatusState(StatusStyle.INFO, getString(R.string.status_detecting), true);
        worker.execute(() -> {
            try {
                Bitmap bitmap = BitmapFactory.decodeResource(getResources(), R.drawable.dummy);
                List<DetectedFace> faces = FaceTagrClient.shared.detectFaces(bitmap);
                mainHandler.post(() -> {
                    setBusyState(false);
                    setStatusState(StatusStyle.SUCCESS, formatFacesMessage(faces), false);
                    bitmap.recycle();
                });
            } catch (Exception exception) {
                showError(exception);
            }
        });
    }

    private void ensureCameraPermissionAndOpen() {
        pendingCameraAction = PendingCameraAction.ANALYZE;
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA)
            == PackageManager.PERMISSION_GRANTED) {
            analyzeFaceLauncher.launch(new Intent(this, CameraAnalyzeActivity.class));
            return;
        }
        cameraPermissionLauncher.launch(Manifest.permission.CAMERA);
    }

    private void launchRegisterCamera() {
        launchCamera(PendingCameraAction.REGISTER);
    }

    private void launchCamera(PendingCameraAction target) {
        pendingCameraAction = target;
        if (ContextCompat.checkSelfPermission(this, Manifest.permission.CAMERA)
            == PackageManager.PERMISSION_GRANTED) {
            launchCameraInternal();
        } else {
            cameraPermissionLauncher.launch(Manifest.permission.CAMERA);
        }
    }

    private void launchCameraInternal() {
        Uri photoUri = createCaptureUri();
        if (photoUri == null) {
            setStatusState(StatusStyle.ERROR, getString(R.string.camera_capture_prepare_failed), false);
            return;
        }
        pendingCaptureUri = photoUri;
        capturePhotoLauncher.launch(photoUri);
    }

    private File captureFile() {
        File directory = new File(getCacheDir(), "captures");
        directory.mkdirs();
        return new File(directory, TEMP_CAPTURE_FILE_NAME);
    }

    private void deleteCaptureFile() {
        captureFile().delete();
    }

    private Uri createCaptureUri() {
        File captureFile = captureFile();
        try {
            return FileProvider.getUriForFile(
                this,
                getPackageName() + ".fileprovider",
                captureFile
            );
        } catch (Exception ignored) {
            return null;
        }
    }

    private Bitmap loadCapturedBitmap() {
        Uri uri = pendingCaptureUri;
        if (uri == null) {
            return null;
        }
        return loadBitmapFromUri(uri);
    }

    private Bitmap loadBitmapFromUri(@NonNull Uri uri) {
        try {
            Bitmap decoded;
            try (InputStream input = getContentResolver().openInputStream(uri)) {
                decoded = input != null ? BitmapFactory.decodeStream(input) : null;
            }
            if (decoded == null) {
                return null;
            }
            int orientation;
            try (InputStream input = getContentResolver().openInputStream(uri)) {
                orientation = input != null
                    ? new ExifInterface(input).getAttributeInt(
                        ExifInterface.TAG_ORIENTATION,
                        ExifInterface.ORIENTATION_NORMAL
                    )
                    : ExifInterface.ORIENTATION_NORMAL;
            }
            Bitmap rotated = rotateForExifOrientation(decoded, orientation);
            return ensureArgb8888(rotated);
        } catch (Exception ignored) {
            return null;
        }
    }

    private String registerFaceFromBitmap(
        @NonNull String externalId,
        @NonNull String externalName,
        @NonNull Bitmap bitmap
    ) {
        try {
            OperationResult result = FaceTagrClient.shared.registerFace(externalId, externalName, bitmap);
            String resolvedExternalId = result.getExternalId() != null ? result.getExternalId() : externalId;
            String title;
            switch (result.getStatusCode()) {
                case 1101:
                    title = getString(R.string.registration_complete);
                    break;
                case 1102:
                    title = "Face already registered";
                    break;
                case 2117:
                    title = "Registration limit exceeded";
                    break;
                default:
                    title = getString(R.string.registration_failed);
                    break;
            }
            String message = title
                + "\nExternal ID: " + resolvedExternalId
                + "\nExternal Name: " + externalName
                + "\nResult: " + result.getStatusCode() + " " + result.getMessage();
            if (result.getStatusCode() == 1101 || result.getStatusCode() == 1102) {
                externalIdInput.getText().clear();
                externalNameInput.getText().clear();
            }
            return message;
        } finally {
            if (!bitmap.isRecycled()) {
                bitmap.recycle();
            }
        }
    }

    private boolean validateRegistrationIdentity(@NonNull String actionLabel) {
        String externalId = externalIdInput.getText().toString().trim();
        String externalName = externalNameInput.getText().toString().trim();
        if (externalId.isBlank()) {
            setStatusState(
                StatusStyle.ERROR,
                getString(R.string.identity_missing_id, actionLabel),
                false
            );
            return false;
        }
        if (externalName.isBlank()) {
            setStatusState(
                StatusStyle.ERROR,
                getString(R.string.identity_missing_name, actionLabel),
                false
            );
            return false;
        }
        return true;
    }

    private void deleteFace() {
        String externalId = externalIdInput.getText().toString().trim();
        if (externalId.isBlank()) {
            setStatusState(
                StatusStyle.ERROR,
                getString(R.string.identity_missing_id, getString(R.string.action_delete_face)),
                false
            );
            return;
        }

        setBusyState(true);
        setStatusState(StatusStyle.INFO, getString(R.string.status_deleting), true);
        worker.execute(() -> {
            try {
                OperationResult result = FaceTagrClient.shared.deleteRegisteredFace(externalId);
                String title;
                switch (result.getStatusCode()) {
                    case 1110:
                        title = getString(R.string.delete_complete);
                        break;
                    case 2111:
                        title = getString(R.string.delete_not_found);
                        break;
                    default:
                        title = getString(R.string.delete_failed);
                        break;
                }
                String resolvedExternalId = result.getExternalId() != null
                    ? result.getExternalId()
                    : externalId;
                String message = title
                    + "\nExternal ID: " + resolvedExternalId
                    + "\nResult: " + result.getStatusCode() + " " + result.getMessage();
                mainHandler.post(() -> {
                    setBusyState(false);
                    setStatusState(
                        result.getStatusCode() == 1110 ? StatusStyle.SUCCESS : StatusStyle.ERROR,
                        message,
                        false
                    );
                    if (result.getStatusCode() == 1110) {
                        externalIdInput.getText().clear();
                        externalNameInput.getText().clear();
                    }
                });
            } catch (Exception exception) {
                showError(exception);
            }
        });
    }

    private Bitmap rotateForExifOrientation(@NonNull Bitmap bitmap, int orientation) {
        Matrix matrix = new Matrix();
        if (orientation == ExifInterface.ORIENTATION_ROTATE_90) {
            matrix.postRotate(90f);
        } else if (orientation == ExifInterface.ORIENTATION_ROTATE_180) {
            matrix.postRotate(180f);
        } else if (orientation == ExifInterface.ORIENTATION_ROTATE_270) {
            matrix.postRotate(270f);
        } else if (orientation == ExifInterface.ORIENTATION_FLIP_HORIZONTAL) {
            matrix.preScale(-1f, 1f);
        } else if (orientation == ExifInterface.ORIENTATION_FLIP_VERTICAL) {
            matrix.preScale(1f, -1f);
        } else {
            return bitmap;
        }
        Bitmap rotated = Bitmap.createBitmap(bitmap, 0, 0, bitmap.getWidth(), bitmap.getHeight(), matrix, true);
        if (rotated != bitmap) {
            bitmap.recycle();
        }
        return rotated;
    }

    private Bitmap ensureArgb8888(@NonNull Bitmap bitmap) {
        if (bitmap.getConfig() == Bitmap.Config.ARGB_8888) {
            return bitmap;
        }
        Bitmap copy = bitmap.copy(Bitmap.Config.ARGB_8888, false);
        bitmap.recycle();
        return copy;
    }

    private void showError(@NonNull Exception exception) {
        mainHandler.post(() -> {
            setBusyState(false);
            setStatusState(StatusStyle.ERROR, "Error: " + exception.getMessage(), false);
        });
    }

    private void postWarmupStatus(@NonNull WarmUpStatus status) {
        mainHandler.post(() -> setStatusState(
            StatusStyle.INFO,
            status.getStage().name() + ": " + status.getMessage(),
            true
        ));
    }

    private void setStatusState(@NonNull StatusStyle style, @NonNull String message, boolean loading) {
        statusView.setText(message);
        warmupProgressBar.setVisibility(loading ? View.VISIBLE : View.GONE);
        if (style == StatusStyle.SUCCESS) {
            statusContainer.setBackgroundResource(R.drawable.bg_status_success);
            statusDot.setBackgroundTintList(getColorStateList(R.color.status_success));
            statusView.setTextColor(getColor(R.color.status_success));
        } else if (style == StatusStyle.ERROR) {
            statusContainer.setBackgroundResource(R.drawable.bg_status_error);
            statusDot.setBackgroundTintList(getColorStateList(R.color.status_error));
            statusView.setTextColor(getColor(R.color.status_error));
        } else {
            statusContainer.setBackgroundResource(R.drawable.bg_status_info);
            statusDot.setBackgroundTintList(getColorStateList(R.color.brand_primary));
            statusView.setTextColor(getColor(R.color.brand_primary_dark));
        }
    }

    private void setBusyState(boolean busy) {
        registerDeviceButton.setEnabled(!busy);
        registerFaceButton.setEnabled(!busy);
        registerGalleryButton.setEnabled(!busy);
        analyzeFaceButton.setEnabled(!busy);
        detectSampleButton.setEnabled(!busy && detectSampleButton.isEnabled());
    }

    private String formatFacesMessage(@NonNull List<DetectedFace> faces) {
        if (faces.isEmpty()) {
            return "Detection complete: no faces found.";
        }

        DetectedFace firstFace = faces.get(0);
        FaceBox box = firstFace.getFaceBox();
        return "Detection complete: " + faces.size()
            + " face(s). First box = ["
            + box.getLeft() + ", "
            + box.getTop() + ", "
            + box.getRight() + ", "
            + box.getBottom() + "]";
    }

    @Override
    protected void onDestroy() {
        FaceTagrClient.shared.shutdown();
        worker.shutdownNow();
        super.onDestroy();
    }

    private enum StatusStyle {
        INFO,
        SUCCESS,
        ERROR
    }

    private enum PendingCameraAction {
        ANALYZE,
        REGISTER
    }

}
