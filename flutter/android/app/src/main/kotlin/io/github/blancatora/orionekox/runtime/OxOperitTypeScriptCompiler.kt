package io.github.blancatora.orionekox.runtime

import android.content.res.AssetManager
import com.dokar.quickjs.QuickJs
import com.dokar.quickjs.binding.function
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withTimeout
import org.json.JSONObject
import java.nio.ByteBuffer
import java.nio.CharBuffer
import java.nio.charset.CharacterCodingException

internal object OxOperitTypeScriptCompiler {
    private const val MAX_FILE_NAME_BYTES = 1024
    private const val MAX_SOURCE_BYTES = 96 * 1024
    // JSON 可以将单字节控制字符编码成六字节转义序列。
    const val MAX_REQUEST_BYTES = (MAX_SOURCE_BYTES + MAX_FILE_NAME_BYTES) * 6 + 256
    const val MAX_RESULT_BYTES = 1024 * 1024
    private const val EVALUATION_TIMEOUT = 3_000L
    private const val COMPILER_TIMEOUT = 4_000L

    fun isValidRequest(fileName: String, source: String, inspectOnly: Boolean): Boolean {
        val extension = if (inspectOnly) ".js" else ".ts"
        return fileName.endsWith(extension, ignoreCase = true) &&
            !fileName.endsWith(".d.ts", ignoreCase = true) &&
            fitsUtf8(fileName, MAX_FILE_NAME_BYTES) &&
            fileName.none { it == '\\' || it == ':' || it < ' ' || it == '\u007f' } &&
            fileName.split('/').none { it.isEmpty() || it == "." || it == ".." } &&
            fitsUtf8(source, MAX_SOURCE_BYTES)
    }

    suspend fun compile(assets: AssetManager, requestJson: String): String = withTimeout(COMPILER_TIMEOUT) {
        val request = JSONObject(requestJson)
        val fileName = request.get("fileName") as String
        val source = request.get("source") as String
        val inspectOnly = if (request.has("inspectOnly")) request.get("inspectOnly") as Boolean else false
        require(isValidRequest(fileName, source, inspectOnly))

        val compiler = readAsset(assets, "typescript.min.js", 4 * 1024 * 1024)
        val adapter = readAsset(assets, "transpile.js", 64 * 1024)
        val program = buildString(compiler.length + adapter.length + 256) {
            append(compiler)
            append("\n;((request) => {\n")
            append("delete globalThis.__oxTypeScriptInput;\nreturn (\n")
            append(adapter)
            append("\n)(request);\n})(JSON.parse(globalThis.__oxTypeScriptInput()));")
        }
        QuickJs.create(Dispatchers.Default).use { engine ->
            engine.memoryLimit = 48L * 1024 * 1024
            engine.maxStackSize = 256L * 1024
            engine.evaluationTimeoutMillis = EVALUATION_TIMEOUT
            engine.function("__oxTypeScriptInput") { requestJson }
            engine.evaluate<String>(program, filename = "operit_compiler/typescript.min.js")
        }
    }

    private fun fitsUtf8(value: String, maxBytes: Int): Boolean {
        if (value.length > maxBytes) return false
        return try {
            Charsets.UTF_8.newEncoder().encode(CharBuffer.wrap(value)).remaining() <= maxBytes
        } catch (_: CharacterCodingException) {
            false
        }
    }

    private fun readAsset(assets: AssetManager, name: String, limit: Int): String =
        assets.open("operit_compiler/$name").use { input ->
            val bytes = ByteArray(limit + 1)
            var size = 0
            while (size < bytes.size) {
                val count = input.read(bytes, size, bytes.size - size)
                if (count < 0) break
                size += count
            }
            require(size in 1..limit)
            Charsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes, 0, size)).toString()
        }
}
