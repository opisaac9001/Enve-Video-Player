package com.enve.video.core.playback

import androidx.media3.session.MediaSession
import androidx.media3.session.MediaSessionService

// The player screen owns the session lifecycle; this service hosts its notification.
class PlaybackService : MediaSessionService() {
    override fun onGetSession(controllerInfo: MediaSession.ControllerInfo): MediaSession? =
        PlaybackSessionHolder.session
}

object PlaybackSessionHolder {
    @Volatile var session: MediaSession? = null
}
