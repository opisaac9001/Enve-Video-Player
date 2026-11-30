package com.enve.video.ui.player

import androidx.lifecycle.ViewModel
import androidx.lifecycle.viewModelScope
import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.downloads.DownloadStore
import com.enve.video.core.downloads.OfflineProgressIdentity
import com.enve.video.core.downloads.OfflineProgressSync
import com.enve.video.core.playback.PlaybackEvents
import com.enve.video.core.providers.MediaProvider
import com.enve.video.core.providers.PlaybackStatus
import com.enve.video.core.providers.ProviderRegistry
import com.enve.video.data.prefs.matchesLanguagePreference
import com.enve.video.data.prefs.PlaybackQuality
import com.enve.video.providers.plex.PlexEpisode
import com.enve.video.providers.plex.PlexFullMetadata
import dagger.hilt.android.lifecycle.HiltViewModel
import javax.inject.Inject
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.Job
import kotlinx.coroutines.currentCoroutineContext
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.delay
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.flow.asStateFlow
import kotlinx.coroutines.isActive
import kotlinx.coroutines.launch

data class PlayerSession(
    val ratingKey: String,
    val title: String,
    val streamUrl: String,
    val streamHeaders: Map<String, String> = emptyMap(),
    val startPositionMillis: Long,
    val metadata: PlexFullMetadata?,
    val selectedAudioId: Int? = null,
    val selectedSubtitleId: Int? = null,
    val selectedQuality: PlaybackQuality = PlaybackQuality.AUTO,
    val selectedMediaVersionId: String? = null,
    val subtitleOffsetMillis: Int = 0,
    val playbackStatus: PlaybackStatus? = null,
    val canChangeQuality: Boolean = false,
    // Local sidecar subtitle files to side-load (offline downloads).
    val subtitles: List<com.enve.video.core.downloads.DownloadedSubtitle> = emptyList(),
    // BIF trickplay index URL for scrubber thumbnails (Plex streaming only).
    val bifUrl: String? = null,
    // Poster URL for the lock-screen / media-notification Now Playing display.
    val artworkUrl: String? = null,
    val reloadToken: Int = 0,
    // Source position = player position + timelineOffsetMillis.
    val timelineOffsetMillis: Long = 0,
    val sourceDurationMillis: Long? = null,
    val canSeekAnywhere: Boolean = true,
    val serverSelectsTracks: Boolean = false,
    val remoteSubtitle: com.enve.video.core.providers.PlaybackSubtitle? = null,
)

data class PlayerUiState(
    val isLoading: Boolean = true,
    val session: PlayerSession? = null,
    val errorText: String? = null,
    val nextEpisode: PlexEpisode? = null,
    val previousEpisode: PlexEpisode? = null,
)

@HiltViewModel
class VideoPlayerViewModel @Inject constructor(
    private val connectionStore: ConnectionStore,
    private val registry: ProviderRegistry,
    private val playbackEvents: PlaybackEvents,
    private val downloadStore: DownloadStore,
    private val offlineProgress: OfflineProgressSync,
    private val prefs: com.enve.video.data.prefs.PreferencesManager,
    @com.enve.video.core.di.ApplicationScope private val appScope: kotlinx.coroutines.CoroutineScope,
) : ViewModel() {

    val allowPortrait: Boolean get() = prefs.cachedAllowPortrait
    val swipeGesturesEnabled: Boolean get() = prefs.cachedSwipeGesturesEnabled
    val preferredAudioLanguage: String get() = prefs.cachedPreferredAudio
    val preferredSubtitleLanguage: String get() = prefs.cachedPreferredSubtitle
    val subtitleScale: Float get() = prefs.cachedSubtitleScale
    val subtitleColor get() = prefs.cachedSubtitleColor
    val subtitleBackground get() = prefs.cachedSubtitleBackground

    private val _state = MutableStateFlow(PlayerUiState())
    val state: StateFlow<PlayerUiState> = _state.asStateFlow()

    private var provider: MediaProvider? = null
    private var connectionId: String = ""
    private var progressJob: Job? = null
    private var requestJob: Job? = null
    private var transitionJob: Job? = null
    private var sessionGeneration = 0
    private var sessionEnded = false
    private var currentRatingKey: String = ""
    private var currentTitle: String = ""
    private var selectedAudioId: Int? = null
    private var selectedSubtitleId: Int? = null
    private var selectedMediaVersionId: String? = null

    // Updated by the player UI each tick so progress reports + stop use the real position.
    @Volatile private var currentPositionMillis: Long = 0
    @Volatile private var durationMillis: Int = 0
    @Volatile private var isPlayingState: Boolean = true
    private var recoveryAttempts = 0
    private var reloadPending = false
    private var desiredQuality = PlaybackQuality.AUTO
    private var desiredSubtitleOffset = 0
    private var keepaliveJob: Job? = null
    private var offlineIdentity: OfflineProgressIdentity? = null
    private var offlineRecordedMillis: Long = 0

    fun updatePosition(positionMillis: Long, durationMs: Long) {
        // Forward progress means the (possibly rebuilt) stream is healthy again.
        if (positionMillis > currentPositionMillis) recoveryAttempts = 0
        currentPositionMillis = positionMillis
        if (durationMs > 0) durationMillis = durationMs.toInt()
    }

    // Plex reaps paused transcodes without a periodic keepalive.
    fun setPlaying(playing: Boolean) {
        if (isPlayingState == playing) return
        isPlayingState = playing
        if (!playing) _state.value.session?.let { recordOfflineProgress(it.ratingKey, completed = false, flush = true, onlyIfMoved = true) }
        keepaliveJob?.cancel()
        if (!playing) {
            keepaliveJob = viewModelScope.launch {
                while (isActive) {
                    delay(20_000)
                    runCatching { provider?.pingPlaybackSession() }
                }
            }
        }
    }

    fun recoverPlayback(positionMs: Long, error: androidx.media3.common.PlaybackException? = null): Boolean {
        val p = provider ?: return false
        val session = _state.value.session ?: return false
        currentPositionMillis = positionMs.coerceAtLeast(0)
        reloadPending = true
        if (requestJob?.isActive == true) return true
        if (recoveryAttempts >= 3) {
            _state.value = _state.value.copy(errorText = "Playback couldn't be restored. Try again or check your source.")
            return false
        }
        recoveryAttempts++
        if (error != null) {
            val networkLost = error.errorCode in androidx.media3.common.PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED..
                androidx.media3.common.PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT
            p.notePlaybackFailure(session.ratingKey, networkLost, error.errorCodeName)
        }
        rebuildPlayback(forceReload = true)
        return true
    }

    // Seeks a server-anchored timeline: the provider re-anchors and returns a new transport.
    fun seekTo(sourcePositionMillis: Long) {
        val session = _state.value.session ?: return
        val p = provider ?: return
        val generation = sessionGeneration
        currentPositionMillis = sourcePositionMillis.coerceAtLeast(0)
        requestJob?.cancel()
        requestJob = viewModelScope.launch {
            try {
                val request = p.seekPlayback(session.ratingKey, currentPositionMillis.toInt()) ?: return@launch
                currentCoroutineContext().ensureActive()
                if (generation != sessionGeneration) return@launch
                if (request.subtitleStreams != null) selectedSubtitleId = request.selectedSubtitleId
                val current = _state.value.session ?: return@launch
                _state.value = _state.value.copy(session = current.applying(request, currentPositionMillis, reload = true), errorText = null)
            } catch (error: CancellationException) {
                throw error
            } catch (_: Exception) {
                if (generation == sessionGeneration) {
                    _state.value = _state.value.copy(errorText = "Couldn't seek. Check your source and try again.")
                }
            }
        }
    }

    private fun PlayerSession.applying(request: com.enve.video.core.providers.MediaPlaybackRequest, resumeAt: Long, reload: Boolean) = copy(
        streamUrl = request.url,
        streamHeaders = request.headers,
        startPositionMillis = if (reload) request.playerStartMillis ?: resumeAt else startPositionMillis,
        metadata = request.subtitleStreams?.let { streams -> metadata?.copy(subtitleStreams = streams) } ?: metadata,
        selectedSubtitleId = if (request.subtitleStreams != null) request.selectedSubtitleId else selectedSubtitleId,
        timelineOffsetMillis = request.timelineOffsetMillis,
        sourceDurationMillis = request.sourceDurationMillis,
        canSeekAnywhere = request.canSeekAnywhere,
        serverSelectsTracks = request.serverSelectsTracks,
        remoteSubtitle = request.subtitle,
        reloadToken = reloadToken + if (reload) 1 else 0,
    )

    fun retryPlayback() {
        recoveryAttempts = 0
        if (_state.value.session == null) {
            viewModelScope.launch { present(connectionId, currentRatingKey, currentTitle, selectedMediaVersionId) }
        } else {
            rebuildPlayback(forceReload = true)
        }
    }

    suspend fun present(connectionId: String, ratingKey: String, title: String, mediaVersionId: String? = null) {
        val generation = ++sessionGeneration
        sessionEnded = false
        this.connectionId = connectionId
        provider = null
        requestJob?.cancel()
        progressJob?.cancel()
        keepaliveJob?.cancel()
        offlineIdentity = null
        recoveryAttempts = 0
        reloadPending = false
        desiredQuality = prefs.qualityBlocking()
        desiredSubtitleOffset = 0
        isPlayingState = true
        _state.value = PlayerUiState(isLoading = true)
        currentRatingKey = ratingKey
        currentTitle = title
        selectedMediaVersionId = mediaVersionId
        selectedAudioId = null
        selectedSubtitleId = null
        currentPositionMillis = 0
        durationMillis = 0

        try {
            // Read persisted records so a cold-start deep link can play offline immediately.
            val localRecord = downloadStore.current().firstOrNull {
                it.connectionId == connectionId && it.ratingKey == ratingKey &&
                    it.status == com.enve.video.core.downloads.DownloadStatus.COMPLETED
            }
            currentCoroutineContext().ensureActive()
            if (generation != sessionGeneration) return
            val local = localRecord?.localPath
            if (local != null && java.io.File(local).isFile) {
                val resume = localRecord.resumeMillis.toLong()
                currentPositionMillis = resume
                durationMillis = 0
                offlineIdentity = localRecord.offlineProgressIdentity
                offlineRecordedMillis = resume
                _state.value = PlayerUiState(
                    isLoading = false,
                    session = PlayerSession(
                        ratingKey, title, android.net.Uri.fromFile(java.io.File(local)).toString(), emptyMap(),
                        resume, null, null, null, PlaybackQuality.ORIGINAL, null, 0, null, false, localRecord.subtitles,
                    ),
                )
                if (offlineIdentity != null) startOfflineProgress(ratingKey)
                return
            }

            val connection = connectionStore.awaitLoaded().firstOrNull { it.id == connectionId }
            val p = connection?.let { registry.mediaProvider(it) }
            if (p == null) {
                if (generation == sessionGeneration) {
                    _state.value = PlayerUiState(isLoading = false, errorText = "Source not found.")
                }
                return
            }
            currentCoroutineContext().ensureActive()
            if (generation != sessionGeneration) return
            provider = p
            val meta = try {
                p.fetchFullMetadata(ratingKey, includeNextEpisode = true)
            } catch (error: CancellationException) {
                throw error
            } catch (_: Exception) {
                null
            }
            currentCoroutineContext().ensureActive()
            if (generation != sessionGeneration) return
            val offset = meta?.viewOffsetMillis ?: 0
            selectedAudioId = pickAudio(meta?.audioStreams.orEmpty())
            selectedSubtitleId = pickSubtitle(meta?.subtitleStreams.orEmpty())
            selectedMediaVersionId = mediaVersionId ?: meta?.selectedMediaVersionId
            val request = p.playbackRequest(ratingKey, offset, selectedAudioId, selectedSubtitleId, selectedMediaVersionId)
            currentCoroutineContext().ensureActive()
            if (generation != sessionGeneration) return
            if (request.subtitleStreams != null) selectedSubtitleId = request.selectedSubtitleId
            currentPositionMillis = offset.toLong()
            durationMillis = request.sourceDurationMillis?.toInt() ?: meta?.durationMillis ?: 0
            _state.value = PlayerUiState(
                isLoading = false,
                session = PlayerSession(
                    ratingKey, title, request.url, request.headers, offset.toLong(), meta,
                    selectedAudioId, selectedSubtitleId, prefs.qualityBlocking(), selectedMediaVersionId,
                    0, p.playbackStatus(ratingKey), p.supportsQualitySelection,
                    bifUrl = meta?.bifPartID?.let { p.thumbnailBifUrl(it) },
                    artworkUrl = meta?.artworkPath?.let { p.imageURL(it, 600, 900) },
                ).applying(request, offset.toLong(), reload = false)
                    .copy(startPositionMillis = request.playerStartMillis ?: offset.toLong()),
                nextEpisode = meta?.nextEpisode,
                previousEpisode = meta?.previousEpisode,
            )
            try {
                p.reportPlaybackStart(ratingKey, offset)
            } catch (error: CancellationException) {
                throw error
            } catch (_: Exception) {
                // Reporting failure must not prevent a playable stream from starting.
            }
            if (generation == sessionGeneration) startProgressReporting(ratingKey)
        } catch (error: CancellationException) {
            throw error
        } catch (_: Exception) {
            if (generation == sessionGeneration) {
                _state.value = PlayerUiState(isLoading = false, errorText = "Couldn't start playback. Check your source and try again.")
            }
        }
    }

    fun selectAudio(streamId: Int) {
        selectedAudioId = streamId
        rebuildPlayback()
    }

    fun selectSubtitle(streamId: Int?) {
        selectedSubtitleId = streamId
        rebuildPlayback()
    }

    fun selectQuality(quality: PlaybackQuality) {
        val session = _state.value.session ?: return
        if (!session.canChangeQuality || quality == session.selectedQuality) return
        desiredQuality = quality
        rebuildPlayback()
    }

    fun selectVersion(sourceId: String) {
        if (sourceId == selectedMediaVersionId) return
        selectedMediaVersionId = sourceId
        rebuildPlayback()
    }

    fun adjustSubtitleOffset(deltaMillis: Int) {
        if (_state.value.session == null) return
        val offset = (desiredSubtitleOffset + deltaMillis).coerceIn(-10_000, 10_000)
        if (offset != desiredSubtitleOffset) {
            desiredSubtitleOffset = offset
            rebuildPlayback()
        }
    }

    private fun rebuildPlayback(
        forceReload: Boolean = false,
    ) {
        val session = _state.value.session ?: return
        val generation = sessionGeneration
        val p = provider
        val resumeAt = currentPositionMillis.coerceAtLeast(0).toInt()
        val audioId = selectedAudioId
        val subtitleId = selectedSubtitleId
        val versionId = selectedMediaVersionId
        val offset = desiredSubtitleOffset
        val quality = desiredQuality
        if (forceReload) reloadPending = true
        requestJob?.cancel()
        _state.value = _state.value.copy(errorText = null)
        requestJob = viewModelScope.launch {
            try {
                if (p != null && quality != prefs.qualityBlocking()) prefs.setQuality(quality)
                val request = p?.playbackRequest(session.ratingKey, resumeAt, audioId, subtitleId, versionId, offset)
                currentCoroutineContext().ensureActive()
                if (generation != sessionGeneration) return@launch
                val url = request?.url ?: session.streamUrl
                val headers = request?.headers ?: session.streamHeaders
                val reload = reloadPending || url != session.streamUrl || headers != session.streamHeaders ||
                    request?.subtitle != session.remoteSubtitle
                if (request?.subtitleStreams != null) selectedSubtitleId = request.selectedSubtitleId
                val updated = session.copy(
                    selectedAudioId = audioId,
                    selectedSubtitleId = subtitleId,
                    selectedMediaVersionId = versionId,
                    selectedQuality = if (p != null) quality else session.selectedQuality,
                    subtitleOffsetMillis = offset,
                    playbackStatus = p?.playbackStatus(session.ratingKey),
                )
                _state.value = _state.value.copy(
                    session = if (request != null) {
                        updated.applying(request, resumeAt.toLong(), reload)
                    } else {
                        updated.copy(
                            startPositionMillis = if (reload) resumeAt.toLong() else session.startPositionMillis,
                            reloadToken = session.reloadToken + if (reload) 1 else 0,
                        )
                    },
                    errorText = null,
                )
                reloadPending = false
            } catch (error: CancellationException) {
                throw error
            } catch (_: Exception) {
                if (generation == sessionGeneration) {
                    _state.value = _state.value.copy(errorText = "Couldn't update playback. Check your source and try again.")
                }
            }
        }
    }

    private fun startProgressReporting(ratingKey: String) {
        progressJob?.cancel()
        progressJob = viewModelScope.launch {
            while (isActive) {
                delay(10_000)
                val p = provider ?: return@launch
                runCatching { p.reportPlaybackProgress(ratingKey, reportableOffset(completed = false), durationMillis, !isPlayingState) }
            }
        }
    }

    // Durable checkpoints only; uploads wait for pause, stop or a lifecycle trigger.
    private fun startOfflineProgress(ratingKey: String) {
        progressJob = viewModelScope.launch {
            while (isActive) {
                delay(10_000)
                recordOfflineProgress(ratingKey, completed = false, flush = false, onlyIfMoved = true)
            }
        }
    }

    // Completion reports the full duration; the local resume point resets separately.
    private fun recordOfflineProgress(ratingKey: String, completed: Boolean, flush: Boolean, onlyIfMoved: Boolean) {
        val identity = offlineIdentity ?: return
        val duration = durationMillis.toLong()
        val position = if (completed && duration > 0) duration else currentPositionMillis.coerceAtLeast(0)
        if (onlyIfMoved && position == offlineRecordedMillis) return
        offlineProgress.record(identity, ratingKey, position, duration, forceOverwrite = position < offlineRecordedMillis, flush = flush)
        offlineRecordedMillis = position
    }

    fun playNext(onLoaded: () -> Unit) {
        playEpisode(_state.value.nextEpisode, completed = true, onLoaded)
    }

    fun playPrevious(onLoaded: () -> Unit) {
        playEpisode(_state.value.previousEpisode, completed = false, onLoaded)
    }

    private fun playEpisode(episode: PlexEpisode?, completed: Boolean, onLoaded: () -> Unit) {
        if (episode == null || transitionJob?.isActive == true) return
        val generation = sessionGeneration
        val p = provider
        val current = _state.value.session
        val sourceId = connectionId
        val offset = reportableOffset(completed)
        val duration = durationMillis
        progressJob?.cancel()
        keepaliveJob?.cancel()
        requestJob?.cancel()
        transitionJob = viewModelScope.launch {
            if (p != null && current != null) {
                runCatching { p.reportPlaybackStop(current.ratingKey, offset, duration) }
                if (completed) runCatching { p.setWatched(current.ratingKey) }
                playbackEvents.notifySessionEnded()
            }
            currentCoroutineContext().ensureActive()
            if (generation != sessionGeneration) return@launch
            present(sourceId, episode.ratingKey, episode.grandparentTitle ?: episode.title)
            onLoaded()
        }
    }

    // Called when the player screen is dismissed.
    fun endSession(completed: Boolean = false) {
        if (sessionEnded) return
        sessionEnded = true
        sessionGeneration++
        transitionJob?.cancel()
        requestJob?.cancel()
        progressJob?.cancel()
        keepaliveJob?.cancel()
        val p = provider
        val session = _state.value.session
        if (p != null && session != null) {
            val key = session.ratingKey
            val offset = reportableOffset(completed)
            val duration = durationMillis
            // Back navigation cancels viewModelScope before the stop report finishes.
            appScope.launch {
                runCatching { p.reportPlaybackStop(key, offset, duration) }
                // EOF must clear Continue Watching even if the server heuristic does not fire.
                if (completed) runCatching { p.setWatched(key) }
                playbackEvents.notifySessionEnded()
            }
        } else if (session != null) {
            // Offline download: persist the resume point; EOF resets to the start.
            val nearEnd = durationMillis > 0 && currentPositionMillis >= durationMillis - 30_000
            val resume = if (completed || nearEnd) 0L else currentPositionMillis
            val sourceId = connectionId
            val bound = offlineIdentity != null
            recordOfflineProgress(session.ratingKey, completed, flush = true, onlyIfMoved = false)
            appScope.launch {
                if (!bound) downloadStore.updateResumePosition(sourceId, session.ratingKey, resume)
                playbackEvents.notifySessionEnded()
            }
        }
    }

    // Honor the preferred-language settings, then the server's selected/default.
    private fun pickAudio(streams: List<com.enve.video.providers.plex.PlexVideoStream>): Int? {
        val pref = prefs.cachedPreferredAudio
        if (pref.isNotEmpty()) streams.firstOrNull { matchesLanguagePreference(it.language, pref) }?.let { return it.id }
        return streams.firstOrNull { it.isSelected }?.id
            ?: streams.firstOrNull { it.isDefault }?.id
            ?: streams.firstOrNull()?.id
    }

    private fun pickSubtitle(streams: List<com.enve.video.providers.plex.PlexVideoStream>): Int? {
        val pref = prefs.cachedPreferredSubtitle
        if (pref == "off") return null
        if (pref.isNotEmpty()) streams.firstOrNull { matchesLanguagePreference(it.language, pref) }?.let { return it.id }
        return streams.firstOrNull { it.isSelected }?.id
    }

    private fun reportableOffset(completed: Boolean): Int {
        val position = currentPositionMillis.coerceAtLeast(0).toInt()
        val duration = durationMillis
        if (duration <= 0) return position
        if (completed) return duration
        val completionFloor = (duration * 0.90f).toInt()
        if (position < completionFloor) return position
        return (duration * 0.89f).toInt().coerceAtLeast(0)
    }
}
