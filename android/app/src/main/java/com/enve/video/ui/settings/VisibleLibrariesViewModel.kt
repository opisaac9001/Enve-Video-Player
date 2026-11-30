package com.enve.video.ui.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.connections.mediaSources
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.providers.LibraryVisibilityStore
import com.enve.video.core.providers.ProviderRegistry
import com.enve.video.providers.plex.PlexLibrary
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

data class SourceLibraries(
    val connection: ServerConnection,
    val libraries: List<PlexLibrary>,
)

data class VisibleLibrariesUiState(
    val isLoading: Boolean = true,
    val sections: List<SourceLibraries> = emptyList(),
)

@HiltViewModel
class VisibleLibrariesViewModel @Inject constructor(
    private val connectionStore: ConnectionStore,
    private val registry: ProviderRegistry,
    private val visibility: LibraryVisibilityStore,
) : ViewModel() {

    private val _state = MutableStateFlow(VisibleLibrariesUiState())
    val state: StateFlow<VisibleLibrariesUiState> = _state.asStateFlow()

    // Raw store entries, collected by the screen so the switches recompose.
    val hiddenEntries: StateFlow<Set<String>> = visibility.hidden
        .map { it.orEmpty() }
        .stateIn(viewModelScope, SharingStarted.Eagerly, emptySet())

    fun isHidden(connectionId: String, libraryId: String): Boolean =
        visibility.isHidden(connectionId, libraryId)

    fun setHidden(hidden: Boolean, connectionId: String, libraryId: String) {
        viewModelScope.launch { visibility.setHidden(hidden, connectionId, libraryId) }
    }

    suspend fun load() {
        val sections = connectionStore.awaitLoaded().mediaSources.mapNotNull { connection ->
            val libraries = registry.mediaProvider(connection)
                ?.let { runCatching { it.fetchLibraries() }.getOrNull() }
            if (libraries.isNullOrEmpty()) null else SourceLibraries(connection, libraries)
        }
        _state.value = VisibleLibrariesUiState(isLoading = false, sections = sections)
    }
}
