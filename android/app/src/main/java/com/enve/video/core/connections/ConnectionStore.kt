package com.enve.video.core.connections

import android.content.Context
import androidx.datastore.core.DataMigration
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import com.enve.video.core.model.ConnectionType
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.providers.RefreshEvents
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.JsonPrimitive

private val connectionsKey = stringPreferencesKey("connections_json")

private val Context.connectionDataStore: DataStore<Preferences> by preferencesDataStore(
    name = "enve_video_connections",
    produceMigrations = {
        listOf(object : DataMigration<Preferences> {
            override suspend fun shouldMigrate(currentData: Preferences): Boolean =
                currentData[connectionsKey]?.let(::removeLegacyConnectAccessKeys) != null

            override suspend fun migrate(currentData: Preferences): Preferences {
                val sanitized = currentData[connectionsKey]?.let(::removeLegacyConnectAccessKeys)
                    ?: return currentData
                return currentData.toMutablePreferences().apply { this[connectionsKey] = sanitized }
            }

            override suspend fun cleanUp() = Unit
        })
    },
)

@Singleton
class ConnectionStore @Inject constructor(
    @ApplicationContext private val context: Context,
    private val refreshEvents: RefreshEvents,
) {
    private val key = connectionsKey
    private val json = Json { ignoreUnknownKeys = true }
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    val connections: StateFlow<List<ServerConnection>?> = context.connectionDataStore.data
        .map { prefs -> decode(prefs[key]) }
        .stateIn(scope, SharingStarted.Eagerly, null)

    private fun decode(raw: String?): List<ServerConnection> {
        if (raw.isNullOrEmpty()) return emptyList()
        return runCatching { json.decodeFromString<List<ServerConnection>>(raw) }.getOrDefault(emptyList())
    }

    suspend fun awaitLoaded(): List<ServerConnection> =
        connections.first { it != null } ?: emptyList()

    suspend fun add(connection: ServerConnection) = mutate { it + connection }

    suspend fun remove(id: String) = mutate { list -> list.filterNot { it.id == id } }

    suspend fun removeUnconnected(id: String): Boolean {
        var removed = false
        context.connectionDataStore.edit { prefs ->
            val connections = decode(prefs[key])
            val remaining = connections.filterNot { it.id == id && !it.isConnected }
            removed = remaining.size != connections.size
            if (removed) prefs[key] = json.encodeToString(remaining)
        }
        if (removed) refreshEvents.notifyConnectionsChanged()
        return removed
    }

    suspend fun update(connection: ServerConnection) =
        mutate { list -> list.map { if (it.id == connection.id) connection else it } }

    // Swap just the resolved base URL after a network-move rebase.
    suspend fun updateUrl(id: String, url: String) =
        mutate { list -> list.map { if (it.id == id) it.copy(url = url) else it } }

    // Replaces the whole Plex set after (re-)auth, preserving ids handled by caller.
    suspend fun replacePlexConnections(plex: List<ServerConnection>) =
        mutate { list -> list.filterNot { it.type == ConnectionType.PLEX } + plex }

    suspend fun removePlexConnections() =
        mutate { list -> list.filterNot { it.type == ConnectionType.PLEX } }

    suspend fun existingPlexConnectionID(machineIdentifier: String): String? =
        awaitLoaded().firstOrNull { it.type == ConnectionType.PLEX && it.userId == machineIdentifier }?.id

    private suspend fun mutate(transform: (List<ServerConnection>) -> List<ServerConnection>) {
        context.connectionDataStore.edit { prefs ->
            prefs[key] = json.encodeToString(transform(decode(prefs[key])))
        }
        refreshEvents.notifyConnectionsChanged()
    }
}

val List<ServerConnection>.libraryStyle: List<ServerConnection>
    get() = filter { it.isConnected && it.type.isLibraryStyle }

val List<ServerConnection>.mediaSources: List<ServerConnection>
    get() = filter {
        it.isConnected && (it.type.isLibraryStyle || it.type == ConnectionType.LOCAL || it.type == ConnectionType.WEBDAV ||
            it.type == ConnectionType.TORBOX || it.type == ConnectionType.PREMIUMIZE)
    }

val List<ServerConnection>.fileBrowser: List<ServerConnection>
    get() = filter { it.isConnected && !it.type.isLibraryStyle }

// Scrub raw JSON so entries from newer app versions survive the migration.
internal fun removeLegacyConnectAccessKeys(raw: String): String? {
    val entries = runCatching { Json.parseToJsonElement(raw) }.getOrNull() as? JsonArray ?: return null
    var changed = false
    val sanitized = entries.map { entry ->
        val connection = entry as? JsonObject ?: return@map entry
        if ((connection["type"] as? JsonPrimitive)?.content != "EMBY") return@map entry
        val metadata = connection["providerData"] as? JsonObject ?: return@map entry
        if ("connectAccessKey" !in metadata) return@map entry
        changed = true
        JsonObject(connection + ("providerData" to JsonObject(metadata - "connectAccessKey")))
    }
    return if (changed) JsonArray(sanitized).toString() else null
}
