package com.enve.video.core.downloads

import com.enve.video.core.providers.MediaDownloadRequest
import java.io.File
import java.io.IOException
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.ensureActive
import kotlinx.coroutines.launch
import kotlinx.coroutines.runBlocking
import kotlinx.coroutines.withTimeout
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.SocketPolicy
import okio.Buffer
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class DownloadTransferTest {
    @get:Rule val tmp = TemporaryFolder()

    private val server = MockWebServer()
    private val client = OkHttpClient.Builder().readTimeout(30, TimeUnit.SECONDS).build()
    private val media = ByteArray(4096) { (it % 251).toByte() }

    @Before fun setUp() = server.start()

    @After fun tearDown() = server.shutdown()

    private fun partial(bytes: ByteArray = ByteArray(0)): File = tmp.newFile("item.part").apply { writeBytes(bytes) }

    private fun source() = MediaDownloadRequest(server.url("/media").toString(), "mkv")

    private suspend fun attempt(
        file: File,
        validator: String?,
        minFreeBytes: Long = 0,
        onStart: (String?) -> Unit = {},
    ) = transferAttempt(client, source(), file, validator, minFreeBytes, onStart = { v, _ -> onStart(v) }, onProgress = {})

    private fun failure(block: suspend () -> Unit): DownloadFailure = runBlocking {
        try {
            block()
        } catch (e: DownloadFailure) {
            return@runBlocking e
        }
        throw AssertionError("expected DownloadFailure")
    }

    private fun body(bytes: ByteArray) = Buffer().write(bytes)

    @Test fun freshDownloadPersistsStrongValidator() = runBlocking {
        server.enqueue(MockResponse().setHeader("ETag", "\"v1\"").setBody(body(media)))
        val file = partial()
        var validator: String? = null
        attempt(file, validator = null) { validator = it }
        assertNull(server.takeRequest().getHeader("Range"))
        assertEquals("\"v1\"", validator)
        assertArrayEquals(media, file.readBytes())
    }

    @Test fun weakEtagFallsBackToLastModified() = runBlocking {
        val lastModified = "Wed, 21 Oct 2026 07:28:00 GMT"
        server.enqueue(MockResponse().setHeader("ETag", "W/\"v1\"").setHeader("Last-Modified", lastModified).setBody(body(media)))
        var validator: String? = null
        attempt(partial(), validator = null) { validator = it }
        assertEquals(lastModified, validator)
    }

    @Test fun resumesWithRangeAndIfRange() = runBlocking {
        server.enqueue(
            MockResponse().setResponseCode(206)
                .setHeader("Content-Range", "bytes 1000-4095/4096")
                .setBody(body(media.copyOfRange(1000, 4096))),
        )
        val file = partial(media.copyOf(1000))
        attempt(file, validator = "\"v1\"")
        val request = server.takeRequest()
        assertEquals("bytes=1000-", request.getHeader("Range"))
        assertEquals("\"v1\"", request.getHeader("If-Range"))
        assertEquals("identity", request.getHeader("Accept-Encoding"))
        assertArrayEquals(media, file.readBytes())
    }

    @Test fun serverIgnoringRangeRestartsFromZero() = runBlocking {
        server.enqueue(MockResponse().setHeader("ETag", "\"v2\"").setBody(body(media)))
        val file = partial(ByteArray(1000) { 7 })
        var validator: String? = null
        attempt(file, validator = "\"v1\"") { validator = it }
        assertEquals("\"v2\"", validator)
        assertArrayEquals(media, file.readBytes())
    }

    @Test fun partialWithoutValidatorIsDiscarded() = runBlocking {
        server.enqueue(MockResponse().setBody(body(media)))
        val file = partial(ByteArray(1000) { 7 })
        attempt(file, validator = null)
        assertNull(server.takeRequest().getHeader("Range"))
        assertArrayEquals(media, file.readBytes())
    }

    @Test fun misalignedContentRangeDiscardsPartial() {
        server.enqueue(
            MockResponse().setResponseCode(206)
                .setHeader("Content-Range", "bytes 0-4095/4096")
                .setBody(body(media)),
        )
        val file = partial(media.copyOf(1000))
        val failure = failure { attempt(file, validator = "\"v1\"") }
        assertTrue(failure.transient)
        assertFalse(file.exists())
    }

    @Test fun changedValidatorNeverAppendsDifferentContent() {
        server.enqueue(MockResponse().setResponseCode(206)
            .setHeader("ETag", "\"v2\"")
            .setHeader("Content-Range", "bytes 1000-4095/4096")
            .setBody(body(media.copyOfRange(1000, 4096))))
        val file = partial(media.copyOf(1000))
        assertTrue(failure { attempt(file, validator = "\"v1\"") }.transient)
        assertFalse(file.exists())
    }

    @Test fun tinyUnsatisfiableRangeCannotBecomePlayable() {
        server.enqueue(MockResponse().setResponseCode(416).setHeader("Content-Range", "bytes */512"))
        val file = partial(media.copyOf(512))
        assertTrue(failure { attempt(file, validator = "\"v1\"") }.transient)
        assertFalse(file.exists())
    }

    @Test fun shortKnownLengthKeepsBytesForResume() {
        server.enqueue(
            MockResponse().setResponseCode(206)
                .setHeader("Content-Range", "bytes 1000-1999/4096")
                .setBody(body(media.copyOfRange(1000, 2000))),
        )
        val file = partial(media.copyOf(1000))
        val failure = failure { attempt(file, validator = "\"v1\"") }
        assertTrue(failure.transient)
        assertArrayEquals(media.copyOf(2000), file.readBytes())
    }

    @Test fun droppedConnectionKeepsReceivedBytes() {
        server.enqueue(
            MockResponse().setHeader("ETag", "\"v1\"").setBody(body(media))
                .setSocketPolicy(SocketPolicy.DISCONNECT_DURING_RESPONSE_BODY),
        )
        val file = partial()
        val thrown = runCatching { runBlocking { attempt(file, validator = null) } }.exceptionOrNull()
        assertTrue(thrown is IOException)
        assertTrue(file.length() in 1 until media.size)
    }

    @Test fun unsatisfiableRangeOnCompleteFileSucceeds() = runBlocking {
        server.enqueue(MockResponse().setResponseCode(416).setHeader("Content-Range", "bytes */4096"))
        val file = partial(media)
        attempt(file, validator = "\"v1\"")
        assertArrayEquals(media, file.readBytes())
    }

    @Test fun unsatisfiableRangeOtherwiseRestarts() {
        server.enqueue(MockResponse().setResponseCode(416).setHeader("Content-Range", "bytes */9000"))
        val file = partial(media)
        val failure = failure { attempt(file, validator = "\"v1\"") }
        assertTrue(failure.transient)
        assertFalse(file.exists())
    }

    @Test fun serverErrorsAreTransientAndAuthErrorsAreNot() {
        server.enqueue(MockResponse().setResponseCode(503))
        assertTrue(failure { attempt(partial(), validator = null) }.transient)
        server.enqueue(MockResponse().setResponseCode(401))
        assertFalse(failure { attempt(File(tmp.root, "other.part"), validator = null) }.transient)
    }

    @Test fun lowStorageFailsWithoutRetry() {
        server.enqueue(MockResponse().setBody(body(media)))
        val failure = failure { attempt(partial(), validator = null, minFreeBytes = Long.MAX_VALUE) }
        assertFalse(failure.transient)
        assertEquals("Not enough free storage", failure.message)
    }

    @Test fun cancellationAbortsPendingResponse() = runBlocking {
        server.enqueue(MockResponse().setSocketPolicy(SocketPolicy.NO_RESPONSE))
        val job = launch(Dispatchers.IO) {
            try {
                attempt(partial(), validator = null)
            } catch (e: IOException) {
                ensureActive()
            }
        }
        server.takeRequest(5, TimeUnit.SECONDS)
        job.cancel()
        withTimeout(1_500) { job.join() }
        assertTrue(job.isCancelled)
    }

    @Test fun cancellationAbortsBlockedBodyRead() = runBlocking {
        // After the first chunk the server stalls 3s; cancellation must not wait it out.
        server.enqueue(
            MockResponse().setHeader("ETag", "\"v1\"").setBody(body(ByteArray(64 * 1024)))
                .throttleBody(1024, 3, TimeUnit.SECONDS),
        )
        val started = CompletableDeferred<Unit>()
        val job = launch(Dispatchers.IO) {
            try {
                attempt(partial(), validator = null) { started.complete(Unit) }
            } catch (e: IOException) {
                ensureActive()
            }
        }
        withTimeout(5_000) { started.await() }
        job.cancel()
        withTimeout(1_500) { job.join() }
        assertTrue(job.isCancelled)
    }
}
