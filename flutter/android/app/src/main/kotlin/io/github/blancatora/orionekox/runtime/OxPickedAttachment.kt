package io.github.blancatora.orionekox.runtime

import android.content.Context
import android.net.Uri
import android.os.CancellationSignal
import android.provider.OpenableColumns
import java.io.File
import java.io.InputStream
import java.security.MessageDigest
import java.util.UUID

/** 系统选择和应用分享共用的附件副本，按实际读取量限制为 16 MiB。 */
internal object OxPickedAttachment {
    class TooLarge : Exception("所选文件超过 16 MB 上限。")

    fun displayName(context: Context, uri: Uri): String? = try {
        context.contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use {
            val index = it.getColumnIndex(OpenableColumns.DISPLAY_NAME)
            if (index >= 0 && it.moveToFirst()) it.getString(index) else null
        }
    } catch (_: Exception) {
        null
    }

    fun copy(context: Context, uri: Uri, digest: MessageDigest? = null, cancel: CancellationSignal? = null): File {
        val raw = displayName(context, uri) ?: uri.lastPathSegment.orEmpty()
        val name = File(raw).name.takeUnless { it.isBlank() || it == "." || it == ".." } ?: "picked.bin"
        return selection(context, name) { file -> copyInto(context, uri, file, digest, cancel) }
    }

    fun selection(context: Context, name: String, write: (File) -> Unit): File {
        require(name.isNotBlank() && name != "." && name != ".." && File(name).name == name)
        val root = File(context.cacheDir, "picked").apply { mkdirs() }
        val selection = File(root, "selection-${UUID.randomUUID()}")
        check(selection.mkdir()) { "无法暂存所选文件" }
        val file = File(selection, name)
        try {
            write(file)
            return file
        } catch (error: Exception) {
            discard(context, file)
            throw error
        }
    }

    fun copyInto(
        context: Context, uri: Uri, target: File, digest: MessageDigest? = null, cancel: CancellationSignal? = null,
    ) {
        val resolver = context.contentResolver
        val descriptor = cancel?.let { resolver.openAssetFileDescriptor(uri, "r", it) }
        descriptor.use {
            val input = if (cancel == null) resolver.openInputStream(uri) else descriptor?.createInputStream()
            (input ?: error("无法打开所选文件")).use { source ->
                cancel?.setOnCancelListener { runCatching { source.close() } }
                try {
                    write(source, target, digest, cancel)
                } finally {
                    cancel?.setOnCancelListener(null)
                }
            }
        }
    }

    fun write(source: InputStream, target: File, digest: MessageDigest?, cancel: CancellationSignal? = null) {
        target.outputStream().use { output ->
            val buffer = ByteArray(64 * 1024)
            var total = 0L
            while (true) {
                cancel?.throwIfCanceled()
                val count = source.read(buffer)
                if (count < 0) break
                total += count
                if (total > 16L * 1024 * 1024) throw TooLarge()
                output.write(buffer, 0, count)
                digest?.update(buffer, 0, count)
            }
        }
    }

    fun discard(context: Context, file: File) {
        val selection = file.parentFile ?: return
        if (selection.parentFile == File(context.cacheDir, "picked") && selection.name.startsWith("selection-")) {
            file.delete()
            selection.delete()
        }
    }
}
