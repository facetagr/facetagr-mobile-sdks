package com.facetagr.flutter_facetagr_app

import android.content.Context
import android.os.Build
import android.provider.Settings
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.graphics.Rect
import android.graphics.YuvImage
import com.facetagr.sdk.engine.DetectedFace
import com.facetagr.sdk.engine.FaceTagrClient
import com.facetagr.sdk.engine.InitResult
import com.facetagr.sdk.engine.MatchResult
import com.facetagr.sdk.engine.OperationResult
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.net.URL
import java.nio.charset.StandardCharsets
import java.security.MessageDigest
import java.util.Locale
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors

class FaceTagrFlutterChannelHandler(
    private val appContext: Context,
    private val channelName: String = "com.facetagr.sample/sdk"
) : MethodChannel.MethodCallHandler {
    private val worker: ExecutorService = Executors.newSingleThreadExecutor()
    private var channel: MethodChannel? = null
    private val secureStore = SecureStore(appContext, SECURE_PREFS).apply {
        migrateLegacyPlaintext(LEGACY_PREFS, TOKEN_KEY, API_URL_KEY, CLIENT_ID_KEY, CLIENT_SECRET_KEY, OTP_KEY)
    }

    fun register(binaryMessenger: BinaryMessenger) {
        channel = MethodChannel(binaryMessenger, channelName).also {
            it.setMethodCallHandler(this)
        }
    }

    fun shutdownWorker() {
        channel?.setMethodCallHandler(null)
        channel = null
        worker.shutdown()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "initialize" -> initializeSdk(call, result)
            "deviceInfo" -> deviceInfo(result)
            "getStoredDeviceToken" -> getStoredDeviceToken(result)
            "storeDeviceToken" -> storeDeviceToken(call, result)
            "getRegistrationConfig" -> getRegistrationConfig(result)
            "storeRegistrationConfig" -> storeRegistrationConfig(call, result)
            "signRegistrationRequest" -> signRegistrationRequest(call, result)
            "registerFace" -> registerFace(call, result)
            "deleteFace" -> deleteFace(call, result)
            "updateEnrollmentLimit" -> updateEnrollmentLimit(call, result)
            "updateSettings" -> updateSettings(call, result)
            "restoreFaceTemplate" -> restoreFaceTemplate(call, result)
            "registerFaceAndExportTemplate" -> registerFaceAndExportTemplate(call, result)
            "saveModelFiles" -> saveModelFiles(call, result)
            "getDevicePublicKey" -> getDevicePublicKey(result)
            "saveDataToken" -> saveDataToken(call, result)
            "shutdown" -> shutdown(result)
            "analyzeFrame" -> analyzeFrame(call, result)
            else -> result.notImplemented()
        }
    }

    private fun initializeSdk(call: MethodCall, result: MethodChannel.Result) {
        val licenseToken = call.argument<String>("licenseToken")
        if (licenseToken.isNullOrBlank()) {
            result.error("invalid_args", "License token is required", null)
            return
        }

        worker.execute {
            try {
                val refreshToken = call.argument<String>("refreshToken")?.trim()?.takeIf { it.isNotEmpty() }
                val initResult: InitResult = FaceTagrClient.shared.startOffline(
                    appContext,
                    licenseToken,
                    refreshToken
                ) { status ->
                    android.util.Log.d("FaceTagrFlutter", "${status.stage}: ${status.message}")
                }
                respond(
                    result,
                    mapOf(
                        "success" to initResult.isSuccess,
                        "message" to if (initResult.isSuccess) {
                            "SDK ready. Setup is complete and ready for reuse."
                        } else {
                            "SDK init failed ${initResult.code} ${initResult.message}"
                        }
                    )
                )
            } catch (error: Exception) {
                fail(result, "initialize_failed", error)
            }
        }
    }

    private fun deviceInfo(result: MethodChannel.Result) {
        val deviceUuid = Settings.Secure.getString(
            appContext.contentResolver,
            Settings.Secure.ANDROID_ID
        ).orEmpty()
        respond(result, mapOf(
            "deviceUuid" to deviceUuid,
            "deviceName" to Build.BRAND.orEmpty().ifBlank { "Android" }.replace(' ', '_'),
            "deviceModel" to Build.MODEL.orEmpty().ifBlank { "Android" }.replace(' ', '_'),
            "deviceType" to "Android",
            "appVersion" to appContext.packageManager.getPackageInfo(appContext.packageName, 0).versionName.orEmpty()
        ))
    }

    private fun getStoredDeviceToken(result: MethodChannel.Result) {
        respond(result, secureStore.getString(TOKEN_KEY))
    }

    private fun storeDeviceToken(call: MethodCall, result: MethodChannel.Result) {
        val token = call.argument<String>("deviceToken")?.trim()
        if (token.isNullOrBlank()) {
            result.error("invalid_args", "DeviceToken is required", null)
            return
        }
        secureStore.putString(TOKEN_KEY, token)
        respond(result, true)
    }

    /**
     * Returns the saved API URL and client ID. The client secret never crosses the
     * channel: `hasSavedCredentials` says whether native code holds it, and
     * signRegistrationRequest computes the request hash with it.
     */
    private fun getRegistrationConfig(result: MethodChannel.Result) {
        respond(result, mapOf(
            "apiUrl" to secureStore.getString(API_URL_KEY),
            "clientId" to secureStore.getString(CLIENT_ID_KEY),
            "hasSavedCredentials" to (
                !secureStore.getString(CLIENT_SECRET_KEY).isNullOrBlank() &&
                    !secureStore.getString(OTP_KEY).isNullOrBlank()
                )
        ))
    }

    /**
     * Computes the registration `Hash` (SHA-512 of clientId + utcDateTime +
     * requestId + secret) so Dart never needs the saved secret. A blank
     * `clientSecret` / `otp` argument means "use the saved value". Returns the
     * hash and the OTP to put in the request as `AccessCode`.
     */
    private fun signRegistrationRequest(call: MethodCall, result: MethodChannel.Result) {
        val clientId = call.argument<String>("clientId")?.trim().orEmpty()
        val utcDateTime = call.argument<String>("utcDateTime")?.trim().orEmpty()
        val requestId = call.argument<String>("requestId")?.trim().orEmpty()
        val clientSecret = call.argument<String>("clientSecret")?.trim().orEmpty()
            .ifBlank { secureStore.getString(CLIENT_SECRET_KEY).orEmpty() }
        val otp = call.argument<String>("otp")?.trim().orEmpty()
            .ifBlank { secureStore.getString(OTP_KEY).orEmpty() }
        if (clientId.isBlank() || utcDateTime.isBlank() || requestId.isBlank() || clientSecret.isBlank() || otp.isBlank()) {
            result.error("invalid_args", "Client ID, timestamp, request ID, client secret and OTP are required", null)
            return
        }
        val hash = MessageDigest.getInstance("SHA-512")
            .digest((clientId + utcDateTime + requestId + clientSecret).toByteArray(StandardCharsets.UTF_8))
            .joinToString("") { "%02X".format(Locale.US, it) }
        respond(result, mapOf("hash" to hash, "accessCode" to otp))
    }

    /** Returns null when the URL is HTTPS on an allowed host, otherwise the reason it is refused. */
    private fun apiUrlRejectionReason(apiUrl: String): String? {
        val url = try {
            URL(apiUrl)
        } catch (error: Exception) {
            return "API URL is not a valid URL"
        }
        if (!url.protocol.equals("https", ignoreCase = true)) return "API URL must use https://"
        val host = url.host.lowercase(Locale.US)
        if (host !in ALLOWED_API_HOSTS) return "API host $host is not in the allowed list"
        return null
    }

    private fun storeRegistrationConfig(call: MethodCall, result: MethodChannel.Result) {
        val apiUrl = call.argument<String>("apiUrl")?.trim()
        val clientId = call.argument<String>("clientId")?.trim()
        val clientSecret = call.argument<String>("clientSecret")?.trim()
        val otp = call.argument<String>("otp")?.trim()
        if (apiUrl.isNullOrBlank() || clientId.isNullOrBlank() || clientSecret.isNullOrBlank() || otp.isNullOrBlank()) {
            result.error("invalid_args", "Registration configuration is incomplete", null)
            return
        }
        apiUrlRejectionReason(apiUrl)?.let {
            result.error("invalid_args", it, null)
            return
        }
        secureStore.putString(API_URL_KEY, apiUrl)
        secureStore.putString(CLIENT_ID_KEY, clientId)
        secureStore.putString(CLIENT_SECRET_KEY, clientSecret)
        secureStore.putString(OTP_KEY, otp)
        respond(result, true)
    }

    private fun registerFace(call: MethodCall, result: MethodChannel.Result) {
        val imageBytes = call.argument<ByteArray>("imageBytes")
        val externalId = call.argument<String>("externalId").orEmpty().trim()
        val externalName = call.argument<String>("externalName").orEmpty().trim()
        if (imageBytes == null || externalId.isBlank() || externalName.isBlank()) {
            result.error("invalid_args", "Image bytes, external ID, and external name are required", null)
            return
        }

        worker.execute {
            var bitmap: Bitmap? = null
            try {
                bitmap = BitmapFactory.decodeByteArray(imageBytes, 0, imageBytes.size)
                if (bitmap == null) {
                    respond(result, mapOf("message" to "Unable to decode captured image", "clearIdentity" to false))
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
                val message = buildString {
                    append(title)
                    append("\nExternal ID: ").append(resolvedExternalId)
                    append("\nExternal Name: ").append(externalName)
                    append("\nResult: ").append(operation.statusCode).append(" ").append(operation.message)
                }
                respond(
                    result,
                    mapOf(
                        "message" to message,
                        "clearIdentity" to (operation.statusCode == 1101 || operation.statusCode == 1102)
                    )
                )
            } catch (error: Exception) {
                fail(result, "register_failed", error)
            } finally {
                bitmap?.takeIf { !it.isRecycled }?.recycle()
            }
        }
    }

    private fun deleteFace(call: MethodCall, result: MethodChannel.Result) {
        val externalId = call.argument<String>("externalId").orEmpty().trim()
        if (externalId.isBlank()) {
            result.error("invalid_args", "External ID is required", null)
            return
        }

        worker.execute {
            try {
                val operation: OperationResult = FaceTagrClient.shared.deleteRegisteredFace(externalId)
                val title = when (operation.statusCode) {
                    1110 -> "Delete complete"
                    2111 -> "Face record not found"
                    else -> "Delete failed"
                }
                val resolvedExternalId = operation.externalId ?: externalId
                val message = buildString {
                    append(title)
                    append("\nExternal ID: ").append(resolvedExternalId)
                    append("\nResult: ").append(operation.statusCode).append(" ").append(operation.message)
                }
                respond(
                    result,
                    mapOf(
                        "message" to message,
                        "clearIdentity" to (operation.statusCode == 1110)
                    )
                )
            } catch (error: Exception) {
                fail(result, "delete_failed", error)
            }
        }
    }

    private fun updateEnrollmentLimit(call: MethodCall, result: MethodChannel.Result) {
        val signedUpdate = call.argument<String>("signedUpdate")?.trim()
        if (signedUpdate.isNullOrBlank()) {
            result.error("invalid_args", "Signed enrollment limit update is required", null)
            return
        }
        worker.execute {
            try {
                val operation = FaceTagrClient.shared.updateEnrollmentLimit(signedUpdate)
                respond(result, mapOf(
                    "success" to operation.success,
                    "statusCode" to operation.statusCode,
                    "message" to operation.message
                ))
            } catch (error: Exception) {
                fail(result, "limit_update_failed", error)
            }
        }
    }

    private fun updateSettings(call: MethodCall, result: MethodChannel.Result) {
        worker.execute {
            try {
                val operation = FaceTagrClient.shared.updateSettings(
                    call.argument<Number>("detectionThreshold")?.toFloat(),
                    call.argument<Number>("minFaceSize")?.toInt(),
                    call.argument<Number>("matchThreshold")?.toFloat(),
                    call.argument<Number>("livenessThreshold")?.toDouble()
                )
                respond(result, mapOf("success" to operation.success, "statusCode" to operation.statusCode, "message" to operation.message))
            } catch (error: Exception) { fail(result, "settings_update_failed", error) }
        }
    }

    private fun restoreFaceTemplate(call: MethodCall, result: MethodChannel.Result) {
        val template = call.argument<String>("encryptedTemplate")?.trim()
        if (template.isNullOrBlank()) { result.error("invalid_args", "Encrypted template is required", null); return }
        worker.execute {
            try {
                val operation = FaceTagrClient.shared.restoreFaceTemplate(template)
                respond(result, mapOf("success" to operation.success, "statusCode" to operation.statusCode, "message" to operation.message))
            } catch (error: Exception) { fail(result, "template_restore_failed", error) }
        }
    }

    private fun registerFaceAndExportTemplate(call: MethodCall, result: MethodChannel.Result) {
        val imageBytes = call.argument<ByteArray>("imageBytes")
        val externalId = call.argument<String>("externalId").orEmpty().trim()
        val externalName = call.argument<String>("externalName").orEmpty().trim()
        if (imageBytes == null || externalId.isBlank() || externalName.isBlank()) { result.error("invalid_args", "Image bytes and identity values are required", null); return }
        worker.execute {
            var bitmap: Bitmap? = null
            try {
                bitmap = BitmapFactory.decodeByteArray(imageBytes, 0, imageBytes.size)?.let(::ensureArgb8888)
                if (bitmap == null) { respond(result, mapOf("success" to false, "message" to "Unable to decode image")); return@execute }
                val export = FaceTagrClient.shared.registerFaceAndExportTemplate(externalId, externalName, bitmap)
                respond(result, mapOf("success" to export.success, "statusCode" to export.statusCode, "message" to export.message, "externalId" to export.externalId, "encryptedTemplate" to export.encryptedTemplate))
            } catch (error: Exception) { fail(result, "template_export_failed", error) }
            finally { bitmap?.takeIf { !it.isRecycled }?.recycle() }
        }
    }

    private fun saveModelFiles(call: MethodCall, result: MethodChannel.Result) {
        val path = call.argument<String>("sourceDirectoryPath")?.trim()
        if (path.isNullOrBlank()) { result.error("invalid_args", "Source directory path is required", null); return }
        worker.execute {
            try {
                val saved = FaceTagrClient.shared.saveModelFiles(appContext, File(path), call.argument<String>("fileToken"))
                respond(result, mapOf("success" to saved.isSuccess, "statusCode" to saved.code.toIntOrNull(), "message" to saved.message, "modelRootPath" to saved.modelRootPath))
            } catch (error: Exception) { fail(result, "model_save_failed", error) }
        }
    }

    private fun getDevicePublicKey(result: MethodChannel.Result) {
        worker.execute {
            try { respond(result, FaceTagrClient.shared.getDevicePublicKey()) }
            catch (error: Exception) { fail(result, "public_key_failed", error) }
        }
    }

    private fun saveDataToken(call: MethodCall, result: MethodChannel.Result) {
        val dataToken = call.argument<String>("dataToken")
        worker.execute {
            try {
                val saved = FaceTagrClient.shared.saveDataToken(appContext, dataToken)
                respond(result, mapOf("success" to saved.success, "statusCode" to saved.statusCode, "message" to saved.message))
            } catch (error: Exception) { fail(result, "data_save_failed", error) }
        }
    }

    private fun shutdown(result: MethodChannel.Result) {
        worker.execute {
            try {
                FaceTagrClient.shared.shutdown()
                respond(result, null)
            } catch (error: Exception) {
                fail(result, "shutdown_failed", error)
            }
        }
    }

    private fun analyzeFrame(call: MethodCall, result: MethodChannel.Result) {
        val width = call.argument<Int>("width")
        val height = call.argument<Int>("height")
        val format = call.argument<String>("format")
        val sensorOrientation = call.argument<Int>("sensorOrientation") ?: 0
        val planes = call.argument<List<Map<String, Any?>>>("planes")
        if (width == null || height == null || format.isNullOrBlank() || planes.isNullOrEmpty()) {
            result.error("invalid_args", "Frame metadata is incomplete", null)
            return
        }

        worker.execute {
            var bitmap: Bitmap? = null
            try {
                bitmap = when (format) {
                    "bgra8888" -> bitmapFromBgra(planes.first(), width, height)
                    else -> bitmapFromYuv(width, height, planes)
                }
                if (bitmap == null) {
                    respond(result, mapOf("statusText" to "Unable to decode live frame", "shouldPause" to false))
                    return@execute
                }
                bitmap = rotate(bitmap, sensorOrientation.toFloat())
                bitmap = ensureArgb8888(bitmap)
                val faces = FaceTagrClient.shared.detectFaces(bitmap)
                val statusText = buildAnalysisSummary(faces)
                val popupTitle = when {
                    statusText.contains("Match: matched", ignoreCase = true) -> "Face Match Found"
                    statusText.contains("Match: not matched", ignoreCase = true) -> "Face Not Matched"
                    else -> null
                }
                respond(
                    result,
                    mapOf(
                        "statusText" to statusText,
                        "popupTitle" to popupTitle,
                        "popupMessage" to popupTitle?.let { statusText },
                        "shouldPause" to (popupTitle != null)
                    )
                )
            } catch (error: Exception) {
                fail(result, "analyze_failed", error)
            } finally {
                bitmap?.takeIf { !it.isRecycled }?.recycle()
            }
        }
    }

    companion object {
        // Older sample versions kept values in plaintext under this name; migrated on first use.
        private const val LEGACY_PREFS = "facetagr_flutter_host"
        private const val SECURE_PREFS = "facetagr_flutter_host_secure"
        private const val TOKEN_KEY = "device_token"
        private const val API_URL_KEY = "api_url"
        private const val CLIENT_ID_KEY = "client_id"
        private const val CLIENT_SECRET_KEY = "client_secret"
        private const val OTP_KEY = "otp"

        /**
         * Hosts the registration API may be called on (keep in sync with
         * `_allowedApiHosts` in lib/main.dart). Add the host FaceTagr gave you if
         * it is different.
         */
        private val ALLOWED_API_HOSTS = setOf("sdk.facetagr.com")
    }

    private fun bitmapFromYuv(width: Int, height: Int, planes: List<Map<String, Any?>>): Bitmap? {
        if (planes.size < 3) return null
        val nv21 = yuv420888ToNv21(width, height, planes)
        val yuvImage = YuvImage(nv21, ImageFormat.NV21, width, height, null)
        val outputStream = ByteArrayOutputStream()
        yuvImage.compressToJpeg(Rect(0, 0, width, height), 92, outputStream)
        val bytes = outputStream.toByteArray()
        return BitmapFactory.decodeByteArray(bytes, 0, bytes.size)
    }

    private fun bitmapFromBgra(plane: Map<String, Any?>, width: Int, height: Int): Bitmap? {
        val bytes = plane["bytes"] as? ByteArray ?: return null
        val bytesPerRow = plane["bytesPerRow"] as? Int ?: return null
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        for (y in 0 until height) {
            val rowStart = y * bytesPerRow
            for (x in 0 until width) {
                val index = rowStart + (x * 4)
                val blue = bytes[index].toInt() and 0xff
                val green = bytes[index + 1].toInt() and 0xff
                val red = bytes[index + 2].toInt() and 0xff
                val alpha = bytes[index + 3].toInt() and 0xff
                bitmap.setPixel(x, y, android.graphics.Color.argb(alpha, red, green, blue))
            }
        }
        return bitmap
    }

    private fun yuv420888ToNv21(width: Int, height: Int, planes: List<Map<String, Any?>>): ByteArray {
        val yPlane = planes[0]
        val uPlane = planes[1]
        val vPlane = planes[2]
        val yBytes = yPlane["bytes"] as ByteArray
        val uBytes = uPlane["bytes"] as ByteArray
        val vBytes = vPlane["bytes"] as ByteArray
        val yRowStride = yPlane["bytesPerRow"] as Int
        val uRowStride = uPlane["bytesPerRow"] as Int
        val vRowStride = vPlane["bytesPerRow"] as Int
        val uPixelStride = uPlane["bytesPerPixel"] as? Int ?: 1
        val vPixelStride = vPlane["bytesPerPixel"] as? Int ?: 1
        val nv21 = ByteArray(width * height * 3 / 2)

        var offset = 0
        for (row in 0 until height) {
            val rowStart = row * yRowStride
            System.arraycopy(yBytes, rowStart, nv21, offset, width)
            offset += width
        }

        val chromaHeight = height / 2
        val chromaWidth = width / 2
        for (row in 0 until chromaHeight) {
            for (col in 0 until chromaWidth) {
                val uIndex = row * uRowStride + col * uPixelStride
                val vIndex = row * vRowStride + col * vPixelStride
                nv21[offset++] = vBytes[vIndex]
                nv21[offset++] = uBytes[uIndex]
            }
        }
        return nv21
    }

    private fun rotate(bitmap: Bitmap, degrees: Float): Bitmap {
        if (degrees == 0f) return bitmap
        val matrix = Matrix().apply { postRotate(degrees) }
        val rotated = Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
        if (rotated != bitmap) bitmap.recycle()
        return rotated
    }

    private fun ensureArgb8888(bitmap: Bitmap): Bitmap {
        if (bitmap.config == Bitmap.Config.ARGB_8888) return bitmap
        val copy = bitmap.copy(Bitmap.Config.ARGB_8888, false)
        bitmap.recycle()
        return copy
    }

    private fun buildAnalysisSummary(faces: List<DetectedFace>): String {
        if (faces.isEmpty()) return "No face detected"
        return buildString {
            append("Faces detected: ").append(faces.size)
            faces.forEachIndexed { index, face ->
                append("\n\nFace ").append(index + 1)
                append("\nLiveness: ").append(describeLiveness(face.liveness.statusCode, face.livenessPassed))
                append("\nMatch: ").append(describeMatch(face.match))
                append("\nBox: ")
                    .append(face.faceBox.left).append(",")
                    .append(face.faceBox.top).append(",")
                    .append(face.faceBox.right).append(",")
                    .append(face.faceBox.bottom)
            }
        }
    }

    private fun describeLiveness(statusCode: Int, passed: Boolean): String {
        return when (statusCode) {
            1001 -> "passed (1001)"
            1000 -> "waiting for more frames (1000)"
            1002 -> "failed (1002)"
            else -> if (passed) "passed ($statusCode)" else "unknown ($statusCode)"
        }
    }

    private fun describeMatch(match: MatchResult): String {
        if (match.matched) {
            val identity = buildList {
                match.externalId?.takeIf { it.isNotBlank() }?.let(::add)
                match.externalName?.takeIf { it.isNotBlank() }?.let(::add)
            }.joinToString(" / ")
            return if (identity.isBlank()) "matched" else "matched: $identity"
        }
        return if (match.statusCode == 2002) "not matched" else "no registered face to compare"
    }

    private fun respond(result: MethodChannel.Result, value: Any?) {
        result.success(value)
    }

    private fun fail(result: MethodChannel.Result, code: String, error: Exception) {
        result.error(code, error.message ?: error.javaClass.simpleName, null)
    }

}
