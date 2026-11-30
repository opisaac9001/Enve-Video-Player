package com.enve.video.providers.plex

import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.providers.MediaCollection
import com.enve.video.core.providers.MediaProvider
import com.enve.video.core.providers.PlaybackStatus
import com.enve.video.core.security.CredentialVault
import com.enve.video.providers.plex.PlexVideoService.ActiveConnection
import com.enve.video.providers.plex.PlexFullMetadata
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.coroutineScope

class PlexMediaProvider(
    private val connection: ServerConnection,
    private val service: PlexVideoService,
    private val vault: CredentialVault,
    private val connectionStore: ConnectionStore,
) : MediaProvider {

    override val connectionId: String = connection.id

    // Namespace every id this provider emits with its connection id so two Plex
    // servers on one device can't collide on small-integer ratingKeys/section
    // keys. ratingKeys stay RAW — they cross back to the service on playback,
    // reporting, and hub-item taps (routes carry connectionId separately).
    private val idPrefix: String = "$connectionId:"

    private fun scopedId(id: String): String = if (id.startsWith(idPrefix)) id else idPrefix + id

    private fun rawId(id: String): String = if (id.startsWith(idPrefix)) id.removePrefix(idPrefix) else id

    private fun scoped(library: PlexLibrary): PlexLibrary = library.copy(id = scopedId(library.id))

    private fun raw(library: PlexLibrary): PlexLibrary = library.copy(id = rawId(library.id))

    private fun scoped(collection: MediaCollection): MediaCollection = collection.copy(id = scopedId(collection.id))

    // Section IDs use the same per-connection scope as library IDs.
    private fun scoped(movie: PlexMovie): PlexMovie =
        movie.copy(id = scopedId(movie.id), librarySectionID = movie.librarySectionID?.let(::scopedId))

    private fun scoped(show: PlexShow): PlexShow =
        show.copy(id = scopedId(show.id), librarySectionID = show.librarySectionID?.let(::scopedId))

    private fun scoped(season: PlexSeason): PlexSeason = season.copy(id = scopedId(season.id))

    private fun scoped(episode: PlexEpisode): PlexEpisode =
        episode.copy(id = scopedId(episode.id), librarySectionID = episode.librarySectionID?.let(::scopedId))

    private fun scoped(item: PlexHubItem): PlexHubItem = when (item) {
        is PlexHubItem.Movie -> PlexHubItem.Movie(scoped(item.movie))
        is PlexHubItem.Episode -> PlexHubItem.Episode(scoped(item.episode))
        is PlexHubItem.Show -> PlexHubItem.Show(scoped(item.show))
    }

    private fun conn(): ActiveConnection {
        val token = vault.token(connection.id) ?: vault.plexAccountToken ?: ""
        // Read the freshest URL: a rebase persists a moved server here, and this
        // cached provider must pick it up without an app restart.
        val url = connectionStore.connections.value
            ?.firstOrNull { it.id == connection.id }?.url ?: connection.url
        return ActiveConnection(
            serverUrl = url,
            token = token,
            machineIdentifier = connection.userId,
            connectionId = connection.id,
        )
    }

    override suspend fun fetchLibraries(): List<PlexLibrary> = service.fetchLibraries(conn()).map(::scoped)

    override suspend fun fetchOnDeck(limit: Int): List<PlexHubItem> = service.fetchOnDeck(conn(), limit).map(::scoped)

    override val supportsLibraryOnDeck: Boolean = true

    override suspend fun fetchLibraryOnDeck(library: PlexLibrary, limit: Int): List<PlexHubItem> =
        service.fetchLibraryOnDeck(conn(), rawId(library.id), limit).map(::scoped)

    // Merge per-video-library feeds; the global endpoint drowns in albums on
    // servers that also host music/audiobooks.
    override suspend fun fetchRecentlyAdded(limit: Int): List<PlexHubItem> = coroutineScope {
        val c = conn()
        val videoLibraries = service.fetchLibraries(c).filter { it.kind.isVideo }
        videoLibraries.map { lib ->
            async { runCatching { service.fetchRecentlyAdded(c, lib.id, limit) }.getOrDefault(emptyList()) }
        }.awaitAll()
            .flatten()
            .sortedByDescending { it.addedAt ?: 0L }
            .take(limit)
            .map(::scoped)
    }

    override suspend fun fetchItems(
        library: PlexLibrary,
        sort: PlexLibrarySort,
        direction: PlexSortDirection,
        genreKey: String?,
        offset: Int,
        limit: Int,
    ): List<PlexHubItem> =
        service.fetchAllItems(conn(), raw(library), sort, direction, genreKey, offset, limit).map(::scoped)

    override suspend fun fetchGenres(library: PlexLibrary): List<PlexGenre> = service.fetchGenres(conn(), raw(library))

    override suspend fun fetchCollections(limit: Int): List<MediaCollection> =
        service.fetchCollections(conn(), limit).map(::scoped)

    override suspend fun fetchCollectionItems(collectionId: String, offset: Int, limit: Int): List<PlexHubItem> =
        service.fetchCollectionItems(conn(), rawId(collectionId), offset, limit).map(::scoped)

    override suspend fun fetchSeasons(showRatingKey: String): List<PlexSeason> = service.fetchSeasons(conn(), showRatingKey).map(::scoped)

    override suspend fun fetchEpisodes(seasonRatingKey: String): List<PlexEpisode> = service.fetchEpisodes(conn(), seasonRatingKey).map(::scoped)

    override suspend fun fetchAllEpisodes(showRatingKey: String): List<PlexEpisode> = service.fetchAllEpisodes(conn(), showRatingKey).map(::scoped)

    override suspend fun search(query: String, limit: Int): List<PlexHubItem> = service.search(conn(), query, limit).map(::scoped)

    override suspend fun fetchItem(ratingKey: String): PlexHubItem? = service.fetchHubItem(conn(), ratingKey)?.let(::scoped)

    override fun imageURL(path: String, width: Int, height: Int): String? =
        service.transcodedImageURL(conn(), path, width, height)

    override suspend fun fetchFullMetadata(ratingKey: String, includeNextEpisode: Boolean): PlexFullMetadata? =
        service.fetchFullMetadata(conn(), ratingKey, includeNextEpisode)

    private var lastPlaybackStatus: PlaybackStatus? = null

    override suspend fun playbackUrl(
        ratingKey: String,
        offsetMillis: Int,
        audioStreamId: Int?,
        subtitleStreamId: Int?,
        mediaSourceId: String?,
        subtitleOffsetMillis: Int,
    ): String {
        val quality = service.currentQuality()
        lastPlaybackStatus = if (quality.maxBitrateKbps > 0) {
            PlaybackStatus("Transcode", quality.displayName)
        } else {
            PlaybackStatus("Direct Stream", "Universal HLS")
        }
        return service.preparePlaybackUrl(conn(), ratingKey, offsetMillis, audioStreamId, subtitleStreamId, subtitleOffsetMillis)
    }

    override fun playbackStatus(ratingKey: String): PlaybackStatus? = lastPlaybackStatus

    override fun thumbnailBifUrl(partId: Int): String? = service.bifUrl(conn(), partId)

    override fun downloadInfo(ratingKey: String, partKey: String?): Pair<String, String>? =
        service.downloadInfo(conn(), ratingKey, partKey)

    override suspend fun subtitleSidecars(ratingKey: String): List<com.enve.video.core.providers.SidecarSubtitle> =
        service.externalSubtitles(conn(), ratingKey)

    override suspend fun pingPlaybackSession() = service.pingTranscodeSession(conn())

    override suspend fun reportPlaybackStart(ratingKey: String, offsetMillis: Int) =
        service.reportTimeline(conn(), ratingKey, "playing", offsetMillis, null)

    override suspend fun reportPlaybackProgress(ratingKey: String, offsetMillis: Int, durationMillis: Int, paused: Boolean) =
        service.reportTimeline(conn(), ratingKey, if (paused) "paused" else "playing", offsetMillis, durationMillis)

    override suspend fun reportPlaybackStop(ratingKey: String, offsetMillis: Int, durationMillis: Int) {
        val connection = conn()
        val sessionId = service.activeTranscodeSessionId(connection)
        service.reportTimeline(connection, ratingKey, "stopped", offsetMillis, durationMillis)
        service.stopTranscodeSession(connection, sessionId)
    }

    override suspend fun setWatched(ratingKey: String) = service.setWatched(conn(), ratingKey)

    override suspend fun setUnwatched(ratingKey: String) = service.setUnwatched(conn(), ratingKey)

    override val supportsServerScan: Boolean = true

    override suspend fun refreshLibrary(libraryId: String) = service.refreshLibrary(conn(), rawId(libraryId))

    override suspend fun refreshAllLibraries() = service.refreshAllLibraries(conn())
}
