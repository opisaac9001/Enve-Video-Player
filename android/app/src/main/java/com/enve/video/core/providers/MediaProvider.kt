package com.enve.video.core.providers

import com.enve.video.core.downloads.OfflinePlaybackProgress
import com.enve.video.core.downloads.OfflineProgressIdentity
import com.enve.video.providers.plex.PlexEpisode
import com.enve.video.providers.plex.PlexFullMetadata
import com.enve.video.providers.plex.PlexGenre
import com.enve.video.providers.plex.PlexHubItem
import com.enve.video.providers.plex.PlexLibrary
import com.enve.video.providers.plex.PlexLibrarySort
import com.enve.video.providers.plex.PlexSeason
import com.enve.video.providers.plex.PlexSortDirection
import com.enve.video.providers.plex.PlexVideoStream
import kotlinx.coroutines.flow.Flow
import kotlinx.coroutines.flow.flowOf

// An external (sidecar) subtitle stream that lives as its own file on the server.
// Downloaded next to the video so offline playback keeps the subtitle options.
data class SidecarSubtitle(
    val url: String,
    val ext: String,
    val language: String?,
    val displayTitle: String,
    val isForced: Boolean,
)

data class PlaybackStatus(
    val method: String,
    val detail: String? = null,
)

data class MediaDownloadRequest(
    val url: String,
    val extension: String,
    val headers: Map<String, String> = emptyMap(),
    val offlineProgressIdentity: OfflineProgressIdentity? = null,
)

// A server-chosen subtitle file the player side-loads (absolute source timestamps
// already shifted onto the player timeline by the provider).
data class PlaybackSubtitle(
    val url: String,
    val mimeType: String,
    val language: String?,
    val label: String,
)

// Positions the VM tracks are source positions: source = player + timelineOffsetMillis.
data class MediaPlaybackRequest(
    val url: String,
    val headers: Map<String, String> = emptyMap(),
    val timelineOffsetMillis: Long = 0,
    // Player position to seek to after load; null means the requested offset.
    val playerStartMillis: Long? = null,
    val sourceDurationMillis: Long? = null,
    // False when the transport can't seek locally; seeks go through seekPlayback.
    val canSeekAnywhere: Boolean = true,
    // The server picked and delivered the tracks; the player must not override them.
    val serverSelectsTracks: Boolean = false,
    val subtitle: PlaybackSubtitle? = null,
    // Authoritative subtitle menu and selection when the server only knows them after planning.
    val subtitleStreams: List<PlexVideoStream>? = null,
    val selectedSubtitleId: Int? = null,
)

enum class MediaMetadataKind { MOVIE, SERIES }

data class MediaMetadataMatch(
    val id: String,
    val kind: MediaMetadataKind,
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

data class MediaCatalogProgress(
    val scannedFolders: Int,
    val discoveredItems: Int,
    val isScanning: Boolean,
)

data class MediaMetadataBatchProgress(
    val completed: Int,
    val total: Int,
    val matched: Int,
    val failed: Int,
)

data class MediaCollection(
    val id: String,
    val title: String,
    val summary: String?,
    val thumbPath: String?,
    val artPath: String?,
    val childCount: Int?,
    val sourceTitle: String?,
)

interface MediaProvider {
    val connectionId: String
    val catalogProgress: Flow<MediaCatalogProgress?> get() = flowOf(null)

    suspend fun fetchLibraries(): List<PlexLibrary>
    suspend fun fetchOnDeck(limit: Int = 20): List<PlexHubItem>
    // Opt-in because not every backend can scope its resume feed to a library.
    val supportsLibraryOnDeck: Boolean get() = false
    suspend fun fetchLibraryOnDeck(library: PlexLibrary, limit: Int = 20): List<PlexHubItem> = emptyList()
    suspend fun fetchRecentlyAdded(limit: Int = 30): List<PlexHubItem>
    suspend fun fetchItems(
        library: PlexLibrary,
        sort: PlexLibrarySort,
        direction: PlexSortDirection,
        genreKey: String?,
        offset: Int,
        limit: Int,
    ): List<PlexHubItem>
    suspend fun fetchGenres(library: PlexLibrary): List<PlexGenre> = emptyList()
    suspend fun fetchCollections(limit: Int = 100): List<MediaCollection> = emptyList()
    suspend fun fetchCollectionItems(collectionId: String, offset: Int, limit: Int): List<PlexHubItem> = emptyList()
    suspend fun fetchSeasons(showRatingKey: String): List<PlexSeason>
    suspend fun fetchEpisodes(seasonRatingKey: String): List<PlexEpisode>
    suspend fun fetchAllEpisodes(showRatingKey: String): List<PlexEpisode>
    suspend fun search(query: String, limit: Int = 30): List<PlexHubItem>
    suspend fun fetchItem(ratingKey: String): PlexHubItem?
    suspend fun diagnosticDetails(): String? = null
    val supportsMetadataMatching: Boolean get() = false
    fun defaultMetadataMatchQuery(ratingKey: String): String = ""
    suspend fun searchMetadataMatches(query: String): List<MediaMetadataMatch> = emptyList()
    suspend fun applyMetadataMatch(ratingKey: String, match: MediaMetadataMatch) {}
    suspend fun clearMetadataMatch(ratingKey: String) {}
    val supportsAutomaticMetadataMatching: Boolean get() = false
    suspend fun applyBestMetadataMatches(
        onProgress: (MediaMetadataBatchProgress) -> Unit,
    ): MediaMetadataBatchProgress = MediaMetadataBatchProgress(0, 0, 0, 0)

    fun imageURL(path: String, width: Int, height: Int): String?

    suspend fun fetchFullMetadata(ratingKey: String, includeNextEpisode: Boolean): PlexFullMetadata?
    suspend fun playbackUrl(
        ratingKey: String,
        offsetMillis: Int,
        audioStreamId: Int?,
        subtitleStreamId: Int?,
        mediaSourceId: String? = null,
        subtitleOffsetMillis: Int = 0,
    ): String
    suspend fun playbackRequest(
        ratingKey: String,
        offsetMillis: Int,
        audioStreamId: Int?,
        subtitleStreamId: Int?,
        mediaSourceId: String? = null,
        subtitleOffsetMillis: Int = 0,
    ): MediaPlaybackRequest = MediaPlaybackRequest(
        playbackUrl(
            ratingKey,
            offsetMillis,
            audioStreamId,
            subtitleStreamId,
            mediaSourceId,
            subtitleOffsetMillis,
        ),
    )
    // Seeks a server-anchored timeline (canSeekAnywhere = false) to a source position.
    suspend fun seekPlayback(ratingKey: String, sourcePositionMillis: Int): MediaPlaybackRequest? = null
    // Tells the provider why the next playbackRequest is a recovery; networkLost means
    // the route itself didn't fail.
    fun notePlaybackFailure(ratingKey: String, networkLost: Boolean, errorCodeName: String) {}
    fun playbackStatus(ratingKey: String): PlaybackStatus? = null
    val supportsQualitySelection: Boolean get() = true
    // URL of the BIF trickplay index for scrubber thumbnails, or null if unsupported.
    fun thumbnailBifUrl(partId: Int): String? = null
    // Whether the source can hand out single-file downloads at all — iOS supportsDownload.
    val supportsDownload: Boolean get() = true
    // (url, file extension) for a single-file download, or null if unavailable.
    fun downloadInfo(ratingKey: String, partKey: String?): Pair<String, String>?
    suspend fun downloadRequest(ratingKey: String, partKey: String?): MediaDownloadRequest? =
        downloadInfo(ratingKey, partKey)?.let { (url, extension) -> MediaDownloadRequest(url, extension) }
    // External subtitle files to fetch next to the video so the download keeps its
    // subtitle options offline. Embedded tracks ride inside the media file.
    suspend fun subtitleSidecars(ratingKey: String): List<SidecarSubtitle> = emptyList()
    suspend fun reportPlaybackStart(ratingKey: String, offsetMillis: Int)
    suspend fun reportPlaybackProgress(ratingKey: String, offsetMillis: Int, durationMillis: Int, paused: Boolean = false)
    suspend fun reportPlaybackStop(ratingKey: String, offsetMillis: Int, durationMillis: Int)
    // Uploads queued offline observations made under [identity]; returns the event
    // ids the server applied. Unreturned events stay queued.
    suspend fun replayOfflineProgress(identity: OfflineProgressIdentity, events: List<OfflinePlaybackProgress>): Set<String> = emptySet()
    // Keeps a server-side transcode session alive while paused (Plex reaps idle
    // sessions). No-op for providers that direct-stream a static file.
    suspend fun pingPlaybackSession() {}

    suspend fun setWatched(ratingKey: String)
    suspend fun setUnwatched(ratingKey: String)

    val supportsServerScan: Boolean get() = false
    suspend fun refreshLibrary(libraryId: String) {}
    suspend fun refreshAllLibraries() {}
}
