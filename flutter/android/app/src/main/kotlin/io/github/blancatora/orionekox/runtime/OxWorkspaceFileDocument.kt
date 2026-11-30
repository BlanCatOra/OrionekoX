package io.github.blancatora.orionekox.runtime

import android.content.Context
import android.net.Uri
import java.io.File
import java.util.Locale

internal object OxWorkspaceFileDocument {
    const val MAX_BYTES = 128L * 1024 * 1024

    private val originalExtensions = setOf(
        "pdf", "doc", "docx", "ppt", "pptx", "xls", "xlsx", "odt", "odp", "ods",
        "zip", "tar", "tgz", "txz", "tbz", "tbz2", "7z", "rar",
        "png", "jpg", "jpeg", "webp", "gif",
        "mp3", "m4a", "aac", "wav", "flac", "ogg", "oga", "opus",
        "mp4", "m4v", "mov", "mkv", "webm",
    )

    fun supportsOriginal(name: String): Boolean {
        val lower = name.lowercase(Locale.ROOT)
        return lower.substringAfterLast('.', "") in originalExtensions ||
            lower.endsWith(".tar.gz") || lower.endsWith(".tar.xz") || lower.endsWith(".tar.bz2")
    }

    fun read(context: Context, uri: Uri, name: String?): Map<String, Any> {
        require(OxWorkspaceTextDocument.validName(name)) { "所选文件缺少有效的文件名。" }
        val validName = requireNotNull(name)
        if (!supportsOriginal(validName)) {
            return OxWorkspaceTextDocument.read(context.contentResolver, uri, validName)
        }

        val temporary = File.createTempFile("ox-workspace-import-", ".tmp", context.cacheDir)
        try {
            val source = context.contentResolver.openInputStream(uri) ?: error("无法读取所选文件。")
            source.use { input ->
                temporary.outputStream().use { output ->
                    val buffer = ByteArray(64 * 1024)
                    var total = 0L
                    while (true) {
                        val count = input.read(buffer)
                        if (count < 0) break
                        total += count.toLong()
                        require(total <= MAX_BYTES) { "文件超过 128 MiB。" }
                        output.write(buffer, 0, count)
                    }
                    require(total > 0L) { "所选文件为空。" }
                }
            }
            return mapOf("name" to validName, "path" to temporary.absolutePath)
        } catch (error: Exception) {
            temporary.delete()
            throw error
        }
    }
}
