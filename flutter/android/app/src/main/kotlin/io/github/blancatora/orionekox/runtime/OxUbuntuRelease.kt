package io.github.blancatora.orionekox.runtime

import android.content.ContentResolver
import android.content.Context
import android.net.Uri
import android.os.Build
import java.io.IOException
import java.io.InputStream
import java.io.OutputStream
import java.security.MessageDigest

internal enum class OxUbuntuRelease(val arch: String, val sha256: String) {
    AMD64("amd64", "242cd8898b33ea806ef5f13b1076ed7c76f9f989d18384452f7166692438ff1a"),
    ARM64("arm64", "075d4abd2817a5023ab0a82f5cb314c5ec0aa64a9c0b40fd3154ca3bfdae979f");

    val label: String get() = "Ubuntu Base $VERSION · $arch"
    val filename: String get() = "ubuntu-base-$VERSION-base-$arch.tar.gz"

    companion object {
        const val SERIES = "22.04"
        const val VERSION = "22.04.5"
        private const val MAX_BYTES = 64L * 1024 * 1024

        fun forAbi(abi: String?): OxUbuntuRelease = when (abi) {
            "x86_64" -> AMD64
            "arm64-v8a" -> ARM64
            else -> throw IllegalArgumentException("此设备没有匹配的 Ubuntu Base 归档")
        }

        fun current(): OxUbuntuRelease = forAbi(Build.SUPPORTED_ABIS.firstOrNull())
    }

    fun verifyDocument(context: Context, uri: Uri, output: OutputStream? = null, cancelled: () -> Boolean = { false }) {
        require(uri.scheme == ContentResolver.SCHEME_CONTENT) { "请从系统文件选择器选择 Ubuntu 归档" }
        try {
            val source = context.contentResolver.openInputStream(uri) ?: throw IOException()
            source.use { verifyStream(it, output, cancelled) }
        } catch (error: SecurityException) {
            throw IOException("所选归档的读取授权已失效，请重新选择", error)
        } catch (error: java.io.FileNotFoundException) {
            throw IOException("无法打开所选归档，请重新选择", error)
        }
    }

    fun verifyStream(input: InputStream, output: OutputStream? = null, cancelled: () -> Boolean = { false }) {
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(64 * 1024)
        var size = 0L
        while (true) {
            if (cancelled()) throw InterruptedException("已取消")
            val count = input.read(buffer)
            if (count < 0) break
            size += count
            require(size <= MAX_BYTES) { "所选归档超过 64 MiB，请选择 $filename" }
            digest.update(buffer, 0, count)
            output?.write(buffer, 0, count)
        }
        val actual = digest.digest().joinToString("") { "%02x".format(it) }
        if (actual == sha256) return
        val other = values().firstOrNull { it.sha256 == actual }
        if (other != null) throw IllegalArgumentException("所选归档为 ${other.arch}，此设备需要 $filename")
        throw IllegalArgumentException("SHA-256 与 $filename 的官方校验值不符，请重新选择")
    }
}
