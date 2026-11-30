package com.enve.video.providers.silo

import android.os.Build
import com.enve.video.BuildConfig
import com.enve.video.core.downloads.executeCancellable
import com.enve.video.core.network.InsecureHttp
import com.enve.video.core.security.CredentialVault
import java.util.concurrent.ConcurrentHashMap
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.sync.Mutex
import kotlinx.coroutines.sync.withLock
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import okhttp3.HttpUrl
import okhttp3.HttpUrl.Companion.toHttpUrlOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

internal val siloJson = Json {
    ignoreUnknownKeys = true
    explicitNulls = false
    encodeDefaults = true
}

// What a request presents: nothing (public), the account bearer, or the bearer
// plus the bound profile and its PIN proof.
internal enum class SiloAuth { NONE, ACCOUNT, PROFILE }

internal class SiloResponse(val code: Int, val body: String, val headers: okhttp3.Headers)

// Transport for one connection's /api/v2. Tokens only ever come from the vault
// entries of this connection id, never another source's.
internal class SiloApi(
    private val connectionId: String,
    private val baseUrl: () -> String,
    private val profileId: () -> String?,
    private val deviceId: () -> String,
    private val vault: CredentialVault,
    private val http: OkHttpClient = InsecureHttp.client,
) {
    private val jsonMedia = "application/json".toMediaType()

    val base: HttpUrl
        get() = baseUrl().trim().trimEnd('/').toHttpUrlOrNull() ?: throw SiloError.InvalidUrl

    fun url(segments: List<String>, query: List<Pair<String, String>> = emptyList()): HttpUrl =
        base.newBuilder().addPathSegment("api").addPathSegment("v2").apply {
            segments.forEach { addPathSegment(it) }
            query.forEach { (k, v) -> addQueryParameter(k, v) }
        }.build()

    // Server URIs are "/api/v2/…" references; keep the saved base's path prefix.
    fun resolve(reference: String): String {
        reference.toHttpUrlOrNull()?.let { return it.toString() }
        val path = if (reference.startsWith("/")) reference else "/$reference"
        val full = if (path.startsWith("/api/")) path else "/api/v2$path"
        return base.toString().trimEnd('/') + full
    }

    fun deviceHeaders(): Map<String, String> = buildMap {
        put("X-Silo-Device-Id", deviceId())
        Build.MODEL?.takeIf { it.isNotBlank() }?.let { put("X-Silo-Device-Name", it) }
        put("X-Silo-Device-Platform", "android")
        put("X-Silo-Client", "Enve Video Player")
        put("X-Silo-Client-Version", BuildConfig.VERSION_NAME)
    }

    // Headers a media request (stream, segment, sidecar, download) needs. The
    // player keeps them for the whole transport, so a token near expiry is
    // rotated first.
    suspend fun mediaHeaders(): Map<String, String> {
        val token = vault.token(connectionId) ?: throw SiloError.NotAuthenticated
        val expiry = accessExpiry[connectionId]
        if (expiry != null && expiry - System.currentTimeMillis() < MEDIA_TOKEN_MARGIN_MS) refreshAfterRejection(token)
        return currentMediaHeaders()
    }

    private fun currentMediaHeaders(): Map<String, String> = buildMap {
        put("Authorization", "Bearer ${vault.token(connectionId) ?: throw SiloError.NotAuthenticated}")
        putAll(profileHeaders())
    }

    private fun profileHeaders(): Map<String, String> = buildMap {
        val profile = profileId()
        if (profile.isNullOrEmpty()) throw SiloError.MissingProfile
        put("X-Profile-Id", profile)
        vault.profileToken(connectionId)?.let { put("X-Profile-Token", it) }
    }

    suspend fun send(
        method: String,
        url: HttpUrl,
        auth: SiloAuth,
        body: String? = null,
        headers: Map<String, String> = emptyMap(),
    ): SiloResponse {
        val usedToken = if (auth == SiloAuth.NONE) null else vault.token(connectionId) ?: throw SiloError.NotAuthenticated
        val first = execute(method, url, auth, body, headers, usedToken)
        if (first.code != 401 || usedToken == null) return checked(first, auth)
        refreshAfterRejection(usedToken)
        return checked(execute(method, url, auth, body, headers, vault.token(connectionId)), auth)
    }

    inline fun <reified T> decode(response: SiloResponse): T = try {
        siloJson.decodeFromString(response.body)
    } catch (e: Exception) {
        throw SiloError.DecodingError(e)
    }

    private suspend fun execute(
        method: String,
        url: HttpUrl,
        auth: SiloAuth,
        body: String?,
        headers: Map<String, String>,
        token: String?,
    ): SiloResponse {
        val builder = Request.Builder().url(url)
            .header("Accept", "application/json")
            .header("User-Agent", "Enve Video Player/${BuildConfig.VERSION_NAME} (${Build.MODEL})")
        deviceHeaders().forEach { (k, v) -> builder.header(k, v) }
        if (auth != SiloAuth.NONE) builder.header("Authorization", "Bearer $token")
        if (auth == SiloAuth.PROFILE) profileHeaders().forEach { (k, v) -> builder.header(k, v) }
        headers.forEach { (k, v) -> builder.header(k, v) }
        builder.method(method, body?.toRequestBody(jsonMedia) ?: if (method == "POST") ByteArray(0).toRequestBody(null) else null)
        return withContext(Dispatchers.IO) {
            http.newCall(builder.build()).executeCancellable { resp ->
                SiloResponse(resp.code, resp.body?.string().orEmpty(), resp.headers)
            }
        }
    }

    // Single-flight across every provider instance of this connection: a refresh
    // rotates the refresh token, so two concurrent ones would revoke each other.
    private suspend fun refreshAfterRejection(rejected: String) {
        refreshLock(connectionId).withLock {
            val current = vault.token(connectionId)
            if (current != null && current != rejected) return
            val refresh = vault.refreshToken(connectionId) ?: throw SiloError.SessionExpired
            val response = execute(
                "POST", url(listOf("auth", "refresh")), SiloAuth.NONE,
                siloJson.encodeToString(SiloRefreshRequest.serializer(), SiloRefreshRequest(refresh)), emptyMap(), null,
            )
            if (response.code == 401) {
                vault.setToken(connectionId, null)
                vault.setRefreshToken(connectionId, null)
                accessExpiry.remove(connectionId)
                throw SiloError.SessionExpired
            }
            val tokens = decode<SiloTokenPair>(checked(response, SiloAuth.NONE))
            storeTokens(tokens)
        }
    }

    fun storeTokens(tokens: SiloTokenPair) {
        vault.setToken(connectionId, tokens.accessToken)
        vault.setRefreshToken(connectionId, tokens.refreshToken)
        accessExpiry[connectionId] = System.currentTimeMillis() + tokens.expiresIn * 1000
    }

    private fun checked(response: SiloResponse, auth: SiloAuth): SiloResponse {
        if (response.code in 200..299 || response.code == 304) return response
        throw problem(response, sessionBound = auth != SiloAuth.NONE)
    }

    companion object {
        private const val MEDIA_TOKEN_MARGIN_MS = 10 * 60_000L
        private val refreshLocks = ConcurrentHashMap<String, Mutex>()
        private val accessExpiry = ConcurrentHashMap<String, Long>()
        private fun refreshLock(connectionId: String) = refreshLocks.getOrPut(connectionId) { Mutex() }

        // A 401 on a session-bound request after a refresh means the session is gone;
        // on a public operation it is that operation's own refusal.
        fun problem(response: SiloResponse, sessionBound: Boolean): SiloError {
            val retryAfter = response.headers["Retry-After"]?.trim()?.toIntOrNull()
            val parsed = runCatching { siloJson.decodeFromString(SiloProblemBody.serializer(), response.body) }.getOrNull()
                ?.takeIf { it.type.isNotEmpty() }
                ?: return if (response.code == 503) SiloError.DependencyUnavailable(retryAfter) else SiloError.HttpError(response.code)
            val id = parsed.type.substringAfterLast('/')
            return when {
                response.code == 401 && sessionBound -> SiloError.SessionExpired
                id == "password_change_required" -> SiloError.PasswordChangeRequired
                id == "profile_verification_required" || id == "profile_unverified" -> SiloError.ProfileUnverified
                id == "playback_session_ended" -> SiloError.PlaybackSessionEnded
                id == "dependency_unavailable" -> SiloError.DependencyUnavailable(retryAfter)
                else -> SiloError.Problem(response.code, id, parsed.title, parsed.detail, retryAfter)
            }
        }
    }
}
