package com.enve.video.providers.premiumize

import com.enve.video.core.model.ConnectionType
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.network.InsecureHttp
import com.enve.video.core.security.CredentialVault
import io.mockk.every
import io.mockk.mockk
import io.mockk.mockkObject
import io.mockk.unmockkObject
import kotlinx.coroutines.runBlocking
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Protocol
import okhttp3.Response
import okhttp3.ResponseBody.Companion.toResponseBody
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class PremiumizeFileIdentityTest {
    @After fun tearDown() { unmockkObject(InsecureHttp) }

    @Test
    fun listingPreservesPlayableRefsAndExposesStableFileIds() = runBlocking {
        val body = """{"status":"success","content":[{"id":"folder-1","name":"Folder","type":"folder"},{"id":"file-1","name":"Movie.mp4","type":"file","link":"https://cdn.example/movie?signature=old"},{"name":"Other.mp4","type":"file","link":"https://cdn.example/other"}]}"""
        mockkObject(InsecureHttp)
        every { InsecureHttp.client } returns OkHttpClient.Builder().addInterceptor { chain ->
            assertEquals("Bearer synthetic-key", chain.request().header("Authorization"))
            Response.Builder().request(chain.request()).protocol(Protocol.HTTP_1_1).code(200).message("OK")
                .body(body.toResponseBody("application/json".toMediaType())).build()
        }.build()
        val vault = mockk<CredentialVault> { every { token("connection") } returns "synthetic-key" }
        val provider = PremiumizeFileProvider(ServerConnection("connection", "Premiumize", "", ConnectionType.PREMIUMIZE), vault)

        val nodes = provider.listRoot()
        assertEquals(listOf("Folder", "Movie.mp4", "Other.mp4"), nodes.map { it.name })
        assertEquals("folder-1", nodes[0].id)
        assertNull(nodes[0].stableProviderId)
        assertEquals("file-1", nodes[1].stableProviderId)
        assertEquals("https://cdn.example/movie?signature=old", nodes[1].id)
        assertEquals(nodes[1].ref, provider.resolvePlayable(nodes[1]))
        assertNull(nodes[2].stableProviderId)
    }
}
