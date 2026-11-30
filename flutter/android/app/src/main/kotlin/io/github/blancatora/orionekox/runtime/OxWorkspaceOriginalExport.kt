package io.github.blancatora.orionekox.runtime

import java.io.File
import java.io.InputStream
import java.security.MessageDigest

internal class OxWorkspaceOriginalExport private constructor(
    val name: String,
    private val sourceAgentId: String,
    private val relativePath: String,
    private val byteCount: Long,
    private val modifiedAt: Long?,
    private val sha256: String?,
    private val fromArchive: Boolean,
    private val imported: Boolean,
) {
    private fun source(files: File): File {
        val base = files.canonicalFile
        val original = when {
            imported -> File(File(base, "oxworkspace-documents"), relativePath)
            fromArchive -> File(File(File(base, "oxworkspace-imports"), sourceAgentId), requireNotNull(sha256))
            else -> File(File(File(base, "oxworkspace"), sourceAgentId), relativePath)
        }
        require(original.absoluteFile == original.canonicalFile &&
            original.isFile && original.length() == byteCount &&
            (modifiedAt == null || original.lastModified() == modifiedAt))
        return original
    }

    fun snapshot(files: File, cache: File): File = snapshotVerifiedOriginal(
        cache, "ox-workspace-", byteCount, sha256,
    ) {
        source(files)
    }

    companion object {
        private val digestPattern = Regex("[a-f0-9]{64}")
        private val archiveOwner = Regex("oxagent-[a-f0-9]{64}")

        private fun segment(value: String): Boolean =
            value.isNotBlank() && value != "." && value != ".." &&
                value.none { it < ' ' || it == '\u007f' || it == '/' || it == '\\' }

        private fun integer(value: Any?) = when (value) {
            is Int -> value.toLong()
            is Long -> value
            else -> null
        }

        fun parse(arguments: Any?): OxWorkspaceOriginalExport? {
            val args = arguments as? Map<*, *> ?: return null
            val name = args["name"] as? String ?: return null
            val agent = args["sourceAgentId"] as? String ?: return null
            val path = args["relativePath"] as? String ?: return null
            val size = integer(args["byteCount"]) ?: return null
            val modifiedAt = integer(args["modifiedAt"])
            val sha256 = args["sha256"] as? String
            val archive = args["fromArchive"] as? Boolean
            val imported = args["imported"] as? Boolean
            if (!segment(name) || (!segment(agent) && !(imported == true && agent.isEmpty())) || path.length > 4096 ||
                path.split('/').any { !segment(it) } || size < 0L ||
                (args.containsKey("modifiedAt") && modifiedAt == null) ||
                (args.containsKey("sha256") && (sha256 == null || !digestPattern.matches(sha256))) ||
                (args.containsKey("fromArchive") && archive == null) ||
                (args.containsKey("imported") && imported == null) ||
                (imported == true && (archive == true || sha256 != path || modifiedAt != null ||
                    size !in 1L..OxWorkspaceFileDocument.MAX_BYTES)) ||
                (archive == true && (!archiveOwner.matches(agent) || sha256 == null || size > 8L * 1024 * 1024))) {
                return null
            }
            return OxWorkspaceOriginalExport(name, agent, path, size, modifiedAt, sha256, archive == true, imported == true)
        }
    }
}

internal fun snapshotVerifiedOriginal(
    cache: File,
    prefix: String,
    byteCount: Long,
    sha256: String?,
    openSource: (File) -> InputStream = { it.inputStream() },
    resolveSource: () -> File,
): File {
    val original = resolveSource()
    val lastModified = original.lastModified()
    val temporary = File.createTempFile(prefix, ".tmp", cache)
    var verified = false
    try {
        val digest = sha256?.let { MessageDigest.getInstance("SHA-256") }
        var remaining = byteCount
        openSource(original).use { input ->
            temporary.outputStream().use { output ->
                val buffer = ByteArray(64 * 1024)
                while (true) {
                    val length = input.read(buffer)
                    if (length < 0) break
                    remaining -= length.toLong()
                    require(remaining >= 0)
                    output.write(buffer, 0, length)
                    digest?.update(buffer, 0, length)
                }
            }
        }
        require(remaining == 0L && resolveSource().lastModified() == lastModified)
        if (digest != null) {
            val actual = digest.digest().joinToString("") {
                (it.toInt() and 0xff).toString(16).padStart(2, '0')
            }
            require(actual == sha256)
        }
        verified = true
        return temporary
    } finally {
        if (!verified) temporary.delete()
    }
}
