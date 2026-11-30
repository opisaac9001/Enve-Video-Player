package com.enve.video.providers.files

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import com.enve.video.core.providers.FileNode
import dagger.hilt.android.qualifiers.ApplicationContext
import java.util.UUID
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.first
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

@Serializable
data class FilePlaybackRecord(
    val connectionId: String,
    val ratingKey: String,
    val positionMillis: Int = 0,
    val durationMillis: Int = 0,
    val lastViewedAt: Long? = null,
    val watched: Boolean = false,
)

private val Context.filePlaybackDataStore: DataStore<Preferences> by preferencesDataStore(name = "enve_file_playback")

@Singleton
class FilePlaybackStore internal constructor(
    private val dataStore: DataStore<Preferences>,
) {
    @Inject constructor(@ApplicationContext context: Context) : this(context.filePlaybackDataStore)

    private val key = stringPreferencesKey("records_json")
    private val json = Json { ignoreUnknownKeys = true }

    suspend fun snapshot(connectionId: String): Map<String, FilePlaybackRecord> =
        decode(dataStore.data.first()[key])
            .filter { it.connectionId == connectionId }
            .associateBy { it.ratingKey }

    suspend fun ratingKeys(connectionId: String, nodes: List<FileNode>): List<String> {
        val keys = nodes.map { UUID.nameUUIDFromBytes("$connectionId:${it.id}".toByteArray()).toString() }.toMutableList()
        val stableIds = nodes.mapIndexedNotNull { index, node ->
            node.stableProviderId?.takeIf { it.isNotBlank() }?.let { index to it }
        }
        if (stableIds.isEmpty()) return keys
        val preference = identityKey(connectionId)
        val existing: Map<String, String> = dataStore.data.first()[preference]
            ?.let { json.decodeFromString(it) } ?: emptyMap()
        if (stableIds.all { (_, id) -> id in existing }) {
            stableIds.forEach { (index, id) -> keys[index] = existing.getValue(id) }
            return keys
        }
        dataStore.edit { prefs ->
            val saved: Map<String, String> = prefs[preference]?.let { json.decodeFromString(it) } ?: emptyMap()
            val identities = saved.toMutableMap()
            stableIds.forEach { (index, id) ->
                // Keep the first observed legacy key so existing progress and metadata remain attached.
                keys[index] = identities.getOrPut(id) { keys[index] }
            }
            if (identities != saved) prefs[preference] = json.encodeToString(identities)
        }
        return keys
    }

    suspend fun update(
        connectionId: String,
        ratingKey: String,
        positionMillis: Int,
        durationMillis: Int,
        watched: Boolean? = null,
    ) {
        mutate { records ->
            val existing = records.firstOrNull { it.connectionId == connectionId && it.ratingKey == ratingKey }
            val next = (existing ?: FilePlaybackRecord(connectionId, ratingKey)).copy(
                positionMillis = positionMillis.coerceAtLeast(0),
                durationMillis = durationMillis.coerceAtLeast(0),
                lastViewedAt = System.currentTimeMillis() / 1000,
                watched = watched ?: existing?.watched ?: false,
            )
            records.filterNot { it.connectionId == connectionId && it.ratingKey == ratingKey } + next
        }
    }

    suspend fun setWatched(connectionId: String, ratingKey: String, watched: Boolean) {
        val existing = snapshot(connectionId)[ratingKey]
        update(
            connectionId = connectionId,
            ratingKey = ratingKey,
            positionMillis = if (watched) 0 else existing?.positionMillis ?: 0,
            durationMillis = existing?.durationMillis ?: 0,
            watched = watched,
        )
    }

    suspend fun removeConnection(connectionId: String) {
        dataStore.edit { prefs ->
            prefs[key] = json.encodeToString(decode(prefs[key]).filterNot { it.connectionId == connectionId })
            prefs.remove(identityKey(connectionId))
        }
    }

    private fun identityKey(connectionId: String) = stringPreferencesKey("identities_$connectionId")

    private fun decode(raw: String?): List<FilePlaybackRecord> {
        if (raw.isNullOrEmpty()) return emptyList()
        return runCatching { json.decodeFromString<List<FilePlaybackRecord>>(raw) }.getOrDefault(emptyList())
    }

    private suspend fun mutate(transform: (List<FilePlaybackRecord>) -> List<FilePlaybackRecord>) {
        dataStore.edit { prefs ->
            prefs[key] = json.encodeToString(transform(decode(prefs[key])))
        }
    }
}
