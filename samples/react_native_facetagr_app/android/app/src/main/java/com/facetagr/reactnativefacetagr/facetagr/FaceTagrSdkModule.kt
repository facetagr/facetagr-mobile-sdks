package com.facetagr.reactnativefacetagr.facetagr

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageDecoder
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import com.facebook.react.bridge.Arguments
import com.facebook.react.bridge.Promise
import com.facebook.react.bridge.ReactApplicationContext
import com.facebook.react.bridge.ReactContextBaseJavaModule
import com.facebook.react.bridge.ReactMethod
import com.facebook.react.bridge.ReadableMap
import com.facetagr.sdk.engine.DetectedFace
import com.facetagr.sdk.engine.FaceTagrClient
import com.facetagr.sdk.engine.InitResult
import com.facetagr.sdk.engine.MatchResult
import com.facetagr.sdk.engine.OperationResult
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileInputStream
import java.util.Locale
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

class FaceTagrSdkModule(
    private val reactContext: ReactApplicationContext
) : ReactContextBaseJavaModule(reactContext) {
    private val worker: ExecutorService = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val secureStore = SecureStore(reactContext, SECURE_PREFS_NAME).apply {
        migrateLegacyPlaintext(LEGACY_PREFS_NAME, TOKEN_KEY, API_URL_KEY, CLIENT_ID_KEY, CLIENT_SECRET_KEY, OTP_KEY)
    }

    override fun getName(): String = "FaceTagrSdkModule"

    @ReactMethod
    fun initialize(args: ReadableMap, promise: Promise) {
        val licenseToken = args.getString("licenseToken")
        if (licenseToken.isNullOrBlank()) {
            promise.reject("invalid_args", "License token is required")
            return
        }

        worker.execute {
            try {
                val initResult: InitResult = FaceTagrClient.shared.startOffline(
                    reactContext.applicationContext,
                    licenseToken,
                    args.getString("refreshToken")?.trim()?.takeIf { it.isNotEmpty() }
                ) { status ->
                    android.util.Log.d("FaceTagrRN", "${status.stage}: ${status.message}")
                }
                val payload = Arguments.createMap().apply {
                    putBoolean("success", initResult.isSuccess)
                    putString(
                        "message",
                        if (initResult.isSuccess) {
                            "SDK ready. Setup is complete and ready for reuse."
                        } else {
                            "SDK init failed ${initResult.code} ${initResult.message}"
                        }
                    )
                }
                resolve(promise, payload)
            } catch (error: Exception) {
                reject(promise, "initialize_failed", error)
            }
        }
    }

    @ReactMethod
    fun getStoredDeviceToken(promise: Promise) {
        resolve(promise, secureStore.getString(TOKEN_KEY))
    }

    @ReactMethod
    fun storeDeviceToken(token: String?, promise: Promise) {
        val value = token?.trim().orEmpty()
        if (value.isBlank()) {
            promise.reject("invalid_args", "DeviceToken is required")
            return
        }
        secureStore.putString(TOKEN_KEY, value)
        resolve(promise, true)
    }

    /**
     * Returns the saved API URL and client ID. The client secret and OTP never
     * cross the bridge: `hasSavedCredentials` says whether native code holds them,
     * and registerDevice / refreshDeviceToken use them when JS passes them blank.
     */
    @ReactMethod
    fun getRegistrationConfig(promise: Promise) {
        resolve(promise, Arguments.createMap().apply {
            secureStore.getString(API_URL_KEY)?.let { putString("apiUrl", it) }
            secureStore.getString(CLIENT_ID_KEY)?.let { putString("clientId", it) }
            putBoolean(
                "hasSavedCredentials",
                !secureStore.getString(CLIENT_SECRET_KEY).isNullOrBlank() && !secureStore.getString(OTP_KEY).isNullOrBlank()
            )
        })
    }

    @ReactMethod
    fun storeRegistrationConfig(args: ReadableMap, promise: Promise) {
        val config = registrationConfig(args)
        if (config == null) {
            promise.reject("invalid_args", "Registration configuration is incomplete")
            return
        }
        try {
            HostDeviceRegistration.requireAllowedApiUrl(config.apiUrl)
        } catch (error: IllegalArgumentException) {
            promise.reject("invalid_args", error.message)
            return
        }
        secureStore.putString(API_URL_KEY, config.apiUrl)
        secureStore.putString(CLIENT_ID_KEY, config.clientId)
        secureStore.putString(CLIENT_SECRET_KEY, config.clientSecret)
        secureStore.putString(OTP_KEY, config.otp)
        resolve(promise, true)
    }

    @ReactMethod
    fun registerDevice(args: ReadableMap, promise: Promise) {
        val config = registrationConfig(args)
        if (config == null) {
            promise.reject("invalid_args", "Registration configuration is incomplete")
            return
        }
        worker.execute {
            try {
                val result = HostDeviceRegistration.register(reactContext.applicationContext, config)
                resolve(promise, Arguments.createMap().apply {
                    putString("deviceToken", result.deviceToken)
                    putInt("modelCount", result.modelCount)
                })
            } catch (error: Exception) {
                reject(promise, "device_registration_failed", error)
            }
        }
    }

    @ReactMethod
    fun refreshDeviceToken(args: ReadableMap, promise: Promise) {
        val config = registrationConfig(args)
        val currentToken = args.getString("deviceToken")?.trim().orEmpty()
        if (config == null || currentToken.isBlank()) {
            promise.reject("invalid_args", "Registration configuration and DeviceToken are required")
            return
        }
        worker.execute {
            try {
                val token = HostDeviceRegistration.refresh(reactContext.applicationContext, config, currentToken)
                resolve(promise, Arguments.createMap().apply { putString("deviceToken", token) })
            } catch (error: Exception) {
                reject(promise, "device_token_refresh_failed", error)
            }
        }
    }

    @ReactMethod
    fun registerFace(args: ReadableMap, promise: Promise) {
        val imageUri = args.getString("imageUri")
        val externalId = args.getString("externalId").orEmpty().trim()
        val externalName = args.getString("externalName").orEmpty().trim()
        if (imageUri.isNullOrBlank() || externalId.isBlank() || externalName.isBlank()) {
            promise.reject("invalid_args", "Image URI, external ID, and external name are required")
            return
        }

        worker.execute {
            var bitmap: Bitmap? = null
            try {
                bitmap = decodeBitmap(imageUri)
                if (bitmap == null) {
                    val payload = Arguments.createMap().apply {
                        putString("message", "Unable to decode selected image")
                        putBoolean("clearIdentity", false)
                    }
                    resolve(promise, payload)
                    return@execute
                }
                bitmap = ensureArgb8888(bitmap)
                val operation = FaceTagrClient.shared.registerFace(externalId, externalName, bitmap)
                val title = when (operation.statusCode) {
                    1101 -> "Registration complete"
                    1102 -> "Face already registered"
                    2117 -> "Registration limit exceeded"
                    else -> "Registration failed"
                }
                val resolvedExternalId = operation.externalId ?: externalId
                val payload = Arguments.createMap().apply {
                    putString(
                        "message",
                        buildString {
                            append(title)
                            append("\nExternal ID: ").append(resolvedExternalId)
                            append("\nExternal Name: ").append(externalName)
                            append("\nResult: ").append(operation.statusCode).append(" ").append(operation.message)
                        }
                    )
                    putBoolean("clearIdentity", operation.statusCode == 1101 || operation.statusCode == 1102)
                }
                resolve(promise, payload)
            } catch (error: Exception) {
                reject(promise, "register_failed", error)
            } finally {
                bitmap?.takeIf { !it.isRecycled }?.recycle()
            }
        }
    }

    @ReactMethod
    fun deleteFace(externalId: String?, promise: Promise) {
        val value = externalId.orEmpty().trim()
        if (value.isBlank()) {
            promise.reject("invalid_args", "External ID is required")
            return
        }

        worker.execute {
            try {
                val operation: OperationResult = FaceTagrClient.shared.deleteRegisteredFace(value)
                val title = when (operation.statusCode) {
                    1110 -> "Delete complete"
                    2111 -> "Face record not found"
                    else -> "Delete failed"
                }
                val payload = Arguments.createMap().apply {
                    putString(
                        "message",
                        buildString {
                            append(title)
                            append("\nExternal ID: ").append(operation.externalId ?: value)
                            append("\nResult: ").append(operation.statusCode).append(" ").append(operation.message)
                        }
                    )
                    putBoolean("clearIdentity", operation.statusCode == 1110)
                }
                resolve(promise, payload)
            } catch (error: Exception) {
                reject(promise, "delete_failed", error)
            }
        }
    }

    @ReactMethod
    fun updateEnrollmentLimit(signedUpdate: String?, promise: Promise) {
        val value = signedUpdate.orEmpty().trim()
        if (value.isBlank()) {
            promise.reject("invalid_args", "Signed enrollment limit update is required")
            return
        }
        worker.execute {
            try {
                val operation = FaceTagrClient.shared.updateEnrollmentLimit(value)
                val payload = Arguments.createMap().apply {
                    putBoolean("success", operation.success)
                    putInt("statusCode", operation.statusCode)
                    putString("message", operation.message)
                }
                resolve(promise, payload)
            } catch (error: Exception) {
                reject(promise, "limit_update_failed", error)
            }
        }
    }

    @ReactMethod
    fun updateSettings(args: ReadableMap, promise: Promise) {
        worker.execute {
            try {
                val operation = FaceTagrClient.shared.updateSettings(
                    if (args.hasKey("detectionThreshold")) args.getDouble("detectionThreshold").toFloat() else null,
                    if (args.hasKey("minFaceSize")) args.getInt("minFaceSize") else null,
                    if (args.hasKey("matchThreshold")) args.getDouble("matchThreshold").toFloat() else null,
                    if (args.hasKey("livenessThreshold")) args.getDouble("livenessThreshold") else null
                )
                val payload = Arguments.createMap().apply { putBoolean("success", operation.success); putInt("statusCode", operation.statusCode); putString("message", operation.message) }
                resolve(promise, payload)
            } catch (error: Exception) { reject(promise, "settings_update_failed", error) }
        }
    }

    @ReactMethod
    fun registerFaceAndExportTemplate(args: ReadableMap, promise: Promise) {
        val imageUri = args.getString("imageUri")
        val externalId = args.getString("externalId").orEmpty().trim()
        val externalName = args.getString("externalName").orEmpty().trim()
        if (imageUri.isNullOrBlank() || externalId.isBlank() || externalName.isBlank()) { promise.reject("invalid_args", "Image URI and identity values are required"); return }
        worker.execute {
            var bitmap: Bitmap? = null
            try {
                bitmap = decodeBitmap(imageUri)?.let(::ensureArgb8888)
                if (bitmap == null) { resolve(promise, Arguments.createMap().apply { putBoolean("success", false); putString("message", "Unable to decode image") }); return@execute }
                val export = FaceTagrClient.shared.registerFaceAndExportTemplate(externalId, externalName, bitmap)
                resolve(promise, Arguments.createMap().apply { putBoolean("success", export.success); putInt("statusCode", export.statusCode); putString("message", export.message); putString("externalId", export.externalId); putString("encryptedTemplate", export.encryptedTemplate) })
            } catch (error: Exception) { reject(promise, "template_export_failed", error) }
            finally { bitmap?.takeIf { !it.isRecycled }?.recycle() }
        }
    }

    @ReactMethod
    fun restoreFaceTemplate(encryptedTemplate: String?, promise: Promise) {
        val value = encryptedTemplate.orEmpty().trim()
        if (value.isBlank()) { promise.reject("invalid_args", "Encrypted template is required"); return }
        worker.execute {
            try {
                val operation = FaceTagrClient.shared.restoreFaceTemplate(value)
                val payload = Arguments.createMap().apply { putBoolean("success", operation.success); putInt("statusCode", operation.statusCode); putString("message", operation.message) }
                resolve(promise, payload)
            } catch (error: Exception) { reject(promise, "template_restore_failed", error) }
        }
    }

    @ReactMethod
    fun saveModelFiles(sourceDirectoryPath: String?, promise: Promise) {
        val path = sourceDirectoryPath?.trim().orEmpty()
        if (path.isBlank()) {
            promise.reject("invalid_args", "Source directory path is required")
            return
        }
        worker.execute {
            try {
                val saved = FaceTagrClient.shared.saveModelFiles(reactContext, File(path))
                resolve(promise, Arguments.createMap().apply {
                    putBoolean("success", saved.isSuccess)
                    putInt("statusCode", saved.code.toIntOrNull() ?: 5001)
                    putString("message", saved.message)
                    putString("modelRootPath", saved.modelRootPath)
                })
            } catch (error: Exception) {
                reject(promise, "model_save_failed", error)
            }
        }
    }

    @ReactMethod
    fun shutdown(promise: Promise) {
        worker.execute {
            try {
                FaceTagrClient.shared.shutdown()
                resolve(promise, null)
            } catch (error: Exception) {
                reject(promise, "shutdown_failed", error)
            }
        }
    }

    @ReactMethod
    fun analyzeImage(args: ReadableMap, promise: Promise) {
        val imageUri = args.getString("imageUri")
        if (imageUri.isNullOrBlank()) {
            promise.reject("invalid_args", "Image URI is required")
            return
        }

        worker.execute {
            var bitmap: Bitmap? = null
            try {
                bitmap = decodeBitmap(imageUri)
                if (bitmap == null) {
                    val payload = Arguments.createMap().apply {
                        putString("statusText", "Unable to decode live frame")
                        putBoolean("shouldPause", false)
                    }
                    resolve(promise, payload)
                    return@execute
                }
                bitmap = ensureArgb8888(bitmap)
                val faces = FaceTagrClient.shared.detectFaces(bitmap)
                val statusText = buildAnalysisSummary(faces)
                val popupTitle = when {
                    statusText.contains("Match: matched", ignoreCase = true) -> "Face Match Found"
                    statusText.contains("Match: not matched", ignoreCase = true) -> "Face Not Matched"
                    else -> null
                }
                val payload = Arguments.createMap().apply {
                    putString("statusText", statusText)
                    if (popupTitle != null) {
                        putString("popupTitle", popupTitle)
                        putString("popupMessage", statusText)
                    } else {
                        putNull("popupTitle")
                        putNull("popupMessage")
                    }
                    putBoolean("shouldPause", popupTitle != null)
                }
                resolve(promise, payload)
            } catch (error: Exception) {
                reject(promise, "analyze_failed", error)
            } finally {
                bitmap?.takeIf { !it.isRecycled }?.recycle()
            }
        }
    }

    private fun decodeBitmap(rawUri: String): Bitmap? {
        val uri = normalizeUri(rawUri)
        return when (uri.scheme) {
            "content", "file" -> {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) {
                    ImageDecoder.createSource(reactContext.contentResolver, uri).let { source ->
                        ImageDecoder.decodeBitmap(source)
                    }
                } else {
                    reactContext.contentResolver.openInputStream(uri)?.use { stream ->
                        BitmapFactory.decodeStream(stream)
                    }
                }
            }
            null -> FileInputStream(File(rawUri)).use { stream -> BitmapFactory.decodeStream(stream) }
            else -> null
        }
    }

    private fun registrationConfig(args: ReadableMap): HostDeviceRegistration.Config? {
        val apiUrl = args.getString("apiUrl")?.trim().orEmpty()
        val clientId = args.getString("clientId")?.trim().orEmpty()
        // Blank secret / OTP from JS means "use the values saved natively".
        val clientSecret = args.getString("clientSecret")?.trim().orEmpty()
            .ifBlank { secureStore.getString(CLIENT_SECRET_KEY).orEmpty() }
        val otp = args.getString("otp")?.trim().orEmpty()
            .ifBlank { secureStore.getString(OTP_KEY).orEmpty() }
        if (apiUrl.isBlank() || clientId.isBlank() || clientSecret.isBlank() || otp.isBlank()) return null
        return HostDeviceRegistration.Config(apiUrl, clientId, clientSecret, otp)
    }

    private fun normalizeUri(rawUri: String): Uri {
        return if (rawUri.startsWith("content://") || rawUri.startsWith("file://")) {
            Uri.parse(rawUri)
        } else {
            Uri.fromFile(File(rawUri))
        }
    }

    private fun ensureArgb8888(bitmap: Bitmap): Bitmap {
        if (bitmap.config == Bitmap.Config.ARGB_8888) {
            return bitmap
        }
        val converted = bitmap.copy(Bitmap.Config.ARGB_8888, false)
        bitmap.recycle()
        return converted
    }

    private fun buildAnalysisSummary(faces: List<DetectedFace>): String {
        if (faces.isEmpty()) {
            return "No face detected"
        }
        val lines = mutableListOf("Faces detected: ${faces.size}")
        faces.forEachIndexed { index, face ->
            lines += ""
            lines += "Face ${index + 1}"
            lines += "Liveness: ${describeLiveness(face)}"
            lines += "Match: ${describeMatch(face.match)}"
            lines += "Box: ${face.faceBox.left},${face.faceBox.top},${face.faceBox.right},${face.faceBox.bottom}"
        }
        return lines.joinToString("\n")
    }

    private fun describeLiveness(face: DetectedFace): String {
        return when (face.liveness.statusCode) {
            1001 -> "passed (1001)"
            1000 -> "waiting for more frames"
            1002 -> "failed (1002)"
            else -> if (face.liveness.passed) {
                "passed (${face.liveness.statusCode})"
            } else {
                "unknown (${face.liveness.statusCode})"
            }
        }
    }

    private fun describeMatch(match: MatchResult): String {
        return if (match.matched) {
            val identity = listOf(match.externalId, match.externalName)
                .mapNotNull { it?.trim()?.takeIf(String::isNotEmpty) }
                .joinToString(" / ")
            if (identity.isBlank()) "matched" else "matched: $identity"
        } else if (match.statusCode == 2002) {
            "not matched"
        } else {
            "no registered face to compare"
        }
    }

    private fun resolve(promise: Promise, value: Any?) {
        mainHandler.post { promise.resolve(value) }
    }

    private fun reject(promise: Promise, code: String, error: Exception) {
        mainHandler.post { promise.reject(code, error.message, error) }
    }

    private companion object {
        // Older sample versions kept values in plaintext under this name; migrated on first use.
        const val LEGACY_PREFS_NAME = "facetagr_react_native_host"
        const val SECURE_PREFS_NAME = "facetagr_react_native_host_secure"
        const val TOKEN_KEY = "device_token"
        const val API_URL_KEY = "api_url"
        const val CLIENT_ID_KEY = "client_id"
        const val CLIENT_SECRET_KEY = "client_secret"
        const val OTP_KEY = "otp"
    }

}
