package com.facetagr.samplejava;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.ImageFormat;
import android.graphics.Matrix;
import android.graphics.Rect;
import android.graphics.YuvImage;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.widget.Button;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.appcompat.app.AppCompatActivity;
import androidx.camera.core.CameraSelector;
import androidx.camera.core.ImageAnalysis;
import androidx.camera.core.ImageProxy;
import androidx.camera.core.Preview;
import androidx.camera.lifecycle.ProcessCameraProvider;
import androidx.camera.view.PreviewView;

import com.facetagr.sdk.engine.DetectedFace;
import com.facetagr.sdk.engine.FaceTagrClient;
import com.facetagr.sdk.engine.MatchResult;
import com.google.android.material.dialog.MaterialAlertDialogBuilder;
import com.google.common.util.concurrent.ListenableFuture;

import java.io.ByteArrayOutputStream;
import java.util.List;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;

public class CameraAnalyzeActivity extends AppCompatActivity {
    public static final String EXTRA_ANALYZE_RESULT = "extra_analyze_result";
    private static final long ANALYZE_INTERVAL_MS = 500L;

    private PreviewView previewView;
    private TextView previewStatus;
    private ExecutorService cameraExecutor;
    private final Handler analyzeHandler = new Handler(Looper.getMainLooper());
    private volatile Bitmap latestFrameBitmap;
    private volatile boolean analyzingFrame = false;
    private boolean autoAnalyzeEnabled = false;
    private boolean popupVisible = false;

    private final Runnable analyzeRunnable = new Runnable() {
        @Override
        public void run() {
            if (!autoAnalyzeEnabled || popupVisible) {
                return;
            }
            analyzeLatestFrame();
            analyzeHandler.postDelayed(this, ANALYZE_INTERVAL_MS);
        }
    };

    @Override
    protected void onCreate(Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        setContentView(R.layout.activity_camera_analyze);

        previewView = findViewById(R.id.previewView);
        previewStatus = findViewById(R.id.previewStatus);
        Button closeButton = findViewById(R.id.closeButton);
        cameraExecutor = Executors.newSingleThreadExecutor();

        closeButton.setOnClickListener(view -> finish());
        startCameraPreview();
    }

    @Override
    protected void onResume() {
        super.onResume();
        startAutoAnalyze();
    }

    @Override
    protected void onPause() {
        stopAutoAnalyze();
        super.onPause();
    }

    @Override
    protected void onDestroy() {
        stopAutoAnalyze();
        if (latestFrameBitmap != null) {
            latestFrameBitmap.recycle();
            latestFrameBitmap = null;
        }
        cameraExecutor.shutdown();
        super.onDestroy();
    }

    private void startAutoAnalyze() {
        if (autoAnalyzeEnabled) {
            return;
        }
        autoAnalyzeEnabled = true;
        analyzeHandler.post(analyzeRunnable);
    }

    private void stopAutoAnalyze() {
        autoAnalyzeEnabled = false;
        analyzeHandler.removeCallbacks(analyzeRunnable);
    }

    private void startCameraPreview() {
        ListenableFuture<ProcessCameraProvider> providerFuture = ProcessCameraProvider.getInstance(this);
        providerFuture.addListener(() -> {
            try {
                ProcessCameraProvider provider = providerFuture.get();
                Preview preview = new Preview.Builder().build();
                preview.setSurfaceProvider(previewView.getSurfaceProvider());

                ImageAnalysis analysis = new ImageAnalysis.Builder()
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .build();
                analysis.setAnalyzer(cameraExecutor, this::cacheLatestFrame);

                provider.unbindAll();
                provider.bindToLifecycle(
                    this,
                    CameraSelector.DEFAULT_FRONT_CAMERA,
                    preview,
                    analysis
                );
                previewStatus.setText(getString(R.string.camera_analyze_body));
            } catch (Exception exception) {
                previewStatus.setText("Camera startup failed: " + exception.getMessage());
            }
        }, getMainExecutor());
    }

    private void cacheLatestFrame(@NonNull ImageProxy imageProxy) {
        try {
            Bitmap bitmap = toFrameBitmap(imageProxy);
            Bitmap rotated = rotate(bitmap, imageProxy.getImageInfo().getRotationDegrees());
            Bitmap argb = ensureArgb8888(rotated);
            Bitmap previous = latestFrameBitmap;
            latestFrameBitmap = argb;
            if (previous != null && !previous.isRecycled()) {
                previous.recycle();
            }
        } finally {
            imageProxy.close();
        }
    }

    private void analyzeLatestFrame() {
        if (analyzingFrame) {
            return;
        }
        Bitmap latest = latestFrameBitmap;
        if (latest == null) {
            previewStatus.setText(getString(R.string.camera_waiting_frame));
            return;
        }
        Bitmap frame = latest.copy(Bitmap.Config.ARGB_8888, false);
        analyzingFrame = true;
        previewStatus.setText(getString(R.string.camera_analyzing_frame));
        cameraExecutor.execute(() -> {
            String analysisResult;
            try {
                List<DetectedFace> faces = FaceTagrClient.shared.detectFaces(frame);
                analysisResult = buildAnalysisSummary(faces);
            } catch (Exception exception) {
                analysisResult = "Face analysis failed: " + (
                    exception.getMessage() != null
                        ? exception.getMessage()
                        : exception.getClass().getSimpleName()
                );
            }
            frame.recycle();
            final String result = analysisResult;
            runOnUiThread(() -> {
                analyzingFrame = false;
                previewStatus.setText(result);
                setResult(RESULT_OK, new android.content.Intent().putExtra(EXTRA_ANALYZE_RESULT, result));
                maybeShowResultPopup(result);
            });
        });
    }

    private void maybeShowResultPopup(@NonNull String result) {
        if (popupVisible) {
            return;
        }
        String title;
        if (result.toLowerCase().contains("match: matched:") || result.toLowerCase().contains("match: matched")) {
            title = getString(R.string.camera_popup_title_match);
        } else if (result.toLowerCase().contains("match: not matched")) {
            title = getString(R.string.camera_popup_title_not_match);
        } else {
            return;
        }

        popupVisible = true;
        stopAutoAnalyze();
        new MaterialAlertDialogBuilder(this)
            .setTitle(title)
            .setMessage(result)
            .setCancelable(false)
            .setPositiveButton(R.string.camera_popup_close, (dialog, which) -> dialog.dismiss())
            .setOnDismissListener(dialog -> {
                popupVisible = false;
                if (!isFinishing() && !isDestroyed()) {
                    startAutoAnalyze();
                }
            })
            .show();
    }

    private String buildAnalysisSummary(@NonNull List<DetectedFace> faces) {
        if (faces.isEmpty()) {
            return "No face detected";
        }
        StringBuilder builder = new StringBuilder();
        builder.append("Faces detected: ").append(faces.size());
        for (int i = 0; i < faces.size(); i++) {
            DetectedFace face = faces.get(i);
            builder.append("\n\nFace ").append(i + 1);
            builder.append("\nLiveness: ")
                .append(describeLiveness(face.getLiveness().getStatusCode(), face.getLivenessPassed()));
            builder.append("\nMatch: ").append(describeMatch(face.getMatch()));
            builder.append("\nBox: ")
                .append(face.getFaceBox().getLeft()).append(",")
                .append(face.getFaceBox().getTop()).append(",")
                .append(face.getFaceBox().getRight()).append(",")
                .append(face.getFaceBox().getBottom());
        }
        return builder.toString();
    }

    private String describeLiveness(int statusCode, boolean passed) {
        if (statusCode == 1001) {
            return "passed (1001)";
        }
        if (statusCode == 1000) {
            return "waiting for more frames (1000)";
        }
        if (statusCode == 1002) {
            return "failed (1002)";
        }
        return passed ? "passed (" + statusCode + ")" : "unknown (" + statusCode + ")";
    }

    private String describeMatch(@NonNull MatchResult match) {
        if (match.getMatched()) {
            StringBuilder identity = new StringBuilder();
            if (match.getExternalId() != null && !match.getExternalId().isBlank()) {
                identity.append(match.getExternalId());
            }
            if (match.getExternalName() != null && !match.getExternalName().isBlank()) {
                if (identity.length() > 0) {
                    identity.append(" / ");
                }
                identity.append(match.getExternalName());
            }
            return identity.length() == 0 ? "matched" : "matched: " + identity;
        }
        if (match.getStatusCode() == 2002) {
            return "not matched";
        }
        return "no registered face to compare";
    }

    private Bitmap rotate(@NonNull Bitmap bitmap, float degrees) {
        if (degrees == 0f) {
            return bitmap;
        }
        Matrix matrix = new Matrix();
        matrix.postRotate(degrees);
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

    private Bitmap toFrameBitmap(@NonNull ImageProxy imageProxy) {
        byte[] nv21 = yuv420888ToNv21(imageProxy);
        YuvImage yuvImage = new YuvImage(nv21, ImageFormat.NV21, imageProxy.getWidth(), imageProxy.getHeight(), null);
        ByteArrayOutputStream outputStream = new ByteArrayOutputStream();
        yuvImage.compressToJpeg(new Rect(0, 0, imageProxy.getWidth(), imageProxy.getHeight()), 90, outputStream);
        byte[] jpegBytes = outputStream.toByteArray();
        return BitmapFactory.decodeByteArray(jpegBytes, 0, jpegBytes.length);
    }

    private byte[] yuv420888ToNv21(@NonNull ImageProxy image) {
        java.nio.ByteBuffer yBuffer = image.getPlanes()[0].getBuffer();
        java.nio.ByteBuffer uBuffer = image.getPlanes()[1].getBuffer();
        java.nio.ByteBuffer vBuffer = image.getPlanes()[2].getBuffer();

        int ySize = yBuffer.remaining();
        int uSize = uBuffer.remaining();
        int vSize = vBuffer.remaining();

        byte[] nv21 = new byte[ySize + uSize + vSize];
        yBuffer.get(nv21, 0, ySize);

        int chromaRowStride = image.getPlanes()[1].getRowStride();
        int chromaPixelStride = image.getPlanes()[1].getPixelStride();
        int width = image.getWidth();
        int height = image.getHeight();
        int offset = ySize;

        byte[] uBytes = new byte[uSize];
        byte[] vBytes = new byte[vSize];
        uBuffer.get(uBytes);
        vBuffer.get(vBytes);

        for (int row = 0; row < height / 2; row++) {
            for (int col = 0; col < width / 2; col++) {
                int index = row * chromaRowStride + col * chromaPixelStride;
                nv21[offset++] = vBytes[index];
                nv21[offset++] = uBytes[index];
            }
        }
        return nv21;
    }
}
