package io.github.blancatora.orionekox.runtime.wake

import android.content.res.AssetManager
import android.system.Os
import org.json.JSONObject
import java.io.File
import java.io.FileOutputStream
import java.io.IOException

internal data class OxWakePhrase(
    val phrase: String,
    val pronunciation: String,
    val keywordLine: String,
) {
    fun result(): Map<String, Any> = mapOf(
        "ok" to true, "phrase" to phrase, "pronunciation" to pronunciation,
    )
}

internal class OxWakePhrases(assets: AssetManager, private val file: File) {
    private val compiler by lazy {
        assets.open("${OxWakeModel.assetsPath}/tokens.txt").bufferedReader().use(::OxChineseWakeKeywords)
    }
    val default by lazy { prepare("文森特卡索", "wén sēn tè kǎ suǒ") }

    fun prepare(phrase: String, pinyin: String?): OxWakePhrase {
        val entry = if (pinyin.isNullOrBlank()) compiler.fromAndroid(phrase)
        else compiler.fromPinyin(phrase, pinyin)
        return OxWakePhrase(entry.name, entry.pinyin.joinToString(" "), entry.keywordLine())
    }

    fun read(): OxWakePhrase {
        if (!file.isFile) return default
        return try {
            val item = JSONObject(file.readText())
            val pronunciation = item.getString("pronunciation")
            require(pronunciation.isNotBlank())
            prepare(item.getString("phrase"), pronunciation)
        } catch (_: Exception) {
            default
        }
    }

    fun save(phrase: OxWakePhrase) {
        val data = JSONObject().put("phrase", phrase.phrase).put("pronunciation", phrase.pronunciation)
        val directory = file.parentFile ?: throw IOException("Wake phrase storage has no directory")
        val draft = File.createTempFile("wake-phrase-", ".new", directory)
        try {
            FileOutputStream(draft).use { output ->
                output.write(data.toString().toByteArray(Charsets.UTF_8))
                output.fd.sync()
            }
            Os.rename(draft.path, file.path)
        } finally {
            draft.delete()
        }
    }

    companion object {
        fun failure(message: String): Map<String, Any> = mapOf("ok" to false, "message" to message)

        fun readingError(error: OxChineseWakeKeywords.UnsupportedReading): Map<String, Any> {
            val message = when (error.code) {
                "invalidName" -> "请输入由汉字组成的唤醒词。"
                "transliteratorUnavailable" -> "此设备需要手动填写带声调的拼音。"
                "tokenUnavailable" -> "当前模型缺少这个读音，请调整拼音或更换唤醒词。"
                else -> "请为每个汉字填写一个带声调的拼音音节，并用空格分隔。"
            }
            return failure(message)
        }
    }
}
