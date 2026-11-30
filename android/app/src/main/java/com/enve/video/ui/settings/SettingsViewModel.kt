package com.enve.video.ui.settings

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.downloads.DownloadManager
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.providers.ProviderRegistry
import com.enve.video.core.security.CredentialVault
import com.enve.video.data.prefs.PlaybackQuality
import com.enve.video.data.prefs.PreferencesManager
import com.enve.video.data.prefs.SubtitleBackground
import com.enve.video.data.prefs.SubtitleColor
import com.enve.video.providers.files.FilePlaybackStore
import com.enve.video.providers.files.FileMetadataStore
import com.enve.video.providers.silo.SiloError
import com.enve.video.providers.silo.SiloMediaProvider
import com.enve.video.providers.silo.SiloProfile
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.flow.SharingStarted
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.map
import kotlinx.coroutines.flow.stateIn
import kotlinx.coroutines.launch

data class SourceDiagnostic(
    val title: String,
    val message: String,
)

data class SiloProfileSwitchState(
    val connection: ServerConnection,
    val profiles: List<SiloProfile>,
    val currentProfileId: String?,
    val isBusy: Boolean = false,
    val errorText: String? = null,
)

@HiltViewModel
class SettingsViewModel @Inject constructor(
    private val connectionStore: ConnectionStore,
    private val prefs: PreferencesManager,
    private val registry: ProviderRegistry,
    private val vault: CredentialVault,
    private val downloadManager: DownloadManager,
    private val filePlaybackStore: FilePlaybackStore,
    private val fileMetadataStore: FileMetadataStore,
) : ViewModel() {
    val connections: StateFlow<List<ServerConnection>> = connectionStore.connections
        .map { it ?: emptyList() }
        .stateIn(viewModelScope, SharingStarted.Eagerly, emptyList())

    // Full teardown so a removed source leaves nothing behind: its downloaded
    // files/records, its vault secret, and its cached provider all go too.
    fun removeConnection(id: String) {
        viewModelScope.launch {
            downloadManager.removeAllForConnection(id)
            filePlaybackStore.removeConnection(id)
            fileMetadataStore.removeConnection(id)
            vault.setToken(id, null)
            vault.setRefreshToken(id, null)
            vault.setProfileToken(id, null)
            registry.invalidate(id)
            connectionStore.remove(id)
        }
    }

    private val _sourceDiagnostic = kotlinx.coroutines.flow.MutableStateFlow<SourceDiagnostic?>(null)
    val sourceDiagnostic: StateFlow<SourceDiagnostic?> = _sourceDiagnostic
    fun clearSourceDiagnostic() { _sourceDiagnostic.value = null }

    // Silo profile switching on an existing connection (PIN verified via the provider).
    private val _siloProfileSwitch = kotlinx.coroutines.flow.MutableStateFlow<SiloProfileSwitchState?>(null)
    val siloProfileSwitch: StateFlow<SiloProfileSwitchState?> = _siloProfileSwitch

    fun openSiloProfileSwitcher(connection: ServerConnection) {
        viewModelScope.launch {
            val provider = registry.mediaProvider(connection) as? SiloMediaProvider ?: return@launch
            val profiles = try {
                provider.fetchProfiles()
            } catch (e: kotlinx.coroutines.CancellationException) {
                throw e
            } catch (e: Exception) {
                _sourceDiagnostic.value = SourceDiagnostic(connection.name, (e as? SiloError)?.message ?: "Couldn't load Silo profiles. Check the connection.")
                return@launch
            }
            if (profiles.isEmpty()) {
                _sourceDiagnostic.value = SourceDiagnostic(connection.name, SiloError.MissingProfile.message.orEmpty())
                return@launch
            }
            _siloProfileSwitch.value = SiloProfileSwitchState(connection, profiles, provider.currentProfileId)
        }
    }

    fun dismissSiloProfileSwitcher() { _siloProfileSwitch.value = null }

    fun selectSiloProfile(profile: SiloProfile, pin: String?) {
        val current = _siloProfileSwitch.value ?: return
        viewModelScope.launch {
            _siloProfileSwitch.value = current.copy(isBusy = true, errorText = null)
            val provider = registry.mediaProvider(current.connection) as? SiloMediaProvider ?: return@launch
            runCatching { provider.selectProfile(profile, pin) }.fold(
                onSuccess = { _siloProfileSwitch.value = null },
                onFailure = { e ->
                    _siloProfileSwitch.value = current.copy(
                        isBusy = false,
                        errorText = (e as? SiloError)?.message ?: "Couldn't switch profile.",
                    )
                },
            )
        }
    }

    fun testConnection(connection: ServerConnection) {
        viewModelScope.launch {
            val provider = registry.mediaProvider(connection)
            if (provider == null) {
                _sourceDiagnostic.value = SourceDiagnostic(connection.name, "This source does not expose a media-library health check.")
                return@launch
            }
            val result = runCatching { provider.fetchLibraries() }
            _sourceDiagnostic.value = result.fold(
                onSuccess = { libs ->
                    val details = runCatching { provider.diagnosticDetails() }.getOrNull()
                    val suffix = details?.let { "\n$it" } ?: ""
                    SourceDiagnostic(
                        connection.name,
                        "Connected as ${connection.username ?: connection.type.displayName}. ${libs.size} librar${if (libs.size == 1) "y" else "ies"} visible.$suffix",
                    )
                },
                onFailure = {
                    SourceDiagnostic(connection.name, "Connection test failed. Check the server URL, token, and user permissions.")
                },
            )
        }
    }

    val quality: StateFlow<PlaybackQuality> = prefs.quality
        .stateIn(viewModelScope, SharingStarted.Eagerly, PlaybackQuality.AUTO)

    fun setQuality(q: PlaybackQuality) {
        viewModelScope.launch { prefs.setQuality(q) }
    }

    val allowPortrait: StateFlow<Boolean> = prefs.allowPortrait
        .stateIn(viewModelScope, SharingStarted.Eagerly, false)
    fun setAllowPortrait(v: Boolean) { viewModelScope.launch { prefs.setAllowPortrait(v) } }

    val swipeGesturesEnabled: StateFlow<Boolean> = prefs.swipeGesturesEnabled
        .stateIn(viewModelScope, SharingStarted.Eagerly, true)
    fun setSwipeGesturesEnabled(v: Boolean) { viewModelScope.launch { prefs.setSwipeGesturesEnabled(v) } }

    val subtitleScale: StateFlow<Float> = prefs.subtitleScale
        .stateIn(viewModelScope, SharingStarted.Eagerly, 1.0f)
    fun setSubtitleScale(v: Float) { viewModelScope.launch { prefs.setSubtitleScale(v) } }

    val subtitleColor: StateFlow<SubtitleColor> = prefs.subtitleColor
        .stateIn(viewModelScope, SharingStarted.Eagerly, SubtitleColor.SYSTEM)
    fun setSubtitleColor(c: SubtitleColor) { viewModelScope.launch { prefs.setSubtitleColor(c) } }

    val subtitleBackground: StateFlow<SubtitleBackground> = prefs.subtitleBackground
        .stateIn(viewModelScope, SharingStarted.Eagerly, SubtitleBackground.SYSTEM)
    fun setSubtitleBackground(b: SubtitleBackground) { viewModelScope.launch { prefs.setSubtitleBackground(b) } }

    val downloadQuality: StateFlow<PlaybackQuality> = prefs.downloadQuality
        .stateIn(viewModelScope, SharingStarted.Eagerly, PlaybackQuality.HIGH_8)
    fun setDownloadQuality(q: PlaybackQuality) { viewModelScope.launch { prefs.setDownloadQuality(q) } }

    val preferredAudio: StateFlow<String> = prefs.preferredAudioLanguage
        .stateIn(viewModelScope, SharingStarted.Eagerly, "")
    fun setPreferredAudio(v: String) { viewModelScope.launch { prefs.setPreferredAudioLanguage(v) } }

    val preferredSubtitle: StateFlow<String> = prefs.preferredSubtitleLanguage
        .stateIn(viewModelScope, SharingStarted.Eagerly, "")
    fun setPreferredSubtitle(v: String) { viewModelScope.launch { prefs.setPreferredSubtitleLanguage(v) } }
}
