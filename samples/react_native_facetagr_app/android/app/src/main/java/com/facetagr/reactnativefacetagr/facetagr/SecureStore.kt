package com.facetagr.reactnativefacetagr.facetagr

import android.content.Context
import android.content.SharedPreferences
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.nio.charset.StandardCharsets
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Stores small secrets (client API secret, OTP, DeviceToken) encrypted with an
 * AES-256-GCM key held in the Android Keystore. The key never leaves the device
 * and is not part of backups. A value that fails to decrypt (for example after a
 * device transfer) is removed and read as missing, so the app registers again.
 *
 * Production apps should avoid keeping the client API secret on the device at
 * all: let your backend call the registration API and hand the app only the
 * DeviceToken.
 */
internal class SecureStore(context: Context, prefsName: String) {
    private val appContext = context.applicationContext
    private val prefs: SharedPreferences = appContext.getSharedPreferences(prefsName, Context.MODE_PRIVATE)

    @Synchronized
    fun getString(key: String): String? {
        val stored = prefs.getString(key, null) ?: return null
        return try {
            val blob = Base64.decode(stored, Base64.NO_WRAP)
            val cipher = Cipher.getInstance(TRANSFORMATION)
            cipher.init(Cipher.DECRYPT_MODE, getOrCreateKey(), GCMParameterSpec(TAG_BITS, blob, 0, IV_LENGTH))
            String(cipher.doFinal(blob, IV_LENGTH, blob.size - IV_LENGTH), StandardCharsets.UTF_8)
        } catch (error: Exception) {
            prefs.edit().remove(key).apply()
            null
        }
    }

    @Synchronized
    fun putString(key: String, value: String?) {
        if (value.isNullOrEmpty()) {
            prefs.edit().remove(key).apply()
            return
        }
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey())
        val blob = cipher.iv + cipher.doFinal(value.toByteArray(StandardCharsets.UTF_8))
        prefs.edit().putString(key, Base64.encodeToString(blob, Base64.NO_WRAP)).apply()
    }

    /** Moves plaintext values written by older sample versions into this store and deletes them. */
    @Synchronized
    fun migrateLegacyPlaintext(legacyPrefsName: String, vararg keys: String) {
        val legacy = appContext.getSharedPreferences(legacyPrefsName, Context.MODE_PRIVATE)
        val cleanup = legacy.edit()
        var changed = false
        for (key in keys) {
            val value = legacy.getString(key, null) ?: continue
            if (getString(key) == null) putString(key, value)
            cleanup.remove(key)
            changed = true
        }
        if (changed) cleanup.apply()
    }

    private companion object {
        const val KEYSTORE = "AndroidKeyStore"
        const val KEY_ALIAS = "facetagr_sample_secure_store"
        const val TRANSFORMATION = "AES/GCM/NoPadding"
        const val IV_LENGTH = 12
        const val TAG_BITS = 128

        fun getOrCreateKey(): SecretKey {
            val keyStore = KeyStore.getInstance(KEYSTORE).apply { load(null) }
            (keyStore.getEntry(KEY_ALIAS, null) as? KeyStore.SecretKeyEntry)?.let { return it.secretKey }
            val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE)
            generator.init(
                KeyGenParameterSpec.Builder(KEY_ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                    .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                    .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                    .setKeySize(256)
                    .build()
            )
            return generator.generateKey()
        }
    }
}
