package com.enve.video.ui.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.enve.video.providers.plex.PlexActiveProfile
import com.enve.video.providers.plex.PlexHomeUser
import com.enve.video.providers.plex.PlexProfileSwitcher
import com.enve.video.providers.plex.PlexSwitchException
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.launch

data class UserSwitcherUiState(
    val isLoading: Boolean = true,
    val users: List<PlexHomeUser> = emptyList(),
    val activeProfile: PlexActiveProfile? = null,
    val switchingUserId: Long? = null,
    val errorText: String? = null,
    val switched: Boolean = false,
) {
    val isSwitching: Boolean get() = switchingUserId != null
}

@HiltViewModel
class UserSwitcherViewModel @Inject constructor(
    private val switcher: PlexProfileSwitcher,
) : ViewModel() {

    private val _state = MutableStateFlow(UserSwitcherUiState())
    val state: StateFlow<UserSwitcherUiState> = _state.asStateFlow()

    init {
        viewModelScope.launch {
            switcher.activeProfile.collect { profile ->
                _state.value = _state.value.copy(activeProfile = profile)
            }
        }
    }

    fun load() {
        viewModelScope.launch {
            switcher.homeUsers()
                .onSuccess { users ->
                    _state.value = UserSwitcherUiState(
                        isLoading = false,
                        users = users,
                        activeProfile = switcher.activeProfile.value,
                        errorText = if (users.isEmpty()) "This account isn't part of a Plex Home." else null,
                    )
                }
                .onFailure {
                    _state.value = UserSwitcherUiState(
                        isLoading = false,
                        activeProfile = switcher.activeProfile.value,
                        errorText = it.switchMessage(),
                    )
                }
        }
    }

    fun switchTo(user: PlexHomeUser, pin: String?, onSwitched: () -> Unit = {}) {
        if (_state.value.isSwitching) return
        _state.value = _state.value.copy(switchingUserId = user.id, errorText = null)
        viewModelScope.launch {
            switcher.switchTo(user, pin)
                .onSuccess {
                    _state.value = _state.value.copy(
                        switchingUserId = null,
                        activeProfile = switcher.activeProfile.value,
                        switched = true,
                    )
                    onSwitched()
                }
                .onFailure {
                    _state.value = _state.value.copy(
                        switchingUserId = null,
                        errorText = it.switchMessage(),
                    )
                }
        }
    }

    fun clearError() {
        _state.value = _state.value.copy(errorText = null)
    }
}

internal fun Throwable.switchMessage(): String = when {
    this is PlexSwitchException && code == 401 -> "That PIN didn't match."
    this is PlexSwitchException && code == 403 -> "This account can't switch Plex Home users."
    this is PlexSwitchException -> "Plex couldn't switch users (HTTP $code)."
    else -> message ?: "Couldn't reach plex.tv."
}
