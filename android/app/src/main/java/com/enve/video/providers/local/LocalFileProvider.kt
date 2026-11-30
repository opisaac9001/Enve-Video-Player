package com.enve.video.providers.local

import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract
import com.enve.video.core.model.ServerConnection
import com.enve.video.core.providers.FileBrowserProvider
import com.enve.video.core.providers.FileNode
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext

class LocalFileProvider(
    private val context: Context,
    private val connection: ServerConnection,
) : FileBrowserProvider {

    override val connectionId: String = connection.id

    override suspend fun listRoot(): List<FileNode> {
        val tree = Uri.parse(connection.url)
        return listChildren(tree, DocumentsContract.getTreeDocumentId(tree))
    }

    override suspend fun listFolder(node: FileNode): List<FileNode> {
        val folder = Uri.parse(node.ref)
        return listChildren(folder, DocumentsContract.getDocumentId(folder))
    }

    override suspend fun resolvePlayable(node: FileNode): String = node.ref

    private suspend fun listChildren(tree: Uri, documentId: String): List<FileNode> = withContext(Dispatchers.IO) {
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, documentId)
        val columns = arrayOf(
            DocumentsContract.Document.COLUMN_DOCUMENT_ID,
            DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_MIME_TYPE,
        )
        val nodes = mutableListOf<FileNode>()
        context.contentResolver.query(children, columns, null, null, null)?.use { cursor ->
            while (cursor.moveToNext()) {
                val name = cursor.getString(1) ?: continue
                val isFolder = cursor.getString(2) == DocumentsContract.Document.MIME_TYPE_DIR
                if (!isFolder && name.substringAfterLast('.', "").lowercase() !in VIDEO_EXTENSIONS) continue
                val uri = DocumentsContract.buildDocumentUriUsingTree(tree, cursor.getString(0)).toString()
                nodes += FileNode(id = uri, name = name, isFolder = isFolder, ref = uri)
            }
        }
        nodes.sortedWith(compareByDescending<FileNode> { it.isFolder }.thenBy { it.name.lowercase() })
    }

    private companion object {
        val VIDEO_EXTENSIONS = setOf("mp4", "mkv", "m4v", "mov", "avi", "webm", "ts", "m2ts", "flv", "wmv")
    }
}
