package com.enve.video.core.playback

import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.asSharedFlow

// Emitted after stop reporting so Home and Season screens refresh watch state.
@Singleton
class PlaybackEvents @Inject constructor() {
    private val _sessionEnded = MutableSharedFlow<Unit>(extraBufferCapacity = 1)
    val sessionEnded: SharedFlow<Unit> = _sessionEnded.asSharedFlow()

    fun notifySessionEnded() {
        _sessionEnded.tryEmit(Unit)
    }
}
