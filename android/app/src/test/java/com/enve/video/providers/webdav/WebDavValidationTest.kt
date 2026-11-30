package com.enve.video.providers.webdav

import com.enve.video.core.model.ConnectionType
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.security.CredentialVault
import io.mockk.every
import io.mockk.mockk
import kotlinx.coroutines.runBlocking
import okhttp3.mockwebserver.MockResponse
import okhttp3.mockwebserver.MockWebServer
import org.junit.Assert.assertTrue
import org.junit.Test

class WebDavValidationTest {
    @Test fun rejectedCredentialsDoNotLookLikeAnEmptyFolder() = runBlocking {
        MockWebServer().use { server ->
            server.enqueue(MockResponse().setResponseCode(401))
            val vault = mockk<CredentialVault>()
            every { vault.token("source") } returns "invalid"
            val connection = ServerConnection("source", "WebDAV", server.url("/dav").toString(), ConnectionType.WEBDAV, username = "tester")
            val result = runCatching { WebDavFileProvider(connection, vault).listRoot() }
            assertTrue(result.isFailure)
            assertTrue(result.exceptionOrNull()!!.message!!.contains("401"))
        }
    }
}
