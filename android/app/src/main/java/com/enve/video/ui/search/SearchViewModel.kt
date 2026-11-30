package com.enve.video.ui.search

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.connections.mediaSources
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
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.Job
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

data class SearchUiState(
    val query: String = "",
    val isSearching: Boolean = false,
    val results: List<PlexHubItem> = emptyList(),
)

@HiltViewModel
class SearchViewModel @Inject constructor(
    private val connectionStore: ConnectionStore,
    private val registry: ProviderRegistry,
    private val visibility: LibraryVisibilityStore,
    refreshEvents: RefreshEvents,
) : ViewModel() {

    private val _state = MutableStateFlow(SearchUiState())
    val state: StateFlow<SearchUiState> = _state.asStateFlow()

    private var ownerByItemID: Map<String, MediaProvider> = emptyMap()
    private var sourcesByItemID: Map<String, List<HubItemSource>> = emptyMap()
    private var searchJob: Job? = null

    init {
        // Re-run the live query so watched badges don't go stale (iOS parity).
        viewModelScope.launch {
            refreshEvents.watchedStateChanged.collect {
                val query = _state.value.query
                if (query.isNotBlank()) performSearch(query)
            }
        }
    }

    fun provider(forItemID: String): MediaProvider? = ownerByItemID[forItemID]

    fun sources(forItemID: String): List<HubItemSource> = sourcesByItemID[forItemID].orEmpty()

    fun imageURL(itemID: String, path: String?, width: Int = 160, height: Int = 112): String? {
        if (path == null) return null
        return ownerByItemID[itemID]?.imageURL(path, width, height)
    }

    fun onQueryChanged(query: String) {
        _state.value = _state.value.copy(query = query)
        searchJob?.cancel()
        if (query.isBlank()) {
            _state.value = _state.value.copy(results = emptyList(), isSearching = false)
            return
        }
        searchJob = viewModelScope.launch {
            delay(350) // same debounce as iOS
            performSearch(query)
        }
    }

    private suspend fun performSearch(query: String) {
        _state.value = _state.value.copy(isSearching = true)
        val connections = connectionStore.awaitLoaded()
        val providers = connections.mediaSources.mapNotNull { registry.mediaProvider(it) }
        val owner = mutableMapOf<String, MediaProvider>()
        val results = coroutineScope {
            providers.map { p ->
                async {
                    runCatching { p.search(query, 30) }.getOrDefault(emptyList()).map { it.withSourceIdentity(p.connectionId) to p }
                }
            }.map { it.await() }
        }.flatten()
        val visible = results.filter { (item, p) ->
            val section = item.librarySectionID ?: return@filter true
            !visibility.isHidden(p.connectionId, section)
        }
        visible.forEach { (item, p) -> owner[item.id] = p }
        ownerByItemID = owner
        sourcesByItemID = hubItemSources(visible.map { (item, p) ->
            HubItemSource(item, p.connectionId, connections.sourceLabel(p.connectionId))
        })
        _state.value = _state.value.copy(
            isSearching = false,
            results = dedupeHubItems(visible.map { it.first }).map { it.primary },
        )
    }
}
