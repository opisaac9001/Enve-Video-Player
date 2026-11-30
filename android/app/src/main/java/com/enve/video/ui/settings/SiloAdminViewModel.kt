package com.enve.video.ui.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.connections.libraryStyle
import com.enve.video.core.model.ConnectionType
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.providers.ProviderRegistry
import com.enve.video.providers.silo.SiloAdminStats
import com.enve.video.providers.silo.SiloLibrary
import com.enve.video.providers.silo.SiloMediaProvider
import com.enve.video.providers.silo.SiloPlaybackSession
import com.enve.video.providers.silo.SiloServerStatus
import com.enve.video.providers.silo.SiloUser
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.async
import kotlinx.coroutines.coroutineScope
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

// Require both the admin role and a successful protected request before granting access.
sealed interface SiloAdminAccessState {
    data object Checking : SiloAdminAccessState
    data object Granted : SiloAdminAccessState
    data class Denied(val username: String, val role: String) : SiloAdminAccessState
    data class Failed(val message: String) : SiloAdminAccessState
}

data class SiloAdminUiState(
    val connections: List<ServerConnection> = emptyList(),
    val selectedConnectionId: String? = null,
    val accessState: SiloAdminAccessState = SiloAdminAccessState.Checking,
    val adminUser: SiloUser? = null,
    val stats: SiloAdminStats? = null,
    val status: SiloServerStatus? = null,
    val libraries: List<SiloLibrary> = emptyList(),
    val sessions: List<SiloPlaybackSession> = emptyList(),
    val isLoading: Boolean = false,
    val errorMessage: String? = null,
) {
    val selectedConnection: ServerConnection?
        get() = connections.firstOrNull { it.id == selectedConnectionId } ?: connections.firstOrNull()
}

@HiltViewModel
class SiloAdminViewModel @Inject constructor(
    private val connectionStore: ConnectionStore,
    private val registry: ProviderRegistry,
) : ViewModel() {

    private val _state = MutableStateFlow(SiloAdminUiState())
    val state: StateFlow<SiloAdminUiState> = _state.asStateFlow()

    init {
        viewModelScope.launch {
            connectionStore.connections.collect { all ->
                val silo = (all ?: emptyList()).libraryStyle.filter { it.type == ConnectionType.SILO }
                _state.value = _state.value.copy(connections = silo)
            }
        }
        viewModelScope.launch {
            connectionStore.awaitLoaded()
            verifyAccessAndLoad()
        }
    }

    private fun provider(): SiloMediaProvider? {
        val connection = _state.value.selectedConnection ?: return null
        return registry.mediaProvider(connection) as? SiloMediaProvider
    }

    fun selectConnection(id: String) {
        if (_state.value.selectedConnectionId == id) return
        _state.value = _state.value.copy(selectedConnectionId = id)
        clearDashboardData()
        viewModelScope.launch { verifyAccessAndLoad() }
    }

    fun refresh() {
        viewModelScope.launch { verifyAccessAndLoad() }
    }

    fun scanLibraries() = runAction("Couldn't start the library scan.") { it.refreshAllLibraries() }

    fun cancelScan() = runAction("Couldn't cancel the library scan.") { provider ->
        _state.value.libraries.forEach { provider.cancelScan(it.id) }
    }

    fun restartServer() = runAction("Couldn't request a server restart.") { it.restartServer() }

    // Reloads after the action and keeps its refusal visible.
    private fun runAction(failure: String, action: suspend (SiloMediaProvider) -> Unit) {
        viewModelScope.launch {
            val provider = provider() ?: return@launch
            val error = try {
                action(provider)
                null
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (e: Exception) {
                (e as? com.enve.video.providers.silo.SiloError)?.message ?: failure
            }
            verifyAccessAndLoad()
            if (error != null) _state.value = _state.value.copy(errorMessage = error)
        }
    }

    private suspend fun verifyAccessAndLoad() {
        val provider = provider() ?: return
        _state.value = _state.value.copy(
            accessState = SiloAdminAccessState.Checking,
            errorMessage = null,
            stats = null, status = null, libraries = emptyList(), sessions = emptyList(),
        )
        try {
            val user = provider.fetchCurrentUser()
            val role = user.role.trim()
            if (!role.equals("admin", ignoreCase = true)) {
                _state.value = _state.value.copy(
                    adminUser = user,
                    accessState = SiloAdminAccessState.Denied(user.username, role.ifEmpty { "user" }),
                )
                return
            }
            val status = provider.fetchServerStatus()
            _state.value = _state.value.copy(
                adminUser = user,
                status = status,
                accessState = SiloAdminAccessState.Granted,
            )
            loadDashboardData(provider)
        } catch (e: Exception) {
            _state.value = _state.value.copy(
                adminUser = null,
                accessState = SiloAdminAccessState.Failed(e.message ?: "Could not reach the Silo server."),
            )
        }
    }

    private suspend fun loadDashboardData(provider: SiloMediaProvider) {
        _state.value = _state.value.copy(isLoading = true, errorMessage = null)
        val (stats, libraries, sessions) = coroutineScope {
            val statsTask = async { runCatching { provider.fetchAdminStats() }.getOrNull() }
            val librariesTask = async { runCatching { provider.fetchAdminLibraries() }.getOrNull() }
            val sessionsTask = async { runCatching { provider.fetchAdminSessions() }.getOrNull() }
            Triple(statsTask.await(), librariesTask.await(), sessionsTask.await())
        }
        _state.value = _state.value.copy(
            isLoading = false,
            stats = stats,
            libraries = libraries ?: emptyList(),
            sessions = sessions ?: emptyList(),
            errorMessage = if (stats == null) {
                "Admin access was confirmed, but Enve could not load all dashboard data."
            } else null,
        )
    }

    private fun clearDashboardData() {
        _state.value = _state.value.copy(
            accessState = SiloAdminAccessState.Checking,
            adminUser = null,
            stats = null, status = null,
            libraries = emptyList(), sessions = emptyList(),
            errorMessage = null,
        )
    }
}
