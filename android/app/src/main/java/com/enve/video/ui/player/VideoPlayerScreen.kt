@file:androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)

package com.enve.video.ui.player

import android.app.Activity
import android.content.ComponentName
import android.content.pm.ActivityInfo
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Image
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.ClosedCaption
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PictureInPictureAlt
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material.icons.filled.Replay
import androidx.compose.material.icons.filled.SkipNext
import androidx.compose.material.icons.filled.SkipPrevious
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.graphicsLayer
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.asImageBitmap
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.ContentScale
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.clearAndSetSemantics
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextAlign
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import com.enve.video.ui.marquee.EmberButton
import com.enve.video.ui.marquee.GlyphButton
import com.enve.video.ui.marquee.LocalMarquee
import com.enve.video.ui.marquee.Marquee
import com.enve.video.ui.marquee.MarqueePalette
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.marquee.Overline
import com.enve.video.ui.marquee.QuietButton
import com.enve.video.ui.marquee.player.MarqueeChapterSheet
import com.enve.video.ui.marquee.player.MarqueeQualitySheet
import com.enve.video.ui.marquee.player.MarqueeTrackSheet
import com.enve.video.ui.marquee.player.MarqueeVersionSheet
import com.enve.video.ui.marquee.player.ReelScrubber
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.session.MediaController
import androidx.media3.session.MediaSession
import androidx.media3.session.SessionToken
import androidx.media3.ui.PlayerView
import androidx.navigation.NavController
import com.enve.video.core.media.BifThumbnailLoader
import com.enve.video.core.media.JellyfinTrickplayLoader
import com.enve.video.core.playback.PlaybackService
import com.enve.video.core.playback.PlaybackSessionHolder
import com.enve.video.data.prefs.PlaybackQuality
import com.enve.video.data.prefs.matchesLanguagePreference
import com.enve.video.providers.plex.PlexMarker
import com.enve.video.providers.plex.PlexVideoStream
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch

@Composable
fun VideoPlayerScreen(
    navController: NavController,
    connectionId: String,
    ratingKey: String,
    title: String,
    initialVersionId: String? = null,
    viewModel: VideoPlayerViewModel = hiltViewModel(),
) {
    val state by viewModel.state.collectAsStateWithLifecycle()
    val context = LocalContext.current
    val activity = context as? Activity

    // Landscape lock + immersive fullscreen (hide status/nav bars) for playback.
    DisposableEffect(Unit) {
        val previous = activity?.requestedOrientation
        activity?.requestedOrientation = if (viewModel.allowPortrait)
            ActivityInfo.SCREEN_ORIENTATION_FULL_SENSOR
        else ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        val controller = activity?.window?.let { androidx.core.view.WindowCompat.getInsetsController(it, it.decorView) }
        controller?.apply {
            systemBarsBehavior = androidx.core.view.WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            hide(androidx.core.view.WindowInsetsCompat.Type.systemBars())
        }
        onDispose {
            activity?.requestedOrientation = previous ?: ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
            controller?.show(androidx.core.view.WindowInsetsCompat.Type.systemBars())
        }
    }

    val exoPlayer = remember { com.enve.video.core.playback.EnvePlayer.build(context) }
    // Lock-screen / media-notification Now Playing, hosted by PlaybackService.
    // The bridge advertises next/previous so the notification exposes episode
    // navigation; callbacks are rebound as episode adjacency loads.
    val sessionPlayer = remember { EpisodeNavPlayer(exoPlayer) }
    val mediaSession = remember { MediaSession.Builder(context, sessionPlayer).build() }
    var tracksVersion by remember { mutableIntStateOf(0) }
    var playbackEnded by remember { mutableStateOf(false) }
    var playbackError by remember { mutableStateOf<PlaybackException?>(null) }

    // Chromecast: hand the stream to the receiver while a session is live, pull
    // playback back on disconnect. Downloads and self-signed streams can't cast.
    val castPlayer = remember {
        runCatching { androidx.media3.cast.CastPlayer(com.google.android.gms.cast.framework.CastContext.getSharedInstance(context)) }.getOrNull()
    }
    var castActive by remember { mutableStateOf(false) }
    var castBlockedTitle by remember { mutableStateOf<String?>(null) }
    DisposableEffect(castPlayer) {
        val cast = castPlayer ?: return@DisposableEffect onDispose {}
        cast.setSessionAvailabilityListener(object : androidx.media3.cast.SessionAvailabilityListener {
            override fun onCastSessionAvailable() {
                val session = viewModel.state.value.session ?: return
                val url = session.streamUrl
                val mime = com.enve.video.core.playback.CastCompatibility.castMimeType(url)
                val castable = session.streamHeaders.isEmpty() && mime != null &&
                    com.enve.video.core.playback.CastCompatibility.isReceiverReachableUri(android.net.Uri.parse(url)) &&
                    com.enve.video.core.playback.CastCompatibility.receiverCanValidate(url)
                if (!castable) {
                    castBlockedTitle = session.title
                    return
                }
                val item = MediaItem.Builder()
                    .setUri(url)
                    .setMimeType(mime)
                    .setMediaMetadata(
                        MediaMetadata.Builder()
                            .setTitle(session.title)
                            .apply { session.artworkUrl?.let { setArtworkUri(android.net.Uri.parse(it)) } }
                            .build(),
                    )
                    .build()
                val startAt = exoPlayer.currentPosition
                exoPlayer.pause()
                cast.setMediaItem(item, startAt)
                cast.prepare()
                cast.play()
                castActive = true
            }

            override fun onCastSessionUnavailable() {
                if (castActive) {
                    val resumeAt = cast.currentPosition
                    castActive = false
                    exoPlayer.seekTo(resumeAt)
                    exoPlayer.play()
                }
            }
        })
        onDispose {
            cast.setSessionAvailabilityListener(null)
            cast.release()
        }
    }
    val activePlayer: Player = if (castActive && castPlayer != null) castPlayer else exoPlayer
    // Controls, reporting and recovery all work in source time; a server-anchored
    // transport routes seeks back through the provider.
    val timelineOffset = state.session?.timelineOffsetMillis ?: 0L
    val sourceDuration = state.session?.sourceDurationMillis
    val canSeekAnywhere = state.session?.canSeekAnywhere ?: true
    val timelinePlayer: Player = remember(activePlayer, timelineOffset, sourceDuration, canSeekAnywhere) {
        if (timelineOffset == 0L && sourceDuration == null && canSeekAnywhere) activePlayer
        else SourceTimelinePlayer(activePlayer, timelineOffset, sourceDuration, canSeekAnywhere) { viewModel.seekTo(it) }
    }
    val currentPlayer by rememberUpdatedState(timelinePlayer)
    LaunchedEffect(timelinePlayer, state.session?.ratingKey) {
        while (true) {
            if (state.session != null) {
                viewModel.updatePosition(timelinePlayer.currentPosition, timelinePlayer.duration.coerceAtLeast(0))
            }
            delay(500)
        }
    }

    DisposableEffect(Unit) {
        PlaybackSessionHolder.session = mediaSession
        // Connecting a controller to PlaybackService makes it adopt our session via
        // onGetSession and post the media-style notification (lock-screen controls);
        // holding the connection keeps the service alive for the screen's lifetime.
        val token = SessionToken(context, ComponentName(context, PlaybackService::class.java))
        val controllerFuture = MediaController.Builder(context, token).buildAsync()
        onDispose {
            viewModel.updatePosition(currentPlayer.currentPosition, currentPlayer.duration.coerceAtLeast(0))
            viewModel.endSession(completed = playbackEnded)
            MediaController.releaseFuture(controllerFuture)
            if (PlaybackSessionHolder.session === mediaSession) PlaybackSessionHolder.session = null
            mediaSession.release()
            exoPlayer.release()
        }
    }

    LaunchedEffect(connectionId, ratingKey, initialVersionId) {
        viewModel.present(connectionId, ratingKey, title, initialVersionId)
    }

    LaunchedEffect(state.nextEpisode, state.previousEpisode) {
        sessionPlayer.onNext = if (state.nextEpisode != null) ({ viewModel.playNext {} }) else null
        sessionPlayer.onPrevious = if (state.previousEpisode != null) ({ viewModel.playPrevious {} }) else null
    }

    // Swap the media item whenever the session changes (initial + auto-advance +
    // session-recovery rebuild, which bumps reloadToken even for an unchanged URL).
    // Offline downloads side-load their sidecar subtitles.
    LaunchedEffect(state.session?.streamUrl, state.session?.streamHeaders, state.session?.reloadToken) {
        val session = state.session ?: return@LaunchedEffect
        playbackEnded = false
        playbackError = null
        // Mid-cast stream rebuild (track/quality switch): reload the receiver at
        // its live position instead of restarting local playback underneath it.
        if (castActive && castPlayer != null) {
            val mime = com.enve.video.core.playback.CastCompatibility.castMimeType(session.streamUrl)
            if (mime != null) {
                val resumeAt = castPlayer.currentPosition
                castPlayer.setMediaItem(
                    MediaItem.Builder().setUri(session.streamUrl).setMimeType(mime)
                        .setMediaMetadata(MediaMetadata.Builder().setTitle(session.title).build())
                        .build(),
                    resumeAt,
                )
                castPlayer.prepare()
                castPlayer.play()
            }
            return@LaunchedEffect
        }
        val builder = MediaItem.Builder().setUri(session.streamUrl)
        builder.setMediaMetadata(
            MediaMetadata.Builder()
                .setTitle(session.title)
                .apply { session.artworkUrl?.let { setArtworkUri(android.net.Uri.parse(it)) } }
                .build(),
        )
        val remoteSubtitle = session.remoteSubtitle
        if (session.subtitles.isNotEmpty()) {
            builder.setSubtitleConfigurations(
                session.subtitles.map { sub ->
                    MediaItem.SubtitleConfiguration.Builder(android.net.Uri.fromFile(java.io.File(sub.path)))
                        .setMimeType(subtitleMime(sub.path))
                        .setLanguage(sub.language)
                        .setLabel(sub.displayTitle)
                        .build()
                },
            )
        } else if (remoteSubtitle != null) {
            builder.setSubtitleConfigurations(
                listOf(
                    MediaItem.SubtitleConfiguration.Builder(android.net.Uri.parse(remoteSubtitle.url))
                        .setId(SERVER_SUBTITLE_ID)
                        .setMimeType(remoteSubtitle.mimeType)
                        .setLanguage(remoteSubtitle.language)
                        .setLabel(remoteSubtitle.label)
                        .setSelectionFlags(C.SELECTION_FLAG_DEFAULT)
                        .build(),
                ),
            )
        }
        com.enve.video.core.playback.EnvePlayer.setRequestHeaders(exoPlayer, session.streamHeaders)
        exoPlayer.setMediaItem(builder.build())
        exoPlayer.prepare()
        if (session.startPositionMillis > 0) exoPlayer.seekTo(session.startPositionMillis)
        exoPlayer.play()
    }

    // When server metadata has no track info (some Jellyfin/Emby items), fall
    // back to the embedded tracks ExoPlayer parsed from the file — positional
    // ids line up with matchingTrack's candidate enumeration.
    val audioStreams = state.session?.metadata?.audioStreams.orEmpty()
        .ifEmpty { remember(tracksVersion) { embeddedTrackStreams(exoPlayer, C.TRACK_TYPE_AUDIO) } }
    val subtitleStreams = state.session?.metadata?.subtitleStreams.orEmpty()
        .ifEmpty { remember(tracksVersion) { embeddedTrackStreams(exoPlayer, C.TRACK_TYPE_TEXT) } }

    // Embedded-track lists carry no server selection, so the preferred languages seed
    // them once per item; a manual pick clears the seed and the session id takes over.
    val sessionKey = state.session?.ratingKey
    var embeddedSeeded by remember(sessionKey) { mutableStateOf(false) }
    var seededAudioId by remember(sessionKey) { mutableStateOf<Int?>(null) }
    var seededSubtitleId by remember(sessionKey) { mutableStateOf<Int?>(null) }
    val selectedAudioId = seededAudioId ?: state.session?.selectedAudioId
    val selectedSubtitleId = seededSubtitleId ?: state.session?.selectedSubtitleId

    LaunchedEffect(selectedAudioId, selectedSubtitleId, state.session?.metadata, tracksVersion) {
        val session = state.session ?: return@LaunchedEffect
        if (session.serverSelectsTracks) {
            applyServerSubtitle(exoPlayer, session.remoteSubtitle != null)
            return@LaunchedEffect
        }
        if (!embeddedSeeded && exoPlayer.currentTracks.groups.isNotEmpty()) {
            embeddedSeeded = true
            if (session.metadata?.audioStreams.isNullOrEmpty()) {
                seededAudioId = preferredTrackId(audioStreams, viewModel.preferredAudioLanguage)
            }
            if (session.metadata?.subtitleStreams.isNullOrEmpty()) {
                seededSubtitleId = preferredTrackId(subtitleStreams, viewModel.preferredSubtitleLanguage)
            }
        }
        applySelectedTrack(
            exoPlayer = exoPlayer,
            trackType = C.TRACK_TYPE_AUDIO,
            selectedId = seededAudioId ?: session.selectedAudioId,
            streams = audioStreams,
        )
        applySelectedTrack(
            exoPlayer = exoPlayer,
            trackType = C.TRACK_TYPE_TEXT,
            selectedId = seededSubtitleId ?: session.selectedSubtitleId,
            streams = subtitleStreams,
        )
    }

    val close: () -> Unit = {
        navController.popBackStack()
    }
    BackHandler { close() }

    // Track the real video aspect ratio + playing state for the PiP window.
    // Keyed on the active player so EOF/errors from the cast receiver count too.
    var videoAspect by remember { mutableStateOf(android.util.Rational(16, 9)) }
    var pipIsPlaying by remember { mutableStateOf(true) }
    var pipSourceRect by remember { mutableStateOf<android.graphics.Rect?>(null) }
    DisposableEffect(activePlayer) {
        val listener = object : Player.Listener {
            override fun onVideoSizeChanged(size: androidx.media3.common.VideoSize) {
                if (size.width > 0 && size.height > 0) videoAspect = pipAspect(size.width, size.height)
            }
            override fun onIsPlayingChanged(isPlaying: Boolean) {
                pipIsPlaying = isPlaying
                viewModel.setPlaying(isPlaying)
            }
            override fun onPlaybackStateChanged(playbackState: Int) {
                if (playbackState == Player.STATE_ENDED) playbackEnded = true
            }
            override fun onTracksChanged(tracks: androidx.media3.common.Tracks) { tracksVersion++ }
            // A reaped Plex transcode session surfaces here; rebuild a fresh stream at the
            // live position, and surface the failure once the VM can't (offline / budget spent).
            override fun onPlayerError(error: PlaybackException) {
                if (!viewModel.recoverPlayback(currentPlayer.currentPosition, error)) playbackError = error
            }
        }
        activePlayer.addListener(listener)
        onDispose { activePlayer.removeListener(listener) }
    }

    fun pipParams(): android.app.PictureInPictureParams =
        android.app.PictureInPictureParams.Builder()
            .setAspectRatio(videoAspect)
            .setActions(listOf(com.enve.video.core.playback.PipActions.playPause(context, pipIsPlaying)))
            .apply {
                pipSourceRect?.let { if (!it.isEmpty) setSourceRectHint(it) }
                if (android.os.Build.VERSION.SDK_INT >= 31) setAutoEnterEnabled(true)
            }
            .build()

    val enterPip: () -> Unit = { runCatching { activity?.enterPictureInPictureMode(pipParams()) } }

    val mainActivity = activity as? com.enve.video.MainActivity
    val playing = state.session != null
    val inPip by (mainActivity?.isInPipMode ?: remember { kotlinx.coroutines.flow.MutableStateFlow(false) })
        .collectAsStateWithLifecycle()

    // The PiP play/pause button broadcasts; toggle the player when it fires.
    DisposableEffect(exoPlayer) {
        val receiver = object : android.content.BroadcastReceiver() {
            override fun onReceive(c: android.content.Context?, i: android.content.Intent?) {
                if (exoPlayer.isPlaying) exoPlayer.pause() else exoPlayer.play()
            }
        }
        androidx.core.content.ContextCompat.registerReceiver(
            context, receiver,
            android.content.IntentFilter(com.enve.video.core.playback.PipActions.ACTION_PLAY_PAUSE),
            androidx.core.content.ContextCompat.RECEIVER_NOT_EXPORTED,
        )
        onDispose { runCatching { context.unregisterReceiver(receiver) } }
    }

    // Keep PiP params fresh (aspect, play/pause icon, auto-enter on API 31+).
    LaunchedEffect(playing, videoAspect, pipIsPlaying, pipSourceRect) {
        if (playing) runCatching { activity?.setPictureInPictureParams(pipParams()) }
    }
    // Home-press entry for pre-Android-12; disarm auto-enter when leaving the player.
    DisposableEffect(Unit) {
        mainActivity?.onUserLeave = {
            if (android.os.Build.VERSION.SDK_INT < 31) runCatching { activity?.enterPictureInPictureMode(pipParams()) }
        }
        onDispose {
            mainActivity?.onUserLeave = null
            if (android.os.Build.VERSION.SDK_INT >= 31) runCatching {
                activity?.setPictureInPictureParams(
                    android.app.PictureInPictureParams.Builder().setAutoEnterEnabled(false).build(),
                )
            }
        }
    }
    // Release the orientation lock while in PiP — a forced landscape request
    // fights the PiP window and kicks it back to fullscreen.
    LaunchedEffect(inPip) {
        activity?.requestedOrientation = when {
            inPip -> ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
            viewModel.allowPortrait -> ActivityInfo.SCREEN_ORIENTATION_FULL_SENSOR
            else -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        }
    }

    var aspectFill by remember { mutableStateOf(false) }
    // Keyboard playback controls belong to the foreground sheet or dialog while one is visible.
    var overlayModalOpen by remember { mutableStateOf(false) }
    var spaceKeyDown by remember { mutableStateOf(false) }
    val keyboardFocus = remember { FocusRequester() }
    LaunchedEffect(state.session != null, overlayModalOpen, castBlockedTitle, inPip, playbackError, state.errorText) {
        val suppressed = overlayModalOpen || castBlockedTitle != null || inPip || playbackError != null || state.errorText != null
        if (suppressed) {
            spaceKeyDown = false
        } else if (state.session != null) {
            keyboardFocus.requestFocus()
        }
    }
    Box(
        Modifier
            .fillMaxSize()
            .background(Color.Black)
            .focusRequester(keyboardFocus)
            .focusable()
            .onKeyEvent { event ->
                if (overlayModalOpen || castBlockedTitle != null || inPip || playbackError != null || state.errorText != null) return@onKeyEvent false
                when (event.key) {
                    Key.Spacebar -> {
                        if (event.type == KeyEventType.KeyUp) {
                            spaceKeyDown = false
                        } else if (!spaceKeyDown) {
                            spaceKeyDown = true
                            if (activePlayer.isPlaying) activePlayer.pause() else activePlayer.play()
                        }
                        true
                    }
                    Key.DirectionLeft, Key.DirectionRight -> {
                        if (event.type == KeyEventType.KeyDown) {
                            timelinePlayer.seekBy(if (event.key == Key.DirectionLeft) -15_000L else 15_000L)
                        }
                        true
                    }
                    else -> false
                }
            },
    ) {
        if (state.session != null) {
            AndroidView(
                factory = {
                    PlayerView(it).apply {
                        player = exoPlayer
                        useController = false
                        keepScreenOn = true
                        setBackgroundColor(android.graphics.Color.BLACK)
                        com.enve.video.core.playback.EnvePlayer.applySubtitleStyle(
                            subtitleView, viewModel.subtitleScale, viewModel.subtitleColor, viewModel.subtitleBackground,
                        )
                    }
                },
                update = {
                    it.resizeMode = if (aspectFill) {
                        androidx.media3.ui.AspectRatioFrameLayout.RESIZE_MODE_ZOOM
                    } else {
                        androidx.media3.ui.AspectRatioFrameLayout.RESIZE_MODE_FIT
                    }
                },
                modifier = Modifier
                    .fillMaxSize()
                    .onGloballyPositioned { coordinates ->
                        val bounds = coordinates.boundsInWindow()
                        pipSourceRect = android.graphics.Rect(
                            bounds.left.roundToInt(),
                            bounds.top.roundToInt(),
                            bounds.right.roundToInt(),
                            bounds.bottom.roundToInt(),
                        )
                    },
            )
            if (!inPip) PlayerControlsOverlay(
                exoPlayer = timelinePlayer,
                title = state.session?.title ?: title,
                metadata = state.session?.metadata,
                bifUrl = state.session?.bifUrl,
                audioStreams = audioStreams,
                subtitleStreams = subtitleStreams,
                selectedAudioId = selectedAudioId,
                selectedSubtitleId = selectedSubtitleId,
                subtitleOffsetMillis = state.session?.subtitleOffsetMillis ?: 0,
                selectedQuality = state.session?.selectedQuality ?: PlaybackQuality.AUTO,
                selectedMediaVersionId = state.session?.selectedMediaVersionId,
                playbackStatus = state.session?.playbackStatus,
                canChangeQuality = state.session?.canChangeQuality == true,
                hasNextEpisode = state.nextEpisode != null,
                hasPreviousEpisode = state.previousEpisode != null,
                nextEpisodeTitle = state.nextEpisode?.let {
                    "${it.seasonEpisodeLabel} · ${it.title}"
                },
                aspectFill = aspectFill,
                swipeGesturesEnabled = viewModel.swipeGesturesEnabled,
                onSetAspectFill = { aspectFill = it },
                onClose = close,
                onPlayNext = { viewModel.playNext {} },
                onPlayPrevious = { viewModel.playPrevious {} },
                onSelectAudio = { seededAudioId = null; viewModel.selectAudio(it) },
                onSelectSubtitle = { seededSubtitleId = null; viewModel.selectSubtitle(it) },
                onAdjustSubtitleOffset = { viewModel.adjustSubtitleOffset(it) },
                onSelectQuality = { viewModel.selectQuality(it) },
                onSelectVersion = { viewModel.selectVersion(it) },
                onEnterPip = enterPip,
                onModalVisibilityChanged = { overlayModalOpen = it },
            )
        } else if (state.isLoading) {
            CircularProgressIndicator(color = Color.White, modifier = Modifier.align(Alignment.Center))
        }

        if (playbackError != null || state.errorText != null) {
            if (!inPip) PlaybackErrorOverlay(
                error = playbackError,
                fallbackMessage = state.errorText ?: if (state.session?.streamUrl?.startsWith("file:") == true) {
                    "This download couldn't be played."
                } else {
                    "This video couldn't be played on this device."
                },
                onRetry = {
                    playbackError = null
                    viewModel.retryPlayback()
                },
                onClose = close,
            )
        }
    }

    castBlockedTitle?.let { blocked ->
        androidx.compose.material3.AlertDialog(
            onDismissRequest = { castBlockedTitle = null },
            title = { Text("Can't Cast This Video") },
            text = { Text("\"$blocked\" streams from a server the Chromecast can't reach directly. Downloads and self-signed servers play on this device only.") },
            confirmButton = {
                androidx.compose.material3.TextButton(onClick = { castBlockedTitle = null }) { Text("OK") }
            },
        )
    }
}

private const val SERVER_SUBTITLE_ID = "server-subtitle"

// The server already chose the tracks: show only its sidecar, never an embedded
// text track it didn't pick.
private fun applyServerSubtitle(exoPlayer: Player, hasSidecar: Boolean) {
    val builder = exoPlayer.trackSelectionParameters.buildUpon()
        .clearOverridesOfType(C.TRACK_TYPE_TEXT)
        .setTrackTypeDisabled(C.TRACK_TYPE_TEXT, !hasSidecar)
    if (hasSidecar) {
        exoPlayer.currentTracks.groups
            .filter { it.type == C.TRACK_TYPE_TEXT }
            .firstNotNullOfOrNull { group ->
                (0 until group.length).firstOrNull { group.getTrackFormat(it).id?.endsWith(SERVER_SUBTITLE_ID) == true }
                    ?.let { TrackSelectionOverride(group.mediaTrackGroup, it) }
            }
            ?.let(builder::setOverrideForType)
    }
    exoPlayer.trackSelectionParameters = builder.build()
}

private fun subtitleMime(path: String): String = when (path.substringAfterLast('.', "").lowercase()) {
    "vtt" -> androidx.media3.common.MimeTypes.TEXT_VTT
    "ass", "ssa" -> androidx.media3.common.MimeTypes.TEXT_SSA
    else -> androidx.media3.common.MimeTypes.APPLICATION_SUBRIP
}

// Android requires the PiP aspect ratio within ~[0.418, 2.39]; clamp wide/tall
// frames so setAspectRatio doesn't throw.
private fun pipAspect(width: Int, height: Int): android.util.Rational {
    val ratio = width.toFloat() / height.toFloat()
    return when {
        ratio > 2.39f -> android.util.Rational(239, 100)
        ratio < 0.42f -> android.util.Rational(42, 100)
        else -> android.util.Rational(width, height)
    }
}

// Synthesizes track entries from the file's embedded tracks for items whose
// server metadata has none. Enumeration order matches matchingTrack's candidate
// list exactly, so the positional id (0, 1, 2…) maps straight back to a track.
private fun embeddedTrackStreams(exoPlayer: Player, trackType: Int): List<PlexVideoStream> =
    exoPlayer.currentTracks.groups.filter { it.type == trackType }
        .flatMap { group -> (0 until group.length).map { index -> group to index } }
        .mapIndexed { position, (group, index) ->
            val format = group.getTrackFormat(index)
            val isAudio = trackType == C.TRACK_TYPE_AUDIO
            val fallback = if (isAudio) "Audio ${position + 1}" else "Subtitle ${position + 1}"
            PlexVideoStream(
                id = position,
                isAudio = isAudio,
                isDefault = false,
                isSelected = group.isTrackSelected(index),
                displayTitle = format.label
                    ?: format.language?.uppercase()
                    ?: format.codecs?.let { "$fallback ($it)" }
                    ?: fallback,
                language = format.language,
                codec = format.codecs,
            )
        }

private fun preferredTrackId(streams: List<PlexVideoStream>, preference: String): Int? =
    if (preference.isEmpty() || preference == "off") null
    else streams.firstOrNull { matchesLanguagePreference(it.language, preference) }?.id

private fun applySelectedTrack(
    exoPlayer: Player,
    trackType: Int,
    selectedId: Int?,
    streams: List<PlexVideoStream>,
) {
    val builder = exoPlayer.trackSelectionParameters
        .buildUpon()
        .clearOverridesOfType(trackType)
        .setTrackTypeDisabled(trackType, trackType == C.TRACK_TYPE_TEXT && selectedId == null)

    if (selectedId != null) {
        val selected = streams.firstOrNull { it.id == selectedId }
        val match = matchingTrack(exoPlayer, trackType, selected, streams)
        if (match != null) {
            builder.setOverrideForType(TrackSelectionOverride(match.group.getMediaTrackGroup(), match.trackIndex))
        }
    }

    exoPlayer.trackSelectionParameters = builder.build()
}

private data class TrackMatch(
    val group: androidx.media3.common.Tracks.Group,
    val trackIndex: Int,
)

private fun matchingTrack(
    exoPlayer: Player,
    trackType: Int,
    selected: PlexVideoStream?,
    streams: List<PlexVideoStream>,
): TrackMatch? {
    val groups = exoPlayer.currentTracks.groups.filter { it.type == trackType }
    val candidates = groups.flatMap { group ->
        (0 until group.length).map { index -> TrackMatch(group, index) }
    }
    if (candidates.isEmpty()) return null

    val selectedPosition = streams.indexOfFirst { it.id == selected?.id }.takeIf { it >= 0 }
    if (selectedPosition != null && selectedPosition < candidates.size) return candidates[selectedPosition]

    val language = selected?.language?.lowercase()?.takeIf { it.isNotBlank() }
    if (language != null) {
        candidates.firstOrNull { match ->
            match.group.getTrackFormat(match.trackIndex).language?.lowercase() == language
        }?.let { return it }
    }

    val title = selected?.displayTitle?.lowercase()
    if (!title.isNullOrBlank()) {
        candidates.firstOrNull { match ->
            val format = match.group.getTrackFormat(match.trackIndex)
            val label = format.label?.lowercase().orEmpty()
            val id = format.id?.lowercase().orEmpty()
            label.isNotBlank() && (title.contains(label) || label.contains(title)) ||
                id.isNotBlank() && title.contains(id)
        }?.let { return it }
    }

    return null
}

@OptIn(androidx.compose.material3.ExperimentalMaterial3Api::class)
@Composable
private fun PlayerControlsOverlay(
    exoPlayer: Player,
    title: String,
    metadata: com.enve.video.providers.plex.PlexFullMetadata?,
    bifUrl: String?,
    audioStreams: List<PlexVideoStream>,
    subtitleStreams: List<PlexVideoStream>,
    selectedAudioId: Int?,
    selectedSubtitleId: Int?,
    subtitleOffsetMillis: Int,
    selectedQuality: PlaybackQuality,
    selectedMediaVersionId: String?,
    playbackStatus: com.enve.video.core.providers.PlaybackStatus?,
    canChangeQuality: Boolean,
    hasNextEpisode: Boolean,
    hasPreviousEpisode: Boolean,
    nextEpisodeTitle: String?,
    aspectFill: Boolean,
    swipeGesturesEnabled: Boolean,
    onSetAspectFill: (Boolean) -> Unit,
    onClose: () -> Unit,
    onPlayNext: () -> Unit,
    onPlayPrevious: () -> Unit,
    onSelectAudio: (Int) -> Unit,
    onSelectSubtitle: (Int?) -> Unit,
    onAdjustSubtitleOffset: (Int) -> Unit,
    onSelectQuality: (PlaybackQuality) -> Unit,
    onSelectVersion: (String) -> Unit,
    onEnterPip: () -> Unit,
    onModalVisibilityChanged: (Boolean) -> Unit,
) {
    val introMarker = metadata?.introMarker
    val creditsMarker = metadata?.creditsMarker
    var controlsVisible by remember { mutableStateOf(true) }
    var isPlaying by remember { mutableStateOf(true) }
    var isBuffering by remember { mutableStateOf(false) }
    var positionMs by remember { mutableLongStateOf(0L) }
    var durationMs by remember { mutableLongStateOf(0L) }
    var ended by remember { mutableStateOf(false) }
    var showNextPrompt by remember { mutableStateOf(false) }
    // Latched by Cancel so the prompt doesn't re-appear on the next position tick.
    var nextPromptDeclined by remember { mutableStateOf(false) }
    var nextCountdown by remember { mutableIntStateOf(0) }
    var scrubbing by remember { mutableStateOf(false) }
    var scrubFraction by remember { mutableStateOf(0f) }
    var speed by remember { mutableStateOf(1f) }
    var showSpeedMenu by remember { mutableStateOf(false) }
    var showTrackSheet by remember { mutableStateOf(false) }
    var showChapterSheet by remember { mutableStateOf(false) }
    var showQualitySheet by remember { mutableStateOf(false) }
    var showVersionSheet by remember { mutableStateOf(false) }

    val modalOpen = showSpeedMenu || showTrackSheet || showChapterSheet ||
        showQualitySheet || showVersionSheet || showNextPrompt
    LaunchedEffect(modalOpen) { onModalVisibilityChanged(modalOpen) }

    // Gestures: double-tap halves = ±15s, pinch = fill/fit; when swipes are enabled,
    // right-side vertical drag = volume and horizontal drag = seek (left vertical is ignored).
    val context = LocalContext.current
    val audioManager = remember { context.getSystemService(android.content.Context.AUDIO_SERVICE) as android.media.AudioManager }
    var gestureMode by remember { mutableIntStateOf(0) }
    var seekTargetMs by remember { mutableLongStateOf(0L) }
    var seekStartMs by remember { mutableLongStateOf(0L) }
    var volumeStart by remember { mutableStateOf(0f) }
    var dragStartX by remember { mutableStateOf(0f) }
    var hud by remember { mutableStateOf<String?>(null) }
    // Bumped for transient HUDs (double-tap, pinch) so they self-dismiss.
    var hudFlash by remember { mutableIntStateOf(0) }
    LaunchedEffect(hudFlash) {
        if (hudFlash > 0) {
            delay(700)
            hud = null
        }
    }

    // BIF scrubber thumbnails (Plex). loadComplete flips so thumbnail() is re-read
    // once the index has been fetched and parsed.
    val bifLoader = remember(bifUrl) { BifThumbnailLoader(bifUrl) }
    var bifLoaded by remember(bifUrl) { mutableStateOf(false) }
    LaunchedEffect(bifUrl) {
        if (bifLoader.isAvailable) { bifLoader.loadIfNeeded(); bifLoaded = true }
    }
    val trickplayInfo = metadata?.trickplay
    val trickplayLoader = remember(trickplayInfo) { JellyfinTrickplayLoader(trickplayInfo) }
    var scrubBitmap by remember(bifUrl, trickplayInfo) { mutableStateOf<android.graphics.Bitmap?>(null) }
    LaunchedEffect(scrubbing, scrubFraction, durationMs, bifLoaded, bifUrl, trickplayInfo) {
        scrubBitmap = if (scrubbing && durationMs > 0) {
            val scrubMs = (scrubFraction * durationMs).toInt()
            if (bifLoaded) bifLoader.thumbnail(scrubMs)
            else if (trickplayLoader.isAvailable) trickplayLoader.thumbnail(scrubMs)
            else null
        } else {
            null
        }
    }

    DisposableEffect(exoPlayer) {
        val listener = object : Player.Listener {
            override fun onIsPlayingChanged(playing: Boolean) { isPlaying = playing }
            override fun onPlaybackStateChanged(playbackState: Int) {
                isBuffering = playbackState == Player.STATE_BUFFERING
                if (playbackState == Player.STATE_ENDED) ended = true
            }
        }
        exoPlayer.addListener(listener)
        onDispose { exoPlayer.removeListener(listener) }
    }

    // Position polling + report-position bridge. Keyed on the player so a
    // cast handoff swaps the source of truth.
    LaunchedEffect(exoPlayer) {
        while (true) {
            if (!scrubbing) positionMs = exoPlayer.currentPosition
            durationMs = exoPlayer.duration.coerceAtLeast(0)
            delay(500)
        }
    }

    // Auto-hide after 4.5s while playing (controls stay up while paused).
    LaunchedEffect(controlsVisible, isPlaying) {
        if (controlsVisible && isPlaying) {
            delay(4500)
            controlsVisible = false
        }
    }

    // Prompt state belongs to one episode; a new item (auto-advance) resets it.
    LaunchedEffect(metadata?.ratingKey) {
        ended = false
        showNextPrompt = false
        nextPromptDeclined = false
    }

    // Near-end prompt: counts down the episode's actual tail so auto-advance
    // lands at the real end. Seeking back out of the ending withdraws it.
    LaunchedEffect(positionMs, durationMs, hasNextEpisode) {
        if (!hasNextEpisode || durationMs <= 0 || scrubbing) return@LaunchedEffect
        val remaining = durationMs - positionMs
        if ((showNextPrompt || nextPromptDeclined) && remaining > 35_000) {
            showNextPrompt = false
            nextPromptDeclined = false
            return@LaunchedEffect
        }
        if (!showNextPrompt && !nextPromptDeclined && remaining in 1..30_000) {
            nextCountdown = ((remaining / 1000).toInt()).coerceAtLeast(1)
            showNextPrompt = true
        }
    }

    // Countdown holds while paused — advancing mid-pause would yank the user
    // off a frame they chose to sit on.
    LaunchedEffect(showNextPrompt) {
        while (showNextPrompt) {
            delay(1000)
            if (!showNextPrompt) break
            if (isPlaying) nextCountdown -= 1
            if (nextCountdown <= 0) {
                showNextPrompt = false
                ended = false
                onPlayNext()
                break
            }
        }
    }

    // End-of-item → advance, prompt, or close.
    LaunchedEffect(ended) {
        if (!ended) return@LaunchedEffect
        when {
            !hasNextEpisode || nextPromptDeclined -> onClose()
            showNextPrompt -> {
                showNextPrompt = false
                ended = false
                onPlayNext()
            }
            else -> {
                // No duration metadata, so the prompt never appeared — offer it now.
                nextCountdown = 10
                showNextPrompt = true
            }
        }
    }

    val activeMarker = remember(positionMs, introMarker, creditsMarker) {
        val pos = positionMs.toInt()
        when {
            introMarker != null && pos in introMarker.startMillis until introMarker.endMillis -> "Skip Intro" to introMarker
            creditsMarker != null && pos in creditsMarker.startMillis until creditsMarker.endMillis -> "Skip Credits" to creditsMarker
            else -> null
        }
    }

    // Scrubber ticks at chapter + intro/credits boundaries (fractions of duration).
    val scrubberTicks = remember(metadata, durationMs) {
        if (durationMs <= 0) emptyList()
        else {
            val total = durationMs.toFloat()
            val list = metadata?.chapters.orEmpty().map { it.startMillis / total }.toMutableList()
            introMarker?.let { list.add(it.startMillis / total) }
            creditsMarker?.let { list.add(it.startMillis / total) }
            list.distinct().sorted()
        }
    }

    // The player is always a dark room — force an ink palette for the on-video
    // chrome (GlyphButton/QuietButton/ReelScrubber) regardless of app theme.
    val ambientAccent = MarqueeTheme.palette.ember
    val ink = remember(ambientAccent) { MarqueePalette.ink(ambientAccent) }

    CompositionLocalProvider(LocalMarquee provides ink) {
    Box(
        Modifier
            .fillMaxSize()
            .pointerInput(Unit) {
                detectTapGestures(
                    onTap = { controlsVisible = !controlsVisible },
                    onDoubleTap = { offset ->
                        val forward = offset.x > size.width / 2f
                        exoPlayer.seekBy(if (forward) 15_000L else -15_000L)
                        hud = if (forward) "+15s" else "−15s"
                        hudFlash++
                    },
                )
            }
            .pointerInput(aspectFill) {
                // Two-finger pinch toggles fill/fit; single-finger events pass
                // through untouched so tap/drag detection keeps working.
                awaitEachGesture {
                    awaitFirstDown(requireUnconsumed = false)
                    var zoom = 1f
                    while (true) {
                        val event = awaitPointerEvent()
                        if (event.changes.none { it.pressed }) break
                        if (event.changes.size >= 2) {
                            zoom *= event.calculateZoom()
                            if (zoom > 1.2f && !aspectFill) {
                                onSetAspectFill(true)
                                hud = "Fill"
                                hudFlash++
                                zoom = 1f
                            } else if (zoom < 0.83f && aspectFill) {
                                onSetAspectFill(false)
                                hud = "Fit"
                                hudFlash++
                                zoom = 1f
                            }
                            event.changes.forEach { it.consume() }
                        }
                    }
                }
            }
            .pointerInput(durationMs, swipeGesturesEnabled) {
                if (!swipeGesturesEnabled) return@pointerInput
                var totalDx = 0f
                var totalDy = 0f
                detectDragGestures(
                    onDragStart = { offset ->
                        totalDx = 0f
                        totalDy = 0f
                        gestureMode = 0
                        dragStartX = offset.x
                        seekStartMs = positionMs
                        val max = audioManager.getStreamMaxVolume(android.media.AudioManager.STREAM_MUSIC).coerceAtLeast(1)
                        volumeStart = audioManager.getStreamVolume(android.media.AudioManager.STREAM_MUSIC).toFloat() / max
                    },
                    onDragEnd = {
                        if (gestureMode == 2) exoPlayer.seekTo(seekTargetMs)
                        gestureMode = 0
                        scrubbing = false
                        hud = null
                    },
                    onDragCancel = {
                        gestureMode = 0
                        scrubbing = false
                        hud = null
                    },
                ) { change, amount ->
                    totalDx += amount.x
                    totalDy += amount.y
                    // 1 = ignored (left vertical), 2 = seek, 3 = volume.
                    if (gestureMode == 0 && (abs(totalDx) > 24f || abs(totalDy) > 24f)) {
                        gestureMode = when {
                            abs(totalDx) > abs(totalDy) -> 2
                            dragStartX > size.width / 2f -> 3
                            else -> 1
                        }
                    }
                    when (gestureMode) {
                        3 -> {
                            val h = size.height.toFloat().coerceAtLeast(1f)
                            val v = (volumeStart - totalDy / h).coerceIn(0f, 1f)
                            val max = audioManager.getStreamMaxVolume(android.media.AudioManager.STREAM_MUSIC)
                            audioManager.setStreamVolume(
                                android.media.AudioManager.STREAM_MUSIC,
                                (v * max).toInt().coerceIn(0, max),
                                0,
                            )
                            hud = "Volume ${(v * 100).toInt()}%"
                        }
                        2 -> {
                            val w = size.width.toFloat().coerceAtLeast(1f)
                            val dur = durationMs.coerceAtLeast(1)
                            val delta = (totalDx / w * dur).toLong()
                            seekTargetMs = (seekStartMs + delta).coerceIn(0, dur)
                            scrubbing = true
                            scrubFraction = seekTargetMs.toFloat() / dur
                            val sign = if (delta >= 0) "+" else "-"
                            hud = "${formatTime(seekTargetMs)}  ($sign${formatTime(abs(delta))})"
                        }
                    }
                    change.consume()
                }
            },
    ) {
        if (isBuffering) {
            CircularProgressIndicator(color = Color.White, modifier = Modifier.align(Alignment.Center))
        }

        hud?.let { text ->
            Box(
                Modifier
                    .align(Alignment.Center)
                    .clip(RoundedCornerShape(Marquee.radiusInner))
                    .background(Color.Black.copy(alpha = 0.6f))
                    .padding(horizontal = 22.dp, vertical = 14.dp),
            ) {
                Text(text, color = Color.White, style = MarqueeType.ui(16.sp, FontWeight.SemiBold))
            }
        }

        // BIF scrubber thumbnail — shown for both the scrubber and the seek gesture,
        // so it sits at the root (the controls Column is hidden during a gesture seek).
        if (scrubbing && durationMs > 0) {
            scrubBitmap?.let { bmp ->
                Image(
                    bitmap = bmp.asImageBitmap(),
                    contentDescription = null,
                    contentScale = ContentScale.Fit,
                    modifier = Modifier
                        .align(Alignment.BottomCenter)
                        .systemBarsPadding()
                        .padding(bottom = 120.dp)
                        .width(168.dp)
                        .height(94.dp)
                        .clip(RoundedCornerShape(8.dp))
                        .border(1.dp, Color.White.copy(alpha = 0.5f), RoundedCornerShape(8.dp)),
                )
            }
        }

        if (controlsVisible) {
            Box(Modifier.fillMaxSize().background(Color.Black.copy(alpha = 0.4f)))

            Column(Modifier.fillMaxSize().systemBarsPadding().padding(horizontal = 20.dp)) {
                Box(Modifier.fillMaxWidth().padding(top = 8.dp)) {
                    GlyphButton(
                        Icons.Filled.Close, "Close",
                        Modifier.align(Alignment.CenterStart), size = 40.dp, glyphSize = 16.dp,
                    ) { onClose() }
                    Column(
                        Modifier.align(Alignment.Center).padding(horizontal = 96.dp),
                        horizontalAlignment = Alignment.CenterHorizontally,
                    ) {
                        Overline("Now Showing", color = Color.White.copy(alpha = 0.6f))
                        Text(
                            title,
                            color = Color.White,
                            style = MarqueeType.display(17.sp, FontWeight.SemiBold),
                            maxLines = 1,
                        )
                    }
                    Row(
                        Modifier.align(Alignment.CenterEnd),
                        horizontalArrangement = Arrangement.spacedBy(10.dp),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        CastButton(Modifier.size(40.dp))
                        GlyphButton(
                            Icons.Filled.PictureInPictureAlt, "Picture in Picture",
                            size = 40.dp, glyphSize = 16.dp,
                        ) { controlsVisible = false; onEnterPip() }
                    }
                }

                Spacer(Modifier.weight(1f))

                if (!scrubbing) {
                    val hasEpisodeNav = hasPreviousEpisode || hasNextEpisode
                    Row(
                        Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(if (hasEpisodeNav) 24.dp else 48.dp, Alignment.CenterHorizontally),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        if (hasPreviousEpisode) {
                            GlyphButton(Icons.Filled.SkipPrevious, "Previous Episode", size = 44.dp, glyphSize = 20.dp) {
                                onPlayPrevious()
                            }
                        }
                        SkipGlyphButton(forward = false) { exoPlayer.seekBy(-15_000L) }
                        GlyphButton(
                            if (isPlaying) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                            if (isPlaying) "Pause" else "Play",
                            size = 78.dp, glyphSize = 34.dp, prominent = true,
                        ) { if (isPlaying) exoPlayer.pause() else exoPlayer.play() }
                        SkipGlyphButton(forward = true) { exoPlayer.seekBy(15_000L) }
                        if (hasNextEpisode) {
                            GlyphButton(Icons.Filled.SkipNext, "Next Episode", size = 44.dp, glyphSize = 20.dp) {
                                showNextPrompt = false
                                ended = false
                                onPlayNext()
                            }
                        }
                    }
                }

                Spacer(Modifier.weight(1f))

                // Accessory row (tracks + ⋯ overflow) above the scrubber.
                Row(
                    Modifier.fillMaxWidth().padding(bottom = 6.dp),
                    horizontalArrangement = Arrangement.spacedBy(10.dp, Alignment.End),
                    verticalAlignment = Alignment.CenterVertically,
                ) {
                    if (audioStreams.isNotEmpty() || subtitleStreams.isNotEmpty()) {
                        GlyphButton(Icons.Filled.ClosedCaption, "Audio & Subtitles", size = 40.dp, glyphSize = 18.dp) { showTrackSheet = true }
                    }
                    Box {
                        GlyphButton(Icons.Filled.MoreHoriz, "More", size = 40.dp, glyphSize = 18.dp) { showSpeedMenu = true }
                        androidx.compose.material3.DropdownMenu(
                            expanded = showSpeedMenu,
                            onDismissRequest = { showSpeedMenu = false },
                        ) {
                            androidx.compose.material3.Text(
                                "Playback Speed",
                                style = MaterialTheme.typography.labelMedium,
                                color = Color.Gray,
                                modifier = Modifier.padding(horizontal = 12.dp, vertical = 4.dp),
                            )
                            listOf(0.5f, 0.75f, 1f, 1.25f, 1.5f, 2f).forEach { value ->
                                androidx.compose.material3.DropdownMenuItem(
                                    text = { Text(if (value == speed) "✓  ${value}×" else "${value}×") },
                                    onClick = {
                                        speed = value
                                        exoPlayer.setPlaybackSpeed(value)
                                        showSpeedMenu = false
                                    },
                                )
                            }
                            if (canChangeQuality) {
                                androidx.compose.material3.DropdownMenuItem(
                                    text = { Text("Quality: ${selectedQuality.displayName}") },
                                    onClick = { showSpeedMenu = false; showQualitySheet = true },
                                )
                            }
                            playbackStatus?.let { status ->
                                androidx.compose.material3.DropdownMenuItem(
                                    text = {
                                        Text(
                                            "Stream: " + listOfNotNull(status.method, status.detail).joinToString(" · "),
                                        )
                                    },
                                    onClick = { },
                                    enabled = false,
                                )
                            }
                            val versions = metadata?.mediaVersions ?: emptyList()
                            if (versions.size > 1) {
                                val selectedVersion = versions.firstOrNull { it.id == selectedMediaVersionId }?.displayTitle
                                    ?: "Version"
                                androidx.compose.material3.DropdownMenuItem(
                                    text = { Text("Version: $selectedVersion") },
                                    onClick = { showSpeedMenu = false; showVersionSheet = true },
                                )
                            }
                            if (!metadata?.chapters.isNullOrEmpty()) {
                                androidx.compose.material3.DropdownMenuItem(
                                    text = { Text("Chapters") },
                                    onClick = { showSpeedMenu = false; showChapterSheet = true },
                                )
                            }
                            metadata?.ratingKey?.let { ratingKey ->
                                androidx.compose.material3.DropdownMenuItem(
                                    text = { Text("Capture in Enve Notes") },
                                    onClick = {
                                        showSpeedMenu = false
                                        val uri = com.enve.video.core.integration.EnveNotesCaptureLink.url(
                                            displayTitle = title,
                                            ratingKey = ratingKey,
                                            timestampMillis = exoPlayer.currentPosition,
                                        )
                                        runCatching {
                                            context.startActivity(android.content.Intent(android.content.Intent.ACTION_VIEW, uri))
                                        }
                                    },
                                )
                            }
                        }
                    }
                }

                val fraction = if (scrubbing) scrubFraction
                else if (durationMs > 0) (positionMs.toFloat() / durationMs) else 0f
                ReelScrubber(
                    fraction = fraction,
                    durationMs = durationMs,
                    scrubbing = scrubbing,
                    ticks = scrubberTicks,
                    onScrubStart = { scrubbing = true },
                    onScrub = { scrubFraction = it },
                    onScrubEnd = {
                        scrubbing = false
                        exoPlayer.seekTo((it * durationMs).toLong())
                    },
                    modifier = Modifier.fillMaxWidth().padding(bottom = 12.dp),
                )
            }
        }

        // Skip Intro/Credits chip (independent of controls visibility, like iOS).
        activeMarker?.let { (label, marker) ->
            Box(
                Modifier
                    .align(Alignment.BottomEnd)
                    .systemBarsPadding()
                    .padding(end = 24.dp, bottom = 96.dp),
            ) {
                QuietButton(title = label) { exoPlayer.seekTo(marker.endMillis.toLong()) }
            }
        }

        if (showNextPrompt && nextEpisodeTitle != null) {
            UpNextOverlay(
                nextTitle = nextEpisodeTitle,
                countdown = nextCountdown,
                onPlayNow = { showNextPrompt = false; ended = false; onPlayNext() },
                onCancel = { showNextPrompt = false; nextPromptDeclined = true; if (ended) onClose() },
                modifier = Modifier.align(Alignment.BottomEnd),
            )
        }
    }
    }

    if (showTrackSheet) {
        MarqueeTrackSheet(
            subtitleStreams = subtitleStreams,
            audioStreams = audioStreams,
            selectedSubtitleId = selectedSubtitleId,
            selectedAudioId = selectedAudioId,
            subtitleOffsetMillis = subtitleOffsetMillis,
            onSelectSubtitle = onSelectSubtitle,
            onSelectAudio = onSelectAudio,
            onAdjustSubtitleOffset = onAdjustSubtitleOffset,
            onDismiss = { showTrackSheet = false },
        )
    }

    if (showChapterSheet && metadata != null) {
        MarqueeChapterSheet(
            chapters = metadata.chapters,
            positionMs = positionMs,
            onSelect = { exoPlayer.seekTo(it.startMillis.toLong()); showChapterSheet = false },
            onDismiss = { showChapterSheet = false },
        )
    }

    if (showQualitySheet) {
        MarqueeQualitySheet(
            selectedQuality = selectedQuality,
            onSelect = onSelectQuality,
            onDismiss = { showQualitySheet = false },
        )
    }

    if (showVersionSheet && metadata != null) {
        MarqueeVersionSheet(
            versions = metadata.mediaVersions,
            selectedVersionId = selectedMediaVersionId,
            onSelect = onSelectVersion,
            onDismiss = { showVersionSheet = false },
        )
    }
}

@Composable
private fun UpNextOverlay(
    nextTitle: String,
    countdown: Int,
    onPlayNow: () -> Unit,
    onCancel: () -> Unit,
    modifier: Modifier = Modifier,
) {
    val m = MarqueeTheme.palette
    Column(
        modifier
            .systemBarsPadding()
            .padding(24.dp)
            .clip(RoundedCornerShape(Marquee.radiusCard))
            .background(Color.Black.copy(alpha = 0.8f))
            .border(1.dp, m.hairline, RoundedCornerShape(Marquee.radiusCard))
            .padding(20.dp),
        horizontalAlignment = Alignment.End,
    ) {
        Overline("Up Next", color = Color.White.copy(alpha = 0.7f))
        Spacer(Modifier.height(6.dp))
        Text(nextTitle, color = Color.White, style = MarqueeType.display(18.sp, FontWeight.SemiBold), maxLines = 2)
        Spacer(Modifier.height(14.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            QuietButton(title = "Cancel", onClick = onCancel)
            EmberButton(title = if (countdown > 0) "Play Now ($countdown)" else "Play Now", onClick = onPlayNow)
        }
    }
}

// Advertises next/previous to the media session so the lock-screen notification
// exposes episode navigation; ExoPlayer itself only ever holds one media item.
private class EpisodeNavPlayer(player: Player) : androidx.media3.common.ForwardingPlayer(player) {
    var onNext: (() -> Unit)? = null
    var onPrevious: (() -> Unit)? = null

    override fun getAvailableCommands(): Player.Commands =
        super.getAvailableCommands().buildUpon()
            .addAll(
                Player.COMMAND_SEEK_TO_NEXT,
                Player.COMMAND_SEEK_TO_NEXT_MEDIA_ITEM,
                Player.COMMAND_SEEK_TO_PREVIOUS,
                Player.COMMAND_SEEK_TO_PREVIOUS_MEDIA_ITEM,
            )
            .build()

    override fun seekToNext() { onNext?.invoke() ?: super.seekToNext() }
    override fun seekToNextMediaItem() { onNext?.invoke() ?: super.seekToNextMediaItem() }
    override fun seekToPrevious() { onPrevious?.invoke() ?: super.seekToPrevious() }
    override fun seekToPreviousMediaItem() { onPrevious?.invoke() ?: super.seekToPreviousMediaItem() }
}

private fun formatTime(ms: Long): String {
    val totalSeconds = (ms / 1000).coerceAtLeast(0)
    val h = totalSeconds / 3600
    val m = (totalSeconds % 3600) / 60
    val s = totalSeconds % 60
    return if (h > 0) "%d:%02d:%02d".format(h, m, s) else "%d:%02d".format(m, s)
}

// Presents a plan's transport on the source timeline: source = player + offset.
private class SourceTimelinePlayer(
    player: Player,
    private val offsetMs: Long,
    private val sourceDurationMs: Long?,
    private val canSeekAnywhere: Boolean,
    private val onServerSeek: (Long) -> Unit,
) : androidx.media3.common.ForwardingPlayer(player) {
    override fun getCurrentPosition(): Long = super.getCurrentPosition() + offsetMs
    override fun getContentPosition(): Long = super.getContentPosition() + offsetMs
    override fun getBufferedPosition(): Long = super.getBufferedPosition() + offsetMs
    override fun getDuration(): Long {
        sourceDurationMs?.let { return it }
        val duration = super.getDuration()
        return if (duration == C.TIME_UNSET) duration else duration + offsetMs
    }
    override fun getContentDuration(): Long = duration

    override fun seekTo(positionMs: Long) {
        if (canSeekAnywhere) super.seekTo((positionMs - offsetMs).coerceAtLeast(0)) else onServerSeek(positionMs)
    }

    override fun seekTo(mediaItemIndex: Int, positionMs: Long) {
        if (canSeekAnywhere) super.seekTo(mediaItemIndex, (positionMs - offsetMs).coerceAtLeast(0)) else onServerSeek(positionMs)
    }
}

internal fun Player.seekBy(deltaMs: Long) {
    val target = (currentPosition + deltaMs).coerceAtLeast(0L)
    seekTo(if (duration > 0L) target.coerceAtMost(duration) else target)
}

// Material has no 15-second glyph: Replay (mirrored for forward) stamped with the interval.
@Composable
internal fun SkipGlyphButton(forward: Boolean, onClick: () -> Unit) {
    Box(contentAlignment = Alignment.Center) {
        GlyphButton(
            Icons.Filled.Replay,
            if (forward) "Forward 15 seconds" else "Back 15 seconds",
            if (forward) Modifier.graphicsLayer(scaleX = -1f) else Modifier,
            size = 56.dp,
            glyphSize = 26.dp,
            onClick = onClick,
        )
        Text(
            "15",
            color = MarqueeTheme.palette.text,
            style = MarqueeType.ui(9.sp, FontWeight.Bold),
            modifier = Modifier.offset(y = 1.dp).clearAndSetSemantics {},
        )
    }
}

@Composable
internal fun PlaybackErrorOverlay(
    error: PlaybackException?,
    fallbackMessage: String,
    onRetry: () -> Unit,
    onClose: () -> Unit,
) {
    val unreachable = error?.errorCode == PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_FAILED ||
        error?.errorCode == PlaybackException.ERROR_CODE_IO_NETWORK_CONNECTION_TIMEOUT ||
        error?.errorCode == PlaybackException.ERROR_CODE_IO_BAD_HTTP_STATUS
    val accent = MarqueeTheme.palette.ember
    val ink = remember(accent) { MarqueePalette.ink(accent) }
    CompositionLocalProvider(LocalMarquee provides ink) {
        Box(
            Modifier
                .fillMaxSize()
                .background(Color.Black.copy(alpha = 0.92f))
                .pointerInput(Unit) { detectTapGestures { } },
            contentAlignment = Alignment.Center,
        ) {
            Column(
                Modifier.padding(40.dp),
                horizontalAlignment = Alignment.CenterHorizontally,
                verticalArrangement = Arrangement.spacedBy(12.dp),
            ) {
                Text(
                    if (unreachable) "Can't Reach Server" else "Playback Failed",
                    color = Color.White,
                    style = MarqueeType.display(20.sp, FontWeight.SemiBold),
                )
                Text(
                    if (unreachable) {
                        "Playback was interrupted and couldn't be restored. Check that your server is online."
                    } else {
                        fallbackMessage
                    },
                    color = Color.White.copy(alpha = 0.7f),
                    style = MarqueeType.ui(14.sp),
                    textAlign = TextAlign.Center,
                )
                Row(Modifier.padding(top = 4.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                    QuietButton(title = "Close", onClick = onClose)
                    EmberButton(title = "Retry", onClick = onRetry)
                }
            }
        }
    }
}
