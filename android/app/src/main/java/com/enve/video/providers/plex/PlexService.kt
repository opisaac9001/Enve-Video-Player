package com.enve.video.providers.plex

import android.os.Build
import java.net.URLEncoder
import java.util.concurrent.TimeUnit
import javax.inject.Inject
import javax.inject.Singleton
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.JsonArray
import kotlinx.serialization.json.JsonElement
import kotlinx.serialization.json.JsonObject
import kotlinx.serialization.json.booleanOrNull
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import kotlinx.serialization.json.longOrNull
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.OkHttpClient
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody

data class PlexPin(val id: Long, val code: String)

data class PlexSharedUser(
    val id: String,
    val title: String,
    val email: String? = null,
    val thumb: String? = null,
)

// `protected = true` requires a 4-digit PIN to switch; `admin` is the owner.
data class PlexHomeUser(
    val id: Long,
    val uuid: String? = null,
    val title: String,
    val admin: Boolean = false,
    val protected: Boolean = false,
    val thumb: String? = null,
)

data class PlexAccount(val id: Long?, val uuid: String?, val title: String, val thumb: String?)

class PlexSwitchException(val code: Int) : Exception("Plex Home switch failed: HTTP $code")

// A discovered server with its best reachable URL already resolved.
data class PlexResolvedServer(
    val url: String,
    val accessToken: String,
    val machineIdentifier: String?,
    val name: String?,
)

// plex.tv PIN OAuth + server discovery. Ported from the book player's
// production-tested PlexPinAuthService; same endpoint quirks handled
// (four response shapes from /api/v2/resources, reachability racing).
@Singleton
class PlexService @Inject constructor(
    private val authStore: PlexAuthStore,
) {
    private val appName = "Enve Video Player"

    private val client: OkHttpClient by lazy {
        OkHttpClient.Builder()
            .connectTimeout(10, TimeUnit.SECONDS)
            .readTimeout(15, TimeUnit.SECONDS)
            .build()
    }

    private val json = Json { ignoreUnknownKeys = true; coerceInputValues = true }

    suspend fun requestPin(): Result<PlexPin> = withContext(Dispatchers.IO) {
        runCatching {
            val url = "https://plex.tv/api/v2/pins?strong=true" +
                "&X-Plex-Product=${appName.encodeQuery()}" +
                "&X-Plex-Client-Identifier=${authStore.clientIdentifier}"
            val request = Request.Builder()
                .url(url)
                .post("".toRequestBody("application/x-www-form-urlencoded".toMediaType()))
                .header("Accept", "application/json")
                .build()
            val body = client.newCall(request).execute().use { it.body?.string() }
                ?: error("Empty response from plex.tv")
            val obj = json.parseToJsonElement(body).jsonObject
            PlexPin(
                id = obj["id"]?.jsonPrimitive?.longOrNull ?: error("No PIN id"),
                code = obj["code"]?.jsonPrimitive?.contentOrNull ?: error("No PIN code"),
            )
        }
    }

    // Flat param format — Plex's auth page does not reliably read the nested
    // context[device][…] form. Verified working in both sibling Enve apps.
    fun buildAuthUrl(pin: PlexPin): String =
        "https://app.plex.tv/auth#?" + listOf(
            "clientID=${authStore.clientIdentifier}",
            "code=${pin.code}",
            "product=${appName.encodeQuery()}",
            "device=${(Build.MODEL ?: "Android").encodeQuery()}",
            "platform=Android",
            "model=${(Build.MODEL ?: "Android").encodeQuery()}",
        ).joinToString("&")

    // Returns the auth token, or null while the user hasn't finished in the browser.
    suspend fun pollPin(pin: PlexPin): Result<String?> = withContext(Dispatchers.IO) {
        runCatching {
            val url = "https://plex.tv/api/v2/pins/${pin.id}?code=${pin.code}" +
                "&X-Plex-Client-Identifier=${authStore.clientIdentifier}" +
                "&_=${System.currentTimeMillis()}"
            val request = Request.Builder()
                .url(url)
                .get()
                .header("Accept", "application/json")
                .build()
            val body = client.newCall(request).execute().use { it.body?.string() } ?: return@runCatching null
            json.parseToJsonElement(body).jsonObject["authToken"]?.jsonPrimitive?.contentOrNull
        }
    }

    suspend fun fetchAccount(token: String): PlexAccount? = withContext(Dispatchers.IO) {
        runCatching {
            val request = Request.Builder()
                .url("https://plex.tv/api/v2/user?X-Plex-Client-Identifier=${authStore.clientIdentifier}")
                .get()
                .header("Accept", "application/json")
                .header("X-Plex-Token", token)
                .build()
            val body = client.newCall(request).execute().use { it.body?.string() } ?: return@runCatching null
            val obj = json.parseToJsonElement(body).jsonObject
            PlexAccount(
                id = obj["id"]?.jsonPrimitive?.longOrNull,
                uuid = obj.optString("uuid"),
                title = obj.optString("title") ?: obj.optString("username") ?: return@runCatching null,
                thumb = obj.optString("thumb"),
            )
        }.getOrNull()
    }

    // Discovers every server on the account and resolves each to its best
    // reachable connection (remote HTTPS → local HTTPS → HTTP → relay last).
    suspend fun resolveAllServers(userToken: String): Result<List<PlexResolvedServer>> =
        withContext(Dispatchers.IO) {
            runCatching {
                val url = "https://plex.tv/api/v2/resources?includeHttps=1&includeRelay=1" +
                    "&X-Plex-Product=${appName.encodeQuery()}" +
                    "&X-Plex-Client-Identifier=${authStore.clientIdentifier}"
                val request = Request.Builder()
                    .url(url)
                    .get()
                    .header("Accept", "application/json")
                    .header("X-Plex-Token", userToken)
                    .build()
                val response = client.newCall(request).execute()
                val body = response.use {
                    if (!it.isSuccessful) error("Plex resources failed: ${it.code}")
                    it.body?.string() ?: error("Empty Plex resources response")
                }

                // plex.tv returns one of: bare array (modern), MediaContainer.Device,
                // MediaContainer.devices, or top-level Device/devices.
                val parsed = json.parseToJsonElement(body)
                val devices: JsonArray = when (parsed) {
                    is JsonArray -> parsed
                    is JsonObject -> {
                        val container = parsed["MediaContainer"] as? JsonObject
                        container?.optArray("Device") ?: container?.optArray("devices")
                            ?: parsed.optArray("Device") ?: parsed.optArray("devices")
                            ?: JsonArray(emptyList())
                    }
                    else -> JsonArray(emptyList())
                }

                devices.mapNotNull { it as? JsonObject }
                    .filter { (it.optString("provides") ?: "").lowercase().contains("server") }
                    .mapNotNull { server ->
                        val serverToken = server.optString("accessToken")?.takeUnless { it.isBlank() } ?: userToken
                        val machineId = server.optString("clientIdentifier")
                        val name = server.optString("name")
                        val connections = server.optArray("connections")
                            ?: server.optArray("Connection")
                            ?: server.optArray("Connections")
                            ?: JsonArray(emptyList())
                        val candidates = connections.mapNotNull { el ->
                            val conn = el as? JsonObject ?: return@mapNotNull null
                            val uri = conn.optString("uri") ?: return@mapNotNull null
                            PlexCandidate(
                                url = uri.trimEnd('/'),
                                local = conn.optBoolean("local") ?: false,
                                secure = uri.startsWith("https://", ignoreCase = true),
                                relay = conn.optBoolean("relay") ?: false,
                            )
                        }.sortedWith(
                            compareByDescending<PlexCandidate> { it.secure }
                                .thenBy { it.local }
                                .thenBy { it.relay }
                        )
                        val best = candidates.firstOrNull { isReachable(it.url, serverToken) }
                            ?: candidates.firstOrNull()
                            ?: return@mapNotNull null
                        PlexResolvedServer(
                            url = best.url,
                            accessToken = serverToken,
                            machineIdentifier = machineId,
                            name = name,
                        )
                    }
            }
        }

    suspend fun getHomeUsers(ownerToken: String): Result<List<PlexHomeUser>> = withContext(Dispatchers.IO) {
        runCatching {
            val request = Request.Builder()
                .url("https://plex.tv/api/v2/home/users?X-Plex-Client-Identifier=${authStore.clientIdentifier}")
                .get().header("Accept", "application/json").header("X-Plex-Token", ownerToken).build()
            val body = client.newCall(request).execute().use {
                if (!it.isSuccessful) error("Home users HTTP ${it.code}")
                it.body?.string() ?: error("Empty")
            }
            val root = json.parseToJsonElement(body).jsonObject
            val users = root["users"] as? JsonArray ?: JsonArray(emptyList())
            users.mapNotNull { el ->
                val obj = el as? JsonObject ?: return@mapNotNull null
                val id = obj.optString("id")?.toLongOrNull() ?: return@mapNotNull null
                PlexHomeUser(
                    id = id,
                    uuid = obj.optString("uuid"),
                    title = obj.optString("title") ?: obj.optString("username") ?: "User",
                    admin = obj.optBoolean("admin") ?: false,
                    protected = obj.optBoolean("protected") ?: false,
                    thumb = obj.optString("thumb"),
                )
            }
        }
    }

    suspend fun switchHomeUser(ownerToken: String, userId: Long, pin: String?): Result<String> = withContext(Dispatchers.IO) {
        runCatching {
            val pinSuffix = pin?.takeIf { it.isNotBlank() }?.let { "&pin=$it" } ?: ""
            val request = Request.Builder()
                .url("https://plex.tv/api/home/users/$userId/switch?X-Plex-Client-Identifier=${authStore.clientIdentifier}$pinSuffix")
                .post("".toRequestBody("application/x-www-form-urlencoded".toMediaType()))
                .header("Accept", "application/json").header("X-Plex-Token", ownerToken).build()
            val body = client.newCall(request).execute().use {
                if (!it.isSuccessful) throw PlexSwitchException(it.code)
                it.body?.string() ?: error("Empty")
            }
            switchToken(body) ?: error("No auth token in switch response")
        }
    }

    private fun switchToken(body: String): String? {
        val jsonToken = runCatching {
            val root = json.parseToJsonElement(body).jsonObject
            val user = root["user"] as? JsonObject
            root.optString("authToken")
                ?: root.optString("authenticationToken")
                ?: user?.optString("authToken")
                ?: user?.optString("authenticationToken")
        }.getOrNull()
        if (jsonToken != null) return jsonToken
        return Regex("""(?:authToken|authenticationToken)=["']([^"']+)["']""")
            .find(body)
            ?.groupValues
            ?.get(1)
    }

    suspend fun fetchSharedUsers(token: String): Result<List<PlexSharedUser>> = withContext(Dispatchers.IO) {
        runCatching {
            val request = Request.Builder()
                .url("https://plex.tv/api/users/?X-Plex-Client-Identifier=${authStore.clientIdentifier}")
                .get().header("X-Plex-Token", token).build()
            val xml = client.newCall(request).execute().use {
                if (!it.isSuccessful) error("Shared users HTTP ${it.code}")
                it.body?.string() ?: error("Empty")
            }
            Regex("<User\\b([^>]*)/?>").findAll(xml).mapNotNull { m ->
                val attrs = m.groupValues[1]
                fun attr(name: String) = Regex("$name=\"([^\"]*)\"").find(attrs)?.groupValues?.get(1)
                val id = attr("id") ?: return@mapNotNull null
                PlexSharedUser(
                    id = id,
                    title = attr("title") ?: attr("username") ?: attr("email") ?: "User",
                    email = attr("email"),
                    thumb = attr("thumb"),
                )
            }.toList()
        }
    }

    suspend fun inviteUserByEmail(token: String, machineIdentifier: String, email: String): Result<Unit> =
        withContext(Dispatchers.IO) {
            runCatching {
                val payload = """{"server_id":"$machineIdentifier","shared_server":{"invitedEmail":"$email","libraries":[],"allowSync":true}}"""
                val request = Request.Builder()
                    .url("https://plex.tv/api/servers/$machineIdentifier/shared_servers?X-Plex-Client-Identifier=${authStore.clientIdentifier}")
                    .post(payload.toRequestBody("application/json".toMediaType()))
                    .header("X-Plex-Token", token).build()
                client.newCall(request).execute().use {
                    if (!it.isSuccessful) error("Invite HTTP ${it.code}")
                }
            }
        }

    suspend fun removeSharedUser(token: String, userId: String): Result<Unit> = withContext(Dispatchers.IO) {
        runCatching {
            val request = Request.Builder()
                .url("https://plex.tv/api/v2/sharings/$userId?X-Plex-Client-Identifier=${authStore.clientIdentifier}")
                .delete().header("X-Plex-Token", token).build()
            client.newCall(request).execute().use {
                if (!it.isSuccessful) error("Remove HTTP ${it.code}")
            }
        }
    }

    private fun isReachable(baseUrl: String, token: String): Boolean = runCatching {
        val request = Request.Builder()
            .url("${baseUrl.trimEnd('/')}/identity")
            .get()
            .header("Accept", "application/json")
            .header("X-Plex-Token", token)
            .header("X-Plex-Product", appName)
            .header("X-Plex-Client-Identifier", authStore.clientIdentifier)
            .build()
        client.newBuilder()
            .connectTimeout(4, TimeUnit.SECONDS)
            .readTimeout(4, TimeUnit.SECONDS)
            .build()
            .newCall(request).execute().use { it.isSuccessful }
    }.getOrDefault(false)

    private fun String.encodeQuery(): String = URLEncoder.encode(this, "UTF-8").replace("+", "%20")
}

private data class PlexCandidate(
    val url: String,
    val local: Boolean,
    val secure: Boolean,
    val relay: Boolean,
)

private fun JsonObject.optString(key: String): String? =
    (this[key] as? JsonElement)?.let { runCatching { it.jsonPrimitive.contentOrNull }.getOrNull() }

private fun JsonObject.optBoolean(key: String): Boolean? =
    (this[key] as? JsonElement)?.let { runCatching { it.jsonPrimitive.booleanOrNull }.getOrNull() }

private fun JsonObject.optArray(key: String): JsonArray? = this[key] as? JsonArray
