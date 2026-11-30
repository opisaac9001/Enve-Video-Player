package com.enve.video.core.playback

import android.content.Context
import android.graphics.Color
import androidx.media3.common.C
import androidx.media3.common.util.UnstableApi
import androidx.media3.datasource.DefaultDataSource
import androidx.media3.datasource.okhttp.OkHttpDataSource
import androidx.media3.exoplayer.DefaultRenderersFactory
import androidx.media3.exoplayer.ExoPlayer
import androidx.media3.exoplayer.source.DefaultMediaSourceFactory
import androidx.media3.ui.CaptionStyleCompat
import androidx.media3.ui.SubtitleView
import com.enve.video.core.network.InsecureHttp
import com.enve.video.data.prefs.SubtitleBackground
import com.enve.video.data.prefs.SubtitleColor

@UnstableApi
object EnvePlayer {
    private val httpFactories = java.util.WeakHashMap<ExoPlayer, OkHttpDataSource.Factory>()

    fun build(context: Context, requestHeaders: Map<String, String> = emptyMap()): ExoPlayer {
        // Keep platform decoders primary; FFmpeg handles unsupported audio formats.
        val renderers = DefaultRenderersFactory(context)
            .setEnableDecoderFallback(true)
            .setExtensionRendererMode(DefaultRenderersFactory.EXTENSION_RENDERER_MODE_ON)
        val httpDataSource = OkHttpDataSource.Factory(InsecureHttp.client)
            .setDefaultRequestProperties(requestHeaders)
        val mediaSourceFactory = DefaultMediaSourceFactory(DefaultDataSource.Factory(context, httpDataSource))
        return ExoPlayer.Builder(context, renderers)
            .setMediaSourceFactory(mediaSourceFactory)
            .setAudioAttributes(
                androidx.media3.common.AudioAttributes.Builder()
                    .setContentType(C.AUDIO_CONTENT_TYPE_MOVIE)
                    .setUsage(C.USAGE_MEDIA)
                    .build(),
                /* handleAudioFocus = */ true,
            )
            .build()
            .apply {
                synchronized(httpFactories) { httpFactories[this] = httpDataSource }
                videoScalingMode = C.VIDEO_SCALING_MODE_SCALE_TO_FIT
                playWhenReady = true
            }
    }

    fun setRequestHeaders(player: ExoPlayer, headers: Map<String, String>) {
        synchronized(httpFactories) {
            httpFactories[player]?.setDefaultRequestProperties(headers)
        }
    }

    fun applySubtitleStyle(
        subtitleView: SubtitleView?,
        scale: Float,
        color: SubtitleColor,
        background: SubtitleBackground,
    ) {
        subtitleView ?: return
        if (color == SubtitleColor.SYSTEM && background == SubtitleBackground.SYSTEM) {
            subtitleView.setUserDefaultStyle()
        } else {
            val fg = when (color) {
                SubtitleColor.WHITE, SubtitleColor.SYSTEM -> Color.WHITE
                SubtitleColor.YELLOW -> Color.YELLOW
                SubtitleColor.CYAN -> Color.CYAN
                SubtitleColor.GREEN -> Color.GREEN
            }
            val bg = when (background) {
                SubtitleBackground.NONE, SubtitleBackground.SYSTEM -> Color.TRANSPARENT
                SubtitleBackground.TRANSLUCENT -> 0xA0000000.toInt()
                SubtitleBackground.SOLID -> Color.BLACK
            }
            subtitleView.setStyle(
                CaptionStyleCompat(fg, bg, Color.TRANSPARENT, CaptionStyleCompat.EDGE_TYPE_OUTLINE, Color.BLACK, null),
            )
        }
        subtitleView.setUserDefaultTextSize()
        if (scale != 1.0f) subtitleView.setFractionalTextSize(SubtitleView.DEFAULT_TEXT_SIZE_FRACTION * scale)
    }
}
