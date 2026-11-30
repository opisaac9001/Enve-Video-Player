package com.enve.video.core.downloads

import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.model.ConnectionType
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.providers.MediaProvider
import com.enve.video.core.providers.ProviderRegistry
import io.mockk.coEvery
import io.mockk.coVerify
import io.mockk.every
import io.mockk.mockk
import java.io.IOException
import java.util.concurrent.atomic.AtomicInteger
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.SupervisorJob
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.cancelAndJoin
import kotlinx.coroutines.delay
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class OfflineProgressTest {
    @get:Rule val tmp = TemporaryFolder()

    private val jobs = mutableListOf<Job>()
    private val connection = ServerConnection("silo-1", "Silo", "https://silo.example", ConnectionType.SILO)
    private val identity = OfflineProgressIdentity("silo-1", "https://silo.example:443", "account-1", "profile-1", "server-1")
    private val connections = mockk<ConnectionStore> { coEvery { awaitLoaded() } returns listOf(connection) }
    private val provider = mockk<MediaProvider>()
    private val downloads = mockk<DownloadStore>(relaxed = true)
    private val registry = mockk<ProviderRegistry> { every { mediaProvider(connection) } returns provider }

    @After
    fun tearDown() = runBlocking { jobs.forEach { it.cancelAndJoin() } }

    private fun scope(): CoroutineScope {
        val job = SupervisorJob().also { jobs += it }
        return CoroutineScope(job + Dispatchers.IO)
    }

    private fun store(file: java.io.File = tmp.root.resolve("queue.json"), scope: CoroutineScope = scope()) =
        OfflineProgressStore(OfflineProgressStore.create(file, scope))

    private fun event(
        id: String,
        item: String = "movie-1",
        position: Long = 60_000,
        owner: OfflineProgressIdentity = identity,
    ) = OfflinePlaybackProgress(id, owner, item, position, 5_400_000, 1_700_000_000_000)

    private fun sync(store: OfflineProgressStore) = OfflineProgressSync(store, downloads, connections, registry, scope())

    @Test
    fun queueSurvivesRestartAndKeepsOnlyLatestPerScopedItem() = runBlocking {
        val file = tmp.root.resolve("queue.json")
        val firstScope = scope()
        val first = store(file, firstScope)
        val otherProfile = identity.copy(profileId = "profile-2")
        first.enqueue(event("a", position = 10_000))
        first.enqueue(event("b", position = 20_000))
        first.enqueue(event("c", owner = otherProfile))
        first.enqueue(event("d", item = "episode-1"))
        firstScope.coroutineContext[Job]!!.cancelAndJoin()

        val restarted = store(file).pending()
        assertEquals(listOf("b", "c", "d"), restarted.map { it.eventId })
        assertEquals(20_000L, restarted.first().positionMillis)
    }

    @Test
    fun olderObservationsCannotReplaceNewerQueuedProgress() = runBlocking {
        val store = store()
        val newer = event("new", position = 90_000)
        store.enqueue(newer)
        store.enqueue(event("old", position = 10_000).copy(observedAtMillis = newer.observedAtMillis - 1000))
        assertEquals(listOf(newer), store.pending())
    }

    @Test
    fun corruptQueueIsPreservedInsteadOfReset() = runBlocking {
        val file = tmp.root.resolve("queue.json")
        val original = "unreadable queue"
        file.writeText(original)
        val store = store(file)
        var rejected = false
        try {
            store.enqueue(event("new"))
        } catch (_: IOException) {
            rejected = true
        }
        assertTrue(rejected)
        assertEquals(original, file.readText())
    }

    @Test
    fun acknowledgementRemovesExactEventsSoAnUpdateDuringUploadSurvives() = runBlocking {
        val store = store()
        store.enqueue(event("old", position = 30_000))
        store.enqueue(event("other", item = "episode-1"))
        coEvery { provider.replayOfflineProgress(identity, any()) } coAnswers {
            store.enqueue(event("new", position = 90_000))
            setOf("old", "other")
        }

        sync(store).flush()

        val pending = store.pending()
        assertEquals(listOf("new"), pending.map { it.eventId })
        assertEquals(90_000L, pending.single().positionMillis)
    }

    @Test
    fun failedOrUnacknowledgedReplayKeepsEverythingQueued() = runBlocking {
        val store = store()
        store.enqueue(event("a"))
        store.enqueue(event("b", item = "episode-1"))
        val sync = sync(store)

        coEvery { provider.replayOfflineProgress(identity, any()) } throws IOException("offline")
        sync.flush()
        assertEquals(listOf("a", "b"), store.pending().map { it.eventId })

        coEvery { provider.replayOfflineProgress(identity, any()) } returns setOf("b", "not-queued")
        sync.flush()
        assertEquals(listOf("a"), store.pending().map { it.eventId })
    }

    @Test
    fun entriesForAMissingConnectionStayPendingWithoutReplay() = runBlocking {
        val store = store()
        val orphan = identity.copy(connectionId = "removed")
        store.enqueue(event("a", owner = orphan))
        coEvery { provider.replayOfflineProgress(any(), any()) } returns setOf("a")

        sync(store).flush()

        assertEquals(listOf("a"), store.pending().map { it.eventId })
        coVerify(exactly = 0) { provider.replayOfflineProgress(any(), any()) }
    }

    @Test
    fun eachIdentityIsReplayedSeparately() = runBlocking {
        val store = store()
        val otherProfile = identity.copy(profileId = "profile-2")
        store.enqueue(event("a"))
        store.enqueue(event("b", owner = otherProfile))
        coEvery { provider.replayOfflineProgress(identity, any()) } answers {
            assertEquals(listOf("a"), secondArg<List<OfflinePlaybackProgress>>().map { it.eventId })
            setOf("a")
        }
        coEvery { provider.replayOfflineProgress(otherProfile, any()) } returns emptySet()

        sync(store).flush()

        assertEquals(listOf("b"), store.pending().map { it.eventId })
    }

    @Test
    fun concurrentFlushesNeverOverlap() = runBlocking {
        val store = store()
        store.enqueue(event("a"))
        val inFlight = AtomicInteger()
        val maxInFlight = AtomicInteger()
        coEvery { provider.replayOfflineProgress(identity, any()) } coAnswers {
            maxInFlight.accumulateAndGet(inFlight.incrementAndGet(), ::maxOf)
            delay(50)
            inFlight.decrementAndGet()
            emptySet()
        }
        val sync = sync(store)

        (1..4).map { async(Dispatchers.IO) { sync.flush() } }.awaitAll()
        repeat(4) { sync.requestFlush() }
        withTimeout(5_000) { while (inFlight.get() > 0) delay(10) }

        assertEquals(1, maxInFlight.get())
    }

    @Test
    fun localCheckpointRespectsDownloadOwnershipAndCompletion() {
        val record = DownloadRecord("movie-1", identity.connectionId, "Movie", resumeMillis = 10_000,
            offlineProgressIdentity = identity)
        val checkpoint = event("new", position = 45_000)
        assertEquals(45_000, record.withOfflineProgress(checkpoint).resumeMillis)
        assertEquals(0, record.withOfflineProgress(checkpoint.copy(positionMillis = checkpoint.durationMillis)).resumeMillis)
        assertEquals(record, record.withOfflineProgress(checkpoint.copy(identity = identity.copy(profileId = "another"))))
        val legacy = record.copy(offlineProgressIdentity = null)
        assertEquals(legacy, legacy.withOfflineProgress(checkpoint))
    }

    @Test
    fun recordedObservationsPersistInOrderAndFlushWhenAsked() = runBlocking {
        val store = store()
        coEvery { provider.replayOfflineProgress(identity, any()) } returns emptySet()
        val sync = sync(store)

        sync.record(identity, "movie-1", 10_000, 5_400_000, forceOverwrite = false, flush = false)
        sync.record(identity, "movie-1", 5_000, 5_400_000, forceOverwrite = true, flush = true)
        withTimeout(5_000) {
            while (store.pending().singleOrNull()?.positionMillis != 5_000L) delay(10)
        }

        val queued = store.pending().single()
        assertTrue(queued.forceOverwrite)
        coVerify { downloads.updateOfflineResume(match { it.positionMillis == 5_000L && it.identity == identity }) }
        withTimeout(5_000) {
            while (true) {
                try {
                    coVerify(atLeast = 1) { provider.replayOfflineProgress(identity, any()) }
                    break
                } catch (e: AssertionError) {
                    delay(10)
                }
            }
        }
    }
}
