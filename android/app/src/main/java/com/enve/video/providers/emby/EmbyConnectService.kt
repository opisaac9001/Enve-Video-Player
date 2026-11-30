package com.enve.video.providers.emby

import android.os.Build
import com.enve.video.core.network.InsecureHttp
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonArray
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive
import okhttp3.FormBody
import okhttp3.Request

// Callers offer manual server entry when Emby Connect is unavailable.
class EmbyConnectService {
    private val appHeader = "Enve Video Player/1.0"
    private val json = Json { ignoreUnknownKeys = true }

    data class ConnectAuth(val connectUserId: String, val token: String)
    data class ConnectServer(val systemId: String, val name: String, val accessKey: String, val url: String?, val localAddress: String?)
    data class ExchangeResult(val serverUrl: String, val accessToken: String, val localUserId: String)

    suspend fun authenticate(nameOrEmail: String, password: String): ConnectAuth = withContext(Dispatchers.IO) {
        val body = FormBody.Builder().add("nameOrEmail", nameOrEmail).add("rawpw", password).build()
        val req = Request.Builder()
            .url("https://connect.emby.media/service/user/authenticate")
            .header("X-Application", appHeader)
            .header("Accept", "application/json")
            .post(body).build()
        InsecureHttp.client.newCall(req).execute().use {
            if (!it.isSuccessful) error("Emby Connect sign-in failed (${it.code})")
            val o = json.parseToJsonElement(it.body?.string() ?: error("Empty body")).jsonObject
            val token = o["AccessToken"]?.jsonPrimitive?.content ?: error("No Connect token")
            val uid = o["ConnectUserId"]?.jsonPrimitive?.content
                ?: o["User"]?.jsonObject?.get("Id")?.jsonPrimitive?.content ?: error("No Connect user id")
            ConnectAuth(uid, token)
        }
    }

    suspend fun servers(auth: ConnectAuth): List<ConnectServer> = withContext(Dispatchers.IO) {
        val req = Request.Builder()
            .url("https://connect.emby.media/service/servers?userId=${auth.connectUserId}")
            .header("X-Application", appHeader)
            .header("X-Connect-UserToken", auth.token)
            .header("Accept", "application/json")
            .get().build()
        InsecureHttp.client.newCall(req).execute().use {
            if (!it.isSuccessful) return@withContext emptyList()
            json.parseToJsonElement(it.body?.string() ?: return@withContext emptyList()).jsonArray.mapNotNull { el ->
                val s = el.jsonObject
                val key = s["AccessKey"]?.jsonPrimitive?.contentOrNull ?: return@mapNotNull null
                ConnectServer(
                    systemId = s["SystemId"]?.jsonPrimitive?.contentOrNull ?: key,
                    name = s["Name"]?.jsonPrimitive?.contentOrNull ?: "Emby Server",
                    accessKey = key,
                    url = s["Url"]?.jsonPrimitive?.contentOrNull,
                    localAddress = s["LocalAddress"]?.jsonPrimitive?.contentOrNull,
                )
            }
        }
    }

    // Exchanges the per-server AccessKey for a local session token. Tries the LAN
    // address first, then the remote URL, returning the first that answers.
    suspend fun exchange(server: ConnectServer, connectUserId: String, deviceId: String): ExchangeResult? {
        val candidates = listOfNotNull(server.localAddress, server.url).map { it.trimEnd('/') }.distinct()
        for (base in candidates) {
            runCatching { exchangeAt(base, server.accessKey, connectUserId, deviceId) }.getOrNull()?.let { return it }
        }
        return null
    }

    private suspend fun exchangeAt(base: String, accessKey: String, connectUserId: String, deviceId: String): ExchangeResult =
        withContext(Dispatchers.IO) {
            val auth = "Emby Client=\"Enve Video Player\", Device=\"${Build.MODEL}\", DeviceId=\"$deviceId\", Version=\"1.0\""
            val req = Request.Builder()
                .url("$base/emby/Connect/Exchange?format=json&ConnectUserId=$connectUserId")
                .header("X-Emby-Token", accessKey)
                .header("Authorization", auth)
                .header("X-Emby-Authorization", auth)
                .header("Accept", "application/json")
                .get().build()
            InsecureHttp.client.newCall(req).execute().use {
                if (!it.isSuccessful) error("Connect exchange failed (${it.code})")
                val o = json.parseToJsonElement(it.body?.string() ?: error("Empty body")).jsonObject
                ExchangeResult(
                    serverUrl = base,
                    accessToken = o["AccessToken"]?.jsonPrimitive?.content ?: error("No access token"),
                    localUserId = o["LocalUserId"]?.jsonPrimitive?.content ?: error("No local user"),
                )
            }
        }
}
