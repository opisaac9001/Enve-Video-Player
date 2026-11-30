package com.enve.video.providers.files

import android.os.SystemClock
import com.enve.video.core.model.ConnectionType
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.providers.FileBrowserProvider
import com.enve.video.core.providers.FileNode
import com.enve.video.core.providers.MediaDownloadRequest
import com.enve.video.core.providers.MediaCatalogProgress
import com.enve.video.core.providers.MediaMetadataBatchProgress
import com.enve.video.core.providers.MediaMetadataKind
import com.enve.video.core.providers.MediaMetadataMatch
import com.enve.video.core.providers.MediaPlaybackRequest
import com.enve.video.core.providers.MediaProvider
import com.enve.video.core.providers.PlaybackStatus
import com.enve.video.providers.plex.PlexEpisode
import com.enve.video.providers.plex.PlexFullMetadata
import com.enve.video.providers.plex.PlexGenre
import com.enve.video.providers.plex.PlexHubItem
import com.enve.video.providers.plex.PlexLibrary
import com.enve.video.providers.plex.PlexLibraryKind
import com.enve.video.providers.plex.PlexLibrarySort
import com.enve.video.providers.plex.PlexMovie
import com.enve.video.providers.plex.PlexSeason
import com.enve.video.providers.plex.PlexSortDirection
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

class FileMediaProvider(
    private val connection: ServerConnection,
    private val files: FileBrowserProvider,
    private val playbackStore: FilePlaybackStore,
    private val metadataStore: FileMetadataStore,
    private val metadataService: ArrMetadataService,
) : MediaProvider {

    override val connectionId: String = connection.id
    private val _catalogProgress = MutableStateFlow<MediaCatalogProgress?>(null)
    override val catalogProgress: StateFlow<MediaCatalogProgress?> = _catalogProgress.asStateFlow()

    private data class CatalogItem(
        val ratingKey: String,
        val node: FileNode,
        val title: String,
        val year: Int?,
        val extension: String,
    )

    private val libraryId = "$connectionId-files"
    private val catalogMutex = Mutex()
    private var cachedAt = 0L
    private var cachedCatalog: List<CatalogItem> = emptyList()

    override suspend fun fetchLibraries(): List<PlexLibrary> {
        val items = catalog()
        return listOf(
            PlexLibrary(
                id = libraryId,
                title = connection.name,
                kind = PlexLibraryKind.MOVIE,
                artPath = null,
                thumbPath = null,
                itemCount = items.size,
            ),
        )
    }

    override suspend fun fetchOnDeck(limit: Int): List<PlexHubItem> {
        val progress = playbackStore.snapshot(connectionId)
        val metadata = metadataStore.snapshot(connectionId)
        return catalog().mapNotNull { item ->
            val record = progress[item.ratingKey] ?: return@mapNotNull null
            if (record.watched || record.durationMillis <= 0 || record.positionMillis < MINIMUM_RESUME_MILLIS ||
                record.positionMillis >= record.durationMillis * 0.95
            ) return@mapNotNull null
            item.toHub(record, metadata[item.ratingKey])
        }.sortedByDescending { it.lastViewedAt ?: 0L }.take(limit)
    }

    override suspend fun fetchRecentlyAdded(limit: Int): List<PlexHubItem> {
        val progress = playbackStore.snapshot(connectionId)
        val metadata = metadataStore.snapshot(connectionId)
        return catalog().take(limit).map { it.toHub(progress[it.ratingKey], metadata[it.ratingKey]) }
    }

    override suspend fun fetchItems(
        library: PlexLibrary,
        sort: PlexLibrarySort,
        direction: PlexSortDirection,
        genreKey: String?,
        offset: Int,
        limit: Int,
    ): List<PlexHubItem> {
        val progress = playbackStore.snapshot(connectionId)
        val metadata = metadataStore.snapshot(connectionId)
        val sorted = when (sort) {
            PlexLibrarySort.YEAR -> catalog().sortedBy { metadata[it.ratingKey]?.year ?: it.year ?: 0 }
            else -> catalog().sortedBy { (metadata[it.ratingKey]?.title ?: it.title).lowercase() }
        }.let { if (direction == PlexSortDirection.DESCENDING) it.reversed() else it }
        return sorted.drop(offset).take(limit).map { it.toHub(progress[it.ratingKey], metadata[it.ratingKey]) }
    }

    override suspend fun fetchGenres(library: PlexLibrary): List<PlexGenre> = emptyList()

    override suspend fun fetchSeasons(showRatingKey: String): List<PlexSeason> = emptyList()

    override suspend fun fetchEpisodes(seasonRatingKey: String): List<PlexEpisode> = emptyList()

    override suspend fun fetchAllEpisodes(showRatingKey: String): List<PlexEpisode> = emptyList()

    override suspend fun search(query: String, limit: Int): List<PlexHubItem> {
        val progress = playbackStore.snapshot(connectionId)
        val metadata = metadataStore.snapshot(connectionId)
        return catalog().asSequence()
            .filter { (metadata[it.ratingKey]?.title ?: it.title).contains(query, ignoreCase = true) }
            .take(limit)
            .map { it.toHub(progress[it.ratingKey], metadata[it.ratingKey]) }
            .toList()
    }

    override suspend fun fetchItem(ratingKey: String): PlexHubItem? {
        val item = catalog().firstOrNull { it.ratingKey == ratingKey } ?: return null
        return item.toHub(
            playbackStore.snapshot(connectionId)[ratingKey],
            metadataStore.snapshot(connectionId)[ratingKey],
        )
    }

    override suspend fun diagnosticDetails(): String = "${catalog().size} playable video files indexed"

    override val supportsMetadataMatching: Boolean = true

    override fun defaultMetadataMatchQuery(ratingKey: String): String {
        val item = cachedCatalog.firstOrNull { it.ratingKey == ratingKey } ?: return ""
        return metadataMatchQuery(item)
    }

    override suspend fun searchMetadataMatches(query: String): List<MediaMetadataMatch> {
        val year = Regex("\\b(19|20)\\d{2}\\b").find(query)?.value?.toIntOrNull()
        val cleanQuery = query.replace(Regex("\\b(19|20)\\d{2}\\b"), " ").replace(Regex("\\s+"), " ").trim()
        return metadataService.search(cleanQuery.ifBlank { query }, year)
    }

    override suspend fun applyMetadataMatch(ratingKey: String, match: MediaMetadataMatch) {
        metadataStore.save(connectionId, ratingKey, match)
    }

    override suspend fun clearMetadataMatch(ratingKey: String) {
        metadataStore.remove(connectionId, ratingKey)
    }

    override val supportsAutomaticMetadataMatching: Boolean = true

    override suspend fun applyBestMetadataMatches(
        onProgress: (MediaMetadataBatchProgress) -> Unit,
    ): MediaMetadataBatchProgress {
        val existing = metadataStore.snapshot(connectionId)
        val pending = catalog().filterNot { it.ratingKey in existing }
        var matched = 0
        var failed = 0
        onProgress(MediaMetadataBatchProgress(0, pending.size, 0, 0))
        pending.forEachIndexed { index, item ->
            currentCoroutineContext().ensureActive()
            val query = metadataMatchQuery(item)
            val matches = runCatching { metadataService.search(query, item.year) }.getOrDefault(emptyList())
            val preferredKind = if (SEASON_EPISODE.containsMatchIn(item.title)) {
                MediaMetadataKind.SERIES
            } else {
                MediaMetadataKind.MOVIE
            }
            val best = matches.firstOrNull { it.kind == preferredKind } ?: matches.firstOrNull()
            if (best == null) {
                failed += 1
            } else {
                metadataStore.save(connectionId, item.ratingKey, best)
                matched += 1
            }
            onProgress(MediaMetadataBatchProgress(index + 1, pending.size, matched, failed))
        }
        return MediaMetadataBatchProgress(pending.size, pending.size, matched, failed)
    }

    override fun imageURL(path: String, width: Int, height: Int): String? =
        path.takeIf { it.startsWith("https://") || it.startsWith("http://") }

    override suspend fun fetchFullMetadata(ratingKey: String, includeNextEpisode: Boolean): PlexFullMetadata? {
        val item = catalog().firstOrNull { it.ratingKey == ratingKey } ?: return null
        val progress = playbackStore.snapshot(connectionId)[ratingKey]
        val metadata = metadataStore.snapshot(connectionId)[ratingKey]
        return PlexFullMetadata(
            ratingKey = ratingKey,
            durationMillis = progress?.durationMillis ?: 0,
            viewOffsetMillis = progress?.positionMillis ?: 0,
            audioStreams = emptyList(),
            subtitleStreams = emptyList(),
            markers = emptyList(),
            chapters = emptyList(),
            nextEpisode = null,
            genres = metadata?.genres.orEmpty(),
            studio = metadata?.studio ?: connection.type.displayName,
            audienceRating = metadata?.audienceRating,
            container = item.extension,
            artworkPath = metadata?.posterUrl,
        )
    }

    override suspend fun playbackUrl(
        ratingKey: String,
        offsetMillis: Int,
        audioStreamId: Int?,
        subtitleStreamId: Int?,
        mediaSourceId: String?,
        subtitleOffsetMillis: Int,
    ): String {
        val item = catalog().first { it.ratingKey == ratingKey }
        return files.resolvePlayable(item.node) ?: item.node.ref
    }

    override suspend fun playbackRequest(
        ratingKey: String,
        offsetMillis: Int,
        audioStreamId: Int?,
        subtitleStreamId: Int?,
        mediaSourceId: String?,
        subtitleOffsetMillis: Int,
    ): MediaPlaybackRequest {
        val item = catalog().first { it.ratingKey == ratingKey }
        val request = files.resolveDownload(item.node)
        return if (request != null) {
            MediaPlaybackRequest(request.url, request.headers)
        } else {
            MediaPlaybackRequest(files.resolvePlayable(item.node) ?: item.node.ref)
        }
    }

    override fun playbackStatus(ratingKey: String): PlaybackStatus =
        PlaybackStatus("Direct play", connection.type.displayName)

    override val supportsQualitySelection: Boolean = false

    override val supportsDownload: Boolean get() = connection.type != ConnectionType.LOCAL

    override fun downloadInfo(ratingKey: String, partKey: String?): Pair<String, String>? = null

    override suspend fun downloadRequest(ratingKey: String, partKey: String?): MediaDownloadRequest? {
        if (!supportsDownload) return null
        val item = catalog().firstOrNull { it.ratingKey == ratingKey } ?: return null
        val request = files.resolveDownload(item.node) ?: return null
        return MediaDownloadRequest(request.url, item.extension, request.headers)
    }

    override suspend fun reportPlaybackStart(ratingKey: String, offsetMillis: Int) {
        val current = playbackStore.snapshot(connectionId)[ratingKey]
        playbackStore.update(connectionId, ratingKey, offsetMillis, current?.durationMillis ?: 0)
    }

    override suspend fun reportPlaybackProgress(
        ratingKey: String,
        offsetMillis: Int,
        durationMillis: Int,
        paused: Boolean,
    ) {
        playbackStore.update(connectionId, ratingKey, offsetMillis, durationMillis)
    }

    override suspend fun reportPlaybackStop(ratingKey: String, offsetMillis: Int, durationMillis: Int) {
        val watched = durationMillis > 0 && offsetMillis >= durationMillis * 0.95
        playbackStore.update(connectionId, ratingKey, if (watched) 0 else offsetMillis, durationMillis, watched)
    }

    override suspend fun setWatched(ratingKey: String) {
        playbackStore.setWatched(connectionId, ratingKey, true)
    }

    override suspend fun setUnwatched(ratingKey: String) {
        playbackStore.setWatched(connectionId, ratingKey, false)
    }

    private suspend fun catalog(): List<CatalogItem> = catalogMutex.withLock {
        val now = SystemClock.elapsedRealtime()
        if (cachedAt != 0L && now - cachedAt < CACHE_MILLIS) return@withLock cachedCatalog

        val videos = mutableListOf<FileNode>()
        val visitedFolders = mutableSetOf<String>()
        var lastProgressAt = 0L

        fun publishProgress(isScanning: Boolean, force: Boolean = false) {
            val timestamp = SystemClock.elapsedRealtime()
            if (!force && timestamp - lastProgressAt < 100L) return
            lastProgressAt = timestamp
            _catalogProgress.value = MediaCatalogProgress(
                scannedFolders = visitedFolders.size,
                discoveredItems = videos.size,
                isScanning = isScanning,
            )
        }

        publishProgress(isScanning = true, force = true)

        suspend fun walk(nodes: List<FileNode>, depth: Int) {
            if (depth > MAX_DEPTH || videos.size >= MAX_ITEMS || visitedFolders.size >= MAX_FOLDERS) return
            for (node in nodes) {
                if (videos.size >= MAX_ITEMS || visitedFolders.size >= MAX_FOLDERS) break
                if (node.isFolder) {
                    if (visitedFolders.add(node.id)) {
                        publishProgress(isScanning = true)
                        walk(runCatching { files.listFolder(node) }.getOrDefault(emptyList()), depth + 1)
                    }
                } else {
                    videos += node
                    publishProgress(isScanning = true)
                }
            }
        }

        try {
            walk(runCatching { files.listRoot() }.getOrDefault(emptyList()), 0)
            val ratingKeys = playbackStore.ratingKeys(connectionId, videos)
            cachedCatalog = videos.mapIndexed { index, node -> catalogItem(node, ratingKeys[index]) }
            cachedAt = now
            cachedCatalog
        } finally {
            publishProgress(isScanning = false, force = true)
        }
    }

    private fun metadataMatchQuery(item: CatalogItem): String {
        val yearStart = Regex("\\b(19|20)\\d{2}\\b").find(item.title)?.range?.first
        return item.title
            .let { title -> yearStart?.let(title::take) ?: title }
            .replace(RELEASE_NOISE, " ")
            .replace(Regex("\\s+"), " ")
            .trim()
            .ifBlank { item.title }
    }

    private fun catalogItem(node: FileNode, ratingKey: String): CatalogItem {
        val baseName = node.name.substringBeforeLast('.', node.name)
        val title = baseName.replace(Regex("[._]+"), " ").replace(Regex("\\s+"), " ").trim()
        val year = Regex("(?<!\\d)(19|20)\\d{2}(?!\\d)").find(title)?.value?.toIntOrNull()
        return CatalogItem(
            ratingKey = ratingKey,
            node = node,
            title = title.ifBlank { node.name },
            year = year,
            extension = node.name.substringAfterLast('.', "mp4").lowercase(),
        )
    }

    private fun CatalogItem.toHub(
        progress: FilePlaybackRecord?,
        metadata: FileMetadataRecord?,
    ): PlexHubItem {
        if (metadata?.kind == MediaMetadataKind.SERIES.name) {
            val episode = episodeIdentity(title)
            return PlexHubItem.Episode(
                PlexEpisode(
                    id = ratingKey,
                    ratingKey = ratingKey,
                    title = episode.title,
                    summary = metadata.summary,
                    index = episode.episode,
                    parentIndex = episode.season,
                    durationMillis = progress?.durationMillis,
                    viewOffsetMillis = progress?.positionMillis,
                    viewCount = if (progress?.watched == true) 1 else 0,
                    thumbPath = metadata.backdropUrl ?: metadata.posterUrl,
                    artPath = metadata.backdropUrl,
                    grandparentTitle = metadata.title,
                    grandparentRatingKey = null,
                    grandparentThumbPath = metadata.posterUrl,
                    parentTitle = episode.season?.let { "Season $it" },
                    partKey = node.ref,
                    addedAt = null,
                    lastViewedAt = progress?.lastViewedAt,
                    librarySectionID = libraryId,
                ),
            )
        }
        return PlexHubItem.Movie(
            PlexMovie(
                id = ratingKey,
                ratingKey = ratingKey,
                title = metadata?.title ?: title,
                year = metadata?.year ?: year,
                summary = metadata?.summary,
                contentRating = null,
                studio = metadata?.studio ?: connection.type.displayName,
                audienceRating = metadata?.audienceRating,
                criticRating = null,
                durationMillis = progress?.durationMillis,
                viewOffsetMillis = progress?.positionMillis,
                viewCount = if (progress?.watched == true) 1 else 0,
                thumbPath = metadata?.posterUrl,
                artPath = metadata?.backdropUrl,
                partKey = node.ref,
                addedAt = null,
                lastViewedAt = progress?.lastViewedAt,
                librarySectionID = libraryId,
                genres = metadata?.genres.orEmpty(),
            ),
        )
    }

    private data class EpisodeIdentity(val season: Int?, val episode: Int?, val title: String)

    private fun episodeIdentity(fileTitle: String): EpisodeIdentity {
        val match = SEASON_EPISODE.find(fileTitle)
        val season = (match?.groups?.get(1)?.value ?: match?.groups?.get(3)?.value)?.toIntOrNull()
        val episode = (match?.groups?.get(2)?.value ?: match?.groups?.get(4)?.value)?.toIntOrNull()
        val episodeTitle = match?.let {
            fileTitle.substring(it.range.last + 1)
                .replace(RELEASE_NOISE, " ")
                .replace(Regex("\\s+"), " ")
                .trim(' ', '-', '–', '—', '.')
        }.orEmpty()
        return EpisodeIdentity(
            season = season,
            episode = episode,
            title = episodeTitle.ifBlank {
                episode?.let { "Episode $it" } ?: fileTitle
            },
        )
    }

    private companion object {
        const val MAX_DEPTH = 10
        const val MAX_FOLDERS = 500
        const val MAX_ITEMS = 2_000
        const val CACHE_MILLIS = 5 * 60 * 1_000L
        const val MINIMUM_RESUME_MILLIS = 5_000
        val SEASON_EPISODE = Regex("\\b(?:S(\\d{1,2})[ ._-]*E(\\d{1,3})|(\\d{1,2})x(\\d{1,3}))\\b", RegexOption.IGNORE_CASE)
        val RELEASE_NOISE = Regex(
            "\\b(2160p|1080p|720p|480p|uhd|bluray|blu-ray|webrip|web-dl|hdtv|x26[45]|hevc|av1|hdr10?|dv|dovi|remux|aac|dts|atmos)\\b",
            RegexOption.IGNORE_CASE,
        )
    }
}
