package com.enve.video.providers.premiumize

import com.enve.video.core.model.ServerConnection
import com.enve.video.core.network.InsecureHttp
import com.enve.video.core.providers.FileBrowserProvider
import com.enve.video.core.providers.FileNode
import com.enve.video.core.security.CredentialVault
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.serialization.Serializable
import kotlinx.serialization.json.Json
import okhttp3.HttpUrl.Companion.toHttpUrl
import okhttp3.Request

// Premiumize folder entries include playable CDN links; no unrestrict request is needed.
class PremiumizeFileProvider(
    private val connection: ServerConnection,
    private val vault: CredentialVault,
) : FileBrowserProvider {

    override val connectionId: String = connection.id

    private val base = "https://www.premiumize.me/api"
    private val json = Json { ignoreUnknownKeys = true }

    @Serializable private data class PMFolderResponse(val status: String, val content: List<PMFile>? = null)
    @Serializable private data class PMFile(
        val id: String? = null,
        val name: String = "",
        val link: String? = null,
        val type: String? = null,
        val size: Long? = null,
    )

    private fun token(): String? = vault.token(connection.id)

    override suspend fun listRoot(): List<FileNode> = nodes(null)

    override suspend fun listFolder(node: FileNode): List<FileNode> = nodes(node.id)

    // For files, the ref is already the direct CDN URL.
    override suspend fun resolvePlayable(node: FileNode): String = node.ref

    private suspend fun nodes(folderId: String?): List<FileNode> = withContext(Dispatchers.IO) {
        val token = token() ?: error("Premiumize API key is missing")
        val urlB = "$base/folder/list".toHttpUrl().newBuilder()
        if (!folderId.isNullOrEmpty()) urlB.addQueryParameter("id", folderId)
        val req = Request.Builder().url(urlB.build())
            .header("Authorization", "Bearer $token").build()
        InsecureHttp.client.newCall(req).execute().use { resp ->
            if (!resp.isSuccessful) error("Premiumize HTTP ${resp.code}")
            val bodyStr = resp.body?.string() ?: error("Empty Premiumize response")
            val parsed = json.decodeFromString<PMFolderResponse>(bodyStr)
            if (parsed.status != "success") error("Premiumize rejected the API key or folder request")
            (parsed.content ?: emptyList()).mapNotNull { f ->
                val isFolder = (f.type?.lowercase()?.contains("folder") == true) || f.link.isNullOrEmpty()
                val ref = if (isFolder) (f.id ?: "") else (f.link ?: "")
                if (ref.isEmpty()) return@mapNotNull null
                if (!isFolder && !isVideo(f.name)) return@mapNotNull null
                FileNode(
                    id = ref,
                    name = f.name.ifBlank { "Item" },
                    isFolder = isFolder,
                    ref = ref,
                    stableProviderId = f.id?.takeIf { !isFolder && it.isNotBlank() },
                )
            }.sortedWith(compareByDescending<FileNode> { it.isFolder }.thenBy { it.name.lowercase() })
        }
    }

    private fun isVideo(name: String): Boolean {
        val ext = name.substringAfterLast('.', "").lowercase()
        return ext in setOf("mp4", "mkv", "m4v", "mov", "avi", "webm", "ts", "m2ts", "flv", "wmv")
    }
}
