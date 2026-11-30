package com.enve.video.core.providers

import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.flow.MutableSharedFlow
import kotlinx.coroutines.flow.SharedFlow
import kotlinx.coroutines.flow.asSharedFlow

@Singleton
class RefreshEvents @Inject constructor() {
    private val _connectionsChanged = MutableSharedFlow<Unit>(extraBufferCapacity = 1)
    val connectionsChanged: SharedFlow<Unit> = _connectionsChanged.asSharedFlow()

    private val _watchedStateChanged = MutableSharedFlow<Unit>(extraBufferCapacity = 1)
    val watchedStateChanged: SharedFlow<Unit> = _watchedStateChanged.asSharedFlow()

    fun notifyConnectionsChanged() {
        _connectionsChanged.tryEmit(Unit)
    }

    fun notifyWatchedStateChanged() {
        _watchedStateChanged.tryEmit(Unit)
    }
}
