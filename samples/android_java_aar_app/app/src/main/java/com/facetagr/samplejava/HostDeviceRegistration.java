package com.facetagr.samplejava;

import android.content.Context;
import android.content.pm.PackageInfo;
import android.os.Build;
import android.provider.Settings;

import androidx.annotation.NonNull;

import com.facetagr.sdk.engine.FaceTagrClient;
import com.facetagr.sdk.engine.ModelSaveResult;
import com.facetagr.sdk.engine.OperationResult;

import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;

import java.io.BufferedInputStream;
import java.io.ByteArrayInputStream;
import java.io.ByteArrayOutputStream;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.io.InputStream;
import java.io.OutputStream;
import java.net.HttpURLConnection;
import java.net.URL;
import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.text.SimpleDateFormat;
import java.util.ArrayList;
import java.util.Date;
import java.util.List;
import java.util.Locale;
import java.util.TimeZone;
import java.util.concurrent.ThreadLocalRandom;

/**
 * Host-owned registration, token refresh, and model provisioning for the Java
 * sample. The SDK is only called after the host downloads the model files.
 */
final class HostDeviceRegistration {
    private static final int CONNECT_TIMEOUT_MS = 15_000;
    private static final int READ_TIMEOUT_MS = 30_000;

    /**
     * Hosts the registration API may be called on. Credentials (client ID, OTP and
     * the request hash) are only ever sent to these hosts over HTTPS. Add the host
     * FaceTagr gave you if it is different.
     */
    static final String[] ALLOWED_API_HOSTS = {"sdk.facetagr.com"};

    private HostDeviceRegistration() {
    }

    static final class Config {
        final String apiUrl;
        final String clientId;
        final String clientApiSecret;
        final String accessCode;

        Config(String apiUrl, String clientId, String clientApiSecret, String accessCode) {
            this.apiUrl = apiUrl;
            this.clientId = clientId;
            this.clientApiSecret = clientApiSecret;
            this.accessCode = accessCode;
        }
    }

    static final class Result {
        final String deviceToken;
        final File modelDirectory;
        final int modelFilesDownloaded;
        /** `file_token` and `data_token` from the registration response. Pass them to the SDK. */
        String fileToken = "";
        String dataToken = "";

        Result(String deviceToken, File modelDirectory, int modelFilesDownloaded) {
            this.deviceToken = deviceToken;
            this.modelDirectory = modelDirectory;
            this.modelFilesDownloaded = modelFilesDownloaded;
        }
    }

    static Result register(@NonNull Context context, @NonNull Config config) throws Exception {
        Response response = postJson(registrationEndpoint(config.apiUrl), buildPayload(context, config, null));
        JSONObject body = requireSuccess(response, "Device registration failed");
        JSONObject jsonData = parseJsonData(body);
        String deviceToken = parseDeviceToken(jsonData);
        List<ModelEntry> models = parseModelEntries(jsonData);
        if (models.isEmpty()) {
            throw new IllegalStateException("Registration response did not include model URLs");
        }
        File modelDirectory = downloadModels(context, models);
        Result result = new Result(deviceToken, modelDirectory, models.size());
        result.fileToken = jsonData.optString("file_token").trim();
        result.dataToken = jsonData.optString("data_token").trim();
        return result;
    }

    static Result refreshDeviceToken(
        @NonNull Context context,
        @NonNull Config config,
        @NonNull String currentDeviceToken
    ) throws Exception {
        if (currentDeviceToken.trim().isEmpty()) {
            throw new IllegalArgumentException("DeviceToken is required");
        }
        String endpoint = refreshEndpoint(config.apiUrl);
        Response response = postJson(endpoint, buildPayload(context, config, currentDeviceToken));
        JSONObject body = requireSuccess(response, "Device token refresh failed");
        return new Result(parseDeviceToken(parseJsonData(body)), null, 0);
    }

    static String saveModels(@NonNull Context context, @NonNull Result registration) throws Exception {
        ModelSaveResult result = FaceTagrClient.shared.saveModelFiles(
            context, registration.modelDirectory, registration.fileToken);
        if (!result.isSuccess()) {
            throw new IllegalStateException(result.getCode() + "|" + result.getMessage());
        }
        if (!registration.dataToken.isEmpty()) {
            OperationResult saved = FaceTagrClient.shared.saveDataToken(context, registration.dataToken);
            if (!saved.getSuccess()) {
                throw new IllegalStateException(saved.getStatusCode() + "|" + saved.getMessage());
            }
        }
        return result.getCode() + "|" + result.getMessage();
    }

    static void deleteRecursivelyForSample(File directory) {
        deleteRecursively(directory);
    }

    private static JSONObject requireSuccess(Response response, String fallbackMessage) throws Exception {
        JSONObject body = new JSONObject(response.body);
        String statusCode = body.optString("StatusCode");
        if (response.httpCode < 200 || response.httpCode > 299 || !"1001".equals(statusCode)) {
            String code = statusCode.isEmpty() ? Integer.toString(response.httpCode) : statusCode;
            String message = body.optString("StatusMessage", fallbackMessage);
            throw new IllegalStateException(code + "|" + message);
        }
        return body;
    }

    private static JSONObject parseJsonData(JSONObject response) throws JSONException {
        Object value = response.opt("JsonData");
        if (value instanceof JSONObject) {
            return (JSONObject) value;
        }
        if (value instanceof String && !((String) value).trim().isEmpty()) {
            return new JSONObject((String) value);
        }
        throw new IllegalStateException("Registration response did not include JsonData");
    }

    private static String parseDeviceToken(JSONObject jsonData) {
        String deviceToken = jsonData.optString("DeviceToken").trim();
        if (deviceToken.isEmpty()) {
            deviceToken = jsonData.optString("MetaData").trim();
        }
        if (deviceToken.isEmpty()) {
            throw new IllegalStateException("Registration response did not include DeviceToken");
        }
        return deviceToken;
    }

    private static List<ModelEntry> parseModelEntries(JSONObject jsonData) throws JSONException {
        Object value = jsonData.opt("ModelDetails");
        JSONArray array;
        if (value instanceof JSONArray) {
            array = (JSONArray) value;
        } else if (value instanceof String && !((String) value).trim().isEmpty()) {
            array = new JSONArray((String) value);
        } else {
            throw new IllegalStateException("Registration response did not include ModelDetails");
        }

        List<ModelEntry> entries = new ArrayList<>();
        for (int index = 0; index < array.length(); index++) {
            JSONObject item = array.optJSONObject(index);
            if (item == null) {
                throw new IllegalStateException("Invalid model URL entry at index " + index);
            }
            String fileName = item.optString("FileName").trim();
            String url = item.optString("PresignedURL").trim();
            if (fileName.isEmpty() || url.isEmpty()) {
                throw new IllegalStateException("Model URL entry is missing FileName or PresignedURL");
            }
            entries.add(new ModelEntry(fileName, url));
        }
        return entries;
    }

    private static File downloadModels(Context context, List<ModelEntry> entries) throws Exception {
        File root = new File(context.getCacheDir(), "facetagr_model_download");
        deleteRecursively(root);
        if (!root.mkdirs() && !root.isDirectory()) {
            throw new IOException("Unable to create model download directory");
        }
        String rootPath = root.getCanonicalPath() + File.separator;
        try {
            for (ModelEntry entry : entries) {
                File destination = new File(root, entry.fileName).getCanonicalFile();
                if (!destination.getPath().startsWith(rootPath)) {
                    throw new IOException("Invalid model file path");
                }
                File parent = destination.getParentFile();
                if (parent != null && !parent.mkdirs() && !parent.isDirectory()) {
                    throw new IOException("Unable to create model directory");
                }
                downloadFile(entry.url, destination);
            }
            return root;
        } catch (Exception exception) {
            deleteRecursively(root);
            throw exception;
        }
    }

    private static void downloadFile(String sourceUrl, File destination) throws Exception {
        URL url = new URL(sourceUrl);
        if (!"https".equalsIgnoreCase(url.getProtocol())) {
            throw new IOException("Model URL must use https://");
        }
        HttpURLConnection connection = (HttpURLConnection) url.openConnection();
        connection.setRequestMethod("GET");
        connection.setConnectTimeout(CONNECT_TIMEOUT_MS);
        connection.setReadTimeout(READ_TIMEOUT_MS);
        connection.setUseCaches(false);
        try {
            if (connection.getResponseCode() < 200 || connection.getResponseCode() > 299) {
                throw new IOException("Model download failed with HTTP " + connection.getResponseCode());
            }
            try (InputStream input = new BufferedInputStream(connection.getInputStream());
                 OutputStream output = new FileOutputStream(destination)) {
                byte[] buffer = new byte[8192];
                int count;
                while ((count = input.read(buffer)) != -1) {
                    output.write(buffer, 0, count);
                }
            }
        } finally {
            connection.disconnect();
        }
    }

    private static String buildPayload(Context context, Config config, String deviceToken) throws Exception {
        requireNonBlank(config.apiUrl, "Registration API URL");
        requireNonBlank(config.clientId, "Client API ID");
        requireNonBlank(config.clientApiSecret, "Client API secret");
        requireNonBlank(config.accessCode, "OTP / access code");

        String utcDateTime = new SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.US) {{
            setTimeZone(TimeZone.getTimeZone("UTC"));
        }}.format(new Date());
        String requestId = Integer.toString(ThreadLocalRandom.current().nextInt(100_000, 1_000_000));
        String hash = sha512Hex(config.clientId + utcDateTime + requestId + config.clientApiSecret);
        String deviceName = Build.BRAND == null || Build.BRAND.trim().isEmpty() ? "Android" : Build.BRAND.replace(' ', '_');
        PackageInfo packageInfo = context.getPackageManager().getPackageInfo(context.getPackageName(), 0);
        String appVersion = packageInfo.versionCode + "-" + packageInfo.versionName;
        JSONObject payload = new JSONObject();
        payload.put("ClientID", config.clientId);
        payload.put("DeviceUUID", Settings.Secure.getString(context.getContentResolver(), Settings.Secure.ANDROID_ID));
        payload.put("DeviceName", deviceName);
        payload.put("DeviceType", "Android");
        payload.put("DevicePublicKey", FaceTagrClient.shared.getDevicePublicKey());
        payload.put("DeviceModel", Build.MODEL.replace(' ', '_'));
        payload.put("Email", "");
        payload.put("Phone", "");
        payload.put("CameraName", deviceName + "_cam");
        payload.put("AccessCode", config.accessCode);
        payload.put("CameraLocation", deviceName + "_cam");
        payload.put("AppType", "1");
        payload.put("RequestID", requestId);
        payload.put("Hash", hash);
        payload.put("UTCDateTime", utcDateTime);
        payload.put("Appversion", appVersion);
        if (deviceToken != null && !deviceToken.trim().isEmpty()) {
            payload.put("DeviceToken", deviceToken);
        }
        return payload.toString();
    }

    private static Response postJson(String endpoint, String payload) throws Exception {
        HttpURLConnection connection = (HttpURLConnection) new URL(endpoint).openConnection();
        connection.setRequestMethod("POST");
        connection.setConnectTimeout(CONNECT_TIMEOUT_MS);
        connection.setReadTimeout(READ_TIMEOUT_MS);
        connection.setDoOutput(true);
        connection.setRequestProperty("Content-Type", "application/json; charset=utf-8");
        connection.setRequestProperty("Accept", "application/json");
        try {
            try (OutputStream output = connection.getOutputStream()) {
                output.write(payload.getBytes(StandardCharsets.UTF_8));
            }
            int statusCode = connection.getResponseCode();
            InputStream stream = statusCode >= 200 && statusCode <= 299
                ? connection.getInputStream()
                : connection.getErrorStream();
            if (stream == null) {
                stream = new ByteArrayInputStream(new byte[0]);
            }
            return new Response(statusCode, readAll(stream));
        } finally {
            connection.disconnect();
        }
    }

    /** Throws unless the URL is HTTPS and its host is in {@link #ALLOWED_API_HOSTS}. */
    static void requireAllowedApiUrl(String apiUrl) {
        URL url;
        try {
            url = new URL(apiUrl.trim());
        } catch (Exception exception) {
            throw new IllegalArgumentException("API URL is not a valid URL");
        }
        if (!"https".equalsIgnoreCase(url.getProtocol())) {
            throw new IllegalArgumentException("API URL must use https://");
        }
        String host = url.getHost().toLowerCase(Locale.US);
        for (String allowed : ALLOWED_API_HOSTS) {
            if (allowed.equals(host)) return;
        }
        throw new IllegalArgumentException("API host " + host + " is not in the allowed list");
    }

    private static String registrationEndpoint(String apiUrl) {
        requireAllowedApiUrl(apiUrl);
        String endpoint = apiUrl.trim().replaceAll("/+\\z", "");
        if (endpoint.toLowerCase(Locale.US).endsWith("/initializedeviceregistration")) {
            return endpoint;
        }
        return endpoint + "/initializedeviceregistration";
    }

    private static String refreshEndpoint(String apiUrl) {
        requireAllowedApiUrl(apiUrl);
        String endpoint = apiUrl.trim().replaceAll("/+\\z", "");
        String lower = endpoint.toLowerCase(Locale.US);
        if (lower.endsWith("/refreshdevicetoken")) {
            return endpoint;
        }
        if (lower.endsWith("/initializedeviceregistration")) {
            return endpoint.substring(0, endpoint.length() - "/initializedeviceregistration".length())
                + "/refreshdevicetoken";
        }
        return endpoint + "/refreshdevicetoken";
    }

    private static String readAll(InputStream stream) throws IOException {
        try (InputStream input = stream; ByteArrayOutputStream output = new ByteArrayOutputStream()) {
            byte[] buffer = new byte[8192];
            int count;
            while ((count = input.read(buffer)) != -1) {
                output.write(buffer, 0, count);
            }
            return output.toString(StandardCharsets.UTF_8.name());
        }
    }

    private static String sha512Hex(String value) throws Exception {
        byte[] digest = MessageDigest.getInstance("SHA-512")
            .digest(value.getBytes(StandardCharsets.UTF_8));
        StringBuilder result = new StringBuilder(digest.length * 2);
        for (byte item : digest) {
            result.append(String.format(Locale.US, "%02X", item & 0xff));
        }
        return result.toString();
    }

    private static void requireNonBlank(String value, String label) {
        if (value == null || value.trim().isEmpty()) {
            throw new IllegalArgumentException(label + " is required");
        }
    }

    private static void deleteRecursively(File file) {
        if (file == null || !file.exists()) return;
        File[] children = file.listFiles();
        if (children != null) {
            for (File child : children) deleteRecursively(child);
        }
        // This is a sample cache directory created by this class.
        //noinspection ResultOfMethodCallIgnored
        file.delete();
    }

    private static final class ModelEntry {
        final String fileName;
        final String url;

        ModelEntry(String fileName, String url) {
            this.fileName = fileName;
            this.url = url;
        }
    }

    private static final class Response {
        final int httpCode;
        final String body;

        Response(int httpCode, String body) {
            this.httpCode = httpCode;
            this.body = body;
        }
    }
}
