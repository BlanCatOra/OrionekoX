package io.github.blancatora.orionekox.runtime

import android.content.Context
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.File
import javax.xml.parsers.SAXParserFactory
import org.xml.sax.Attributes
import org.xml.sax.InputSource
import org.xml.sax.SAXException
import org.xml.sax.SAXParseException
import org.xml.sax.ext.DefaultHandler2

internal object OxLegacyUserData {
    private const val CHANNEL = "orionekox/legacy_user_data"
    private const val WORKFLOW_PREFIX = "ox.autowake."
    private val groupPreferenceKey = Regex("(chat|name|log|created)_([1-9][0-9]{0,18})")
    private val migratedStrings = setOf(
        "ox.provider.id",
        "ox.provider.base_url",
        "ox.provider.api_key",
        "ox.provider.model",
        "model_label",
        "ox.active_agent_id",
        "chat_split_mode",
        "nickname",
        "avatar_path",
        "reasoning_effort",
    )

    fun attach(context: Context, messenger: BinaryMessenger, vault: OxVaultRuntime) {
        val file = preferenceFile(context)
        val groupFile = File(context.applicationInfo.dataDir, "shared_prefs/ox_groups.xml")
        val homeFile = File(context.applicationInfo.dataDir, "shared_prefs/ox_home_cards.xml")
        val togetherFile = File(context.applicationInfo.dataDir, "shared_prefs/ox_together.xml")
        MethodChannel(messenger, CHANNEL, StandardMethodCodec.INSTANCE, messenger.makeBackgroundTaskQueue())
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "readPreferences" -> try {
                        result.success(readPreferences(file))
                    } catch (_: Exception) {
                        result.error("LEGACY_PREFERENCES_READ_FAILED", "无法读取旧版配置。", null)
                    }
                    "readDisplayPreferences" -> try {
                        result.success(readDisplayPreferences(file))
                    } catch (_: Exception) {
                        result.error("LEGACY_DISPLAY_PREFERENCES_READ_FAILED", "无法读取旧版显示设置。", null)
                    }
                    "readGroupPreferences" -> try {
                        result.success(readGroupPreferences(groupFile))
                    } catch (_: Exception) {
                        result.error("LEGACY_GROUP_PREFERENCES_READ_FAILED", "无法读取旧版群组配置。", null)
                    }
                    "readHomePreferences" -> try {
                        result.success(readHomePreferences(homeFile, togetherFile))
                    } catch (_: Exception) {
                        result.error("LEGACY_HOME_PREFERENCES_READ_FAILED", "无法读取旧版桌面排布。", null)
                    }
                    "unwrapCredentials" -> {
                        val raw = (call.arguments as? Map<*, *>)?.get("values") as? Map<*, *>
                        if (raw == null || raw.any { (key, value) -> key !is String || value !is String }) {
                            result.error("LEGACY_CREDENTIALS_INVALID_ARGUMENT", "旧版凭据参数格式有误。", null)
                        } else {
                            val values = raw.entries.associate { (key, value) -> (key as String) to (value as String) }
                            vault.unwrapLegacyCredentials(values, result)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
    }

    private fun preferenceFile(context: Context) =
        File(context.applicationInfo.dataDir, "shared_prefs/orioneko_config.xml")

    fun readPreferences(file: File): Map<String, String> = readSnapshot(file) { name, tag ->
        (tag == "string" && name in migratedStrings) || (tag == "float" && name == "chat_temperature")
    }.mapValues { (_, value) -> value.toString() }

    fun readDisplayPreferences(file: File): Map<String, String> = readSnapshot(file) { name, tag ->
        when (name) {
            "body_scale" -> tag == "float"
            "material_reduce_motion" -> tag == "boolean"
            "wallpaper_id" -> tag == "string"
            else -> false
        }
    }.mapValues { (_, value) -> value.toString() }

    fun readGroupPreferences(file: File): Map<String, Any> = readSnapshot(file) { name, tag ->
        val (key, id) = groupPreferenceKey.matchEntire(name)?.destructured ?: return@readSnapshot false
        val expectedTag = if (key == "created") "boolean" else "string"
        tag == expectedTag && id.toLongOrNull() != null
    }

    fun readHomePreferences(layout: File, together: File): Map<String, Any> =
        readSnapshot(layout, 8L * 1024 * 1024) { name, tag ->
            tag == "string" && name == "layout"
        } + readSnapshot(together, 64L * 1024) { name, tag ->
            tag == "string" && name == "start_date"
        }

    fun readChatSplitMode(context: Context): String? =
        readSnapshot(preferenceFile(context)) { name, tag ->
            name == "chat_split_mode" && tag == "string"
        }["chat_split_mode"] as? String

    fun readWorkflowPolicy(context: Context): Map<String, Any> = readWorkflowPolicy(preferenceFile(context))

    fun readWorkflowPolicy(file: File): Map<String, Any> = readSnapshot(file) { name, tag ->
        if (!name.startsWith(WORKFLOW_PREFIX)) return@readSnapshot false
        val key = name.removePrefix(WORKFLOW_PREFIX)
        when (key) {
            "enabled", "allow_chat" -> tag == "boolean"
            "quiet_start", "quiet_end", "daily_cap", "min_interval_h", "unanswered_limit" -> tag == "int"
            else -> (key.startsWith("sent.") && tag == "string") ||
                (key.startsWith("unanswered.") && tag == "int")
        }
    }.mapKeys { (key, _) -> key.removePrefix(WORKFLOW_PREFIX) }

    private fun readSnapshot(
        file: File,
        maxBytes: Long? = null,
        accepts: (String, String) -> Boolean,
    ): Map<String, Any> {
        // SharedPreferences 会把备份改名到主文件。直接读取已提交的快照，保留两个文件。
        val backup = File("${file.path}.bak")
        val source = if (backup.exists()) backup else file
        if (!source.exists()) return emptyMap()
        if (maxBytes != null) {
            val parent = source.absoluteFile.parentFile?.canonicalFile
                ?: throw SAXException("Invalid preference file")
            if (!source.isFile || source.length() > maxBytes ||
                source.canonicalFile != File(parent, source.name)) {
                throw SAXException("Invalid preference file")
            }
        }

        val values = linkedMapOf<String, Any>()
        val handler = object : DefaultHandler2() {
            private var depth = 0
            private var stringEntry: Pair<String, StringBuilder>? = null

            override fun startElement(uri: String?, localName: String?, tag: String, attributes: Attributes) {
                depth++
                if ((depth == 1 && tag != "map") || stringEntry != null) {
                    throw SAXException("Invalid preference XML")
                }
                if (depth != 2) return
                val name = attributes.getValue("name") ?: return
                if (!accepts(name, tag)) return
                when (tag) {
                    "string" -> stringEntry = name to StringBuilder()
                    "int" -> attributes.getValue("value")?.toIntOrNull()?.let { values[name] = it }
                    "boolean" -> attributes.getValue("value")?.toBooleanStrictOrNull()?.let { values[name] = it }
                    "float" -> attributes.getValue("value")?.toFloatOrNull()
                        ?.takeIf { it.isFinite() }?.let { values[name] = it }
                }
            }

            override fun characters(chars: CharArray, start: Int, length: Int) {
                stringEntry?.second?.append(chars, start, length)
            }

            override fun endElement(uri: String?, localName: String?, tag: String) {
                if (depth == 2) {
                    stringEntry?.let { (name, text) -> values[name] = text.toString() }
                    stringEntry = null
                }
                depth--
            }

            override fun startDTD(name: String?, publicId: String?, systemId: String?) {
                throw SAXException("Preference XML does not use a DTD")
            }

            override fun resolveEntity(publicId: String?, systemId: String?): InputSource {
                throw SAXException("Preference XML does not use external entities")
            }

            override fun error(error: SAXParseException) = throw error
            override fun fatalError(error: SAXParseException) = throw error
        }
        source.inputStream().buffered().use { input ->
            val reader = SAXParserFactory.newInstance().newSAXParser().xmlReader
            reader.contentHandler = handler
            reader.errorHandler = handler
            reader.entityResolver = handler
            reader.setProperty("http://xml.org/sax/properties/lexical-handler", handler)
            reader.parse(InputSource(input))
        }
        return values
    }
}
