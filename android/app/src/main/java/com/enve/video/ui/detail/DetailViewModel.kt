package com.enve.video.ui.detail

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.downloads.DownloadManager
import com.enve.video.core.downloads.DownloadStatus
import com.enve.video.core.downloads.DownloadRecord
import com.enve.video.core.downloads.DownloadStore
import com.enve.video.core.playback.PlaybackEvents
import com.enve.video.core.providers.MediaProvider
import com.enve.video.core.providers.MediaMetadataMatch
import com.enve.video.core.providers.ProviderRegistry
import com.enve.video.core.providers.RefreshEvents
import com.enve.video.providers.plex.PlexEpisode
import com.enve.video.providers.plex.PlexHubItem
import com.enve.video.providers.plex.PlexSeason
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

data class DetailUiState(
    val isLoading: Boolean = true,
    val item: PlexHubItem? = null,
    val fullMeta: com.enve.video.providers.plex.PlexFullMetadata? = null,
    val seasons: List<PlexSeason> = emptyList(),
    val episodes: List<PlexEpisode> = emptyList(),
    val nextUp: PlexEpisode? = null,
    val prevEpisode: PlexEpisode? = null,
    val nextEpisode: PlexEpisode? = null,
    val library: com.enve.video.providers.plex.PlexLibrary? = null,
    val errorText: String? = null,
    val supportsDownload: Boolean = true,
    val supportsMetadataMatching: Boolean = false,
    val metadataQuery: String = "",
    val metadataMatches: List<MediaMetadataMatch> = emptyList(),
    val metadataSearching: Boolean = false,
    val metadataError: String? = null,
)

@HiltViewModel
class DetailViewModel @Inject constructor(
    private val connectionStore: ConnectionStore,
    private val registry: ProviderRegistry,
    private val playbackEvents: PlaybackEvents,
    private val refreshEvents: RefreshEvents,
    private val downloadManager: DownloadManager,
    val downloadStore: DownloadStore,
) : ViewModel() {

    private val _state = MutableStateFlow(DetailUiState())
    val state: StateFlow<DetailUiState> = _state.asStateFlow()

    private var provider: MediaProvider? = null
    private var connId: String = ""

    // What to silently re-fetch when a playback session ends or watched state
    // changes anywhere (resume bars/watched badges).
    private var silentRefresh: (suspend () -> Unit)? = null

    init {
        viewModelScope.launch {
            playbackEvents.sessionEnded.collect { silentRefresh?.invoke() }
        }
        viewModelScope.launch {
            refreshEvents.watchedStateChanged.collect { silentRefresh?.invoke() }
        }
    }

    fun imageURL(path: String?, width: Int, height: Int): String? {
        if (path == null) return null
        return provider?.imageURL(path, width, height)
    }

    private suspend fun resolveProvider(connectionId: String): MediaProvider? {
        connId = connectionId
        provider?.let { return it }
        val connection = connectionStore.awaitLoaded().firstOrNull { it.id == connectionId }
        return connection?.let { registry.mediaProvider(it) }.also { provider = it }
    }

    fun download(item: PlexHubItem) {
        viewModelScope.launch {
            val p = resolveProvider(connId) ?: return@launch
            if (!p.supportsDownload) return@launch
            val existing = downloadStore.current().firstOrNull { it.connectionId == connId && it.ratingKey == item.ratingKey }
            if (existing != null) {
                if (existing.status == DownloadStatus.FAILED) downloadManager.retry(connId, item.ratingKey)
                else downloadManager.cancel(connId, item.ratingKey)
                return@launch
            }
            val partKey = when (item) {
                is PlexHubItem.Movie -> item.movie.partKey
                is PlexHubItem.Episode -> item.episode.partKey
                else -> null
            }
            downloadManager.enqueue(
                DownloadRecord(
                    ratingKey = item.ratingKey,
                    connectionId = connId,
                    title = item.title,
                    subtitle = item.subtitle,
                    thumbPath = item.thumbnailKey,
                    librarySectionID = item.librarySectionID,
                    libraryItemRatingKey = when (item) {
                        is PlexHubItem.Episode -> item.episode.grandparentRatingKey ?: item.ratingKey
                        else -> item.ratingKey
                    },
                    partKey = partKey,
                ),
            )
        }
    }

    // Item detail: fetch the item, plus seasons when it's a show.
    suspend fun loadItem(connectionId: String, ratingKey: String) {
        silentRefresh = { loadItem(connectionId, ratingKey) }
        val p = resolveProvider(connectionId)
        if (p == null) {
            _state.value = DetailUiState(isLoading = false, errorText = "Source not found.")
            return
        }
        val item = runCatching { p.fetchItem(ratingKey) }.getOrNull()
        if (item == null) {
            _state.value = DetailUiState(isLoading = false, errorText = "Item not found.")
            return
        }
        val seasons = if (item is PlexHubItem.Show) {
            runCatching { p.fetchSeasons(item.ratingKey) }.getOrDefault(emptyList())
        } else emptyList()
        val nextUp = if (item is PlexHubItem.Show) {
            val episodes = runCatching { p.fetchAllEpisodes(item.ratingKey) }.getOrDefault(emptyList())
            nextUpEpisode(episodes)
        } else null

        // Episode prev/next within its show, for the in-episode nav row.
        var prev: PlexEpisode? = null
        var next: PlexEpisode? = null
        if (item is PlexHubItem.Episode && item.episode.grandparentRatingKey != null) {
            val all = runCatching { p.fetchAllEpisodes(item.episode.grandparentRatingKey!!) }.getOrDefault(emptyList())
            val idx = all.indexOfFirst { it.ratingKey == ratingKey }
            if (idx > 0) prev = all[idx - 1]
            if (idx >= 0 && idx + 1 < all.size) next = all[idx + 1]
        }

        // Full metadata (cast, director/writer, quality, rating) for the rich
        // detail body. Episodes don't need next-episode here.
        val fullMeta = runCatching { p.fetchFullMetadata(ratingKey, includeNextEpisode = false) }.getOrNull()

        _state.value = DetailUiState(
            isLoading = false, item = item, fullMeta = fullMeta, seasons = seasons,
            nextUp = nextUp, prevEpisode = prev, nextEpisode = next,
            library = item.librarySectionID?.let { libraryId ->
                runCatching { p.fetchLibraries().firstOrNull { it.id == libraryId } }.getOrNull()
            },
            supportsDownload = p.supportsDownload,
            supportsMetadataMatching = p.supportsMetadataMatching,
        )
    }

    fun startMetadataMatch() {
        val p = provider ?: return
        val item = _state.value.item ?: return
        val query = p.defaultMetadataMatchQuery(item.ratingKey).ifBlank { item.title }
        _state.value = _state.value.copy(
            metadataQuery = query,
            metadataMatches = emptyList(),
            metadataError = null,
        )
        searchMetadata(query)
    }

    fun searchMetadata(query: String) {
        val p = provider ?: return
        _state.value = _state.value.copy(
            metadataQuery = query,
            metadataSearching = true,
            metadataError = null,
        )
        viewModelScope.launch {
            runCatching { p.searchMetadataMatches(query.trim()) }
                .onSuccess { matches ->
                    _state.value = _state.value.copy(
                        metadataMatches = matches,
                        metadataSearching = false,
                        metadataError = if (matches.isEmpty()) "No matches found." else null,
                    )
                }
                .onFailure {
                    _state.value = _state.value.copy(
                        metadataMatches = emptyList(),
                        metadataSearching = false,
                        metadataError = "Couldn't reach the metadata service.",
                    )
                }
        }
    }

    fun applyMetadataMatch(match: MediaMetadataMatch) {
        val p = provider ?: return
        val item = _state.value.item ?: return
        viewModelScope.launch {
            p.applyMetadataMatch(item.ratingKey, match)
            refreshEvents.notifyWatchedStateChanged()
            loadItem(connId, item.ratingKey)
        }
    }

    fun clearMetadataMatch() {
        val p = provider ?: return
        val item = _state.value.item ?: return
        viewModelScope.launch {
            p.clearMetadataMatch(item.ratingKey)
            refreshEvents.notifyWatchedStateChanged()
            loadItem(connId, item.ratingKey)
        }
    }

    // First in-progress episode, else first unwatched, else episode 1 — iOS logic.
    private fun nextUpEpisode(episodes: List<PlexEpisode>): PlexEpisode? {
        episodes.firstOrNull { it.hasResume }?.let { return it }
        episodes.firstOrNull { !it.isWatched }?.let { return it }
        return episodes.firstOrNull()
    }

    fun playRandomEpisode(connectionId: String, showRatingKey: String, onPick: (PlexEpisode) -> Unit) {
        viewModelScope.launch {
            val p = resolveProvider(connectionId) ?: return@launch
            val episodes = runCatching { p.fetchAllEpisodes(showRatingKey) }.getOrDefault(emptyList())
            episodes.randomOrNull()?.let(onPick)
        }
    }

    // Season detail: fetch the episode list.
    suspend fun loadSeason(connectionId: String, seasonRatingKey: String) {
        silentRefresh = { silentReloadSeason(connectionId, seasonRatingKey) }
        val p = resolveProvider(connectionId)
        if (p == null) {
            _state.value = DetailUiState(isLoading = false, errorText = "Source not found.")
            return
        }
        val episodes = runCatching { p.fetchEpisodes(seasonRatingKey) }.getOrDefault(emptyList())
        _state.value = DetailUiState(isLoading = false, episodes = episodes)
    }

    private suspend fun silentReloadSeason(connectionId: String, seasonRatingKey: String) {
        val p = resolveProvider(connectionId) ?: return
        val episodes = runCatching { p.fetchEpisodes(seasonRatingKey) }.getOrNull() ?: return
        _state.value = _state.value.copy(episodes = episodes)
    }

    fun markSeasonWatched(connectionId: String, watched: Boolean) {
        viewModelScope.launch {
            val p = resolveProvider(connectionId) ?: return@launch
            _state.value.episodes.forEach {
                if (watched) p.setWatched(it.ratingKey) else p.setUnwatched(it.ratingKey)
            }
            // The watchedStateChanged collector re-runs silentRefresh for this screen.
            refreshEvents.notifyWatchedStateChanged()
        }
    }

    fun toggleWatched(connectionId: String, ratingKey: String, isWatched: Boolean) {
        viewModelScope.launch {
            val p = resolveProvider(connectionId) ?: return@launch
            if (isWatched) p.setUnwatched(ratingKey) else p.setWatched(ratingKey)
            refreshEvents.notifyWatchedStateChanged()
        }
    }
}
