package com.enve.video.core.downloads

import android.content.Context
import androidx.datastore.core.CorruptionException
import androidx.datastore.core.DataStore
import androidx.datastore.core.DataStoreFactory
import androidx.datastore.core.Serializer
import dagger.hilt.android.qualifiers.ApplicationContext
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.flow.first
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json

@Serializable
data class OfflineProgressIdentity(
    val connectionId: String,
    val origin: String,
    val accountId: String,
    val profileId: String,
    val installationId: String,
)

@Serializable
data class OfflinePlaybackProgress(
    val eventId: String,
    val identity: OfflineProgressIdentity,
    val itemId: String,
    val positionMillis: Long,
    val durationMillis: Long,
    val observedAtMillis: Long,
    val forceOverwrite: Boolean = false,
)

@Serializable
internal data class OfflineProgressQueue(val events: List<OfflinePlaybackProgress> = emptyList())

@Singleton
class OfflineProgressStore internal constructor(private val dataStore: DataStore<OfflineProgressQueue>) {

    @Inject constructor(@ApplicationContext context: Context) :
        this(create(File(context.filesDir, "offline_progress.json")))

    suspend fun pending(): List<OfflinePlaybackProgress> = dataStore.data.first().events

    suspend fun enqueue(event: OfflinePlaybackProgress): Boolean {
        var accepted = false
        dataStore.updateData { queue ->
            val previous = queue.events.firstOrNull { it.identity == event.identity && it.itemId == event.itemId }
            if (previous != null && previous.observedAtMillis > event.observedAtMillis) queue
            else {
                accepted = true
                queue.copy(events = queue.events.filterNot { it.identity == event.identity && it.itemId == event.itemId } + event)
            }
        }
        return accepted
    }

    suspend fun acknowledge(eventIds: Set<String>) {
        if (eventIds.isEmpty()) return
        dataStore.updateData { queue -> queue.copy(events = queue.events.filterNot { it.eventId in eventIds }) }
    }

    internal companion object {
        fun create(
            file: File,
            scope: CoroutineScope = CoroutineScope(Dispatchers.IO + SupervisorJob()),
        ): DataStore<OfflineProgressQueue> = DataStoreFactory.create(
            serializer = QueueSerializer,
            scope = scope,
            produceFile = { file },
        )
    }
}

private object QueueSerializer : Serializer<OfflineProgressQueue> {
    private val json = Json { ignoreUnknownKeys = true }

    override val defaultValue = OfflineProgressQueue()

    override suspend fun readFrom(input: InputStream): OfflineProgressQueue = try {
        json.decodeFromString(OfflineProgressQueue.serializer(), input.readBytes().decodeToString())
    } catch (e: IllegalArgumentException) {
        throw CorruptionException("Unreadable offline progress queue", e)
    }

    override suspend fun writeTo(t: OfflineProgressQueue, output: OutputStream) {
        output.write(json.encodeToString(OfflineProgressQueue.serializer(), t).encodeToByteArray())
    }
}
