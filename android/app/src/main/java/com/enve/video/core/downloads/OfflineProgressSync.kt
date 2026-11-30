package com.enve.video.core.downloads

import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.di.ApplicationScope
import com.enve.video.core.providers.ProviderRegistry
import java.io.IOException
import java.util.UUID
import java.util.concurrent.atomic.AtomicBoolean
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.channels.Channel
import kotlinx.coroutines.launch
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock

@Singleton
class OfflineProgressSync @Inject constructor(
    private val store: OfflineProgressStore,
    private val downloads: DownloadStore,
    private val connectionStore: ConnectionStore,
    private val registry: ProviderRegistry,
    @ApplicationScope private val scope: CoroutineScope,
) {
    private class Observation(val event: OfflinePlaybackProgress, val flush: Boolean)

    private val observations = Channel<Observation>(Channel.UNLIMITED)
    private val flushLock = Mutex()
    private val flushRunning = AtomicBoolean(false)
    private val flushRequested = AtomicBoolean(false)

    init {
        scope.launch {
            for (observation in observations) {
                try {
                    if (!store.enqueue(observation.event)) continue
                    downloads.updateOfflineResume(observation.event)
                } catch (e: IOException) {
                    continue
                }
                if (observation.flush) requestFlush()
            }
        }
    }

    fun record(
        identity: OfflineProgressIdentity,
        itemId: String,
        positionMillis: Long,
        durationMillis: Long,
        forceOverwrite: Boolean,
        flush: Boolean,
    ) {
        val event = OfflinePlaybackProgress(
            eventId = UUID.randomUUID().toString(),
            identity = identity,
            itemId = itemId,
            positionMillis = positionMillis.coerceAtLeast(0),
            durationMillis = durationMillis.coerceAtLeast(0),
            observedAtMillis = System.currentTimeMillis(),
            forceOverwrite = forceOverwrite,
        )
        observations.trySend(Observation(event, flush))
    }

    fun requestFlush() {
        flushRequested.set(true)
        if (!flushRunning.compareAndSet(false, true)) return
        scope.launch {
            try {
                while (flushRequested.getAndSet(false)) {
                    try {
                        flush()
                    } catch (e: IOException) {
                        break
                    }
                }
            } finally {
                flushRunning.set(false)
                if (flushRequested.get()) requestFlush()
            }
        }
    }

    suspend fun flush() = flushLock.withLock {
        val pending = store.pending()
        if (pending.isEmpty()) return@withLock
        val connections = connectionStore.awaitLoaded()
        pending.groupBy { it.identity }.forEach { (identity, events) ->
            val connection = connections.firstOrNull { it.id == identity.connectionId } ?: return@forEach
            val provider = registry.mediaProvider(connection) ?: return@forEach
            val applied = try {
                provider.replayOfflineProgress(identity, events)
            } catch (e: CancellationException) {
                throw e
            } catch (e: Exception) {
                emptySet()
            }
            store.acknowledge(applied intersect events.mapTo(HashSet()) { it.eventId })
        }
    }
}
