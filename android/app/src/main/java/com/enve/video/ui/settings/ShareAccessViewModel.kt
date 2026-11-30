package com.enve.video.ui.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.model.ConnectionType
import com.enve.video.core.security.CredentialVault
import com.enve.video.providers.plex.PlexService
import com.enve.video.providers.plex.PlexSharedUser
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

data class ShareAccessUiState(
    val isLoading: Boolean = true,
    val users: List<PlexSharedUser> = emptyList(),
    val message: String? = null,
)

@HiltViewModel
class ShareAccessViewModel @Inject constructor(
    private val service: PlexService,
    private val vault: CredentialVault,
    private val connectionStore: ConnectionStore,
) : ViewModel() {

    private val _state = MutableStateFlow(ShareAccessUiState())
    val state: StateFlow<ShareAccessUiState> = _state.asStateFlow()

    // Plex sharing is owner-only.
    private val token: String? get() = vault.plexOwnerToken
    private suspend fun machineId(): String? =
        connectionStore.awaitLoaded().firstOrNull { it.type == ConnectionType.PLEX }?.userId

    fun load() {
        viewModelScope.launch {
            val t = token
            if (t == null) {
                _state.value = ShareAccessUiState(
                    isLoading = false,
                    message = "Reconnect Plex with the owner account to manage sharing.",
                )
                return@launch
            }
            val users = service.fetchSharedUsers(t).getOrDefault(emptyList())
            _state.value = ShareAccessUiState(isLoading = false, users = users)
        }
    }

    fun invite(email: String) {
        viewModelScope.launch {
            val t = token ?: return@launch
            val mid = machineId() ?: return@launch
            val result = service.inviteUserByEmail(t, mid, email.trim())
            _state.value = _state.value.copy(message = if (result.isSuccess) "Invite sent to $email" else "Invite failed.")
            load()
        }
    }

    fun remove(user: PlexSharedUser) {
        viewModelScope.launch {
            val t = token ?: return@launch
            service.removeSharedUser(t, user.id)
            load()
        }
    }
}
