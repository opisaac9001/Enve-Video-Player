package com.enve.video.providers.jellyfin

import com.enve.video.core.connections.ConnectionStore
import com.enve.video.core.model.ConnectionType
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.security.CredentialVault
import com.enve.video.data.prefs.PlaybackQuality
import com.enve.video.data.prefs.PreferencesManager
import com.enve.video.providers.emby.EmbyMediaProvider
import io.mockk.every
import io.mockk.mockk
import kotlinx.coroutines.runBlocking
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class JellyfinMediaAuthenticationTest {
    private val key = "test+key&with=reserved/characters"

    private fun provider(type: ConnectionType, base: String): JellyfinMediaProvider {
        val connection = ServerConnection("source", "Test", base, type, userId = "user")
        val vault = mockk<CredentialVault>()
        every { vault.token("source") } returns key
        val store = mockk<ConnectionStore>()
        val prefs = mockk<PreferencesManager>()
        every { prefs.qualityBlocking() } returns PlaybackQuality.ORIGINAL
        return if (type == ConnectionType.EMBY) EmbyMediaProvider(connection, vault, store, prefs)
        else JellyfinMediaProvider(connection, vault, store, prefs)
    }

    private fun assertAuthentication(url: String, type: ConnectionType) {
        val parsed = url.toHttpUrl()
        val expected = if (type == ConnectionType.EMBY) "api_key" else "ApiKey"
        assertEquals(listOf(key), parsed.queryParameterValues(expected))
        assertNull(parsed.queryParameter(if (type == ConnectionType.EMBY) "ApiKey" else "api_key"))
        assertNull(parsed.queryParameter("with"))
    }

    @Test fun artworkAndDownloadsUseProviderAuthentication() {
        for (type in listOf(ConnectionType.JELLYFIN, ConnectionType.EMBY)) {
            val provider = provider(type, "https://media.example.test/library")
            assertAuthentication(provider.imageURL("movie|Primary", 200, 300)!!, type)
            assertAuthentication(provider.downloadInfo("movie", null)!!.first, type)
        }
    }

    @Test fun negotiatedStreamsReplaceLegacyAndStaleKeys() = runBlocking {
        for (type in listOf(ConnectionType.JELLYFIN, ConnectionType.EMBY)) {
            MockWebServer().use { server ->
                server.enqueue(MockResponse().setBody("""{"MediaSources":[{"Id":"source","DirectStreamUrl":"/Videos/movie/stream?api_key=old&ApiKey=stale&Static=true"}],"PlaySessionId":"session"}"""))
                val provider = provider(type, server.url("/").toString())
                val url = provider.playbackUrl("movie", 0, null, null, null, 0)
                assertAuthentication(url, type)
                assertEquals("true", url.toHttpUrl().queryParameter("Static"))
            }
        }
    }

    @Test fun externalStreamKeepsItsOwnSignature() = runBlocking {
        val external = "https://media.example.test/stream?ApiKey=signed"
        MockWebServer().use { server ->
            server.enqueue(MockResponse().setBody("""{"MediaSources":[{"Id":"source","DirectStreamUrl":"$external"}]}"""))
            val provider = provider(ConnectionType.JELLYFIN, server.url("/").toString())
            assertEquals(external, provider.playbackUrl("movie", 0, null, null, null, 0))
        }
    }

    @Test fun fallbackStreamsUseProviderAuthentication() = runBlocking {
        for (type in listOf(ConnectionType.JELLYFIN, ConnectionType.EMBY)) {
            MockWebServer().use { server ->
                server.enqueue(MockResponse().setResponseCode(503))
                val provider = provider(type, server.url("/").toString())
                assertAuthentication(provider.playbackUrl("movie", 0, null, null, null, 0), type)
            }
        }
    }

    @Test fun externalSubtitlesUseProviderAuthentication() = runBlocking {
        for (type in listOf(ConnectionType.JELLYFIN, ConnectionType.EMBY)) {
            MockWebServer().use { server ->
                server.enqueue(MockResponse().setBody("""{"Id":"movie","MediaSources":[{"Id":"source","MediaStreams":[{"Index":2,"Type":"Subtitle","IsExternal":true,"Codec":"subrip"}]}]}"""))
                assertAuthentication(provider(type, server.url("/").toString()).subtitleSidecars("movie").single().url, type)
            }
        }
    }
}
