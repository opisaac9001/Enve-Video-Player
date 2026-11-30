package com.enve.video.core.downloads

import android.content.Context
import androidx.datastore.core.DataStore
import androidx.datastore.preferences.core.Preferences
import androidx.datastore.preferences.core.edit
import androidx.datastore.preferences.core.stringPreferencesKey
import androidx.datastore.preferences.preferencesDataStore
import dagger.hilt.android.qualifiers.ApplicationContext
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.distinctUntilChanged
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.first
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.serialization.Serializable
import kotlinx.serialization.encodeToString
import kotlinx.serialization.json.Json

enum class DownloadStatus { PENDING, DOWNLOADING, COMPLETED, FAILED }

// A downloaded external subtitle file, side-loaded at offline playback.
@Serializable
data class DownloadedSubtitle(
    val path: String,
    val language: String? = null,
    val displayTitle: String,
    val isForced: Boolean = false,
)

@Serializable
data class DownloadRecord(
    val ratingKey: String,
    val connectionId: String,
    val title: String,
    val subtitle: String? = null,
    val thumbPath: String? = null,
    val localPath: String? = null,
    val status: DownloadStatus = DownloadStatus.PENDING,
    val progress: Float = 0f,
    val resumeMillis: Int = 0,
    val subtitles: List<DownloadedSubtitle> = emptyList(),
    // Defaults keep records written by older builds decodable.
    val librarySectionID: String? = null,
    val libraryItemRatingKey: String? = null,
    // Server-relative part path only; signed URLs are rebuilt from the provider on retry.
    val partKey: String? = null,
    val statusMessage: String? = null,
    val transferId: String? = null,
    // Strong ETag or Last-Modified of the entity the partial file belongs to.
    val validator: String? = null,
    // Null for legacy and non-replaying downloads: their progress stays local.
    val offlineProgressIdentity: OfflineProgressIdentity? = null,
)

// A completed download reduced to what a library grid needs to match it.
data class DownloadIdentity(
    val connectionId: String,
    val librarySectionID: String?,
    val ratingKey: String,
    val legacySeriesTitle: String?,
)

private val Context.downloadDataStore: DataStore<Preferences> by preferencesDataStore(name = "enve_video_downloads")
private val episodeSubtitle = Regex("""^S\d+E\d+ · """)

@Singleton
class DownloadStore @Inject constructor(
    @ApplicationContext private val context: Context,
) {
    private val key = stringPreferencesKey("downloads_json")
    private val json = Json { ignoreUnknownKeys = true }
    private val scope = CoroutineScope(SupervisorJob() + Dispatchers.IO)

    private val persisted = context.downloadDataStore.data.map { decode(it[key]) }

    val downloads: StateFlow<List<DownloadRecord>> = persisted
        .stateIn(scope, SharingStarted.Eagerly, emptyList())

    // Backed by DataStore directly so a new collector sees a just-committed record
    // rather than the StateFlow's possibly-lagging value.
    val activeDownloads: Flow<List<DownloadRecord>> = persisted
        .map { list -> list.filter { it.status == DownloadStatus.PENDING || it.status == DownloadStatus.DOWNLOADING } }
        .distinctUntilChanged()

    // Excludes progress changes so active downloads do not churn library grids.
    val completedIdentities: StateFlow<List<DownloadIdentity>> = downloads
        .map { list ->
            list.filter { it.status == DownloadStatus.COMPLETED }
                .map { record ->
                    DownloadIdentity(
                        connectionId = record.connectionId,
                        librarySectionID = record.librarySectionID,
                        ratingKey = record.libraryItemRatingKey ?: record.ratingKey,
                        legacySeriesTitle = record.title.takeIf {
                            record.librarySectionID == null && record.subtitle?.contains(episodeSubtitle) == true
                        },
                    )
                }
        }
        .distinctUntilChanged()
        .stateIn(scope, SharingStarted.Eagerly, emptyList())

    private fun decode(raw: String?): List<DownloadRecord> {
        if (raw.isNullOrEmpty()) return emptyList()
        return runCatching { json.decodeFromString<List<DownloadRecord>>(raw) }.getOrDefault(emptyList())
    }

    // Reads the persisted list directly, bypassing the Eagerly-shared StateFlow's
    // initial empty value (which isn't yet populated at cold start).
    suspend fun current(): List<DownloadRecord> =
        decode(context.downloadDataStore.data.first()[key])

    // Identity is (connectionId, ratingKey): two servers can share a ratingKey,
    // so a bare ratingKey would let one server's download clobber the other's.
    fun completed(connectionId: String, ratingKey: String): DownloadRecord? =
        downloads.value.firstOrNull { it.connectionId == connectionId && it.ratingKey == ratingKey && it.status == DownloadStatus.COMPLETED }

    fun record(connectionId: String, ratingKey: String): DownloadRecord? =
        downloads.value.firstOrNull { it.connectionId == connectionId && it.ratingKey == ratingKey }

    suspend fun claim(connectionId: String, ratingKey: String, transferId: String, seed: DownloadRecord?): DownloadRecord? =
        mutate { list ->
            val existing = list.firstOrNull { it.matches(connectionId, ratingKey) }
            val claimed = when {
                existing?.status == DownloadStatus.COMPLETED -> null
                seed == null -> existing?.copy(status = DownloadStatus.PENDING, statusMessage = null, transferId = transferId)
                else -> seed.copy(
                    status = DownloadStatus.PENDING,
                    progress = existing?.progress ?: 0f,
                    resumeMillis = existing?.resumeMillis ?: seed.resumeMillis,
                    statusMessage = null,
                    transferId = transferId,
                    validator = existing?.validator,
                )
            } ?: return@mutate list to null
            val updated = if (existing == null) list + claimed else list.map { if (it === existing) claimed else it }
            updated to claimed
        }

    // Applies only while [transferId] still owns the record, so a cancelled or
    // superseded transfer can never resurrect or overwrite it.
    suspend fun updateTransfer(
        connectionId: String,
        ratingKey: String,
        transferId: String?,
        transform: (DownloadRecord) -> DownloadRecord,
    ): DownloadRecord? = mutate { list ->
        val owned = list.firstOrNull { it.matches(connectionId, ratingKey) && it.transferId == transferId }
            ?: return@mutate list to null
        val updated = transform(owned)
        list.map { if (it === owned) updated else it } to updated
    }

    suspend fun removeTransfer(connectionId: String, ratingKey: String, transferId: String?): DownloadRecord? =
        mutate { list ->
            val owned = list.firstOrNull { it.matches(connectionId, ratingKey) && it.transferId == transferId }
                ?: return@mutate list to null
            list.filterNot { it === owned } to owned
        }

    // Offline resume position; the player resets it to 0 at end-of-file.
    suspend fun updateResumePosition(connectionId: String, ratingKey: String, millis: Long) = mutate { list ->
        list.map {
            if (it.matches(connectionId, ratingKey)) it.copy(resumeMillis = millis.coerceAtLeast(0).toInt()) else it
        } to Unit
    }

    suspend fun updateOfflineResume(event: OfflinePlaybackProgress) = mutate { list ->
        list.map { it.withOfflineProgress(event) } to Unit
    }

    private suspend fun <T> mutate(transform: (List<DownloadRecord>) -> Pair<List<DownloadRecord>, T>): T {
        var result: Pair<List<DownloadRecord>, T>? = null
        context.downloadDataStore.edit { prefs ->
            val transformed = transform(decode(prefs[key]))
            prefs[key] = json.encodeToString(transformed.first)
            result = transformed
        }
        return result!!.second
    }
}

private fun DownloadRecord.matches(connectionId: String, ratingKey: String) =
    this.connectionId == connectionId && this.ratingKey == ratingKey

internal fun DownloadRecord.withOfflineProgress(event: OfflinePlaybackProgress): DownloadRecord {
    if (offlineProgressIdentity != event.identity || ratingKey != event.itemId || connectionId != event.identity.connectionId) return this
    val nearEnd = event.durationMillis > 0 && event.positionMillis >= event.durationMillis - 30_000
    return copy(resumeMillis = if (nearEnd) 0 else event.positionMillis.coerceIn(0, Int.MAX_VALUE.toLong()).toInt())
}
