package com.enve.video.providers.silo

import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.downloads.OfflinePlaybackProgress
import com.enve.video.core.downloads.OfflineProgressIdentity
import com.enve.video.core.model.ConnectionType
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.security.CredentialVault
import com.enve.video.data.prefs.PreferencesManager
import io.mockk.coEvery
import io.mockk.every
import io.mockk.mockk
import java.time.Instant
import java.util.UUID
import kotlinx.coroutines.runBlocking
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.boolean
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.long
import okhttp3.mockwebserver.Dispatcher
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import okhttp3.mockwebserver.RecordedRequest
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test

class SiloOfflineProgressTest {
    private val server = MockWebServer()
    private val connectionId = "silo-${UUID.randomUUID()}"
    private var serverId = "server-1"
    private var accountId = "account-1"
    private var syncResponse: (List<JsonObject>) -> MockResponse = { items -> success(items) }
    private val syncBodies = mutableListOf<RecordedRequest>()

    private val vault = mockk<CredentialVault> {
        every { token(any()) } returns "access"
        every { refreshToken(any()) } returns "refresh"
        every { profileToken(any()) } returns null
    }
    private lateinit var connection: ServerConnection
    private val connections = mockk<ConnectionStore>(relaxed = true)

    @Before
    fun setUp() {
        server.dispatcher = object : Dispatcher() {
            override fun dispatch(request: RecordedRequest): MockResponse = when (request.path) {
                "/silo/api/v2/playback/capabilities" -> json("""{"state":"available","allowed":true,"protocol_versions":[3],"installation_id":"$serverId"}""")
                "/silo/api/v2/account/me" -> json("""{"id":"$accountId","username":"viewer","role":"user"}""")
                "/silo/api/v2/sync/progress" -> synchronized(syncBodies) {
                    syncBodies += request
                    syncResponse(items(request))
                }
                "/silo/api/v2/watch/movie-1" ->
                    json("""{"content_id":"movie-1","type":"movie","title":"Movie","versions":[{"file_id":"file-1","container":"mp4"}]}""")
                else -> MockResponse().setResponseCode(404)
            }
        }
        server.start()
        connection = ServerConnection(
            connectionId, "Silo", server.url("/silo/").toString(), ConnectionType.SILO,
            userId = "account-1", providerData = mapOf("profileId" to "profile-1", "downloadAllowed" to "true"),
        )
        coEvery { connections.awaitLoaded() } answers { listOf(connection) }
    }

    @After
    fun tearDown() = server.shutdown()

    private fun provider() = SiloMediaProvider(connection, vault, connections, mockk<PreferencesManager>(relaxed = true))

    private fun identity() = OfflineProgressIdentity(
        connectionId, SiloMediaProvider.normalizedOrigin(connection.url)!!, "account-1", "profile-1", "server-1",
    )

    private fun event(id: String, item: String, position: Long = 60_000, force: Boolean = false) =
        OfflinePlaybackProgress(id, identity(), item, position, 5_400_000, 1_762_000_000_123, force)

    private fun json(body: String) = MockResponse().setHeader("Content-Type", "application/json").setBody(body)

    private fun items(request: RecordedRequest): List<JsonObject> =
        siloJson.parseToJsonElement(request.body.clone().readUtf8()).jsonObject["items"]!!.jsonArray.map { it.jsonObject }

    private fun success(items: List<JsonObject>): MockResponse = json(
        """{"items":[${items.mapIndexed { i, item -> successItem(i, item) }.joinToString(",")}],
           "summary":{"total":${items.size},"succeeded":${items.size},"failed":0}}""",
    )

    private fun successItem(index: Int, item: JsonObject, clientRef: String = item.string("client_ref")) =
        """{"index":$index,"client_ref":"$clientRef","media_item_id":"${item.string("media_item_id")}","status":"success"}"""

    private fun JsonObject.string(key: String) = getValue(key).jsonPrimitive.content

    @Test
    fun downloadPreparationCapturesLiveScope() = runBlocking {
        val request = provider().downloadRequest("movie-1", null)
        assertEquals(identity(), request.offlineProgressIdentity)
    }

    @Test
    fun replayPostsContractShapedItemsUnderTheCapturedProfile() = runBlocking {
        val applied = provider().replayOfflineProgress(
            identity(), listOf(event("e1", "movie-1"), event("e2", "episode-1", position = 5_000, force = true)),
        )

        assertEquals(setOf("e1", "e2"), applied)
        val request = syncBodies.single()
        assertEquals("POST", request.method)
        assertEquals("profile-1", request.getHeader("X-Profile-Id"))
        assertEquals("Bearer access", request.getHeader("Authorization"))
        val body = siloJson.parseToJsonElement(request.body.readUtf8()).jsonObject
        assertEquals(setOf("items"), body.keys)
        val items = body["items"]!!.jsonArray.map { it.jsonObject }
        val schemaKeys = setOf("client_ref", "media_item_id", "position_ms", "duration_ms", "force_overwrite", "updated_at")
        items.forEach { assertTrue(schemaKeys.containsAll(it.keys)) }
        assertTrue(items.all { it.keys.containsAll(setOf("media_item_id", "position_ms", "duration_ms")) })
        val second = items[1]
        assertEquals("e2", second.string("client_ref"))
        assertEquals("episode-1", second.string("media_item_id"))
        assertEquals(5_000L, second.getValue("position_ms").jsonPrimitive.long)
        assertEquals(5_400_000L, second.getValue("duration_ms").jsonPrimitive.long)
        assertTrue(second.getValue("force_overwrite").jsonPrimitive.boolean)
        assertEquals(Instant.ofEpochMilli(1_762_000_000_123), Instant.parse(second.string("updated_at")))
        assertTrue(Regex("""^\d{4}-\d{2}-\d{2}T\d{2}:\d{2}:\d{2}(\.\d+)?Z$""").matches(second.string("updated_at")))
    }

    @Test
    fun onlyExactPerItemSuccessesAreAcknowledged() = runBlocking {
        syncResponse = { items ->
            json(
                """{"items":[
                    ${successItem(0, items[0])},
                    {"index":1,"client_ref":"${items[1].string("client_ref")}","media_item_id":"${items[1].string("media_item_id")}",
                     "status":"failure","failure":{"type":"https://siloserver.org/docs/api/v2/problems/not_found",
                     "title":"Not found","status":404,"detail":"Catalog item not found."}},
                    ${successItem(2, items[2], clientRef = "someone-else")}
                   ],
                   "summary":{"total":3,"succeeded":2,"failed":1}}""",
            )
        }

        val applied = provider().replayOfflineProgress(
            identity(), listOf(event("e1", "movie-1"), event("e2", "gone"), event("e3", "episode-1")),
        )

        assertEquals(setOf("e1"), applied)
    }

    @Test
    fun wholeBatchProblemAcknowledgesNothing() = runBlocking {
        syncResponse = {
            MockResponse().setResponseCode(503).setHeader("Content-Type", "application/problem+json").setBody(
                """{"type":"https://siloserver.org/docs/api/v2/problems/dependency_unavailable","title":"Unavailable",
                   "status":503,"detail":"Progress is unavailable.","instance":"urn:silo:request:1"}""",
            )
        }

        assertEquals(emptySet<String>(), provider().replayOfflineProgress(identity(), listOf(event("e1", "movie-1"))))
    }

    @Test
    fun largeQueuesAreSplitIntoContractSizedBatches() = runBlocking {
        val events = (0 until 150).map { event("e$it", "item-$it") }

        val applied = provider().replayOfflineProgress(identity(), events)

        assertEquals(events.map { it.eventId }.toSet(), applied)
        assertEquals(listOf(100, 50), syncBodies.map { items(it).size })
    }

    @Test
    fun switchedProfileNeverUploadsOldProfileEvents() = runBlocking {
        connection = connection.copy(providerData = connection.providerData + ("profileId" to "profile-2"))

        assertEquals(emptySet<String>(), provider().replayOfflineProgress(identity(), listOf(event("e1", "movie-1"))))
        assertEquals(0, server.requestCount)
    }

    @Test
    fun repointedOriginNeverUploads() = runBlocking {
        val moved = identity().copy(origin = "https://old.example:443/silo")

        assertEquals(emptySet<String>(), provider().replayOfflineProgress(moved, listOf(event("e1", "movie-1").copy(identity = moved))))
        assertEquals(0, server.requestCount)
    }

    @Test
    fun differentAccountOrDeploymentNeverUploads() = runBlocking {
        accountId = "account-2"
        try {
            provider().replayOfflineProgress(identity(), listOf(event("e1", "movie-1")))
        } catch (_: SiloError.NotAuthenticated) {}

        accountId = "account-1"
        serverId = "server-reinstalled"
        assertEquals(emptySet<String>(), provider().replayOfflineProgress(identity(), listOf(event("e1", "movie-1"))))
        assertTrue(syncBodies.isEmpty())
    }

    @Test
    fun originNormalizationIgnoresCaseDefaultPortAndTrailingSlash() {
        assertEquals("https://silo.example:443/media", SiloMediaProvider.normalizedOrigin("HTTPS://Silo.Example/media/"))
        assertEquals("http://10.0.0.2:8096", SiloMediaProvider.normalizedOrigin(" http://10.0.0.2:8096/ "))
        assertNull(SiloMediaProvider.normalizedOrigin("not a url"))
    }
}
