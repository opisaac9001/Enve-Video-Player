package com.enve.video.core.playback

import java.net.InetAddress
import kotlinx.coroutines.flow.MutableSharedFlow

// Cast receivers fetch streams independently, without app headers or relaxed TLS validation.
object CastCompatibility {

    // Exclude private HTTPS endpoints whose certificates the receiver cannot validate.
    fun receiverCanValidate(url: String): Boolean {
        val lower = url.lowercase()
        if (!lower.startsWith("https://")) return true
        val host = runCatching { java.net.URI(url).host }.getOrNull()?.lowercase() ?: return false
        if (host.endsWith(".plex.direct")) return true
        if (host.endsWith(".ts.net") || host.endsWith(".local") ||
            host.endsWith(".lan") || host.endsWith(".home") || host.endsWith(".internal")
        ) {
            return false
        }
        val literal = runCatching { InetAddress.getByName(host) }.getOrNull()
        if (literal != null && literal.hostAddress == host) return false
        return true
    }

    fun isReceiverReachableUri(uri: android.net.Uri): Boolean {
        val scheme = uri.scheme?.lowercase()
        if (scheme != "http" && scheme != "https") return false
        val host = uri.host?.lowercase() ?: return false
        return host != "localhost" && host != "0.0.0.0" && host != "::1" && !host.startsWith("127.")
    }

    // The receiver needs an explicit MIME type; null marks an unsupported container.
    fun castMimeType(url: String): String? {
        val path = url.substringBefore('?').lowercase()
        return when {
            path.endsWith(".m3u8") -> "application/x-mpegURL"
            path.endsWith(".mpd") -> "application/dash+xml"
            path.endsWith(".webm") -> "video/webm"
            path.endsWith(".mkv") -> null
            path.endsWith(".mp4") || path.endsWith(".m4v") || path.endsWith(".mov") -> "video/mp4"
            // Plex transcode paths serve HLS.
            path.contains("/transcode/") -> "application/x-mpegURL"
            else -> "video/mp4"
        }
    }
}

// Player and root dialog use separate scopes; the payload is the display title.
object CastBlockedSignal {
    val events = MutableSharedFlow<String>(extraBufferCapacity = 1)
    fun emit(title: String) { events.tryEmit(title) }
}
