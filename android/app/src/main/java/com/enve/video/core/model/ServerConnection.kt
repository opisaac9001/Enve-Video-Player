package com.enve.video.core.model

import kotlinx.serialization.Serializable

@Serializable
enum class ConnectionType(val displayName: String, val isLibraryStyle: Boolean) {
    PLEX("Plex", true),
    SILO("Silo", true),
    JELLYFIN("Jellyfin", true),
    EMBY("Emby", true),
    LOCAL("Local", false),
    WEBDAV("WebDAV", false),
    TORBOX("TorBox", false),
    PREMIUMIZE("Premiumize", false),
}

// Credentials belong in CredentialVault, keyed by connection ID.
@Serializable
data class ServerConnection(
    val id: String,
    val name: String,
    val url: String,
    val type: ConnectionType,
    val username: String? = null,
    val userId: String? = null,
    val isConnected: Boolean = true,
    val providerData: Map<String, String> = emptyMap(),
)
