package com.enve.video.providers.silo

import com.enve.video.core.security.CredentialVault
import io.mockk.every
import io.mockk.mockk
import java.util.UUID
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.async
import kotlinx.coroutines.awaitAll
import kotlinx.coroutines.runBlocking
import okhttp3.OkHttpClient
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Assert.assertTrue
import org.junit.Test

class SiloApiTest {
    private val server = MockWebServer()
    private val connectionId = "conn-${UUID.randomUUID()}"
    private val secrets = ConcurrentHashMap<String, String>()
    private val vault = mockk<CredentialVault> {
        every { token(any()) } answers { secrets["access:${firstArg<String>()}"] }
        every { refreshToken(any()) } answers { secrets["refresh:${firstArg<String>()}"] }
        every { profileToken(any()) } answers { secrets["profile:${firstArg<String>()}"] }
        every { setToken(any(), any()) } answers { put("access", firstArg(), secondArg()) }
        every { setRefreshToken(any(), any()) } answers { put("refresh", firstArg(), secondArg()) }
    }

    private fun put(kind: String, id: String, value: String?) {
        if (value == null) secrets.remove("$kind:$id") else secrets["$kind:$id"] = value
    }

    private fun api() = SiloApi(
        connectionId = connectionId,
        baseUrl = { server.url("/silo").toString() },
        profileId = { "profile-1" },
        deviceId = { "enve-video-test" },
        vault = vault,
        http = OkHttpClient(),
    )

    @After
    fun tearDown() = server.shutdown()

    @Test
    fun concurrentRejectionsRefreshOnceAndRetryWithRotatedToken() = runBlocking {
        put("access", connectionId, "old-access")
        put("refresh", connectionId, "refresh-1")
        var refreshes = 0
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse = when (request.path) {
                "/silo/api/v2/auth/refresh" -> {
                    synchronized(this) { refreshes++ }
                    Thread.sleep(100)
                    MockResponse().setBody("""{"access_token":"new-access","refresh_token":"refresh-2","expires_in":28800}""")
                }
                else -> if (request.getHeader("Authorization") == "Bearer new-access") {
                    MockResponse().setBody("{}")
                } else {
                    problem(401, "token_refresh_required")
                }
            }
        }
        val api = api()
        (1..4).map { async { api.send("GET", api.url(listOf("profiles")), SiloAuth.PROFILE) } }.awaitAll()
        assertEquals(1, refreshes)
        assertEquals("new-access", secrets["access:$connectionId"])
        assertEquals("refresh-2", secrets["refresh:$connectionId"])
    }

    @Test
    fun refusedRefreshEndsTheSession() = runBlocking {
        put("access", connectionId, "old-access")
        put("refresh", connectionId, "refresh-1")
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse = when (request.path) {
                "/silo/api/v2/auth/refresh" -> problem(401, "session_expired")
                else -> problem(401, "invalid_token")
            }
        }
        val api = api()
        assertThrows(SiloError.SessionExpired::class.java) {
            runBlocking { api.send("GET", api.url(listOf("account", "me")), SiloAuth.ACCOUNT) }
        }
        assertEquals(null, secrets["access:$connectionId"])
        assertEquals(null, secrets["refresh:$connectionId"])
    }

    @Test
    fun publicRefusalKeepsItsProblemType() = runBlocking {
        server.enqueue(problem(422, "validation_failed", "password is required"))
        val api = api()
        val error = assertThrows(SiloError.Problem::class.java) {
            runBlocking { api.send("POST", api.url(listOf("auth", "login")), SiloAuth.NONE, "{}") }
        }
        assertEquals("validation_failed", error.id)
        assertEquals(422, error.status)
        assertEquals("password is required", error.message)
    }

    @Test
    fun profileRequestsCarryViewerHeadersAndPinProof() = runBlocking {
        put("access", connectionId, "access")
        put("profile", connectionId, "pin-proof")
        server.enqueue(MockResponse().setBody("{}"))
        val api = api()
        api.send("GET", api.url(listOf("catalog", "items", "a/b")), SiloAuth.PROFILE)
        val request = server.takeRequest()
        assertEquals("/silo/api/v2/catalog/items/a%2Fb", request.path)
        assertEquals("profile-1", request.getHeader("X-Profile-Id"))
        assertEquals("pin-proof", request.getHeader("X-Profile-Token"))
        assertEquals("enve-video-test", request.getHeader("X-Silo-Device-Id"))
    }

    @Test
    fun serverReferencesKeepTheSavedPrefix() {
        val api = api()
        val base = server.url("/silo").toString().trimEnd('/')
        assertEquals("$base/api/v2/stream/s1?st=x", api.resolve("/api/v2/stream/s1?st=x"))
        assertEquals("$base/api/v2/stream/s1", api.resolve("/stream/s1"))
        assertTrue(api.resolve("https://cdn.example.com/a.jpg").startsWith("https://cdn.example.com/"))
    }

    @Test
    fun unavailableDependencyIsRetryableNotAuthFailure() = runBlocking {
        put("access", connectionId, "access")
        server.enqueue(problem(503, "dependency_unavailable").addHeader("Retry-After", "3"))
        val api = api()
        val error = assertThrows(SiloError.DependencyUnavailable::class.java) {
            runBlocking { api.send("GET", api.url(listOf("account", "me")), SiloAuth.ACCOUNT) }
        }
        assertEquals(3, error.retryAfterSeconds)
    }

    private fun problem(status: Int, id: String, detail: String = ""): MockResponse = MockResponse()
        .setResponseCode(status)
        .setHeader("Content-Type", "application/problem+json")
        .setBody(
            """{"type":"https://siloserver.org/docs/api/v2/problems/$id","title":"$id","status":$status,"detail":"$detail","instance":"urn:silo:request:1"}""",
        )
}
