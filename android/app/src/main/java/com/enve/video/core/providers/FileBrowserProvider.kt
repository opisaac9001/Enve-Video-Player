package com.enve.video.core.providers

data class FileNode(
    val id: String,
    val name: String,
    val isFolder: Boolean,
    // Opaque folder path for listing children, or a playable URL/URI for files.
    val ref: String,
    val stableProviderId: String? = null,
)

data class FileDownloadRequest(
    val url: String,
    val headers: Map<String, String> = emptyMap(),
)

interface FileBrowserProvider {
    val connectionId: String
    suspend fun listRoot(): List<FileNode>
    suspend fun listFolder(node: FileNode): List<FileNode>
    // Resolves a file node to a playable URL. Often just the node's ref.
    suspend fun resolvePlayable(node: FileNode): String?

    suspend fun resolveDownload(node: FileNode): FileDownloadRequest? =
        resolvePlayable(node)?.let { FileDownloadRequest(url = it) }
}
