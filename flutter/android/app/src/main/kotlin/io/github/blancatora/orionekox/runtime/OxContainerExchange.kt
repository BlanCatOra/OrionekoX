package io.github.blancatora.orionekox.runtime

import android.content.Context
import android.os.Build
import android.system.StructStat
import android.net.Uri
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import java.io.File
import java.io.FileInputStream
import java.io.IOException
import java.security.MessageDigest
import android.webkit.MimeTypeMap

/** 手机与 Ubuntu 共用的文件目录；所有选择器条目均为目录中的普通文件。 */
internal class OxContainerExchange(private val context: Context) {
    private fun directory(): File {
        val dir = File(context.filesDir, "ubuntu-exchange")
        if (!dir.isDirectory && !dir.mkdirs() && !dir.isDirectory) throw IOException("无法创建交换目录")
        return dir
    }

    fun binding(): String = "${directory().absolutePath}:$GUEST_PATH"

    fun entries(): List<Map<String, Any>> {
        val files = directory().listFiles() ?: throw IOException("无法读取交换目录")
        return files.mapNotNull { file ->
            val info = runCatching { Os.lstat(file.path) }.getOrNull() ?: return@mapNotNull null
            if (!OsConstants.S_ISREG(info.st_mode)) return@mapNotNull null
            mapOf<String, Any>("name" to file.name, "bytes" to info.st_size, "revision" to revision(info))
        }.sortedBy { it["name"].toString() }
    }

    private fun revision(info: StructStat): String {
        val time = if (Build.VERSION.SDK_INT >= 27) {
            "${info.st_mtim.tv_sec}.${info.st_mtim.tv_nsec}/${info.st_ctim.tv_sec}.${info.st_ctim.tv_nsec}"
        } else "${info.st_mtime}/${info.st_ctime}"
        return "${info.st_dev}/${info.st_ino}/${info.st_size}/$time"
    }

    fun attach(name: String, expected: String): Map<String, Any> {
        require(name.isNotBlank() && name != "." && name != ".." && File(name).name == name)
        val file = File(directory(), name)
        val fd = Os.open(file.path, OsConstants.O_RDONLY or OsConstants.O_NOFOLLOW or OsConstants.O_NONBLOCK, 0)
        try {
            val stat = Os.fstat(fd)
            check(OsConstants.S_ISREG(stat.st_mode) && revision(stat) == expected) { "文件已更改，请重新选择。" }
            val digest = MessageDigest.getInstance("SHA-256")
            val copy = OxPickedAttachment.selection(context, name) { target ->
                FileInputStream(fd).use { input ->
                    OxPickedAttachment.write(input, target, digest)
                    check(target.length() == stat.st_size && revision(Os.fstat(fd)) == expected &&
                        revision(Os.lstat(file.path)) == expected) { "文件已更改，请重新选择。" }
                }
            }
            return mapOf("name" to name, "path" to copy.path, "id" to copy.parentFile!!.name,
                "bytes" to stat.st_size, "sha256" to digest.digest().joinToString("") { "%02x".format(it) },
                "mime" to (MimeTypeMap.getSingleton().getMimeTypeFromExtension(file.extension.lowercase()) ?: ""))
        } finally {
            if (fd.valid()) Os.close(fd)
        }
    }

    fun receive(uri: Uri, displayName: String?): Map<String, Any> {
        val resolver = context.contentResolver
        val name = cleanName(displayName ?: "文件")
        val staging = File(context.filesDir, "ubuntu-transfer-staging")
        synchronized(importLock) {
            if (!staging.isDirectory && !staging.mkdirs() && !staging.isDirectory) throw IOException("无法暂存传入文件")
            staging.listFiles()?.filter { it.name.endsWith(".partial") }?.forEach { it.delete() }
            val temp = File.createTempFile("incoming-", ".partial", staging)
            try {
                val size = (resolver.openInputStream(uri) ?: throw IOException("无法读取所选文件")).use { input ->
                    temp.outputStream().use { output -> input.copyTo(output, BUFFER) }
                }
                val folder = directory()
                val dot = name.lastIndexOf('.').takeIf { it > 0 } ?: name.length
                var chosen = name
                var suffix = 2
                while (true) {
                    try {
                        Os.link(temp.path, File(folder, chosen).path)
                        return mapOf("name" to chosen, "bytes" to size)
                    } catch (error: ErrnoException) {
                        if (error.errno != OsConstants.EEXIST) throw error
                        chosen = "${name.substring(0, dot)} (${suffix++})${name.substring(dot)}"
                    }
                }
            } finally {
                temp.delete()
            }
        }
    }

    fun send(name: String, target: Uri): Map<String, Any> {
        require(name.isNotEmpty() && name != "." && name != ".." && File(name).name == name)
        val file = File(directory(), name)
        val fd = Os.open(file.path, OsConstants.O_RDONLY or OsConstants.O_NONBLOCK or OsConstants.O_NOFOLLOW, 0)
        try {
            val info = Os.fstat(fd)
            require(OsConstants.S_ISREG(info.st_mode)) { "请选择普通文件" }
            val size = FileInputStream(fd).use { input ->
                val stream = context.contentResolver.openOutputStream(target, "wt") ?: throw IOException("无法打开保存位置")
                stream.use { output -> input.copyTo(output, BUFFER) }
            }
            if (size != info.st_size) throw IOException("文件在传输中发生变化，请重试")
            return mapOf("name" to name, "bytes" to size)
        } finally {
            if (fd.valid()) Os.close(fd)
        }
    }

    companion object {
        const val GUEST_PATH = "/mnt/ox"
        private const val BUFFER = 64 * 1024
        private val importLock = Any()

        private fun cleanName(raw: String): String {
            val leaf = raw.substringAfterLast('/').substringAfterLast('\\').trim()
            val clean = buildString {
                var bytes = 0
                var offset = 0
                while (offset < leaf.length) {
                    val code = Character.codePointAt(leaf, offset)
                    offset += Character.charCount(code)
                    val character = String(Character.toChars(code))
                    val safe = if (Character.isISOControl(code)) "_" else character
                    bytes += safe.toByteArray(Charsets.UTF_8).size
                    if (bytes > 220) break
                    append(safe)
                }
            }
            return clean.takeUnless { it.isEmpty() || it == "." || it == ".." } ?: "文件"
        }
    }
}
