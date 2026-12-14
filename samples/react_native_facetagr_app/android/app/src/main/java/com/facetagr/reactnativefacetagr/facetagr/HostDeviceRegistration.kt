package com.facetagr.reactnativefacetagr.facetagr

import android.content.Context
import android.os.Build
import android.provider.Settings
import com.facetagr.sdk.engine.FaceTagrClient
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedInputStream
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.net.HttpURLConnection
import java.net.URL
import java.nio.charset.StandardCharsets
import java.security.MessageDigest
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.UUID
import java.util.concurrent.ThreadLocalRandom

internal object HostDeviceRegistration {
    data class Config(
        val apiUrl: String,
        val clientId: String,
        val clientSecret: String,
        val otp: String
    )

    data class Result(val deviceToken: String, val modelCount: Int)

    /**
     * Hosts the registration API may be called on. Credentials (client ID, OTP and
     * the request hash) are only ever sent to these hosts over HTTPS. Add the host
     * FaceTagr gave you if it is different.
     */
    val ALLOWED_API_HOSTS = setOf("sdk.facetagr.com")

    /** Throws IllegalArgumentException unless the URL is HTTPS and its host is allowed. */
    fun requireAllowedApiUrl(apiUrl: String) {
        val url = try {
            URL(apiUrl.trim())
        } catch (error: Exception) {
            throw IllegalArgumentException("API URL is not a valid URL")
        }
        require(url.protocol.equals("https", ignoreCase = true)) { "API URL must use https://" }
        val host = url.host.lowercase(Locale.US)
        require(host in ALLOWED_API_HOSTS) { "API host $host is not in the allowed list" }
    }

    fun register(context: Context, config: Config): Result {
        val response = postJson(registrationEndpoint(config.apiUrl), buildPayload(context, config, null))
        val data = requireSuccess(response, "Device registration failed")
        val deviceToken = parseDeviceToken(data)
        val models = parseModels(data)
        if (models.isEmpty()) error("Registration response did not include model URLs")
        val root = downloadModels(context, models)
        try {
            val saved = FaceTagrClient.shared.saveModelFiles(context, root, data.optString("file_token"))
            check(saved.isSuccess) { "${saved.code}|${saved.message}" }
            val dataToken = data.optString("data_token").trim()
            if (dataToken.isNotEmpty()) {
                val tokenSaved = FaceTagrClient.shared.saveDataToken(context, dataToken)
                check(tokenSaved.success) { "${tokenSaved.statusCode}|${tokenSaved.message}" }
            }
        } finally {
            root.deleteRecursively()
        }
        return Result(deviceToken, models.size)
    }

    fun refresh(context: Context, config: Config, currentToken: String): String {
        require(currentToken.isNotBlank()) { "DeviceToken is required" }
        val endpoint = refreshEndpoint(config.apiUrl)
        val data = requireSuccess(postJson(endpoint, buildPayload(context, config, currentToken)), "Device token refresh failed")
        return parseDeviceToken(data)
    }

    private fun requireSuccess(response: Response, fallback: String): JSONObject {
        val body = JSONObject(response.body)
        val status = body.optString("StatusCode")
        if (response.httpCode !in 200..299 || status != "1001") {
            error("${status.ifBlank { response.httpCode.toString() }}|${body.optString("StatusMessage", fallback)}")
        }
        val value = body.opt("JsonData")
        return when (value) {
            is JSONObject -> value
            is String -> JSONObject(value)
            else -> error("Host API response did not include JsonData")
        }
    }

    private fun parseDeviceToken(data: JSONObject): String {
        val token = data.optString("DeviceToken").ifBlank { data.optString("MetaData") }.trim()
        if (token.isBlank()) error("Host API response did not include DeviceToken")
        return token
    }

    private data class Model(val fileName: String, val url: String)

    private fun parseModels(data: JSONObject): List<Model> {
        val value = data.opt("ModelDetails")
        val array = when (value) {
            is JSONArray -> value
            is String -> JSONArray(value)
            else -> error("Host API response did not include ModelDetails")
        }
        return buildList {
            for (index in 0 until array.length()) {
                val item = array.optJSONObject(index) ?: error("Invalid model URL entry at index $index")
                val fileName = item.optString("FileName").trim()
                val url = item.optString("PresignedURL").trim()
                if (fileName.isBlank() || url.isBlank()) error("Model URL entry is missing FileName or PresignedURL")
                add(Model(fileName, url))
            }
        }
    }

    private fun downloadModels(context: Context, models: List<Model>): File {
        val root = File(context.cacheDir, "facetagr_rn_model_download").apply {
            deleteRecursively()
            check(mkdirs() || isDirectory) { "Unable to create model download directory" }
        }
        val rootPath = root.canonicalPath + File.separator
        try {
            models.forEach { model ->
                val destination = File(root, model.fileName).canonicalFile
                check(destination.path.startsWith(rootPath)) { "Invalid model file path" }
                destination.parentFile?.let { check(it.mkdirs() || it.isDirectory) }
                downloadFile(model.url, destination)
            }
            return root
        } catch (error: Exception) {
            root.deleteRecursively()
            throw error
        }
    }

    private fun downloadFile(source: String, destination: File) {
        val url = URL(source)
        if (!url.protocol.equals("https", ignoreCase = true)) throw IOException("Model URL must use https://")
        val connection = url.openConnection() as HttpURLConnection
        connection.connectTimeout = 15_000
        connection.readTimeout = 30_000
        connection.useCaches = false
        try {
            check(connection.responseCode in 200..299) { "Model download failed with HTTP ${connection.responseCode}" }
            BufferedInputStream(connection.inputStream).use { input ->
                FileOutputStream(destination).use { output -> input.copyTo(output, 8192) }
            }
        } finally {
            connection.disconnect()
        }
    }

    private fun buildPayload(context: Context, config: Config, deviceToken: String?): String {
        require(config.apiUrl.isNotBlank()) { "Registration API URL is required" }
        require(config.clientId.isNotBlank()) { "Client API ID is required" }
        require(config.clientSecret.isNotBlank()) { "Client API secret is required" }
        require(config.otp.isNotBlank()) { "OTP / access code is required" }
        val utcDateTime = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss", Locale.US).apply {
            timeZone = TimeZone.getTimeZone("UTC")
        }.format(Date())
        val requestId = ThreadLocalRandom.current().nextInt(100_000, 1_000_000).toString()
        val deviceName = Build.BRAND.orEmpty().ifBlank { "Android" }.replace(' ', '_')
        val deviceUuid = Settings.Secure.getString(context.contentResolver, Settings.Secure.ANDROID_ID)
            .orEmpty().ifBlank { UUID.randomUUID().toString() }
        val versionName = context.packageManager.getPackageInfo(context.packageName, 0).versionName.orEmpty()
        return JSONObject().apply {
            put("ClientID", config.clientId)
            put("DeviceUUID", deviceUuid)
            put("DeviceName", deviceName)
            put("DeviceType", "Android")
            put("DevicePublicKey", FaceTagrClient.shared.getDevicePublicKey())
            put("DeviceModel", Build.MODEL.orEmpty().ifBlank { "Android" }.replace(' ', '_'))
            put("Email", "")
            put("Phone", "")
            put("CameraName", "${deviceName}_cam")
            put("AccessCode", config.otp)
            put("CameraLocation", "${deviceName}_cam")
            put("AppType", "1")
            put("RequestID", requestId)
            put("Hash", sha512Hex(config.clientId + utcDateTime + requestId + config.clientSecret))
            put("UTCDateTime", utcDateTime)
            put("Appversion", versionName)
            if (!deviceToken.isNullOrBlank()) put("DeviceToken", deviceToken)
        }.toString()
    }

    private fun postJson(endpoint: String, payload: String): Response {
        val connection = URL(endpoint).openConnection() as HttpURLConnection
        connection.requestMethod = "POST"
        connection.connectTimeout = 15_000
        connection.readTimeout = 30_000
        connection.doOutput = true
        connection.setRequestProperty("Content-Type", "application/json; charset=utf-8")
        connection.setRequestProperty("Accept", "application/json")
        try {
            connection.outputStream.use { it.write(payload.toByteArray(StandardCharsets.UTF_8)) }
            val status = connection.responseCode
            val stream = if (status in 200..299) connection.inputStream else connection.errorStream ?: ByteArrayInputStream(ByteArray(0))
            return Response(status, readAll(stream))
        } finally {
            connection.disconnect()
        }
    }

    /** Accepts either the full `.../initializedeviceregistration` URL or just the base URL and returns the full endpoint. */
    private fun registrationEndpoint(apiUrl: String): String {
        requireAllowedApiUrl(apiUrl)
        val endpoint = apiUrl.trim().replace(Regex("/+$"), "")
        if (endpoint.isEmpty()) return endpoint
        return when {
            endpoint.lowercase(Locale.US).endsWith("/initializedeviceregistration") -> endpoint
            endpoint.lowercase(Locale.US).endsWith("/refreshdevicetoken") ->
                endpoint.removeSuffix("/refreshdevicetoken") + "/initializedeviceregistration"
            else -> "$endpoint/initializedeviceregistration"
        }
    }

    private fun refreshEndpoint(apiUrl: String): String {
        requireAllowedApiUrl(apiUrl)
        val endpoint = apiUrl.trim().replace(Regex("/+$"), "")
        return when {
            endpoint.lowercase(Locale.US).endsWith("/refreshdevicetoken") -> endpoint
            endpoint.lowercase(Locale.US).endsWith("/initializedeviceregistration") ->
                endpoint.removeSuffix("/initializedeviceregistration") + "/refreshdevicetoken"
            else -> "$endpoint/refreshdevicetoken"
        }
    }

    private fun readAll(stream: InputStream): String = stream.use { input ->
        ByteArrayOutputStream().use { output -> input.copyTo(output, 8192); output.toString(StandardCharsets.UTF_8.name()) }
    }

    private fun sha512Hex(value: String): String = MessageDigest.getInstance("SHA-512")
        .digest(value.toByteArray(StandardCharsets.UTF_8))
        .joinToString("") { "%02X".format(Locale.US, it) }

    private data class Response(val httpCode: Int, val body: String)
}
