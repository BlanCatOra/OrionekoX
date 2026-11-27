package io.github.blancatora.orionekox.runtime

import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import java.io.DataInputStream
import java.io.File
import java.io.IOException
import java.io.OutputStream
import java.util.UUID
import java.util.zip.GZIPInputStream

/** 在私有空目录中展开 Ubuntu 的 POSIX tar，保留普通文件、目录和链接。 */
internal object OxUbuntuArchive {
    private const val BLOCK = 512
    private val File.containerParent: File
        get() = parentFile ?: throw IOException("容器路径缺少父目录：$name")
    private val activeStages = mutableSetOf<File>()

    private data class Link(val path: File, val target: File)
    private data class Mode(val path: File, val mode: Int, val mtime: Long)

    fun expectedDigest(arm64: Boolean): String = if (arm64) {
        "075d4abd2817a5023ab0a82f5cb314c5ec0aa64a9c0b40fd3154ca3bfdae979f"
    } else {
        "242cd8898b33ea806ef5f13b1076ed7c76f9f989d18384452f7166692438ff1a"
    }

    fun digest(bytes: ByteArray): String = bytes.joinToString("") { "%02x".format(it) }

    fun hasShell(root: File): Boolean = sequenceOf("usr/bin/dash", "bin/sh")
        .map { File(root, it) }
        .any { it.isFile && it.canExecute() && it.length() > 0 }

    /** 优先恢复尚未完成替换的旧根目录，避免启动或重试把它当作全新安装。 */
    @Synchronized
    fun recover(destination: File) {
        val parent = destination.containerParent
        val pending = File(parent, "${destination.name}.replacing")
        val stage = File(parent.canonicalFile, "${destination.name}.installing")
        if (stage !in activeStages) clearStage(stage)
        val backups = parent.listFiles { file -> file.name.startsWith("${destination.name}.previous-") }
            ?.toMutableList() ?: mutableListOf()

        if (pending.exists() && !hasShell(destination)) {
            if (destination.exists()) {
                val interrupted = File(parent, "${destination.name}.previous-${UUID.randomUUID()}")
                move(destination, interrupted)
                backups.add(interrupted)
            }
            move(pending, destination)
        } else if (pending.exists()) {
            keepInContainer(pending, destination)
        }
        if (!hasShell(destination) && backups.isNotEmpty()) {
            val usable = backups.filter(::hasShell)
            val restore = when {
                usable.size == 1 -> usable.single()
                usable.isEmpty() && backups.size == 1 && !destination.exists() -> backups.single()
                usable.size > 1 || (!destination.exists() && backups.size > 1) ->
                    throw IOException("存在多份旧容器目录，请先选择要恢复的 ubuntu-rootfs.previous-*")
                else -> null
            }
            if (restore != null) {
                if (destination.exists()) {
                    val interrupted = File(parent, "${destination.name}.previous-${UUID.randomUUID()}")
                    move(destination, interrupted)
                    backups.add(interrupted)
                }
                move(restore, destination)
                backups.remove(restore)
            }
        }
        if (hasShell(destination)) backups.forEach { keepInContainer(it, destination) }
    }

    private fun keepInContainer(previous: File, destination: File) {
        if (previous.isDirectory && previous.list()?.isEmpty() == true && previous.delete()) return
        var recovered = File(destination, "orionekox-recovery")
        if (destination.list()?.contains(recovered.name) == true) {
            recovered = File(destination, "orionekox-recovery-${UUID.randomUUID()}")
        }
        move(previous, recovered)
    }

    private fun move(source: File, target: File) {
        if (!source.renameTo(target)) throw IOException("无法将 ${source.name} 移至 ${target.name}")
    }

    @Synchronized
    private fun publish(stage: File, destination: File) {
        recover(destination)
        if (hasShell(destination)) return
        val pending = File(destination.containerParent, "${destination.name}.replacing")
        if (destination.exists()) move(destination, pending)
        try {
            move(stage, destination)
        } finally {
            recover(destination)
        }
    }

    fun install(archive: File, destination: File, prepare: (File) -> Unit) {
        val parent = destination.containerParent.canonicalFile
        val stage = File(parent, "${destination.name}.installing")
        synchronized(this) {
            recover(destination)
            if (hasShell(destination)) return
            if (stage in activeStages || !stage.mkdir()) throw IOException("无法创建容器解包目录")
            activeStages.add(stage)
        }
        try {
            unpack(archive, stage)
            prepare(stage)
            publish(stage, destination)
        } finally {
            synchronized(this) {
                activeStages.remove(stage)
                clearStage(stage)
            }
        }
    }

    private fun clearStage(path: File) {
        // unlink 先行，可直接移除指向目录的链接。
        if (path.delete() || !path.exists()) return
        if (!path.isDirectory || path.canonicalFile != File(path.containerParent.canonicalFile, path.name)) {
            throw IOException("无法清理解包文件 ${path.name}")
        }
        path.setReadable(true, true)
        path.setWritable(true, true)
        path.setExecutable(true, true)
        val children = path.listFiles() ?: throw IOException("无法读取解包目录 ${path.name}")
        children.forEach(::clearStage)
        if (!path.delete()) throw IOException("无法清理解包目录 ${path.name}")
    }

    private fun unpack(archive: File, root: File) {
        val files = HashMap<File, File>()
        val hardLinks = mutableListOf<Link>()
        val symbolicLinks = mutableListOf<Link>()
        val directories = mutableListOf<Mode>()
        val buffer = ByteArray(64 * 1024)
        val header = ByteArray(BLOCK)
        val global = mutableMapOf<String, String>()
        val next = mutableMapOf<String, String>()
        archive.inputStream().buffered().use { raw ->
            val tar = DataInputStream(GZIPInputStream(raw, buffer.size).buffered())
            tar.use {
                while (true) {
                    tar.readFully(header)
                    if (header.all { it == 0.toByte() }) {
                        tar.readFully(header)
                        require(header.all { it == 0.toByte() }) { "tar 结束标记不完整" }
                        while (true) {
                            val n = tar.read(buffer)
                            if (n < 0) break
                            require((0 until n).all { buffer[it] == 0.toByte() }) { "tar 结尾含有额外数据" }
                        }
                        break
                    }
                    val checksum = header.indices.sumOf { i -> if (i in 148..155) 32 else header[i].toInt() and 255 }
                    require(checksum.toLong() == octal(header, 148, 8)) { "tar 头校验失败" }
                    val type = header[156].toInt().toChar()
                    val size = octal(header, 124, 12)
                    if (type in "xgLK") {
                        require(size in 0..(1024 * 1024L)) { "tar 扩展头过大" }
                        val data = ByteArray(size.toInt())
                        tar.readFully(data)
                        when (type) {
                            'L' -> next["path"] = field(data, 0, data.size)
                            'K' -> next["linkpath"] = field(data, 0, data.size)
                            else -> parsePax(data, if (type == 'g') global else next)
                        }
                        skipPadding(tar, size, buffer)
                        continue
                    }
                    val attrs = global + next
                    next.clear()
                    val prefix = if (field(header, 257, 6) == "ustar") field(header, 345, 155) else ""
                    val name = attrs["path"] ?: listOf(prefix, field(header, 0, 100))
                        .filter { it.isNotEmpty() }.joinToString("/")
                    val path = member(root, name)
                    val length = attrs["size"]?.toLong() ?: size
                    require(length >= 0) { "tar 文件长度无效" }
                    val mode = Mode(path, octal(header, 100, 8).toInt() and 1023,
                        attrs["mtime"]?.substringBefore('.')?.toLong() ?: octal(header, 136, 12))
                    if (path != root && !path.containerParent.isDirectory && !path.containerParent.mkdirs()) {
                        throw IOException("无法创建容器目录 ${path.containerParent.name}")
                    }
                    when (type) {
                        '0', '\u0000', '7' -> {
                            require(path != root && path.createNewFile()) { "tar 文件重复或与目录冲突：$name" }
                            path.outputStream().use { copyEntry(tar, it, length, buffer) }
                            applyMode(mode)
                            files[path] = path
                        }
                        '5' -> {
                            require(length == 0L && (path.isDirectory || path.mkdir())) { "tar 目录无效：$name" }
                            directories.add(mode)
                        }
                        '1', '2' -> {
                            require(length == 0L && path != root) { "tar 链接无效：$name" }
                            val target = attrs["linkpath"] ?: field(header, 157, 100)
                            if (type == '1') hardLinks.add(Link(path, member(root, target)))
                            else symbolicLinks.add(Link(path, symbolicTarget(root, path, target)))
                        }
                        else -> throw IOException("不支持的 tar 条目类型 $type：$name")
                    }
                    skipPadding(tar, length, buffer)
                }
            }
        }
        // 所有普通文件写完才创建链接，归档中的链接不能成为写入路径的父目录。
        for ((path, target) in hardLinks) {
            val source = requireNotNull(files[target]) { "tar 硬链接没有对应的普通文件：${target.name}" }
            if (!tryHardLink(source, path)) {
                Os.symlink(source.relativeTo(path.containerParent).path, path.path)
            }
            files[path] = source
        }
        for ((path, target) in symbolicLinks) {
            Os.symlink(target.relativeTo(path.containerParent).path.ifEmpty { "." }, path.path)
        }
        directories.asReversed().forEach(::applyMode)
    }

    fun needsLinkEmulation(root: File): Boolean {
        val probe = File(root, ".ox-links-${UUID.randomUUID()}")
        if (!probe.mkdir()) return false
        val original = File(probe, "original")
        val alias = File(probe, "alias")
        return try {
            original.createNewFile() && !tryHardLink(original, alias)
        } catch (_: IOException) {
            false
        } catch (_: ErrnoException) {
            false
        } finally {
            alias.delete()
            original.delete()
            probe.delete()
        }
    }

    private fun tryHardLink(source: File, alias: File): Boolean {
        return try {
            Os.link(source.path, alias.path)
            true
        } catch (error: ErrnoException) {
            when (error.errno) {
                OsConstants.EACCES, OsConstants.EPERM, OsConstants.EOPNOTSUPP, OsConstants.EXDEV -> false
                else -> throw error
            }
        }
    }

    private fun applyMode(entry: Mode) {
        Os.chmod(entry.path.path, entry.mode)
        entry.path.setLastModified(entry.mtime * 1000)
    }

    private fun member(root: File, name: String): File {
        require(name.isNotEmpty() && !name.startsWith('/') && '\u0000' !in name && ".." !in name.split('/')) {
            "tar 成员路径无效：$name"
        }
        return root.resolve(name).normalize()
    }

    private fun symbolicTarget(root: File, path: File, name: String): File {
        require(name.isNotEmpty() && '\u0000' !in name) { "tar 符号链接目标为空或无效" }
        val target = if (name.startsWith('/')) root.resolve(name.trimStart('/')) else path.containerParent.resolve(name)
        return target.normalize().also { require(it.startsWith(root)) { "tar 符号链接超出容器目录：$name" } }
    }

    private fun copyEntry(input: DataInputStream, output: OutputStream, size: Long, buffer: ByteArray) {
        var left = size
        while (left > 0) {
            val n = minOf(buffer.size.toLong(), left).toInt()
            input.readFully(buffer, 0, n)
            output.write(buffer, 0, n)
            left -= n
        }
    }

    private fun skipPadding(input: DataInputStream, size: Long, buffer: ByteArray) {
        input.readFully(buffer, 0, ((BLOCK - size % BLOCK) % BLOCK).toInt())
    }

    private fun field(bytes: ByteArray, start: Int, length: Int): String {
        var end = start
        while (end < start + length && bytes[end] != 0.toByte()) end++
        return String(bytes, start, end - start, Charsets.UTF_8)
    }

    private fun octal(bytes: ByteArray, start: Int, length: Int): Long =
        field(bytes, start, length).trim().ifEmpty { "0" }.toLong(8)

    private fun parsePax(data: ByteArray, attrs: MutableMap<String, String>) {
        var i = 0
        while (i < data.size) {
            var space = i
            while (space < data.size && data[space] in 48..57) space++
            require(space > i && space < data.size && data[space] == 32.toByte()) { "tar PAX 长度无效" }
            val length = String(data, i, space - i, Charsets.US_ASCII).toInt()
            require(length in (space - i + 3)..(data.size - i) && data[i + length - 1] == 10.toByte()) { "tar PAX 记录无效" }
            val record = String(data, space + 1, i + length - space - 2, Charsets.UTF_8)
            val key = record.substringBefore('=')
            require('=' in record && !key.startsWith("GNU.sparse")) { "不支持的 tar PAX 键：$key" }
            if (key in setOf("path", "linkpath", "size", "mtime")) attrs[key] = record.substringAfter('=')
            i += length
        }
    }
}
