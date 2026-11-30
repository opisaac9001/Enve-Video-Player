package com.enve.video.core.security

import android.content.Context
import android.content.SharedPreferences
import androidx.security.crypto.EncryptedSharedPreferences
import androidx.security.crypto.MasterKey
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Singleton

// All secrets live here (EncryptedSharedPreferences) — never DataStore.
// Per-connection keys so two accounts on one host don't collide.
@Singleton
class CredentialVault @Inject constructor(
    @ApplicationContext private val context: Context,
) {
    private val prefs: SharedPreferences by lazy {
        try {
            buildPrefs()
        } catch (e: Exception) {
            // Auto Backup restores the encrypted file to a device whose Keystore
            // master key is absent → AEADBadTagException. Wipe and rebuild so the
            // user lands signed out instead of crash-looping every launch.
            context.deleteSharedPreferences(VAULT_NAME)
            buildPrefs()
        }
    }

    private fun buildPrefs(): SharedPreferences {
        val masterKey = MasterKey.Builder(context)
            .setKeyScheme(MasterKey.KeyScheme.AES256_GCM)
            .build()
        return EncryptedSharedPreferences.create(
            context,
            VAULT_NAME,
            masterKey,
            EncryptedSharedPreferences.PrefKeyEncryptionScheme.AES256_SIV,
            EncryptedSharedPreferences.PrefValueEncryptionScheme.AES256_GCM,
        )
    }

    // Retained owner credential used only for Plex Home administration.
    var plexOwnerToken: String?
        get() = prefs.getString("plex_owner_token", null)
        set(value) = prefs.edit().apply {
            if (value == null) remove("plex_owner_token") else putString("plex_owner_token", value)
        }.apply()

    // The active profile's token — what every Plex request runs as.
    var plexAccountToken: String?
        get() = prefs.getString("plex_account_token", null)
        set(value) = prefs.edit().apply {
            if (value == null) remove("plex_account_token") else putString("plex_account_token", value)
        }.apply()

    fun token(connectionId: String): String? =
        prefs.getString("connection_token_$connectionId", null)

    fun setToken(connectionId: String, token: String?) {
        prefs.edit().apply {
            if (token == null) remove("connection_token_$connectionId")
            else putString("connection_token_$connectionId", token)
        }.apply()
    }

    // Second per-connection secret for providers with rotating refresh tokens (Silo).
    fun refreshToken(connectionId: String): String? =
        prefs.getString("connection_refresh_$connectionId", null)

    fun setRefreshToken(connectionId: String, token: String?) {
        prefs.edit().apply {
            if (token == null) remove("connection_refresh_$connectionId")
            else putString("connection_refresh_$connectionId", token)
        }.apply()
    }

    // Silo profile verification token (X-Profile-Token) for PIN-locked profiles.
    fun profileToken(connectionId: String): String? =
        prefs.getString("connection_profile_$connectionId", null)

    fun setProfileToken(connectionId: String, token: String?) {
        prefs.edit().apply {
            if (token == null) remove("connection_profile_$connectionId")
            else putString("connection_profile_$connectionId", token)
        }.apply()
    }

    fun clearPlex(connectionIds: List<String>) {
        prefs.edit().apply {
            remove("plex_account_token")
            remove("plex_owner_token")
            connectionIds.forEach { remove("connection_token_$it") }
        }.apply()
    }

    private companion object {
        const val VAULT_NAME = "enve_video_vault"
    }
}
