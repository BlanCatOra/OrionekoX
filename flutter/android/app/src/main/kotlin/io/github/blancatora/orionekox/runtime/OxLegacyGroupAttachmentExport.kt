package io.github.blancatora.orionekox.runtime

import android.os.ParcelFileDescriptor
import android.system.Os
import android.system.OsConstants
import java.io.File
import java.io.InputStream

internal class OxLegacyGroupAttachmentExport private constructor(
    val name: String,
    val mime: String?,
    private val groupId: String,
    private val fileName: String,
    private val byteCount: Long,
    private val sha256: String,
) {
    fun snapshot(
        files: File,
        cache: File,
        openSource: (File) -> InputStream = ::openRegularFile,
    ): File {
        val root = files.absoluteFile
        // 解析 Android 数据目录的别名，同时让 files 本身参与符号链接检查。
        val filesRoot = File(requireNotNull(root.parentFile).canonicalFile, root.name)
        val original = File(filesRoot, "oxgroups/$groupId/attachments/$fileName")
        return snapshotVerifiedOriginal(cache, "ox-group-attachment-", byteCount, sha256, openSource) {
            require(original == original.canonicalFile && original.isFile && original.length() == byteCount)
            original
        }
    }

    private fun openRegularFile(file: File): InputStream {
        val flags = OsConstants.O_RDONLY or OsConstants.O_NOFOLLOW or OsConstants.O_NONBLOCK
        val fd = Os.open(file.path, flags, 0)
        try {
            val opened = Os.fstat(fd)
            val named = Os.lstat(file.path)
            require(OsConstants.S_ISREG(opened.st_mode) && opened.st_size == byteCount &&
                opened.st_dev == named.st_dev && opened.st_ino == named.st_ino && file == file.canonicalFile)
            return ParcelFileDescriptor.AutoCloseInputStream(ParcelFileDescriptor.dup(fd))
        } finally {
            Os.close(fd)
        }
    }

    companion object {
        private const val MAX_BYTES = 64L * 1024 * 1024
        private val groupIdPattern = Regex("[1-9][0-9]{0,18}")
        private val digestPattern = Regex("[a-f0-9]{64}")

        private fun validName(value: String): Boolean {
            val trimmed = value.trim()
            return value.length <= 4096 && trimmed != "." && trimmed != ".." &&
                OxWorkspaceTextDocument.validName(value) && value.toByteArray(Charsets.UTF_8).size <= 4096
        }

        fun parse(arguments: Any?): OxLegacyGroupAttachmentExport? {
            val args = arguments as? Map<*, *> ?: return null
            val groupId = args["groupId"] as? String ?: return null
            val fileName = args["fileName"] as? String ?: return null
            val name = args["name"] as? String ?: return null
            val sha256 = args["sha256"] as? String ?: return null
            val bytes = when (val value = args["bytes"]) {
                is Int -> value.toLong()
                is Long -> value
                else -> return null
            }
            if (!groupIdPattern.matches(groupId) || groupId.toLongOrNull() == null ||
                !validName(fileName) || !validName(name) || bytes !in 1L..MAX_BYTES || !digestPattern.matches(sha256)) {
                return null
            }
            return OxLegacyGroupAttachmentExport(name, args["mime"] as? String, groupId, fileName, bytes, sha256)
        }
    }
}
