package com.enve.video.ui.files

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.connections.fileBrowser
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.providers.FileBrowserProvider
import com.enve.video.core.providers.FileNode
import com.enve.video.core.providers.FileProviderRegistry
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn

@HiltViewModel
class FilesViewModel @Inject constructor(
    private val connectionStore: ConnectionStore,
    private val registry: FileProviderRegistry,
) : ViewModel() {

    val connections: StateFlow<List<ServerConnection>> = connectionStore.connections
        .map { (it ?: emptyList()).fileBrowser }
        .stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())

    fun provider(connectionId: String): FileBrowserProvider? =
        connectionStore.connections.value?.firstOrNull { it.id == connectionId }?.let { registry.fileProvider(it) }

    suspend fun listRoot(connectionId: String): List<FileNode> =
        provider(connectionId)?.listRoot() ?: emptyList()

    suspend fun listFolder(connectionId: String, node: FileNode): List<FileNode> =
        provider(connectionId)?.listFolder(node) ?: emptyList()

    suspend fun resolvePlayable(connectionId: String, node: FileNode): String? =
        provider(connectionId)?.resolvePlayable(node)
}
