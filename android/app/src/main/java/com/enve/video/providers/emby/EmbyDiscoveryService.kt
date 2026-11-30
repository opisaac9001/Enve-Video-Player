package com.enve.video.providers.emby

import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.json.Json
import kotlinx.serialization.json.contentOrNull
import kotlinx.serialization.json.jsonObject
import kotlinx.serialization.json.jsonPrimitive

data class EmbyDiscoveredServer(
    val name: String,
    val address: String,
    val id: String?,
)

class EmbyDiscoveryService {
    private val json = Json { ignoreUnknownKeys = true }

    suspend fun discover(timeoutMillis: Int = 1800): List<EmbyDiscoveredServer> = withContext(Dispatchers.IO) {
        val message = "who is EmbyServer?".toByteArray(Charsets.UTF_8)
        val found = linkedMapOf<String, EmbyDiscoveredServer>()
        DatagramSocket(null).use { socket ->
            socket.reuseAddress = true
            socket.broadcast = true
            socket.soTimeout = timeoutMillis
            socket.bind(InetSocketAddress(0))
            val packet = DatagramPacket(message, message.size, InetAddress.getByName("255.255.255.255"), 7359)
            socket.send(packet)

            val deadline = System.currentTimeMillis() + timeoutMillis
            val buffer = ByteArray(4096)
            while (System.currentTimeMillis() < deadline) {
                val receive = DatagramPacket(buffer, buffer.size)
                val server = runCatching {
                    socket.receive(receive)
                    decode(String(receive.data, 0, receive.length))
                }.getOrNull()
                if (server != null) found[server.address] = server
            }
        }
        found.values.toList()
    }

    private fun decode(raw: String): EmbyDiscoveredServer? {
        val obj = json.parseToJsonElement(raw).jsonObject
        val address = obj["Address"]?.jsonPrimitive?.contentOrNull ?: return null
        return EmbyDiscoveredServer(
            name = obj["Name"]?.jsonPrimitive?.contentOrNull ?: "Emby Server",
            address = address.trimEnd('/'),
            id = obj["Id"]?.jsonPrimitive?.contentOrNull,
        )
    }
}
