package com.facetagr.samplejava;

import android.content.Context;
import android.content.SharedPreferences;
import android.security.keystore.KeyGenParameterSpec;
import android.security.keystore.KeyProperties;
import android.util.Base64;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.nio.ByteBuffer;
import java.nio.charset.StandardCharsets;
import java.security.KeyStore;

import javax.crypto.Cipher;
import javax.crypto.KeyGenerator;
import javax.crypto.SecretKey;
import javax.crypto.spec.GCMParameterSpec;

/**
 * Stores small secrets (client API secret, OTP, DeviceToken) encrypted with an
 * AES-256-GCM key held in the Android Keystore. The key never leaves the device
 * and is not included in backups, so copied ciphertext cannot be decrypted
 * elsewhere. Values that fail to decrypt (for example after a device transfer)
 * are removed and read as missing, so the app falls back to re-registration.
 *
 * Production apps should avoid keeping the client API secret on the device at
 * all: let your backend call the registration API and hand the app only the
 * DeviceToken.
 */
final class SecureStore {
    private static final String KEYSTORE = "AndroidKeyStore";
    private static final String KEY_ALIAS = "facetagr_sample_secure_store";
    private static final String TRANSFORMATION = "AES/GCM/NoPadding";
    private static final int IV_LENGTH = 12;
    private static final int TAG_BITS = 128;

    private final SharedPreferences prefs;

    SecureStore(@NonNull Context context, @NonNull String prefsName) {
        prefs = context.getApplicationContext().getSharedPreferences(prefsName, Context.MODE_PRIVATE);
    }

    @Nullable
    synchronized String getString(@NonNull String key) {
        String stored = prefs.getString(key, null);
        if (stored == null) return null;
        try {
            byte[] blob = Base64.decode(stored, Base64.NO_WRAP);
            Cipher cipher = Cipher.getInstance(TRANSFORMATION);
            cipher.init(Cipher.DECRYPT_MODE, getOrCreateKey(),
                new GCMParameterSpec(TAG_BITS, blob, 0, IV_LENGTH));
            byte[] plain = cipher.doFinal(blob, IV_LENGTH, blob.length - IV_LENGTH);
            return new String(plain, StandardCharsets.UTF_8);
        } catch (Exception exception) {
            prefs.edit().remove(key).apply();
            return null;
        }
    }

    synchronized void putString(@NonNull String key, @Nullable String value) {
        if (value == null || value.isEmpty()) {
            prefs.edit().remove(key).apply();
            return;
        }
        try {
            Cipher cipher = Cipher.getInstance(TRANSFORMATION);
            cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey());
            byte[] iv = cipher.getIV();
            byte[] encrypted = cipher.doFinal(value.getBytes(StandardCharsets.UTF_8));
            byte[] blob = ByteBuffer.allocate(iv.length + encrypted.length).put(iv).put(encrypted).array();
            prefs.edit().putString(key, Base64.encodeToString(blob, Base64.NO_WRAP)).apply();
        } catch (Exception exception) {
            throw new IllegalStateException("Unable to encrypt value for secure storage", exception);
        }
    }

    /** Moves plaintext values written by older sample versions into this store and deletes them. */
    synchronized void migrateLegacyPlaintext(@NonNull Context context, @NonNull String legacyPrefsName, @NonNull String... keys) {
        SharedPreferences legacy = context.getApplicationContext()
            .getSharedPreferences(legacyPrefsName, Context.MODE_PRIVATE);
        SharedPreferences.Editor cleanup = legacy.edit();
        boolean changed = false;
        for (String key : keys) {
            String value = legacy.getString(key, null);
            if (value == null) continue;
            if (getString(key) == null) putString(key, value);
            cleanup.remove(key);
            changed = true;
        }
        if (changed) cleanup.apply();
    }

    private static SecretKey getOrCreateKey() throws Exception {
        KeyStore keyStore = KeyStore.getInstance(KEYSTORE);
        keyStore.load(null);
        KeyStore.Entry entry = keyStore.getEntry(KEY_ALIAS, null);
        if (entry instanceof KeyStore.SecretKeyEntry) {
            return ((KeyStore.SecretKeyEntry) entry).getSecretKey();
        }
        KeyGenerator generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, KEYSTORE);
        generator.init(new KeyGenParameterSpec.Builder(
            KEY_ALIAS, KeyProperties.PURPOSE_ENCRYPT | KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .build());
        return generator.generateKey();
    }
}
