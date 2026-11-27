package io.github.blancatora.orionekox.runtime

import android.app.Activity
import android.net.Uri
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.nio.ByteBuffer

internal object OxJavaMemoryFiles {
    private const val fileLimit = 16L * 1024 * 1024
    private const val totalLimit = 64L * 1024 * 1024
    private val names = setOf("memory.md", "core.md")
    private var cleaned = false
    private data class Node(val id: String, val name: String, val directory: Boolean)

    @Synchronized
    private fun cache(activity: Activity): File {
        val dir = File(activity.cacheDir, "java-memory-import")
        if (!dir.isDirectory && !dir.mkdirs()) throw IllegalStateException("无法暂存所选 ZIP")
        if (!cleaned) {
            dir.listFiles()?.forEach { it.delete() }
            cleaned = true
        }
        return dir
    }

    fun copyBackup(activity: Activity, uri: Uri, limit: Long? = null): String {
        val file = File.createTempFile("backup-", ".zip", cache(activity))
        try {
            activity.contentResolver.openInputStream(uri)?.use { input ->
                file.outputStream().use { output ->
                    if (limit == null) input.copyTo(output) else copyBounded(input, output, limit, "模型 ZIP 超过读取上限")
                }
            } ?: throw IllegalArgumentException("无法打开所选 ZIP")
            return file.absolutePath
        } catch (error: Exception) {
            file.delete()
            throw error
        }
    }

    fun readDirectory(activity: Activity, tree: Uri): List<Map<String, String>> {
        val resolver = activity.contentResolver
        val projection = arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE)
        fun list(uri: Uri): List<Node> {
            val nodes = mutableListOf<Node>()
            resolver.query(uri, projection, null, null, null)?.use { cursor ->
                while (cursor.moveToNext()) {
                    nodes.add(Node(cursor.getString(0), cursor.getString(1), cursor.getString(2) == Document.MIME_TYPE_DIR))
                }
            } ?: throw IllegalArgumentException("所选目录无法读取")
            return nodes
        }
        fun children(node: Node) = list(DocumentsContract.buildChildDocumentsUriUsingTree(tree, node.id))
        val rootId = DocumentsContract.getTreeDocumentId(tree)
        var root = list(DocumentsContract.buildDocumentUriUsingTree(tree, rootId)).single()
        var nodes = children(root)
        fun isMemoryFile(node: Node) = !node.directory && node.name in names
        if (nodes.none(::isMemoryFile)) {
            val nested = nodes.firstOrNull { it.name == "oxagents" && it.directory }
                ?: nodes.firstOrNull { it.name == "files" && it.directory }?.let { files ->
                    children(files).firstOrNull { it.name == "oxagents" && it.directory }
                }
            if (nested != null) {
                root = nested
                nodes = children(root)
            }
        }
        val docs = mutableListOf<Map<String, String>>()
        var total = 0L
        fun accept(agent: Node, members: List<Node>) {
            for (doc in members.filter(::isMemoryFile)) {
                val uri = DocumentsContract.buildDocumentUriUsingTree(tree, doc.id)
                val output = ByteArrayOutputStream()
                val count = resolver.openInputStream(uri)?.use { input ->
                    copyBounded(input, output, minOf(fileLimit, totalLimit - total))
                } ?: throw IllegalArgumentException("无法读取 ${doc.name}")
                total += count
                val text = Charsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(output.toByteArray())).toString()
                docs.add(mapOf("agent" to agent.name, "file" to doc.name, "text" to text))
            }
        }
        if (nodes.any(::isMemoryFile)) {
            accept(root, nodes)
        } else {
            for (agent in nodes.filter { it.directory }) accept(agent, children(agent))
        }
        return docs
    }

    private fun copyBounded(
        input: InputStream,
        output: OutputStream,
        limit: Long,
        limitMessage: String = "旧版记忆文件超过读取上限（单个 16 MB，合计 64 MB）",
    ): Long {
        val buffer = ByteArray(8192)
        var size = 0L
        while (true) {
            val bytes = input.read(buffer)
            if (bytes < 0) return size
            size += bytes
            require(size <= limit) { limitMessage }
            output.write(buffer, 0, bytes)
        }
    }
}
