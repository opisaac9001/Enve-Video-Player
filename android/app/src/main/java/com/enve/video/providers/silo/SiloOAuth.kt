package com.enve.video.providers.silo

import android.app.Activity
import android.content.Intent
import android.os.Bundle
import com.enve.video.MainActivity
import java.net.URI
import java.net.URLDecoder
import java.security.MessageDigest
import java.security.SecureRandom
import java.util.Base64
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.withTimeoutOrNull

// Native AS-equivalent sign-in (docs/auth-api.md "OAuth sign-in flows"): the
// system browser runs the provider flow and returns to the fixed app redirect.
internal object SiloOAuth {
    const val REDIRECT_SCHEME = "org.siloserver.silo"
    private const val REDIRECT_PATH = "/auth/callback"
    private val random = SecureRandom()

    class Pending(
        val baseUrl: String,
        val serverId: String,
        val state: String,
        val verifier: String,
    )

    fun newSecret(): String = ByteArray(32).also(random::nextBytes).let(::base64Url)

    fun challenge(verifier: String): String =
        base64Url(MessageDigest.getInstance("SHA-256").digest(verifier.toByteArray(Charsets.US_ASCII)))

    private fun base64Url(bytes: ByteArray): String = Base64.getUrlEncoder().withoutPadding().encodeToString(bytes)

    // scheme://host[:port], lower case, default port dropped, IPv6 bracketed —
    // the serialization the server uses for `iss`.
    fun origin(url: String): String? {
        val uri = runCatching { URI(url.trim()) }.getOrNull() ?: return null
        val scheme = uri.scheme?.lowercase() ?: return null
        val host = uri.host?.lowercase()?.removePrefix("[")?.removeSuffix("]") ?: return null
        val shownHost = if (':' in host) "[$host]" else host
        val defaultPort = when (scheme) { "http" -> 80; "https" -> 443; else -> -1 }
        val port = if (uri.port == -1 || uri.port == defaultPort) "" else ":${uri.port}"
        return "$scheme://$shownHost$port"
    }

    // Returns the completion code, or throws the reason nothing may be redeemed.
    fun validateCallback(callback: String, pending: Pending): String {
        val uri = runCatching { URI(callback) }.getOrNull() ?: throw SiloError.OAuthStateMismatch
        if (!uri.scheme.equals(REDIRECT_SCHEME, ignoreCase = true) || uri.path != REDIRECT_PATH ||
            !uri.rawAuthority.isNullOrEmpty() || uri.rawFragment != null
        ) throw SiloError.OAuthStateMismatch
        val pairs = (uri.rawQuery ?: "").split('&').filter { it.isNotEmpty() }.map { pair ->
            val key = URLDecoder.decode(pair.substringBefore('='), "UTF-8")
            key to URLDecoder.decode(pair.substringAfter('=', ""), "UTF-8")
        }
        if (pairs.map { it.first }.distinct().size != pairs.size) throw SiloError.OAuthStateMismatch
        val params = pairs.toMap()
        if (!MessageDigest.isEqual(params["state"].orEmpty().toByteArray(), pending.state.toByteArray())) throw SiloError.OAuthStateMismatch
        val iss = params["iss"] ?: throw SiloError.OAuthWrongServer
        if (iss != origin(pending.baseUrl)) throw SiloError.OAuthWrongServer
        if (params["server"] != pending.serverId) throw SiloError.OAuthWrongServer
        if (params.containsKey("link") || (params.containsKey("code") && params.containsKey("error"))) throw SiloError.OAuthStateMismatch
        params["error"]?.let { throw SiloError.OAuthFailed(it) }
        return params["code"]?.takeIf { it.isNotEmpty() } ?: throw SiloError.OAuthStateMismatch
    }

    // One browser flow at a time; a redirect with nothing waiting is dropped unredeemed.
    private var waiting: CompletableDeferred<String>? = null

    suspend fun awaitCallback(timeoutMillis: Long): String {
        val deferred = CompletableDeferred<String>()
        synchronized(this) {
            waiting?.cancel()
            waiting = deferred
        }
        try {
            return withTimeoutOrNull(timeoutMillis) { deferred.await() } ?: throw SiloError.OAuthTimedOut
        } finally {
            synchronized(this) { if (waiting === deferred) waiting = null }
        }
    }

    fun deliver(callback: String) {
        synchronized(this) { waiting }?.complete(callback)
    }
}

// Receives org.siloserver.silo:/auth/callback and returns to the app.
class SiloOAuthCallbackActivity : Activity() {
    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        intent?.dataString?.let(SiloOAuth::deliver)
        startActivity(Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP))
        finish()
    }
}
