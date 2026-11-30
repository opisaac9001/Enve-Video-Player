package com.enve.video.providers.emby

import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.security.CredentialVault
import com.enve.video.data.prefs.PreferencesManager
import com.enve.video.providers.jellyfin.JellyfinMediaProvider

// Emby speaks the same API as Jellyfin; it just lives under an /emby base path
// on some installs. Insert the prefix when the user didn't include it.
class EmbyMediaProvider(
    connection: ServerConnection,
    vault: CredentialVault,
    connectionStore: ConnectionStore,
    prefs: PreferencesManager,
) : JellyfinMediaProvider(connection, vault, connectionStore, prefs) {

    override fun normalizedBase(): String {
        val base = connection.url.trimEnd('/')
        return if (base.endsWith("/emby")) base else "$base/emby"
    }
}
