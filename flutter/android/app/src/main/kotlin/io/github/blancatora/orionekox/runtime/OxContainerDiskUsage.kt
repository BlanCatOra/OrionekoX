package io.github.blancatora.orionekox.runtime

import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import java.io.File
import java.io.IOException
import java.util.Locale

internal object OxContainerDiskUsage {
    data class Entry(val device: Long, val inode: Long, val links: Long, val blocks: Long, val directory: Boolean)

    data class Usage(val bytes: Long, val complete: Boolean) {
        fun label(): String {
            if (!complete && bytes == 0L) return "无法读取"
            val size = when {
                bytes == 0L -> "0 B"
                bytes < 1024L * 1024 -> String.format(Locale.ROOT, "%.1f KiB", bytes / 1024.0)
                else -> String.format(Locale.ROOT, "%.1f MiB", bytes / (1024.0 * 1024))
            }
            return if (complete) size else "至少 $size"
        }
    }

    private fun lstat(path: File): Entry? {
        return try {
            val s = Os.lstat(path.path)
            Entry(s.st_dev, s.st_ino, s.st_nlink, s.st_blocks, OsConstants.S_ISDIR(s.st_mode))
        } catch (error: ErrnoException) {
            if (error.errno == OsConstants.ENOENT || error.errno == OsConstants.ENOTDIR) null
            else throw IOException(error)
        }
    }

    /** 用 lstat 累计根所在文件系统已分配的 512 字节块，同一 inode 计一次。 */
    fun measure(root: File, inspect: (File) -> Entry? = ::lstat): Usage {
        val pending = ArrayDeque<File>()
        val linked = hashSetOf<Pair<Long, Long>>()
        pending.addLast(root)
        var device: Long? = null
        var blocks = 0L
        var complete = true
        while (pending.isNotEmpty()) {
            if (Thread.currentThread().isInterrupted) throw InterruptedException()
            val path = pending.removeLast()
            val entry = try {
                inspect(path)
            } catch (_: IOException) {
                complete = false
                null
            } ?: continue
            if (device == null) device = entry.device
            if (entry.device != device) continue
            if (entry.links > 1 && !linked.add(entry.device to entry.inode)) continue
            blocks += entry.blocks
            if (entry.directory) {
                val children = path.listFiles()
                if (children == null) complete = false else pending.addAll(children)
            }
        }
        return Usage(blocks * 512, complete)
    }
}
