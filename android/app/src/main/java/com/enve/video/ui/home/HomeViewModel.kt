package com.enve.video.ui.home

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.connections.mediaSources
import com.enve.video.core.playback.PlaybackEvents
import com.enve.video.core.widgets.VideoWidgetItem
import com.enve.video.core.widgets.VideoWidgetPublisher
import com.enve.video.core.providers.HubItemSource
import com.enve.video.core.providers.LibraryVisibilityStore
import com.enve.video.core.providers.MediaProvider
import com.enve.video.core.providers.ProviderRegistry
import com.enve.video.core.providers.RefreshEvents
import com.enve.video.core.providers.dedupeHubItems
import com.enve.video.core.providers.hubItemSources
import com.enve.video.core.providers.sourceLabel
import com.enve.video.core.providers.withSourceIdentity
import com.enve.video.providers.plex.PlexHubItem
import com.enve.video.providers.plex.PlexLibrary
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

data class HomeUiState(
    val isLoading: Boolean = false,
    val errorText: String? = null,
    val onDeck: List<PlexHubItem> = emptyList(),
    val recentlyAdded: List<PlexHubItem> = emptyList(),
    val libraries: List<PlexLibrary> = emptyList(),
    val filterProviders: List<Pair<String, String>> = emptyList(), // (connectionId, name)
    val selectedProviderId: String? = null,
)

@HiltViewModel
class HomeViewModel @Inject constructor(
    private val connectionStore: ConnectionStore,
    private val registry: ProviderRegistry,
    private val visibility: LibraryVisibilityStore,
    private val refreshEvents: RefreshEvents,
    playbackEvents: PlaybackEvents,
    private val widgetPublisher: VideoWidgetPublisher,
) : ViewModel() {

    private val _state = MutableStateFlow(HomeUiState())
    val state: StateFlow<HomeUiState> = _state.asStateFlow()

    init {
        // Refresh Continue Watching after a playback session ends (iOS parity).
        viewModelScope.launch {
            playbackEvents.sessionEnded.collect { load() }
        }
        // iOS connectionsChanged/watchedStateChanged: sources or library
        // visibility changed, or a watched toggle landed anywhere.
        viewModelScope.launch {
            refreshEvents.connectionsChanged.collect { load() }
        }
        viewModelScope.launch {
            refreshEvents.watchedStateChanged.collect { load() }
        }
    }

    // Item id → owning provider, rebuilt every load so image/watched calls
    // resolve against the source the item came from (iOS ownerByItemID).
    private var ownerByItemID: Map<String, MediaProvider> = emptyMap()
    private var ownerByLibraryID: Map<String, MediaProvider> = emptyMap()
    private var sourcesByItemID: Map<String, List<HubItemSource>> = emptyMap()

    fun provider(forItemID: String): MediaProvider? = ownerByItemID[forItemID]

    // Every source copy of a deduped card; empty when the title is single-source.
    fun sources(forItemID: String): List<HubItemSource> = sourcesByItemID[forItemID].orEmpty()

    fun libraryProvider(forLibraryID: String): MediaProvider? = ownerByLibraryID[forLibraryID]

    fun imageURL(itemID: String, path: String?, width: Int = 300, height: Int = 450): String? {
        if (path == null) return null
        return ownerByItemID[itemID]?.imageURL(path, width, height)
    }

    fun libraryImageURL(libraryID: String, path: String?, width: Int, height: Int): String? {
        if (path == null) return null
        return ownerByLibraryID[libraryID]?.imageURL(path, width, height)
    }

    suspend fun load() {
        val connections = connectionStore.awaitLoaded()
        val providers = connections.mediaSources.mapNotNull { registry.mediaProvider(it) }
        if (providers.isEmpty()) {
            _state.value = HomeUiState(errorText = "No source connected. Add one in Settings.")
            return
        }
        _state.value = _state.value.copy(isLoading = true, errorText = null)

        data class ProviderLoad(
            val provider: MediaProvider,
            val libs: List<PlexLibrary>,
            val libsError: String?,
            val deck: List<PlexHubItem>,
            val recent: List<PlexHubItem>,
        )

        val results = coroutineScope {
            providers.map { p ->
                async {
                    val libsResult = runCatching { p.fetchLibraries() }
                    val deck = runCatching { p.fetchOnDeck(20) }.getOrDefault(emptyList())
                    val recent = runCatching { p.fetchRecentlyAdded(30) }.getOrDefault(emptyList())
                    ProviderLoad(
                        provider = p,
                        libs = libsResult.getOrDefault(emptyList()).map { it.copy(sourceConnectionId = p.connectionId) },
                        libsError = libsResult.exceptionOrNull()?.message,
                        deck = deck.map { it.withSourceIdentity(p.connectionId) },
                        recent = recent.map { it.withSourceIdentity(p.connectionId) },
                    )
                }
            }.map { it.await() }
        }

        val itemOwner = mutableMapOf<String, MediaProvider>()
        val libOwner = mutableMapOf<String, MediaProvider>()
        val deck = mutableListOf<PlexHubItem>()
        val recent = mutableListOf<PlexHubItem>()
        val libs = mutableListOf<PlexLibrary>()
        val sourceEntries = mutableListOf<HubItemSource>()
        var anySucceeded = false
        var firstError: String? = null

        visibility.awaitLoaded()
        for (entry in results) {
            val p = entry.provider
            val label = connections.sourceLabel(p.connectionId)
            fun isVisible(item: PlexHubItem): Boolean {
                val section = item.librarySectionID ?: return true
                return !visibility.isHidden(p.connectionId, section)
            }
            if (entry.libsError != null) {
                if (firstError == null) firstError = entry.libsError
            } else {
                val visibleLibs = entry.libs.filter { !visibility.isHidden(p.connectionId, it.id) }
                visibleLibs.forEach { libOwner[it.sourceKey] = p }
                libs += visibleLibs
                anySucceeded = true
            }
            val visibleDeck = entry.deck.filter(::isVisible)
            visibleDeck.forEach { itemOwner[it.id] = p }
            deck += visibleDeck
            val visibleRecent = entry.recent.filter(::isVisible)
            visibleRecent.forEach { itemOwner.putIfAbsent(it.id, p) }
            recent += visibleRecent
            (visibleDeck + visibleRecent).mapTo(sourceEntries) { HubItemSource(it, p.connectionId, label) }
        }

        ownerByItemID = itemOwner
        ownerByLibraryID = libOwner
        sourcesByItemID = hubItemSources(sourceEntries)

        val filterProviders = if (providers.size > 1) providers.mapNotNull { p ->
            connections.firstOrNull { it.id == p.connectionId }?.let { p.connectionId to it.name }
        } else emptyList()
        // Drop a stale filter whose source was removed, else every hub goes empty.
        val selected = _state.value.selectedProviderId
            ?.takeIf { id -> filterProviders.any { it.first == id } }

        _state.value = HomeUiState(
            isLoading = false,
            errorText = if (anySucceeded) null else firstError,
            // Continue Watching is chronological across all sources (most recently
            // played first), not grouped by whichever server loaded first.
            onDeck = deck.sortedByDescending { it.lastViewedAt ?: 0L },
            recentlyAdded = recent,
            libraries = libs,
            filterProviders = filterProviders,
            selectedProviderId = selected,
        )
        val widgetItems = dedupeHubItems(_state.value.onDeck).map { it.primary }
        widgetPublisher.publish(widgetItems.mapNotNull { item ->
            val provider = ownerByItemID[item.id] ?: return@mapNotNull null
            VideoWidgetItem(
                connectionId = provider.connectionId,
                ratingKey = item.ratingKey,
                title = item.title,
                subtitle = item.subtitle ?: "Resume",
                progress = item.progressFraction?.toFloat() ?: 0f,
                artworkUrl = item.wideArtKey?.let { provider.imageURL(it, 720, 405) },
            )
        })
    }

    fun setProviderFilter(connectionId: String?) {
        _state.value = _state.value.copy(selectedProviderId = connectionId)
    }

    // Filter a hub list to the selected provider (null = all).
    fun filtered(items: List<PlexHubItem>, selectedId: String?): List<PlexHubItem> {
        val sourceItems = if (selectedId == null) {
            items
        } else {
            items.filter { ownerByItemID[it.id]?.connectionId == selectedId }
        }
        return dedupeHubItems(sourceItems).map { it.primary }
    }

    fun filteredLibraries(libs: List<PlexLibrary>, selectedId: String?): List<PlexLibrary> {
        if (selectedId == null) return libs
        return libs.filter { ownerByLibraryID[it.sourceKey]?.connectionId == selectedId }
    }

    fun toggleWatched(item: PlexHubItem) {
        val provider = ownerByItemID[item.id] ?: return
        viewModelScope.launch {
            if (item.isWatched) provider.setUnwatched(item.ratingKey)
            else provider.setWatched(item.ratingKey)
            // The watchedStateChanged collector reloads Home along with everyone else.
            refreshEvents.notifyWatchedStateChanged()
        }
    }
}
