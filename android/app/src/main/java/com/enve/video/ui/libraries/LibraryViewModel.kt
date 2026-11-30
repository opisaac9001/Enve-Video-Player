package com.enve.video.ui.libraries

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.downloads.DownloadIdentity
import com.enve.video.core.downloads.DownloadStore
import com.enve.video.core.providers.MediaProvider
import com.enve.video.core.providers.MediaCatalogProgress
import com.enve.video.core.providers.MediaMetadataBatchProgress
import com.enve.video.core.providers.ProviderRegistry
import com.enve.video.core.providers.RefreshEvents
import com.enve.video.providers.plex.PlexGenre
import com.enve.video.providers.plex.PlexHubItem
import com.enve.video.providers.plex.PlexLibrary
import com.enve.video.providers.plex.PlexLibraryKind
import com.enve.video.providers.plex.PlexLibrarySort
import com.enve.video.providers.plex.PlexSortDirection
import dagger.hilt.android.lifecycle.HiltViewModel
import java.util.Calendar
import javax.inject.Inject
import kotlinx.coroutines.Job
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

enum class WatchedFilter(val displayName: String) {
    ALL("All"), UNWATCHED("Unwatched"), WATCHED("Watched")
}

enum class LibraryQuickFilter {
    ALL_TITLES, RECENT_DOWNLOADS, RECENTLY_AIRED;

    fun displayName(kind: PlexLibraryKind): String = when (this) {
        ALL_TITLES -> "All Titles"
        RECENT_DOWNLOADS -> "Recent Downloads"
        RECENTLY_AIRED -> if (kind == PlexLibraryKind.SHOW) "Recently Aired" else "Recently Released"
    }

    // The server sort that makes the filter mean what it says.
    fun sort(kind: PlexLibraryKind): PlexLibrarySort? = when (this) {
        RECENTLY_AIRED ->
            if (kind == PlexLibraryKind.SHOW) PlexLibrarySort.LAST_EPISODE_AIRED else PlexLibrarySort.RELEASE_DATE
        else -> null
    }
}

enum class DecadeFilter(val displayName: String, val range: IntRange?) {
    ANY("Any Year", null),
    D2020("2020s", 2020..2029),
    D2010("2010s", 2010..2019),
    D2000("2000s", 2000..2009),
    D1990("1990s", 1990..1999),
    OLDER("Older", 1800..1989),
}

data class LibraryUiState(
    val isLoading: Boolean = true,
    val items: List<PlexHubItem> = emptyList(),
    val continueWatching: List<PlexHubItem> = emptyList(),
    val genres: List<PlexGenre> = emptyList(),
    val sort: PlexLibrarySort = PlexLibrarySort.TITLE,
    val direction: PlexSortDirection = PlexSortDirection.ASCENDING,
    val selectedGenres: Set<String> = emptySet(),
    val watchedFilter: WatchedFilter = WatchedFilter.ALL,
    val decadeFilter: DecadeFilter = DecadeFilter.ANY,
    val quickFilter: LibraryQuickFilter = LibraryQuickFilter.ALL_TITLES,
    val downloadedItems: List<DownloadIdentity> = emptyList(),
    val catalogProgress: MediaCatalogProgress? = null,
    val metadataMatchProgress: MediaMetadataBatchProgress? = null,
    val errorText: String? = null,
) {
    val filteredItems: List<PlexHubItem>
        get() = quickFiltered.filter { item ->
            val watchedOk = when (watchedFilter) {
                WatchedFilter.ALL -> true
                WatchedFilter.UNWATCHED -> !item.isWatched
                WatchedFilter.WATCHED -> item.isWatched
            }
            val year = when (item) {
                is PlexHubItem.Movie -> item.movie.year
                is PlexHubItem.Show -> item.show.year
                is PlexHubItem.Episode -> null
            }
            val decadeOk = decadeFilter.range?.let { year != null && year in it } ?: true
            // First selected genre filters server-side; the rest client-side.
            val extraGenres = selectedGenres.drop(1)
            val genreOk = extraGenres.isEmpty() || extraGenres.all { wanted ->
                val genres = when (item) {
                    is PlexHubItem.Movie -> item.movie.genres
                    is PlexHubItem.Show -> item.show.genres
                    is PlexHubItem.Episode -> emptyList()
                }
                genres.any { it.equals(wanted, ignoreCase = true) }
            }
            watchedOk && decadeOk && genreOk
        }

    private val quickFiltered: List<PlexHubItem>
        get() = if (quickFilter == LibraryQuickFilter.RECENT_DOWNLOADS) {
            val keyRank = downloadedItems.withIndex().associate { (index, identity) -> identity.ratingKey to index }
            val legacyTitleRank = downloadedItems.withIndex()
                .mapNotNull { (index, identity) -> identity.legacySeriesTitle?.let { it to index } }
                .toMap()
            items.mapNotNull { item ->
                (keyRank[item.ratingKey] ?: legacyTitleRank[item.title])?.let { item to it }
            }
                .sortedByDescending { it.second }
                .map { it.first }
        } else {
            items
        }
}

@HiltViewModel
class LibraryViewModel @Inject constructor(
    private val connectionStore: ConnectionStore,
    private val registry: ProviderRegistry,
    private val refreshEvents: RefreshEvents,
    private val downloadStore: DownloadStore,
) : ViewModel() {

    private val _state = MutableStateFlow(LibraryUiState())
    val state: StateFlow<LibraryUiState> = _state.asStateFlow()

    private var provider: MediaProvider? = null
    private var library: PlexLibrary? = null
    private var catalogProgressJob: Job? = null
    private var metadataMatchJob: Job? = null

    // The sort the user chose, parked while the aired quick filter forces its own.
    private var restoreSort: Pair<PlexLibrarySort, PlexSortDirection>? = null

    init {
        // Watched toggles elsewhere refresh this grid too (iOS watchedStateChanged).
        viewModelScope.launch {
            refreshEvents.watchedStateChanged.collect { if (provider != null) refetch() }
        }
        viewModelScope.launch {
            refreshEvents.connectionsChanged.collect {
                if (provider != null) { refetch(); loadContinueWatching() }
            }
        }
        viewModelScope.launch {
            downloadStore.completedIdentities.collect { identities ->
                _state.value = _state.value.copy(downloadedItems = matchingDownloads(identities))
            }
        }
    }

    private fun matchingDownloads(identities: List<DownloadIdentity>): List<DownloadIdentity> {
        val p = provider ?: return emptyList()
        val sectionId = library?.id
        return identities
            .filter { it.connectionId == p.connectionId && (it.librarySectionID == null || it.librarySectionID == sectionId) }
    }

    fun providerOrNull(): MediaProvider? = provider

    val supportsServerScan: Boolean get() = provider?.supportsServerScan == true
    val supportsAutomaticMetadataMatching: Boolean
        get() = provider?.supportsAutomaticMetadataMatching == true

    private val _scanMessage = MutableStateFlow<String?>(null)
    val scanMessage: StateFlow<String?> = _scanMessage.asStateFlow()
    fun clearScanMessage() { _scanMessage.value = null }

    fun scanLibrary() {
        val p = provider ?: return
        val lib = library ?: return
        if (!p.supportsServerScan) return
        viewModelScope.launch {
            val ok = runCatching { p.refreshLibrary(lib.id) }.isSuccess
            _scanMessage.value = if (ok) "Scanning “${lib.title}” on the server…"
            else "Scan failed — a server scan may require an admin account."
        }
    }

    fun imageURL(path: String?, width: Int = 300, height: Int = 450): String? {
        if (path == null) return null
        return provider?.imageURL(path, width, height)
    }

    suspend fun load(connectionId: String, libraryId: String, kind: PlexLibraryKind, title: String) {
        if (provider == null) {
            val connection = connectionStore.awaitLoaded().firstOrNull { it.id == connectionId }
            provider = connection?.let { registry.mediaProvider(it) }
            library = PlexLibrary(id = libraryId, title = title, kind = kind, artPath = null, thumbPath = null, itemCount = null)
            catalogProgressJob?.cancel()
            catalogProgressJob = provider?.let { source ->
                viewModelScope.launch {
                    source.catalogProgress.collect { progress ->
                        _state.value = _state.value.copy(
                            catalogProgress = progress?.takeIf { it.isScanning },
                        )
                    }
                }
            }
            _state.value = _state.value.copy(
                sort = if (kind == PlexLibraryKind.SHOW) PlexLibrarySort.TITLE else PlexLibrarySort.TITLE,
                direction = PlexLibrarySort.TITLE.defaultDirection,
            )
        }
        val p = provider
        if (p == null) {
            _state.value = _state.value.copy(isLoading = false, errorText = "Source not found.")
            return
        }
        _state.value = _state.value.copy(downloadedItems = matchingDownloads(downloadStore.completedIdentities.value))
        viewModelScope.launch {
            val genres = runCatching { p.fetchGenres(library!!) }.getOrDefault(emptyList())
            _state.value = _state.value.copy(genres = genres)
        }
        viewModelScope.launch { loadContinueWatching() }
        refetch()
    }

    private suspend fun loadContinueWatching() {
        val p = provider ?: return
        val lib = library ?: return
        if (!p.supportsLibraryOnDeck) return
        val deck = runCatching { p.fetchLibraryOnDeck(lib) }.getOrDefault(emptyList())
        _state.value = _state.value.copy(continueWatching = deck)
    }

    // Bumped on every refetch so a sort/filter change abandons the previous
    // fetch's remaining pages instead of interleaving into the new list.
    private var fetchGeneration = 0

    private suspend fun refetch() {
        val p = provider ?: return
        val lib = library ?: return
        val s = _state.value
        val generation = ++fetchGeneration
        _state.value = s.copy(isLoading = true, errorText = null)
        val all = mutableListOf<PlexHubItem>()
        val pageSize = 200
        var offset = 0
        while (true) {
            val page = runCatching {
                p.fetchItems(
                    library = lib,
                    sort = s.sort,
                    direction = s.direction,
                    genreKey = s.selectedGenres.firstOrNull(),
                    offset = offset,
                    limit = pageSize,
                )
            }.getOrElse {
                if (generation == fetchGeneration && all.isEmpty()) {
                    _state.value = _state.value.copy(isLoading = false, errorText = it.message)
                }
                return
            }
            if (generation != fetchGeneration) return
            all += page
            // The grid renders after the first page; the rest stream in behind it.
            _state.value = _state.value.copy(isLoading = false, items = all.toList())
            if (page.size < pageSize) break
            offset += pageSize
        }
    }

    fun applyBestMetadataMatches() {
        val p = provider ?: return
        if (!p.supportsAutomaticMetadataMatching || metadataMatchJob?.isActive == true) return
        metadataMatchJob = viewModelScope.launch {
            val result = runCatching {
                p.applyBestMetadataMatches { progress ->
                    _state.value = _state.value.copy(metadataMatchProgress = progress)
                }
            }
            _state.value = _state.value.copy(metadataMatchProgress = null)
            result.onSuccess { progress ->
                refetch()
                _scanMessage.value = when {
                    progress.total == 0 -> "Every item already has matched metadata."
                    progress.failed == 0 -> "Matched metadata for ${progress.matched} item${if (progress.matched == 1) "" else "s"}."
                    else -> "Matched ${progress.matched} of ${progress.total} items; ${progress.failed} had no result."
                }
            }.onFailure {
                _scanMessage.value = "Automatic metadata matching stopped: ${it.message ?: "unknown error"}"
            }
        }
    }

    fun setQuickFilter(filter: LibraryQuickFilter, kind: PlexLibraryKind) {
        val current = _state.value
        if (current.quickFilter == filter) return
        val forcedSort = filter.sort(kind)
        when {
            // Entering the aired filter: park the user's sort so leaving restores it.
            forcedSort != null -> {
                if (restoreSort == null) restoreSort = current.sort to current.direction
                _state.value = current.copy(
                    quickFilter = filter,
                    sort = forcedSort,
                    direction = PlexSortDirection.DESCENDING,
                )
                viewModelScope.launch { refetch() }
            }
            restoreSort != null -> {
                val (sort, direction) = restoreSort!!
                restoreSort = null
                _state.value = current.copy(quickFilter = filter, sort = sort, direction = direction)
                viewModelScope.launch { refetch() }
            }
            else -> _state.value = current.copy(quickFilter = filter)
        }
    }

    fun setSort(sort: PlexLibrarySort) {
        val current = _state.value
        // An explicit sort choice supersedes the aired filter's forced one.
        restoreSort = null
        val direction = if (current.sort == sort) {
            if (current.direction == PlexSortDirection.ASCENDING) PlexSortDirection.DESCENDING else PlexSortDirection.ASCENDING
        } else sort.defaultDirection
        val quickFilter = if (current.quickFilter == LibraryQuickFilter.RECENTLY_AIRED) {
            LibraryQuickFilter.ALL_TITLES
        } else {
            current.quickFilter
        }
        _state.value = current.copy(sort = sort, direction = direction, quickFilter = quickFilter)
        viewModelScope.launch { refetch() }
    }

    fun toggleGenre(genre: PlexGenre?) {
        val current = _state.value
        val newSelection = when {
            genre == null -> emptySet()
            genre.key in current.selectedGenres -> current.selectedGenres - genre.key
            else -> current.selectedGenres + genre.key
        }
        val serverGenreChanged = newSelection.firstOrNull() != current.selectedGenres.firstOrNull()
        _state.value = current.copy(selectedGenres = newSelection)
        if (serverGenreChanged) viewModelScope.launch { refetch() }
    }

    fun setWatchedFilter(filter: WatchedFilter) {
        _state.value = _state.value.copy(watchedFilter = filter)
    }

    fun setDecadeFilter(filter: DecadeFilter) {
        _state.value = _state.value.copy(decadeFilter = filter)
    }

    fun toggleWatched(item: PlexHubItem) {
        val p = provider ?: return
        viewModelScope.launch {
            if (item.isWatched) p.setUnwatched(item.ratingKey) else p.setWatched(item.ratingKey)
            loadContinueWatching()
            refreshEvents.notifyWatchedStateChanged()
        }
    }
}
