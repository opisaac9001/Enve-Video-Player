package com.enve.video.providers.plex

import android.content.Context
import android.content.SharedPreferences
import dagger.hilt.android.qualifiers.ApplicationContext
import java.util.UUID
import javax.inject.Inject
import javax.inject.Singleton

// Non-secret Plex account/server state. Tokens live in CredentialVault.
@Singleton
class PlexAuthStore @Inject constructor(
    @ApplicationContext context: Context,
) {
    private val prefs: SharedPreferences =
        context.getSharedPreferences("enve_video_plex", Context.MODE_PRIVATE)

    val clientIdentifier: String
        get() = prefs.getString("client_identifier", null) ?: UUID.randomUUID().toString().also {
            prefs.edit().putString("client_identifier", it).apply()
        }

    var accountName: String?
        get() = prefs.getString("account_name", null)
        set(value) = prefs.edit().putString("account_name", value).apply()

    var activeServerUrl: String?
        get() = prefs.getString("active_server_url", null)
        set(value) = prefs.edit().putString("active_server_url", value).apply()

    var signedInAccountId: Long?
        get() = prefs.getLong("signed_in_account_id", -1L).takeIf { it >= 0 }
        set(value) = prefs.edit().apply {
            if (value == null) remove("signed_in_account_id") else putLong("signed_in_account_id", value)
        }.apply()

    var signedInAccountUuid: String?
        get() = prefs.getString("signed_in_account_uuid", null)
        set(value) = prefs.edit().putString("signed_in_account_uuid", value).apply()

    var ownerHomeUserId: Long?
        get() = prefs.getLong("owner_home_user_id", -1L).takeIf { it >= 0 }
        set(value) = prefs.edit().apply {
            if (value == null) remove("owner_home_user_id") else putLong("owner_home_user_id", value)
        }.apply()

    var activeProfileId: Long?
        get() = prefs.getLong("active_profile_id", -1L).takeIf { it >= 0 }
        set(value) = prefs.edit().apply {
            if (value == null) remove("active_profile_id") else putLong("active_profile_id", value)
        }.apply()

    var activeProfileName: String?
        get() = prefs.getString("active_profile_name", null)
        set(value) = prefs.edit().putString("active_profile_name", value).apply()

    var activeProfileThumb: String?
        get() = prefs.getString("active_profile_thumb", null)
        set(value) = prefs.edit().putString("active_profile_thumb", value).apply()

    fun connectionId(machineIdentifier: String): String? =
        prefs.getString("connection_id_$machineIdentifier", null)

    fun saveConnectionId(machineIdentifier: String, connectionId: String) {
        prefs.edit().putString("connection_id_$machineIdentifier", connectionId).apply()
    }

    fun clearAccount() {
        val editor = prefs.edit()
            .remove("account_name")
            .remove("active_server_url")
            .remove("signed_in_account_id")
            .remove("signed_in_account_uuid")
            .remove("signed_in_user_id")
            .remove("signed_in_user_uuid")
            .remove("owner_home_user_id")
            .remove("active_profile_id")
            .remove("active_profile_name")
            .remove("active_profile_thumb")
        prefs.all.keys.filter { it.startsWith("connection_id_") }.forEach(editor::remove)
        editor.apply()
    }
}
