package io.github.blancatora.orionekox.runtime

import android.os.Binder
import android.os.IBinder
import android.os.Parcel
import org.json.JSONObject
import java.io.ByteArrayOutputStream
import java.io.Closeable
import java.io.File
import java.util.zip.ZipFile

/** 供隔离进程按需读取当前工具包内的模块文件。 */
internal class OxOperitModuleFiles private constructor(
    private val archive: File,
    private val zip: ZipFile,
) : Binder(), Closeable {
    private var remaining = 512 * 1024

    @Synchronized
    override fun onTransact(code: Int, data: Parcel, reply: Parcel?, flags: Int): Boolean {
        if (code != READ || reply == null) return super.onTransact(code, data, reply, flags)
        data.enforceInterface(DESCRIPTOR)
        val path = data.readString().orEmpty()
        val source = try {
            read(path)
        } catch (_: Exception) {
            reply.writeNoException()
            reply.writeInt(1)
            return true
        }
        reply.writeNoException()
        reply.writeInt(0)
        reply.writeString(source)
        return true
    }

    fun verifyInputMenu(entry: String, source: String, action: Int, arguments: String, environment: String) =
        OxOperitMenuPackage.verify(zip, entry, source, action, arguments, JSONObject(environment))

    private fun read(path: String): String? {
        if (path.length > 384 || !isModulePath(path)) return null
        val entry = zip.getEntry(path) ?: return null
        require(!entry.isDirectory && entry.size in 0..minOf(remaining, MAX_FILE).toLong()) {
            "Operit 模块超过读取上限"
        }
        val output = ByteArrayOutputStream()
        zip.getInputStream(entry).use { source ->
            val buffer = ByteArray(8192)
            while (true) {
                val size = source.read(buffer)
                if (size < 0) break
                remaining -= size
                require(remaining >= 0 && output.size() + size <= MAX_FILE) {
                    "Operit 模块超过读取上限"
                }
                output.write(buffer, 0, size)
            }
        }
        return Charsets.UTF_8.newDecoder().decode(java.nio.ByteBuffer.wrap(output.toByteArray())).toString()
    }

    @Synchronized
    override fun close() {
        try {
            zip.close()
        } finally {
            archive.delete()
        }
    }

    companion object {
        private const val DESCRIPTOR = "io.github.blancatora.orionekox.operit_modules"
        private const val READ = IBinder.FIRST_CALL_TRANSACTION
        private const val MAX_FILE = 96 * 1024

        fun isModulePath(path: String): Boolean =
            (path.endsWith(".js") || path.endsWith(".json")) &&
                !path.contains('\\') && !path.contains('\u0000') &&
                path.split('/').none { it.isEmpty() || it == "." || it == ".." }

        fun open(directory: File, bytes: ByteArray): OxOperitModuleFiles {
            require(bytes.size in 1..16 * 1024 * 1024)
            val file = File.createTempFile("operit-modules-", ".zip", directory)
            try {
                file.writeBytes(bytes)
                val zip = ZipFile(file)
                if (zip.size() > 2048 ||
                    zip.entries().asSequence().map { it.name }.toSet().size != zip.size()
                ) {
                    zip.close()
                    throw IllegalArgumentException("工具包文件数量超过上限")
                }
                return OxOperitModuleFiles(file, zip)
            } catch (error: Exception) {
                file.delete()
                throw error
            }
        }

        fun readFrom(binder: IBinder, path: String): String? {
            val request = Parcel.obtain()
            val reply = Parcel.obtain()
            try {
                request.writeInterfaceToken(DESCRIPTOR)
                request.writeString(path)
                check(binder.transact(READ, request, reply, 0))
                reply.readException()
                check(reply.readInt() == 0)
                return reply.readString()
            } finally {
                reply.recycle()
                request.recycle()
            }
        }
    }
}
