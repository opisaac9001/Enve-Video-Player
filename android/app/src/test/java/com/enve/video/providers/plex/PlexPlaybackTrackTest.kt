package com.enve.video.providers.plex

import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.model.ConnectionType
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.security.CredentialVault
import com.enve.video.data.prefs.PlaybackQuality
import com.enve.video.data.prefs.PreferencesManager
import com.enve.video.providers.plex.PlexVideoService.ActiveConnection
import io.mockk.every
import io.mockk.mockk
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class PlexPlaybackTrackTest {
    private val server = MockWebServer()
    private var rejected: (RecordedRequest) -> Boolean = { false }
    private var onTimeline: (() -> Unit)? = null
    private lateinit var service: PlexVideoService
    private lateinit var connection: ActiveConnection

    private companion object {
        const val METADATA = "GET /library/metadata/episode"
        const val SELECT = "PUT /library/parts/42"
        const val STOP = "GET /video/:/transcode/universal/stop"
        const val DECISION = "GET /video/:/transcode/universal/decision"
        const val PING = "GET /video/:/transcode/universal/ping"
        const val TIMELINE = "GET /:/timeline"
    }

    @Before
    fun setUp() {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse = when {
                rejected(request) -> MockResponse().setResponseCode(400)
                request.requestUrl!!.encodedPath == "/library/metadata/episode" -> MockResponse().setBody(
                    """{"MediaContainer":{"Metadata":[{"ratingKey":"episode","Media":[{"Part":[{"id":42}]}]}]}}""",
                )
                request.call == TIMELINE -> {
                    onTimeline?.invoke()
                    MockResponse()
                }
                // Slow enough that unserialized preparations would interleave.
                request.method == "PUT" -> MockResponse().setHeadersDelay(20, TimeUnit.MILLISECONDS)
                else -> MockResponse()
            }
        }
        val authStore = mockk<PlexAuthStore>()
        every { authStore.clientIdentifier } returns "client"
        val prefs = mockk<PreferencesManager>()
        every { prefs.qualityBlocking() } returns PlaybackQuality.AUTO
        service = PlexVideoService(authStore, prefs, mockk(), mockk())
        connection = ActiveConnection(server.url("/").toString(), "fixture-token", connectionId = "source")
    }

    @After
    fun tearDown() = server.shutdown()

    private fun requests(): List<RecordedRequest> = List(server.requestCount) { server.takeRequest() }

    private val RecordedRequest.call: String get() = "$method ${requestUrl!!.encodedPath}"

    private fun RecordedRequest.query(name: String): String? = requestUrl!!.queryParameter(name)

    private suspend fun prepare(audioId: Int? = 101, subtitleId: Int? = 203): HttpUrl =
        service.preparePlaybackUrl(connection, "episode", 60_000, audioId, subtitleId).toHttpUrl()

    private fun playbackUrl(subtitleId: Int?): HttpUrl =
        service.playbackUrl(connection, "episode", 60_000, 101, subtitleId).toHttpUrl()

    private fun provider(): PlexMediaProvider {
        val source = ServerConnection("source", "Fixture", connection.serverUrl, ConnectionType.PLEX)
        val vault = mockk<CredentialVault> { every { token("source") } returns "fixture-token" }
        val store = mockk<ConnectionStore> {
            every { connections } returns MutableStateFlow<List<ServerConnection>?>(listOf(source))
        }
        return PlexMediaProvider(source, service, vault, store)
    }

    @Test
    fun delayedStopFromRecreatedProviderLeavesNewSessionActive() = runBlocking {
        val oldProvider = provider()
        val oldSession = oldProvider.playbackUrl("episode", 0, 101, 203, null, 0).toHttpUrl().queryParameter("session")
        val timelineStarted = CompletableDeferred<Unit>()
        val releaseTimeline = CountDownLatch(1)
        onTimeline = {
            timelineStarted.complete(Unit)
            releaseTimeline.await(10, TimeUnit.SECONDS)
        }
        val oldStop = async { oldProvider.reportPlaybackStop("episode", 30_000, 90_000) }
        try {
            withTimeout(5_000) { timelineStarted.await() }
            val newSession = provider().playbackUrl("episode", 0, 102, 204, null, 0).toHttpUrl().queryParameter("session")
            assertNotEquals(oldSession, newSession)
            releaseTimeline.countDown()
            withTimeout(5_000) { oldStop.await() }
            service.pingTranscodeSession(connection)

            val requests = requests()
            assertEquals(listOf(oldSession, oldSession), requests.filter { it.call == STOP }.map { it.query("session") })
            assertEquals(newSession, requests.last { it.call == PING }.query("session"))
            assertEquals(newSession, service.activeTranscodeSessionId(connection))
        } finally {
            releaseTimeline.countDown()
        }
    }

    @Test
    fun stopWithoutOwnedSessionDoesNotAdoptPlaybackStartedDuringTimeline() = runBlocking {
        val oldProvider = provider()
        val timelineStarted = CompletableDeferred<Unit>()
        val releaseTimeline = CountDownLatch(1)
        onTimeline = {
            timelineStarted.complete(Unit)
            releaseTimeline.await(10, TimeUnit.SECONDS)
        }
        val oldStop = async { oldProvider.reportPlaybackStop("episode", 30_000, 90_000) }
        try {
            withTimeout(5_000) { timelineStarted.await() }
            val newSession = provider().playbackUrl("episode", 0, 101, null, null, 0).toHttpUrl().queryParameter("session")
            releaseTimeline.countDown()
            withTimeout(5_000) { oldStop.await() }
            service.pingTranscodeSession(connection)

            val requests = requests()
            assertFalse(requests.any { it.call == STOP })
            assertEquals(newSession, requests.last { it.call == PING }.query("session"))
            assertEquals(newSession, service.activeTranscodeSessionId(connection))
        } finally {
            releaseTimeline.countDown()
        }
    }

    @Test
    fun failedOwnedStopDoesNotClearReplacementSession() = runBlocking {
        val oldSession = playbackUrl(203).queryParameter("session")
        val replacement = playbackUrl(204).queryParameter("session")
        rejected = { it.call == STOP }

        service.stopTranscodeSession(connection, oldSession)
        service.pingTranscodeSession(connection)

        val requests = requests()
        assertEquals(listOf(STOP, PING), requests.map { it.call })
        assertEquals(oldSession, requests[0].query("session"))
        assertEquals(replacement, requests[1].query("session"))
        assertEquals(replacement, service.activeTranscodeSessionId(connection))
    }

    @Test
    fun preparationSelectsStopsAndDecidesBeforeReturningStreamAndReusesMetadata() = runBlocking {
        val streams = List(2) { prepare() }
        val requests = requests()
        assertEquals(listOf(METADATA, SELECT, DECISION, SELECT, STOP, DECISION), requests.map { it.call })
        for (selection in requests.filter { it.call == SELECT }) {
            assertEquals("101", selection.query("audioStreamID"))
            assertEquals("203", selection.query("subtitleStreamID"))
            assertEquals("fixture-token", selection.query("X-Plex-Token"))
        }
        assertEquals(streams[0].queryParameter("session"), requests[4].query("session"))
        assertEquals(streams.map { it.query }, requests.filter { it.call == DECISION }.map { it.requestUrl!!.query })
        assertTrue(streams.all { it.encodedPath == "/video/:/transcode/universal/start.m3u8" })
    }

    @Test
    fun rapidTrackChangesAreAppliedInOrder() = runBlocking {
        val streams = listOf(203, 204, 205).map { async { prepare(subtitleId = it) } }.awaitAll()
        val requests = requests()
        assertEquals(
            listOf(METADATA, SELECT, DECISION, SELECT, STOP, DECISION, SELECT, STOP, DECISION),
            requests.map { it.call },
        )
        assertEquals(
            listOf("203", "204", "205"),
            requests.filter { it.call == SELECT }.map { it.query("subtitleStreamID") },
        )
        assertEquals(
            streams.map { it.queryParameter("session") },
            requests.filter { it.call == DECISION }.map { it.query("session") },
        )
    }

    @Test
    fun preparationDoesNotReturnStreamWhenPlexRejectsDecision() = runBlocking {
        rejected = { it.call == DECISION }
        val failure = runCatching { prepare() }.exceptionOrNull()
        assertTrue(failure?.message.orEmpty().contains("HTTP 400"))
    }

    @Test
    fun preparationDoesNotReturnStreamWhenPlexRejectsSelection() = runBlocking {
        rejected = { it.method == "PUT" }
        val failure = runCatching { prepare() }.exceptionOrNull()
        assertTrue(failure?.message.orEmpty().contains("HTTP 400"))
        assertFalse(requests().any { it.call == DECISION })
    }

    @Test
    fun subtitlesOffClearsServerSelectionWithoutChangingAudio() = runBlocking {
        val stream = prepare(audioId = null, subtitleId = null)
        val selection = requests().single { it.call == SELECT }
        assertEquals("0", selection.query("subtitleStreamID"))
        assertNull(selection.query("audioStreamID"))
        assertEquals("none", stream.queryParameter("subtitles"))
    }

    @Test
    fun keepaliveAndStopTargetLatestTranscodeSession() = runBlocking {
        prepare()
        val latest = playbackUrl(204).queryParameter("session")
        service.pingTranscodeSession(connection)
        service.stopTranscodeSession(connection)
        service.pingTranscodeSession(connection)
        val requests = requests().takeLast(2)
        assertEquals(listOf(PING, STOP), requests.map { it.call })
        assertEquals(listOf(latest, latest), requests.map { it.query("session") })
    }

    @Test
    fun selectedSubtitlesAreBurnedIntoHLS() {
        val stream = playbackUrl(203)
        assertEquals("burn", stream.queryParameter("subtitles"))
        assertEquals("burn", stream.queryParameter("advancedSubtitles"))
        assertEquals("0", stream.queryParameter("directPlay"))
        assertEquals("hls", stream.queryParameter("protocol"))
        assertEquals("/library/metadata/episode", stream.queryParameter("path"))
        assertNull(stream.queryParameter("subtitleStreamID"))
    }

    @Test
    fun streamRebuildUsesFreshTranscodeSessionUnderStableSessionIdentifier() {
        val (first, second, recovery) = listOf(203, 204, 204).map { playbackUrl(it) }
        assertNotEquals(first.queryParameter("session"), second.queryParameter("session"))
        assertNotEquals(second.queryParameter("session"), recovery.queryParameter("session"))
        for (stream in listOf(first, second, recovery)) {
            assertEquals("client", stream.queryParameter("X-Plex-Session-Identifier"))
            assertEquals("client", stream.queryParameter("X-Plex-Client-Identifier"))
            assertNotEquals("client", stream.queryParameter("session"))
        }
    }
}
