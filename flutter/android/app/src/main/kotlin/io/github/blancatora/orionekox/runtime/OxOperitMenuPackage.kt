package io.github.blancatora.orionekox.runtime

import org.hjson.JsonValue
import org.json.JSONArray
import org.json.JSONObject
import java.io.DataInputStream
import java.nio.ByteBuffer
import java.security.MessageDigest
import java.util.zip.ZipFile

/** 将菜单事件、主脚本和可见配置核对到同一个已打开的归档。 */
internal object OxOperitMenuPackage {
    private const val MAX_DOCUMENTS = 2 * 1024 * 1024
    private const val THINKING_GUIDANCE_SETTING = "OPERIT_THINKING_GUIDANCE_ENABLED"
    private const val THINKING_GUIDANCE_SHA256 = "80ac2469b1a18f4dbb01965a2e69025232540c8c3a8d5907142eaa8bfa4a36db"
    private val metadata = Regex("""^\s*(?:(?:"use strict"|'use strict')\s*;\s*)?/\*\s*METADATA\b""")

    fun verify(zip: ZipFile, entry: String, source: String, action: Int, arguments: String, environment: JSONObject) {
        var remaining = MAX_DOCUMENTS
        fun read(path: String, limit: Int = remaining): String? {
            val file = zip.getEntry(path) ?: return null
            require(!file.isDirectory && file.size in 0..minOf(limit, remaining).toLong())
            val bytes = ByteArray(file.size.toInt())
            remaining -= bytes.size
            DataInputStream(zip.getInputStream(file)).use {
                it.readFully(bytes)
                require(it.read() == -1)
            }
            return Charsets.UTF_8.newDecoder().decode(ByteBuffer.wrap(bytes)).toString().removePrefix("\uFEFF")
        }
        fun document(text: String) = try {
            JSONObject(JsonValue.readHjson(text).asObject().toString())
        } catch (error: StackOverflowError) {
            throw IllegalArgumentException("工具包声明层级过深", error)
        }
        val manifest = document(requireNotNull(read("manifest.json") ?: read("manifest.hjson")))
        remaining = MAX_DOCUMENTS
        require(manifest.get("main") == entry && read(entry, OxOperitScriptService.MAX_SOURCE * 4) == source.removePrefix("\uFEFF"))
        val owner = manifest.get("toolpkg_id")
        require(owner is String && owner.isNotBlank())
        OxOperitInputMenu.checkEvent(action, arguments, owner.trim())
        require(environment.length() <= OxOperitInputMenu.MAX_FIELDS)
        if (environment.length() == 0) return

        remaining = MAX_DOCUMENTS
        val global = fields(manifest)
        val counts = mutableMapOf<String, Int>()
        val packages = array(manifest, "subpackages")
        require(packages.length() <= 32)
        var total = global.size
        for (index in 0 until packages.length()) {
            val path = packages.getJSONObject(index).get("entry")
            require(path is String && path.endsWith(".js") && OxOperitModuleFiles.isModulePath(path))
            val script = requireNotNull(read(path))
            val start = requireNotNull(metadata.find(script)).range.last + 1
            val end = script.indexOf("*/", start)
            require(end >= start)
            val names = fields(document(script.substring(start, end)))
            total += names.size
            require(total <= OxOperitInputMenu.MAX_FIELDS)
            for (name in names) counts[name] = (counts[name] ?: 0) + 1
        }
        // Operit 7a39941bad80209973c535046a18195c5da9e647 的思考引导主入口使用一个未在清单声明的布尔值。
        val guidance = environment.opt(THINKING_GUIDANCE_SETTING)
        if (environment.length() == 1 && (guidance == "true" || guidance == "false") &&
            global.isEmpty() && counts.isEmpty() && owner == "com.operit.thinking_guidance" &&
            manifest.opt("version") == "1.0.0" && entry == "dist/main.js" &&
            MessageDigest.getInstance("SHA-256").digest(source.removePrefix("\uFEFF").toByteArray(Charsets.UTF_8))
                .joinToString("") { "%02x".format(it) } == THINKING_GUIDANCE_SHA256
        ) return
        for (name in environment.keys()) {
            require(name in global || counts[name] == 1)
            val value = environment.get(name)
            require(value is String && value.toByteArray(Charsets.UTF_8).size <= OxOperitInputMenu.MAX_VALUE_BYTES)
        }
    }

    private fun array(document: JSONObject, key: String): JSONArray =
        if (document.isNull(key)) JSONArray() else document.getJSONArray(key)

    private fun fields(document: JSONObject): Set<String> {
        val fields = array(document, "env")
        require(fields.length() <= OxOperitInputMenu.MAX_FIELDS)
        val names = mutableSetOf<String>()
        for (index in 0 until fields.length()) {
            val spec = fields.get(index)
            val raw = if (spec is JSONObject) spec.get("name") else spec
            require(raw is String)
            val name = raw.trim()
            require(name.isNotEmpty() && name.length <= 128 &&
                name.none { it.code < 32 || it.code == 127 } && names.add(name))
        }
        return names
    }
}
