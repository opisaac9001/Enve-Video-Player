package com.enve.video.core.providers

import android.content.Context
import com.enve.video.core.model.ConnectionType
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.security.CredentialVault
import com.enve.video.providers.local.LocalFileProvider
import com.enve.video.providers.premiumize.PremiumizeFileProvider
import com.enve.video.providers.webdav.WebDavFileProvider
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Singleton

@Singleton
class FileProviderRegistry @Inject constructor(
    @ApplicationContext private val context: Context,
    private val vault: CredentialVault,
) {
    private val cache = mutableMapOf<String, FileBrowserProvider>()

    fun fileProvider(connection: ServerConnection): FileBrowserProvider? {
        cache[connection.id]?.let { return it }
        val provider = when (connection.type) {
            // TorBox is a hosted WebDAV endpoint, so it reuses the WebDAV browser.
            ConnectionType.WEBDAV, ConnectionType.TORBOX -> WebDavFileProvider(connection, vault)
            ConnectionType.PREMIUMIZE -> PremiumizeFileProvider(connection, vault)
            ConnectionType.LOCAL -> LocalFileProvider(context, connection)
            else -> null
        }
        return provider?.also { cache[connection.id] = it }
    }
}
