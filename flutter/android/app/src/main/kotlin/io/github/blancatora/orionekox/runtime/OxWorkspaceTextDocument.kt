package io.github.blancatora.orionekox.runtime

import android.content.ContentResolver
import android.net.Uri
import android.webkit.MimeTypeMap
import java.io.ByteArrayOutputStream

internal object OxWorkspaceTextDocument {
    const val MAX_BYTES = 16 * 1024 * 1024

    fun validName(name: String?): Boolean = !name.isNullOrBlank() && name != "." && name != ".." &&
        name.none { it == '/' || it == '\\' || it.code < 32 || it.code == 127 }

    fun mimeType(name: String): String {
        val extension = name.substringAfterLast('.', "").lowercase()
        return MimeTypeMap.getSingleton().getMimeTypeFromExtension(extension) ?: "application/octet-stream"
    }

    fun read(resolver: ContentResolver, uri: Uri, name: String?): Map<String, Any> {
        require(validName(name)) { "所选文件缺少有效的文件名" }
        val source = resolver.openInputStream(uri) ?: throw IllegalStateException("无法打开所选文件")
        val bytes = source.use { input ->
            val output = ByteArrayOutputStream()
            val buffer = ByteArray(64 * 1024)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                require(output.size() + count <= MAX_BYTES) { "文本文件超过 16 MiB" }
                output.write(buffer, 0, count)
            }
            output.toByteArray()
        }
        return mapOf("name" to requireNotNull(name), "bytes" to bytes)
    }
}
