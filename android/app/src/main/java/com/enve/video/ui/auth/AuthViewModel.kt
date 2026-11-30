package com.enve.video.ui.auth

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.downloads.DownloadManager
import com.enve.video.core.model.ConnectionType
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.security.CredentialVault
import com.enve.video.providers.plex.PlexAuthStore
import com.enve.video.providers.plex.PlexPin
import com.enve.video.providers.plex.PlexProfileSwitcher
import com.enve.video.providers.plex.PlexService
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.Job
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.flow.filterNotNull
import kotlinx.coroutines.launch

sealed interface AuthState {
    data object Checking : AuthState
    data object SignedOut : AuthState
    data class SigningIn(val authUrl: String, val pinCode: String) : AuthState
    // Empty list = discovery found nothing / failed; screen offers retry.
    data class PickingServer(val resolving: Boolean) : AuthState
    data object Authenticated : AuthState
}

data class PlexServerRefresh(
    val isRefreshing: Boolean = false,
    val errorText: String? = null,
)

// Same state machine as iOS AuthViewModel: checking → signedOut → signingIn
// → (auto-connect all discovered servers) → authenticated.
@HiltViewModel
class AuthViewModel @Inject constructor(
    private val service: PlexService,
    private val authStore: PlexAuthStore,
    private val vault: CredentialVault,
    private val connectionStore: ConnectionStore,
    private val downloadManager: DownloadManager,
    private val profileSwitcher: PlexProfileSwitcher,
) : ViewModel() {

    private val _state = MutableStateFlow<AuthState>(AuthState.Checking)
    val state: StateFlow<AuthState> = _state.asStateFlow()

    private val _serverRefresh = MutableStateFlow(PlexServerRefresh())
    val serverRefresh: StateFlow<PlexServerRefresh> = _serverRefresh.asStateFlow()

    private var pollJob: Job? = null

    init {
        viewModelScope.launch {
            connectionStore.connections.filterNotNull().collect { connections ->
                when (_state.value) {
                    is AuthState.SigningIn, is AuthState.PickingServer -> Unit
                    else -> updateState(connections)
                }
            }
        }
        viewModelScope.launch { refresh() }
    }

    suspend fun refresh() {
        updateState(connectionStore.awaitLoaded())
    }

    private fun updateState(connections: List<ServerConnection>) {
        val connected = connections.filter { it.isConnected }
        val hasPlex = connected.any { it.type == ConnectionType.PLEX }
        _state.value = when {
            vault.plexAccountToken != null && hasPlex -> AuthState.Authenticated
            vault.plexAccountToken != null -> {
                viewModelScope.launch { connectAllServers() }
                AuthState.PickingServer(resolving = true)
            }
            connected.isNotEmpty() -> AuthState.Authenticated
            else -> AuthState.SignedOut
        }
    }

    // MARK: sign in

    fun startSignIn(openBrowser: (String) -> Unit) {
        viewModelScope.launch {
            val pin = service.requestPin().getOrNull()
            if (pin == null) {
                _state.value = AuthState.SignedOut
                return@launch
            }
            val url = service.buildAuthUrl(pin)
            _state.value = AuthState.SigningIn(url, pin.code)
            openBrowser(url)
            startPolling(pin)
        }
    }

    private fun startPolling(pin: PlexPin) {
        pollJob?.cancel()
        pollJob = viewModelScope.launch {
            // Aggressive for 30s (users sign in fast), then back off — same
            // schedule as iOS.
            val schedule = List(30) { 1L } + List(100) { 3L }
            for (delaySeconds in schedule) {
                delay(delaySeconds * 1000)
                val token = service.pollPin(pin).getOrNull()
                if (token != null) {
                    handleToken(token)
                    return@launch
                }
            }
            _state.value = AuthState.SignedOut
        }
    }

    private suspend fun handleToken(token: String) {
        profileSwitcher.adoptSignIn(token)
        _state.value = AuthState.PickingServer(resolving = true)
        connectAllServers()
    }

    fun cancelSignIn() {
        pollJob?.cancel()
        _state.value = AuthState.SignedOut
    }

    // MARK: server registration

    fun retryServerDiscovery() {
        viewModelScope.launch {
            _state.value = AuthState.PickingServer(resolving = true)
            connectAllServers()
        }
    }

    private suspend fun connectAllServers() {
        val token = vault.plexAccountToken
        if (token == null) {
            _state.value = AuthState.SignedOut
            return
        }
        _state.value = if (rebuildPlexConnections(token).isSuccess) {
            AuthState.Authenticated
        } else {
            AuthState.PickingServer(resolving = false)
        }
    }

    // Settings → Plex "Refresh Servers": re-query plex.tv for the active profile
    // while staying Authenticated. Connection ids, and so library visibility,
    // carry over; a failure leaves the current servers untouched.
    fun refreshPlexServers() {
        val token = vault.plexAccountToken ?: return
        if (_serverRefresh.value.isRefreshing) return
        viewModelScope.launch {
            _serverRefresh.value = PlexServerRefresh(isRefreshing = true)
            val error = rebuildPlexConnections(token).exceptionOrNull()
            _serverRefresh.value = PlexServerRefresh(
                errorText = error?.let { it.message ?: "Couldn't refresh Plex servers." },
            )
        }
    }

    // Refresh the current account name on every (re)connect so a Home-user
    // switch updates it — connection.username drives history scoping.
    private suspend fun rebuildPlexConnections(token: String): Result<Unit> {
        service.fetchAccount(token)?.let { authStore.accountName = it.title }
        return profileSwitcher.rebuildConnections(token)
    }

    // MARK: sign out

    fun signOutOfPlex() {
        pollJob?.cancel()
        viewModelScope.launch {
            val plexIds = connectionStore.awaitLoaded()
                .filter { it.type == ConnectionType.PLEX }
                .map { it.id }
            // Same teardown as removing a source: signing out must not leave the
            // signed-out account's downloaded files on disk (iOS parity).
            plexIds.forEach { downloadManager.removeAllForConnection(it) }
            vault.clearPlex(plexIds)
            authStore.clearAccount()
            profileSwitcher.clear()
            connectionStore.removePlexConnections()
            refresh()
        }
    }
}
