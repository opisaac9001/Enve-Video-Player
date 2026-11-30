@file:androidx.annotation.OptIn(androidx.media3.common.util.UnstableApi::class)

package com.enve.video.ui.files

import android.app.Activity
import android.content.ComponentName
import android.content.pm.ActivityInfo
import android.net.Uri
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.focusable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.gestures.detectDragGestures
import androidx.compose.foundation.gestures.detectTapGestures
import androidx.compose.foundation.interaction.MutableInteractionSource
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.systemBarsPadding
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Check
import androidx.compose.material.icons.filled.Close
import androidx.compose.material.icons.filled.ClosedCaption
import androidx.compose.material.icons.filled.MoreHoriz
import androidx.compose.material.icons.filled.Pause
import androidx.compose.material.icons.filled.PictureInPictureAlt
import androidx.compose.material.icons.filled.PlayArrow
import androidx.compose.material3.CircularProgressIndicator
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.Icon
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.Text
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.CompositionLocalProvider
import androidx.compose.runtime.DisposableEffect
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableLongStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.input.key.Key
import androidx.compose.ui.input.key.KeyEventType
import androidx.compose.ui.input.key.key
import androidx.compose.ui.input.key.onKeyEvent
import androidx.compose.ui.input.key.type
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.layout.boundsInWindow
import androidx.compose.ui.layout.onGloballyPositioned
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.viewinterop.AndroidView
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import androidx.core.view.WindowInsetsControllerCompat
import androidx.hilt.navigation.compose.hiltViewModel
import androidx.lifecycle.compose.collectAsStateWithLifecycle
import androidx.media3.common.C
import androidx.media3.common.MediaItem
import androidx.media3.common.MediaMetadata
import androidx.media3.session.MediaController
import androidx.media3.session.MediaSession
import androidx.media3.session.SessionToken
import androidx.media3.common.PlaybackException
import androidx.media3.common.Player
import androidx.media3.common.TrackSelectionOverride
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.ui.AspectRatioFrameLayout
import androidx.media3.ui.PlayerView
import androidx.navigation.NavController
import com.enve.video.core.playback.EnvePlayer
import com.enve.video.core.playback.PlaybackService
import com.enve.video.core.playback.PlaybackSessionHolder
import com.enve.video.data.prefs.matchesLanguagePreference
import com.enve.video.providers.plex.PlexVideoStream
import com.enve.video.ui.player.PlaybackErrorOverlay
import com.enve.video.ui.player.SkipGlyphButton
import com.enve.video.ui.player.seekBy
import com.enve.video.ui.marquee.GlyphButton
import com.enve.video.ui.marquee.LocalMarquee
import com.enve.video.ui.marquee.Marquee
import com.enve.video.ui.marquee.MarqueePalette
import com.enve.video.ui.marquee.MarqueeTheme
import com.enve.video.ui.marquee.MarqueeType
import com.enve.video.ui.marquee.Overline
import com.enve.video.ui.marquee.player.ReelScrubber
import com.enve.video.ui.marquee.pressable
import kotlin.math.abs
import kotlin.math.roundToInt
import kotlinx.coroutines.delay

// Plays a raw URL (content:// or http(s)://) from the Files browser with the
// same custom Marquee chrome as VideoPlayerScreen — no library metadata, so no
// markers/chapters/trickplay. Honors the shared subtitle/orientation prefs.
@Composable
fun FilePlayerScreen(
    navController: NavController,
    url: String,
    viewModel: FilePlayerViewModel = hiltViewModel(),
) {
    val context = LocalContext.current
    val activity = context as? Activity
    val mainActivity = activity as? com.enve.video.MainActivity
    val inPip by (mainActivity?.isInPipMode ?: remember { kotlinx.coroutines.flow.MutableStateFlow(false) })
        .collectAsStateWithLifecycle()

    DisposableEffect(Unit) {
        val previous = activity?.requestedOrientation
        val controller = activity?.window?.let { WindowCompat.getInsetsController(it, it.decorView) }
        controller?.apply {
            systemBarsBehavior = WindowInsetsControllerCompat.BEHAVIOR_SHOW_TRANSIENT_BARS_BY_SWIPE
            hide(WindowInsetsCompat.Type.systemBars())
        }
        onDispose {
            activity?.requestedOrientation = previous ?: ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
            controller?.show(WindowInsetsCompat.Type.systemBars())
        }
    }

    val title = remember(url) { fileDisplayTitle(url) }
    val exoPlayer = remember(url) {
        EnvePlayer.build(context, filePlaybackHeaders(url)).apply {
            setMediaItem(MediaItem.Builder().setUri(Uri.parse(url))
                .setMediaMetadata(MediaMetadata.Builder().setTitle(title).build()).build())
            prepare()
            play()
        }
    }
    val mediaSession = remember(exoPlayer) { MediaSession.Builder(context, exoPlayer).build() }
    DisposableEffect(exoPlayer, mediaSession) {
        PlaybackSessionHolder.session = mediaSession
        val token = SessionToken(context, ComponentName(context, PlaybackService::class.java))
        val controller = MediaController.Builder(context, token).buildAsync()
        onDispose {
            MediaController.releaseFuture(controller)
            if (PlaybackSessionHolder.session === mediaSession) PlaybackSessionHolder.session = null
            mediaSession.release()
            exoPlayer.release()
        }
    }
    BackHandler { navController.popBackStack() }

    // Track video aspect + playing state for the PiP window; arm auto-enter.
    var videoAspect by remember { mutableStateOf(android.util.Rational(16, 9)) }
    var pipIsPlaying by remember { mutableStateOf(true) }
    var pipSourceRect by remember { mutableStateOf<android.graphics.Rect?>(null) }
    var tracksVersion by remember { mutableIntStateOf(0) }
    var ended by remember { mutableStateOf(false) }
    var playbackError by remember { mutableStateOf<PlaybackException?>(null) }
    DisposableEffect(exoPlayer) {
        val l = object : Player.Listener {
            override fun onVideoSizeChanged(size: androidx.media3.common.VideoSize) {
                if (size.width > 0 && size.height > 0) videoAspect = filePipAspect(size.width, size.height)
            }
            override fun onIsPlayingChanged(isPlaying: Boolean) { pipIsPlaying = isPlaying }
            override fun onTracksChanged(tracks: androidx.media3.common.Tracks) { tracksVersion++ }
            override fun onPlaybackStateChanged(playbackState: Int) {
                if (playbackState == Player.STATE_ENDED) ended = true
            }
            override fun onPlayerError(error: PlaybackException) { playbackError = error }
        }
        exoPlayer.addListener(l)
        onDispose { exoPlayer.removeListener(l) }
    }
    LaunchedEffect(ended) { if (ended) navController.popBackStack() }

    // Preferred languages seed the first track list only, so later track updates
    // never undo a manual pick from the sheet.
    var languagesApplied by remember(url) { mutableStateOf(false) }
    LaunchedEffect(tracksVersion) {
        if (languagesApplied || exoPlayer.currentTracks.groups.isEmpty()) return@LaunchedEffect
        languagesApplied = true
        applyPreferredLanguage(exoPlayer, C.TRACK_TYPE_AUDIO, viewModel.preferredAudioLanguage)
        applyPreferredLanguage(exoPlayer, C.TRACK_TYPE_TEXT, viewModel.preferredSubtitleLanguage)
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
    LaunchedEffect(videoAspect, pipIsPlaying, pipSourceRect) {
        runCatching { activity?.setPictureInPictureParams(pipParams()) }
    }
    DisposableEffect(Unit) {
        mainActivity?.onUserLeave = {
            if (android.os.Build.VERSION.SDK_INT < 31) runCatching { activity?.enterPictureInPictureMode(pipParams()) }
        }
        onDispose {
            mainActivity?.onUserLeave = null
            if (android.os.Build.VERSION.SDK_INT >= 31) runCatching {
                activity?.setPictureInPictureParams(android.app.PictureInPictureParams.Builder().setAutoEnterEnabled(false).build())
            }
        }
    }
    // Release the orientation lock in PiP so it doesn't fight the window.
    LaunchedEffect(inPip) {
        activity?.requestedOrientation = when {
            inPip -> ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
            viewModel.allowPortrait -> ActivityInfo.SCREEN_ORIENTATION_FULL_SENSOR
            else -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
        }
    }

    var aspectFill by remember { mutableStateOf(false) }
    var spaceKeyDown by remember { mutableStateOf(false) }
    val keyboardFocus = remember { FocusRequester() }
    LaunchedEffect(inPip) {
        if (inPip) {
            spaceKeyDown = false
        } else {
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
                if (inPip || playbackError != null) return@onKeyEvent false
                when (event.key) {
                    Key.Spacebar -> {
                        if (event.type == KeyEventType.KeyUp) {
                            spaceKeyDown = false
                        } else if (!spaceKeyDown) {
                            spaceKeyDown = true
                            if (exoPlayer.isPlaying) exoPlayer.pause() else exoPlayer.play()
                        }
                        true
                    }
                    Key.DirectionLeft, Key.DirectionRight -> {
                        if (event.type == KeyEventType.KeyDown) {
                            exoPlayer.seekBy(if (event.key == Key.DirectionLeft) -15_000L else 15_000L)
                        }
                        true
                    }
                    else -> false
                }
            },
    ) {
        AndroidView(
            factory = {
                PlayerView(it).apply {
                    player = exoPlayer
                    useController = false
                    keepScreenOn = true
                    setBackgroundColor(android.graphics.Color.BLACK)
                    EnvePlayer.applySubtitleStyle(subtitleView, viewModel.subtitleScale, viewModel.subtitleColor, viewModel.subtitleBackground)
                }
            },
            update = {
                it.resizeMode = if (aspectFill) AspectRatioFrameLayout.RESIZE_MODE_ZOOM else AspectRatioFrameLayout.RESIZE_MODE_FIT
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
        if (!inPip) {
            FileControlsOverlay(
                exoPlayer = exoPlayer,
                title = title,
                tracksVersion = tracksVersion,
                aspectFill = aspectFill,
                swipeGesturesEnabled = viewModel.swipeGesturesEnabled,
                onSetAspectFill = { aspectFill = it },
                onClose = { navController.popBackStack() },
                onEnterPip = { runCatching { activity?.enterPictureInPictureMode(pipParams()) } },
            )
            playbackError?.let { error ->
                PlaybackErrorOverlay(
                    error = error,
                    fallbackMessage = "This file couldn't be played.",
                    onRetry = {
                        playbackError = null
                        exoPlayer.prepare()
                        exoPlayer.play()
                    },
                    onClose = { navController.popBackStack() },
                )
            }
        }
    }
}

// Trimmed sibling of VideoPlayerScreen's PlayerControlsOverlay: same layout and
// gestures, minus everything that needs library metadata (markers, chapters,
// trickplay, quality/version, episode nav).
@Composable
private fun FileControlsOverlay(
    exoPlayer: ExoPlayer,
    title: String,
    tracksVersion: Int,
    aspectFill: Boolean,
    swipeGesturesEnabled: Boolean,
    onSetAspectFill: (Boolean) -> Unit,
    onClose: () -> Unit,
    onEnterPip: () -> Unit,
) {
    var controlsVisible by remember { mutableStateOf(true) }
    var isPlaying by remember { mutableStateOf(true) }
    var isBuffering by remember { mutableStateOf(false) }
    var positionMs by remember { mutableLongStateOf(0L) }
    var durationMs by remember { mutableLongStateOf(0L) }
    var scrubbing by remember { mutableStateOf(false) }
    var scrubFraction by remember { mutableStateOf(0f) }
    var speed by remember { mutableStateOf(1f) }
    var showSpeedMenu by remember { mutableStateOf(false) }
    var showTrackSheet by remember { mutableStateOf(false) }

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

    val audioStreams = remember(tracksVersion) { embeddedTrackStreams(exoPlayer, C.TRACK_TYPE_AUDIO) }
    val subtitleStreams = remember(tracksVersion) { embeddedTrackStreams(exoPlayer, C.TRACK_TYPE_TEXT) }

    DisposableEffect(exoPlayer) {
        val listener = object : Player.Listener {
            override fun onIsPlayingChanged(playing: Boolean) { isPlaying = playing }
            override fun onPlaybackStateChanged(playbackState: Int) {
                isBuffering = playbackState == Player.STATE_BUFFERING
            }
        }
        exoPlayer.addListener(listener)
        onDispose { exoPlayer.removeListener(listener) }
    }

    LaunchedEffect(Unit) {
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

    // The player is always a dark room — force an ink palette for the on-video
    // chrome (GlyphButton/ReelScrubber) regardless of app theme.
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
                            hud = "${formatFileTime(seekTargetMs)}  ($sign${formatFileTime(abs(delta))})"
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
                    GlyphButton(
                        Icons.Filled.PictureInPictureAlt, "Picture in Picture",
                        Modifier.align(Alignment.CenterEnd), size = 40.dp, glyphSize = 16.dp,
                    ) { controlsVisible = false; onEnterPip() }
                }

                Spacer(Modifier.weight(1f))

                if (!scrubbing) {
                    Row(
                        Modifier.fillMaxWidth(),
                        horizontalArrangement = Arrangement.spacedBy(48.dp, Alignment.CenterHorizontally),
                        verticalAlignment = Alignment.CenterVertically,
                    ) {
                        SkipGlyphButton(forward = false) { exoPlayer.seekBy(-15_000L) }
                        GlyphButton(
                            if (isPlaying) Icons.Filled.Pause else Icons.Filled.PlayArrow,
                            if (isPlaying) "Pause" else "Play",
                            size = 78.dp, glyphSize = 34.dp, prominent = true,
                        ) { if (isPlaying) exoPlayer.pause() else exoPlayer.play() }
                        SkipGlyphButton(forward = true) { exoPlayer.seekBy(15_000L) }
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
                        DropdownMenu(
                            expanded = showSpeedMenu,
                            onDismissRequest = { showSpeedMenu = false },
                        ) {
                            Text(
                                "Playback Speed",
                                style = MaterialTheme.typography.labelMedium,
                                color = Color.Gray,
                                modifier = Modifier.padding(horizontal = 12.dp, vertical = 4.dp),
                            )
                            listOf(0.5f, 0.75f, 1f, 1.25f, 1.5f, 2f).forEach { value ->
                                DropdownMenuItem(
                                    text = { Text(if (value == speed) "✓  ${value}×" else "${value}×") },
                                    onClick = {
                                        speed = value
                                        exoPlayer.setPlaybackSpeed(value)
                                        showSpeedMenu = false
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
    }
    }

    if (showTrackSheet) {
        FileTrackSheet(
            audioStreams = audioStreams,
            subtitleStreams = subtitleStreams,
            onSelectAudio = { applyEmbeddedTrack(exoPlayer, C.TRACK_TYPE_AUDIO, it) },
            onSelectSubtitle = { applyEmbeddedTrack(exoPlayer, C.TRACK_TYPE_TEXT, it) },
            onDismiss = { showTrackSheet = false },
        )
    }
}

// Minimal Marquee track sheet for embedded tracks (the shared MarqueeTrackSheet
// carries subtitle-sync controls that need a server-side transcode rebuild).
@OptIn(ExperimentalMaterial3Api::class)
@Composable
private fun FileTrackSheet(
    audioStreams: List<PlexVideoStream>,
    subtitleStreams: List<PlexVideoStream>,
    onSelectAudio: (Int) -> Unit,
    onSelectSubtitle: (Int?) -> Unit,
    onDismiss: () -> Unit,
) {
    val m = MarqueeTheme.palette
    ModalBottomSheet(
        onDismissRequest = onDismiss,
        sheetState = rememberModalBottomSheetState(skipPartiallyExpanded = true),
        containerColor = m.bg,
        contentColor = m.text,
    ) {
        Column(
            Modifier
                .verticalScroll(rememberScrollState())
                .padding(horizontal = 24.dp)
                .padding(bottom = 32.dp),
            verticalArrangement = Arrangement.spacedBy(20.dp),
        ) {
            Text("Audio & Subtitles", style = MarqueeType.display(22.sp, FontWeight.SemiBold), color = m.text)
            if (subtitleStreams.isNotEmpty()) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Overline("Subtitles")
                    FileTrackRow("Off", subtitleStreams.none { it.isSelected }) { onSelectSubtitle(null); onDismiss() }
                    subtitleStreams.forEach { s ->
                        FileTrackRow(s.displayTitle, s.isSelected) { onSelectSubtitle(s.id); onDismiss() }
                    }
                }
            }
            if (audioStreams.isNotEmpty()) {
                Column(verticalArrangement = Arrangement.spacedBy(8.dp)) {
                    Overline("Audio")
                    audioStreams.forEach { s ->
                        FileTrackRow(s.displayTitle, s.isSelected) { onSelectAudio(s.id); onDismiss() }
                    }
                }
            }
        }
    }
}

@Composable
private fun FileTrackRow(name: String, isSelected: Boolean, onClick: () -> Unit) {
    val m = MarqueeTheme.palette
    val interaction = remember { MutableInteractionSource() }
    Row(
        Modifier
            .fillMaxWidth()
            .pressable(interaction)
            .clip(RoundedCornerShape(Marquee.radiusInner))
            .background(if (isSelected) m.emberSoft else m.bgElevated)
            .border(
                1.dp,
                if (isSelected) m.ember.copy(alpha = 0.5f) else m.hairline,
                RoundedCornerShape(Marquee.radiusInner),
            )
            .clickable(interaction, indication = null, onClick = onClick)
            .padding(horizontal = 16.dp, vertical = 13.dp),
        verticalAlignment = Alignment.CenterVertically,
        horizontalArrangement = Arrangement.spacedBy(12.dp),
    ) {
        Text(
            name,
            style = MarqueeType.ui(15.sp, if (isSelected) FontWeight.SemiBold else FontWeight.Normal),
            color = m.text,
            modifier = Modifier.weight(1f),
        )
        if (isSelected) Icon(Icons.Filled.Check, contentDescription = null, tint = m.ember, modifier = Modifier.size(18.dp))
    }
}

// Positional entries synthesized from the file's embedded tracks — the id (0,
// 1, 2…) indexes straight back into the same enumeration in applyEmbeddedTrack.
private fun embeddedTrackStreams(exoPlayer: ExoPlayer, trackType: Int): List<PlexVideoStream> =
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

private fun applyEmbeddedTrack(exoPlayer: ExoPlayer, trackType: Int, position: Int?) {
    val builder = exoPlayer.trackSelectionParameters
        .buildUpon()
        .clearOverridesOfType(trackType)
        .setTrackTypeDisabled(trackType, trackType == C.TRACK_TYPE_TEXT && position == null)
    if (position != null) {
        val candidates = exoPlayer.currentTracks.groups.filter { it.type == trackType }
            .flatMap { group -> (0 until group.length).map { index -> group to index } }
        candidates.getOrNull(position)?.let { (group, index) ->
            builder.setOverrideForType(TrackSelectionOverride(group.getMediaTrackGroup(), index))
        }
    }
    exoPlayer.trackSelectionParameters = builder.build()
}

private fun applyPreferredLanguage(exoPlayer: ExoPlayer, trackType: Int, preference: String) {
    when (preference) {
        "" -> Unit
        "off" -> applyEmbeddedTrack(exoPlayer, trackType, null)
        else -> embeddedTrackStreams(exoPlayer, trackType)
            .firstOrNull { matchesLanguagePreference(it.language, preference) }
            ?.let { applyEmbeddedTrack(exoPlayer, trackType, it.id) }
    }
}

// content:// document ids decode to "primary:Movies/foo.mkv"; http URLs keep a
// plain filename — either way the display title is the last path piece, no ext.
private fun fileDisplayTitle(url: String): String {
    val segment = Uri.parse(url).lastPathSegment ?: return "Now Playing"
    return segment.substringAfterLast('/').substringAfterLast(':')
        .substringBeforeLast('.').ifBlank { "Now Playing" }
}

private fun filePlaybackHeaders(url: String): Map<String, String> = runCatching {
    val userInfo = java.net.URI(url).rawUserInfo ?: return emptyMap()
    val decoded = java.net.URLDecoder.decode(userInfo, Charsets.UTF_8.name())
    val separator = decoded.indexOf(':')
    if (separator <= 0) return emptyMap()
    mapOf("Authorization" to okhttp3.Credentials.basic(decoded.substring(0, separator), decoded.substring(separator + 1)))
}.getOrDefault(emptyMap())

private fun formatFileTime(ms: Long): String {
    val totalSeconds = (ms / 1000).coerceAtLeast(0)
    val h = totalSeconds / 3600
    val m = (totalSeconds % 3600) / 60
    val s = totalSeconds % 60
    return if (h > 0) "%d:%02d:%02d".format(h, m, s) else "%d:%02d".format(m, s)
}

// Clamp to the PiP-valid aspect range so setAspectRatio doesn't throw.
private fun filePipAspect(width: Int, height: Int): android.util.Rational {
    val r = width.toFloat() / height.toFloat()
    return when {
        r > 2.39f -> android.util.Rational(239, 100)
        r < 0.42f -> android.util.Rational(42, 100)
        else -> android.util.Rational(width, height)
    }
}
