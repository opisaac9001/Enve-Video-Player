package com.enve.video.providers.webdav

import android.util.Xml
import org.xmlpull.v1.XmlPullParser
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.network.InsecureHttp
import com.enve.video.core.providers.FileBrowserProvider
import com.enve.video.core.providers.FileDownloadRequest
import com.enve.video.core.providers.FileNode
import com.enve.video.core.security.CredentialVault
import okhttp3.Credentials
import okhttp3.MediaType.Companion.toMediaType
import okhttp3.Request
import okhttp3.RequestBody.Companion.toRequestBody
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

class WebDavFileProvider(
    private val connection: ServerConnection,
    private val vault: CredentialVault,
) : FileBrowserProvider {

    override val connectionId: String = connection.id

    private val base = connection.url.trimEnd('/')

    private fun authHeader(): String? {
        val user = connection.username ?: return null
        val pass = vault.token(connection.id) ?: return null
        return Credentials.basic(user, pass)
    }

    override suspend fun listRoot(): List<FileNode> = propfind(base)

    override suspend fun listFolder(node: FileNode): List<FileNode> = propfind(node.ref)

    override suspend fun resolvePlayable(node: FileNode): String {
        // The file-player route carries encoded credentials and rebuilds its Basic auth header.
        val user = connection.username
        val pass = vault.token(connection.id)
        if (user != null && pass != null) {
            val scheme = node.ref.substringBefore("://")
            val rest = node.ref.substringAfter("://")
            val u = java.net.URLEncoder.encode(user, "UTF-8").replace("+", "%20")
            val p = java.net.URLEncoder.encode(pass, "UTF-8").replace("+", "%20")
            return "$scheme://$u:$p@$rest"
        }
        return node.ref
    }

    override suspend fun resolveDownload(node: FileNode): FileDownloadRequest = FileDownloadRequest(
        url = node.ref,
        headers = authHeader()?.let { mapOf("Authorization" to it) } ?: emptyMap(),
    )

    private suspend fun propfind(url: String): List<FileNode> = withContext(Dispatchers.IO) {
        val body = """<?xml version="1.0"?><d:propfind xmlns:d="DAV:"><d:prop><d:displayname/><d:resourcetype/></d:prop></d:propfind>"""
        val builder = Request.Builder()
            .url(url)
            .method("PROPFIND", body.toRequestBody("application/xml".toMediaType()))
            .header("Depth", "1")
        authHeader()?.let { builder.header("Authorization", it) }
        InsecureHttp.client.newCall(builder.build()).execute().use { resp ->
            if (!resp.isSuccessful) error("WebDAV HTTP ${resp.code}")
            val xml = resp.body?.string() ?: error("Empty WebDAV response")
            parse(xml, url)
        }
    }

    private fun parse(xml: String, requestUrl: String): List<FileNode> {
        val parser = Xml.newPullParser().apply {
            setFeature(XmlPullParser.FEATURE_PROCESS_NAMESPACES, true)
            setInput(xml.reader())
        }
        if (parser.nextTag() != XmlPullParser.START_TAG || parser.name != "multistatus") {
            error("Server didn't return a WebDAV directory")
        }
        val nodes = mutableListOf<FileNode>()
        var href: String? = null
        var displayName: String? = null
        var isFolder = false
        var inResponse = false
        while (parser.next() != XmlPullParser.END_DOCUMENT) {
            when (parser.eventType) {
                XmlPullParser.START_TAG -> when (parser.name) {
                    "response" -> { inResponse = true; href = null; displayName = null; isFolder = false }
                    "href" -> if (inResponse) href = parser.nextText().trim()
                    "displayname" -> if (inResponse) displayName = parser.nextText()
                    "collection" -> if (inResponse) isFolder = true
                }
                XmlPullParser.END_TAG -> if (parser.name == "response") {
                    inResponse = false
                    val path = href ?: continue
                    val absolute = java.net.URI(requestUrl.trimEnd('/') + "/").resolve(path).toString()
                    if (absolute.trimEnd('/') == requestUrl.trimEnd('/')) continue
                    val name = displayName?.takeIf { it.isNotBlank() }
                        ?: android.net.Uri.decode(java.net.URI(absolute).rawPath.trimEnd('/').substringAfterLast('/'))
                    if (!isFolder && !isVideo(name)) continue
                    nodes += FileNode(id = absolute, name = name, isFolder = isFolder, ref = absolute)
                }
            }
        }
        return nodes.sortedWith(compareByDescending<FileNode> { it.isFolder }.thenBy { it.name.lowercase() })
    }

    private fun isVideo(name: String): Boolean {
        val ext = name.substringAfterLast('.', "").lowercase()
        return ext in setOf("mp4", "mkv", "m4v", "mov", "avi", "webm", "ts", "m2ts", "flv", "wmv")
    }
}
