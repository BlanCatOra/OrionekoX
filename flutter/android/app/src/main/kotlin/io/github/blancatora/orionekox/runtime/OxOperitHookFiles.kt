package io.github.blancatora.orionekox.runtime

import android.os.Bundle
import android.os.ParcelFileDescriptor
import java.io.Closeable
import java.io.DataInputStream
import java.io.File
import java.io.InputStream
import java.io.OutputStream
import java.nio.ByteBuffer

/** 大型请求与结果通过本次调用独占的文件描述符交换。 */
internal class OxOperitHookFiles private constructor(
    private val input: Handles,
    private val output: Handles,
) : Closeable {
    fun attach(bundle: Bundle) {
        bundle.putParcelable(INPUT, input.reader)
        bundle.putParcelable(OUTPUT, output.writer)
    }

    fun result(maxBytes: Int = MAX_BYTES): String = read(output.reader, maxBytes)

    override fun close() {
        try { input.close() } finally { output.close() }
    }

    private class Handles(val reader: ParcelFileDescriptor, val writer: ParcelFileDescriptor) : Closeable {
        override fun close() {
            try { reader.close() } finally { writer.close() }
        }
    }

    companion object {
        const val INPUT = "hookInput"
        const val OUTPUT = "hookOutput"
        const val MAX_BYTES = 4 * 1024 * 1024

        private fun handles(directory: File): Handles {
            val file = File.createTempFile("operit-hook-", ".tmp", directory)
            try {
                val reader = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_READ_ONLY)
                try {
                    val writer = ParcelFileDescriptor.open(file, ParcelFileDescriptor.MODE_WRITE_ONLY)
                    if (file.delete()) return Handles(reader, writer)
                    writer.close()
                    error("无法创建匿名临时文件")
                } catch (error: Exception) {
                    reader.close()
                    throw error
                }
            } finally {
                if (file.exists()) file.delete()
            }
        }

        fun open(directory: File, arguments: String, maxBytes: Int = MAX_BYTES): OxOperitHookFiles {
            val input = handles(directory)
            try {
                write(input.writer, arguments, maxBytes)
                return OxOperitHookFiles(input, handles(directory))
            } catch (error: Exception) {
                input.close()
                throw error
            }
        }

        fun write(fd: ParcelFileDescriptor, text: String, maxBytes: Int = MAX_BYTES) =
            ParcelFileDescriptor.AutoCloseOutputStream(fd).use { encode(text, it, maxBytes) }

        fun read(fd: ParcelFileDescriptor, maxBytes: Int = MAX_BYTES): String {
            val size = fd.statSize
            return ParcelFileDescriptor.AutoCloseInputStream(fd).use { decode(it, size, maxBytes) }
        }

        internal fun encode(text: String, output: OutputStream, maxBytes: Int = MAX_BYTES) {
            require(maxBytes in 1..MAX_BYTES && text.length in 1..maxBytes)
            val encoded = Charsets.UTF_8.newEncoder()
            val chars = java.nio.CharBuffer.wrap(text)
            val buffer = ByteBuffer.allocate(8192)
            var written = 0
            while (true) {
                val status = encoded.encode(chars, buffer, true)
                if (status.isError) status.throwException()
                val count = buffer.position()
                written += count
                require(written <= maxBytes)
                output.write(buffer.array(), 0, count)
                if (status.isUnderflow) return
                buffer.clear()
            }
        }

        internal fun decode(input: InputStream, size: Long, maxBytes: Int = MAX_BYTES): String {
            require(maxBytes in 1..MAX_BYTES && size in 1..maxBytes.toLong())
            val bytes = ByteArray(size.toInt())
            DataInputStream(input).readFully(bytes)
            require(input.read() == -1)
            return Charsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString()
        }
    }
}
