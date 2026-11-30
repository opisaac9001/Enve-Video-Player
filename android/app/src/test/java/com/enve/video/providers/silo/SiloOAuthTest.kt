package com.enve.video.providers.silo

import org.junit.Assert.assertEquals
import org.junit.Assert.assertThrows
import org.junit.Test

class SiloOAuthTest {
    private val pending = SiloOAuth.Pending(
        baseUrl = "https://Media.Example.com:443/silo",
        serverId = "server-1",
        state = "state-abc",
        verifier = "dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk",
    )

    private fun callback(query: String) = "org.siloserver.silo:/auth/callback?$query"

    @Test
    fun challengeMatchesRfc7636Vector() {
        assertEquals("E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM", SiloOAuth.challenge(pending.verifier))
    }

    @Test
    fun originSerializationDropsDefaultPortAndPath() {
        assertEquals("https://media.example.com", SiloOAuth.origin("https://Media.Example.com:443/silo"))
        assertEquals("http://192.168.1.5:8090", SiloOAuth.origin("http://192.168.1.5:8090/"))
        assertEquals("http://[fd00::1]:8090", SiloOAuth.origin("http://[FD00::1]:8090"))
    }

    @Test
    fun validCallbackYieldsCode() {
        val code = SiloOAuth.validateCallback(
            callback("code=abc%2B1&state=state-abc&server=server-1&iss=https%3A%2F%2Fmedia.example.com"),
            pending,
        )
        assertEquals("abc+1", code)
    }

    @Test
    fun stateMismatchIsRejected() {
        assertThrows(SiloError.OAuthStateMismatch::class.java) {
            SiloOAuth.validateCallback(callback("code=x&state=other&server=server-1&iss=https%3A%2F%2Fmedia.example.com"), pending)
        }
    }

    @Test
    fun foreignIssuerOrServerIsRejected() {
        assertThrows(SiloError.OAuthWrongServer::class.java) {
            SiloOAuth.validateCallback(callback("code=x&state=state-abc&server=server-1&iss=https%3A%2F%2Fevil.example.com"), pending)
        }
        assertThrows(SiloError.OAuthWrongServer::class.java) {
            SiloOAuth.validateCallback(callback("code=x&state=state-abc&server=server-2&iss=https%3A%2F%2Fmedia.example.com"), pending)
        }
        assertThrows(SiloError.OAuthWrongServer::class.java) {
            SiloOAuth.validateCallback(callback("code=x&state=state-abc&server=server-1"), pending)
        }
    }

    @Test
    fun providerErrorSurfacesReasonAfterChecks() {
        val error = assertThrows(SiloError.OAuthFailed::class.java) {
            SiloOAuth.validateCallback(
                callback("error=not_permitted&state=state-abc&server=server-1&iss=https%3A%2F%2Fmedia.example.com"),
                pending,
            )
        }
        assertEquals("not_permitted", error.reason)
    }

    @Test
    fun linkRedirectIsNeverRedeemedAsSignIn() {
        assertThrows(SiloError.OAuthStateMismatch::class.java) {
            SiloOAuth.validateCallback(
                callback("code=x&link=1&state=state-abc&server=server-1&iss=https%3A%2F%2Fmedia.example.com"),
                pending,
            )
        }
    }

    @Test
    fun ambiguousCallbacksAreRejected() {
        val valid = "code=x&state=state-abc&server=server-1&iss=https%3A%2F%2Fmedia.example.com"
        val invalid = listOf(
            callback("$valid&state=state-abc"),
            callback("$valid&code=second"),
            callback("$valid&error=failed"),
            callback("$valid&link=0"),
            callback(valid) + "#fragment",
            "org.siloserver.silo://foreign/auth/callback?$valid",
        )
        invalid.forEach { value ->
            assertThrows(SiloError.OAuthStateMismatch::class.java) { SiloOAuth.validateCallback(value, pending) }
        }
    }
}
