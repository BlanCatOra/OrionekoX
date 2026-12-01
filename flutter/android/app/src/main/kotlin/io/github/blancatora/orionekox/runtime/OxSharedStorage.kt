package io.github.blancatora.orionekox.runtime

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.os.Build
import android.os.Environment
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import java.io.IOException
import java.io.InputStreamReader
import java.nio.charset.CharacterCodingException
import java.nio.charset.CodingErrorAction

internal object OxSharedStorage {
    private const val MAX_ENTRIES = 120
    private const val MAX_CHARS = 16_000

    fun attach(context: Context, messenger: BinaryMessenger) {
        MethodChannel(
            messenger,
            "orionekox/phone_files",
            StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler { call, result ->
            if (call.method != "list" && call.method != "read") {
                result.notImplemented()
                return@setMethodCallHandler
            }
            try {
                if (!canRead(context)) {
                    throw StorageError("请在设置 → 权限 → 应用权限中允许访问共享文件。")
                }
                val path = call.argument<String>("path") ?: ""
                val root = Environment.getExternalStorageDirectory().canonicalFile
                val folderOrFile = resolve(root, path)
                val response = if (call.method == "list") list(root, folderOrFile)
                    else read(folderOrFile)
                result.success(response + ("path" to relative(root, folderOrFile)))
            } catch (error: StorageError) {
                result.error("phone_files", error.message, null)
            } catch (_: CharacterCodingException) {
                result.error("phone_files", "此文件无法以 UTF-8 文本读取。", null)
            } catch (_: IOException) {
                result.error("phone_files", "无法读取共享文件，请检查路径。", null)
            } catch (_: SecurityException) {
                result.error("phone_files", "Android 拒绝访问此文件。", null)
            }
        }
    }

    fun canRead(context: Context): Boolean = if (Build.VERSION.SDK_INT >= 30)
        Environment.isExternalStorageManager()
    else context.checkSelfPermission(Manifest.permission.READ_EXTERNAL_STORAGE) ==
        PackageManager.PERMISSION_GRANTED

    private fun resolve(root: File, path: String): File {
        if (path.isNotEmpty() && (path.length > 1024 || path.contains('\\') ||
                path.any { it.isISOControl() } || path.split('/').any {
                    it.isEmpty() || it == "." || it == ".."
                })) {
            throw StorageError("请使用共享存储中的相对路径。")
        }
        val file = root.resolve(path).canonicalFile
        if (!available(root, file)) throw StorageError("此目录不在共享文件范围内。")
        return file
    }

    private fun relative(root: File, file: File): String =
        file.path.removePrefix(root.path).removePrefix("/")

    private fun available(root: File, file: File): Boolean {
        if (file == root) return true
        if (!file.path.startsWith(root.path + File.separator)) return false
        val path = relative(root, file)
        return listOf("Android/data", "Android/obb").none {
            path.equals(it, ignoreCase = true) || path.startsWith("$it/", ignoreCase = true)
        }
    }

    private fun list(root: File, folder: File): Map<String, Any> {
        val files = folder.listFiles()
            ?: throw StorageError("找不到可读取的目录。")
        val entries = files.asSequence()
            .sortedBy { it.name.lowercase() }
            .filter { available(root, it.canonicalFile) }
            .take(MAX_ENTRIES + 1)
            .map { file ->
                mapOf("name" to file.name, "directory" to file.isDirectory,
                    "bytes" to file.length().takeUnless { file.isDirectory })
            }.toList()
        return mapOf("entries" to entries.take(MAX_ENTRIES), "truncated" to (entries.size > MAX_ENTRIES))
    }

    private fun read(file: File): Map<String, Any> {
        if (!file.isFile) throw StorageError("找不到可读取的文件。")
        val decoder = Charsets.UTF_8.newDecoder().onMalformedInput(CodingErrorAction.REPORT)
        val buffer = CharArray(MAX_CHARS + 2)
        var count = 0
        InputStreamReader(file.inputStream(), decoder).use { reader ->
            while (count < buffer.size) {
                val next = reader.read(buffer, count, buffer.size - count)
                if (next == -1) break
                count += next
            }
        }
        var length = minOf(count, MAX_CHARS)
        if (length > 0 && buffer[length - 1].isHighSurrogate()) length--
        val text = String(buffer, 0, length)
        if (text.contains('\u0000')) throw StorageError("此文件无法以 UTF-8 文本读取。")
        return mapOf("text" to text, "truncated" to (count > length))
    }

    private class StorageError(message: String) : IOException(message)
}
