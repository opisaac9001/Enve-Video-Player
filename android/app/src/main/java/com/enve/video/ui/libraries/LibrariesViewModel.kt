package com.enve.video.ui.libraries

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.connections.mediaSources
import com.enve.video.core.providers.LibraryVisibilityStore
import com.enve.video.core.providers.MediaCatalogProgress
import com.enve.video.core.providers.MediaCollection
import com.enve.video.core.providers.MediaProvider
import com.enve.video.core.providers.ProviderRegistry
import com.enve.video.core.providers.RefreshEvents
import com.enve.video.providers.plex.PlexLibrary
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.collect
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

data class LibrariesUiState(
    val isLoading: Boolean = true,
    val libraries: List<PlexLibrary> = emptyList(),
    val collections: List<CollectionTile> = emptyList(),
    val catalogProgress: List<MediaCatalogProgress> = emptyList(),
    val errorText: String? = null,
)

data class CollectionTile(
    val connectionId: String,
    val collection: MediaCollection,
) {
    val id: String = "$connectionId:${collection.id}"
}

@HiltViewModel
class LibrariesViewModel @Inject constructor(
    private val connectionStore: ConnectionStore,
    private val registry: ProviderRegistry,
    private val visibility: LibraryVisibilityStore,
    refreshEvents: RefreshEvents,
) : ViewModel() {

    private val _state = MutableStateFlow(LibrariesUiState())
    val state: StateFlow<LibrariesUiState> = _state.asStateFlow()

    init {
        // Sources or library visibility changed — reload (iOS connectionsChanged).
        viewModelScope.launch {
            refreshEvents.connectionsChanged.collect { load() }
        }
    }

    // Raw store entries, collected by the screen so visibility toggles recompose.
    val hiddenEntries: StateFlow<Set<String>> = visibility.hidden
        .map { it.orEmpty() }
        .stateIn(viewModelScope, SharingStarted.Eagerly, emptySet())

    fun isHidden(library: PlexLibrary): Boolean {
        val p = ownerByLibraryID[library.sourceKey] ?: return false
        return visibility.isHidden(p.connectionId, library.id)
    }

    fun setHidden(library: PlexLibrary, hidden: Boolean) {
        val p = ownerByLibraryID[library.sourceKey] ?: return
        viewModelScope.launch { visibility.setHidden(hidden, p.connectionId, library.id) }
    }

    private var ownerByLibraryID: Map<String, MediaProvider> = emptyMap()

    fun provider(forLibraryID: String): MediaProvider? = ownerByLibraryID[forLibraryID]

    // One-shot toast text for scan feedback; the screen shows it then clears it.
    private val _scanMessage = MutableStateFlow<String?>(null)
    val scanMessage: StateFlow<String?> = _scanMessage.asStateFlow()
    fun clearScanMessage() { _scanMessage.value = null }

    val anyServerScan: Boolean get() = ownerByLibraryID.values.any { it.supportsServerScan }

    fun scanLibrary(library: PlexLibrary) {
        val p = ownerByLibraryID[library.sourceKey] ?: return
        if (!p.supportsServerScan) return
        viewModelScope.launch {
            val ok = runCatching { p.refreshLibrary(library.id) }.isSuccess
            _scanMessage.value = if (ok) "Scanning “${library.title}” on the server…"
            else "Scan failed — a server scan may require an admin account."
        }
    }

    fun scanAllLibraries() {
        val providers = ownerByLibraryID.values.distinct().filter { it.supportsServerScan }
        if (providers.isEmpty()) return
        viewModelScope.launch {
            var failed = false
            providers.forEach { p -> if (runCatching { p.refreshAllLibraries() }.isFailure) failed = true }
            _scanMessage.value = if (failed) "A server couldn't start a scan — may require an admin account."
            else "Scanning all libraries on the server…"
        }
    }

    suspend fun load() {
        val providers = connectionStore.awaitLoaded().mediaSources
            .mapNotNull { registry.mediaProvider(it) }
        if (providers.isEmpty()) {
            _state.value = LibrariesUiState(isLoading = false, errorText = "No source connected. Add one in Settings.")
            return
        }
        _state.value = _state.value.copy(isLoading = true, catalogProgress = emptyList(), errorText = null)
        data class ProviderLoad(
            val provider: MediaProvider,
            val libraries: List<PlexLibrary>,
            val collections: List<MediaCollection>,
        )
        val loads = coroutineScope {
            val progressByConnection = mutableMapOf<String, MediaCatalogProgress>()
            val progressJobs = providers.map { provider ->
                launch {
                    provider.catalogProgress.collect { progress ->
                        if (progress?.isScanning == true) {
                            progressByConnection[provider.connectionId] = progress
                        } else {
                            progressByConnection.remove(provider.connectionId)
                        }
                        _state.value = _state.value.copy(
                            catalogProgress = progressByConnection.values.toList(),
                        )
                    }
                }
            }
            try {
                providers.map { p ->
                    async {
                        ProviderLoad(
                            provider = p,
                            libraries = runCatching { p.fetchLibraries() }.getOrDefault(emptyList()),
                            collections = runCatching { p.fetchCollections() }.getOrDefault(emptyList()),
                        )
                    }
                }.map { it.await() }
            } finally {
                progressJobs.forEach { job -> job.cancel() }
            }
        }
        val owner = mutableMapOf<String, MediaProvider>()
        val libs = loads.flatMap { load -> load.libraries.map { it.copy(sourceConnectionId = load.provider.connectionId) to load.provider } }
        libs.forEach { (lib, p) -> owner[lib.sourceKey] = p }
        ownerByLibraryID = owner
        val collections = loads.flatMap { load ->
            load.collections.map { collection -> CollectionTile(load.provider.connectionId, collection) }
        }
        _state.value = LibrariesUiState(
            isLoading = false,
            libraries = libs.map { it.first },
            collections = collections,
        )
    }
}
