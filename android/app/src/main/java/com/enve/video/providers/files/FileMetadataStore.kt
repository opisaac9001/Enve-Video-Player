package com.enve.video.providers.files

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import com.enve.video.core.providers.MediaMetadataMatch
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.first
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

@Serializable
data class FileMetadataRecord(
    val connectionId: String,
    val ratingKey: String,
    val providerId: String,
    val kind: String,
    val title: String,
    val year: Int?,
    val summary: String?,
    val posterUrl: String?,
    val backdropUrl: String?,
    val genres: List<String>,
    val studio: String?,
    val audienceRating: Double?,
    val source: String,
)

private val Context.fileMetadataDataStore: DataStore<Preferences> by preferencesDataStore(name = "enve_file_metadata")

@Singleton
class FileMetadataStore @Inject constructor(
    @ApplicationContext private val context: Context,
) {
    private val key = stringPreferencesKey("matches_json")
    private val json = Json { ignoreUnknownKeys = true }

    suspend fun snapshot(connectionId: String): Map<String, FileMetadataRecord> =
        decode(context.fileMetadataDataStore.data.first()[key])
            .filter { it.connectionId == connectionId }
            .associateBy { it.ratingKey }

    suspend fun save(connectionId: String, ratingKey: String, match: MediaMetadataMatch) {
        mutate { records ->
            records.filterNot { it.connectionId == connectionId && it.ratingKey == ratingKey } +
                FileMetadataRecord(
                    connectionId = connectionId,
                    ratingKey = ratingKey,
                    providerId = match.id,
                    kind = match.kind.name,
                    title = match.title,
                    year = match.year,
                    summary = match.summary,
                    posterUrl = match.posterUrl,
                    backdropUrl = match.backdropUrl,
                    genres = match.genres,
                    studio = match.studio,
                    audienceRating = match.audienceRating,
                    source = match.source,
                )
        }
    }

    suspend fun remove(connectionId: String, ratingKey: String) {
        mutate { records ->
            records.filterNot { it.connectionId == connectionId && it.ratingKey == ratingKey }
        }
    }

    suspend fun removeConnection(connectionId: String) {
        mutate { records -> records.filterNot { it.connectionId == connectionId } }
    }

    private fun decode(raw: String?): List<FileMetadataRecord> {
        if (raw.isNullOrEmpty()) return emptyList()
        return runCatching { json.decodeFromString<List<FileMetadataRecord>>(raw) }.getOrDefault(emptyList())
    }

    private suspend fun mutate(transform: (List<FileMetadataRecord>) -> List<FileMetadataRecord>) {
        context.fileMetadataDataStore.edit { prefs ->
            prefs[key] = json.encodeToString(transform(decode(prefs[key])))
        }
    }
}
