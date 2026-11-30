package com.enve.video.core.providers

import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.model.ConnectionType
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.security.CredentialVault
import com.enve.video.data.prefs.PreferencesManager
import com.enve.video.providers.emby.EmbyMediaProvider
import com.enve.video.providers.files.FileMediaProvider
import com.enve.video.providers.files.FileMetadataStore
import com.enve.video.providers.files.FilePlaybackStore
import com.enve.video.providers.files.ArrMetadataService
import com.enve.video.providers.jellyfin.JellyfinMediaProvider
import com.enve.video.providers.plex.PlexMediaProvider
import com.enve.video.providers.plex.PlexVideoService
import com.enve.video.providers.silo.SiloMediaProvider
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class ProviderRegistry @Inject constructor(
    private val plexVideoService: PlexVideoService,
    private val vault: CredentialVault,
    private val connectionStore: ConnectionStore,
    private val prefs: PreferencesManager,
    private val fileProviderRegistry: FileProviderRegistry,
    private val filePlaybackStore: FilePlaybackStore,
    private val fileMetadataStore: FileMetadataStore,
    private val arrMetadataService: ArrMetadataService,
) {
    private val cache = mutableMapOf<String, MediaProvider>()

    fun mediaProvider(connection: ServerConnection): MediaProvider? {
        cache[connection.id]?.let { return it }
        val provider = when (connection.type) {
            ConnectionType.PLEX -> PlexMediaProvider(connection, plexVideoService, vault, connectionStore)
            ConnectionType.SILO -> SiloMediaProvider(connection, vault, connectionStore, prefs)
            ConnectionType.JELLYFIN -> JellyfinMediaProvider(connection, vault, connectionStore, prefs)
            ConnectionType.EMBY -> EmbyMediaProvider(connection, vault, connectionStore, prefs)
            ConnectionType.LOCAL, ConnectionType.WEBDAV, ConnectionType.TORBOX, ConnectionType.PREMIUMIZE -> {
                val fileProvider = fileProviderRegistry.fileProvider(connection) ?: return null
                FileMediaProvider(connection, fileProvider, filePlaybackStore, fileMetadataStore, arrMetadataService)
            }
        }
        return provider?.also { cache[connection.id] = it }
    }

    fun invalidate(connectionId: String) {
        cache.remove(connectionId)
    }
}
