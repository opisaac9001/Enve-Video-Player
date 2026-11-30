package com.enve.video.ui.libraries

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.providers.MediaProvider
import com.enve.video.core.providers.ProviderRegistry
import com.enve.video.core.providers.RefreshEvents
import com.enve.video.providers.plex.PlexHubItem
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

data class CollectionUiState(
    val isLoading: Boolean = true,
    val items: List<PlexHubItem> = emptyList(),
    val errorText: String? = null,
)

@HiltViewModel
class CollectionViewModel @Inject constructor(
    private val connectionStore: ConnectionStore,
    private val registry: ProviderRegistry,
    private val refreshEvents: RefreshEvents,
) : ViewModel() {

    private val _state = MutableStateFlow(CollectionUiState())
    val state: StateFlow<CollectionUiState> = _state.asStateFlow()

    private var provider: MediaProvider? = null
    private var collectionId: String? = null

    init {
        // Watched toggles elsewhere refresh this grid too (iOS watchedStateChanged).
        viewModelScope.launch {
            refreshEvents.watchedStateChanged.collect { if (provider != null) refetch() }
        }
    }

    fun imageURL(path: String?, width: Int = 300, height: Int = 450): String? {
        if (path == null) return null
        return provider?.imageURL(path, width, height)
    }

    suspend fun load(connectionId: String, collectionId: String) {
        if (provider == null) {
            val connection = connectionStore.awaitLoaded().firstOrNull { it.id == connectionId }
            provider = connection?.let { registry.mediaProvider(it) }
            this.collectionId = collectionId
        }
        refetch()
    }

    private suspend fun refetch() {
        val p = provider
        val id = collectionId
        if (p == null || id == null) {
            _state.value = CollectionUiState(isLoading = false, errorText = "Source not found.")
            return
        }
        _state.value = _state.value.copy(isLoading = true, errorText = null)
        val all = mutableListOf<PlexHubItem>()
        val pageSize = 200
        var offset = 0
        while (true) {
            val page = runCatching {
                p.fetchCollectionItems(collectionId = id, offset = offset, limit = pageSize)
            }.getOrElse {
                _state.value = _state.value.copy(isLoading = false, errorText = it.message)
                return
            }
            all += page
            if (page.size < pageSize) break
            offset += pageSize
        }
        _state.value = CollectionUiState(isLoading = false, items = all)
    }

    fun toggleWatched(item: PlexHubItem) {
        val p = provider ?: return
        viewModelScope.launch {
            if (item.isWatched) p.setUnwatched(item.ratingKey) else p.setWatched(item.ratingKey)
            refreshEvents.notifyWatchedStateChanged()
        }
    }
}
