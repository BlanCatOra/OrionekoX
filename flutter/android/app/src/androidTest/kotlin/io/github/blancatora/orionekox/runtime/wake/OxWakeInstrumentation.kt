package io.github.blancatora.orionekox.runtime.wake

import android.app.Activity
import android.app.Instrumentation
import android.content.Context
import android.content.ContextWrapper
import android.os.Bundle
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.UUID

/** 使用实验 APK 的 JNI、配置和官方 PCM 验证当前词及旧词排除。 */
class OxWakeInstrumentation : Instrumentation() {
    override fun onCreate(arguments: Bundle?) {
        super.onCreate(arguments)
        start()
    }

    override fun onStart() {
        val report = Bundle()
        val result = try {
            check(OxWakeModel.available(targetContext))
            val scratch = targetContext.cacheDir.resolve("wake-probe-${UUID.randomUUID()}")
            check(scratch.mkdir())
            try {
                probe(scratch, report)
            } finally {
                scratch.deleteRecursively()
            }
            report.putBoolean("passed", true)
            Activity.RESULT_OK
        } catch (error: Throwable) {
            report.putBoolean("passed", false)
            report.putString("error", error.toString())
            Activity.RESULT_CANCELED
        }
        finish(result, report)
    }

    private fun probe(scratch: File, report: Bundle) {
        val context = object : ContextWrapper(targetContext) {
            override fun getCacheDir(): File = scratch
        }
        val file = scratch.resolve("saved-phrase.json")
        val store = OxWakePhrases(context.assets, file)
        val original = store.read()
        check(original.phrase == "文森特卡索" && original.pronunciation == "wén sēn tè kǎ suǒ")

        val alternate = store.prepare(" 周望军 ", "zhōu wàng jūn")
        check(alternate.keywordLine == "zh ōu w àng j ūn @周望军")
        check(!file.exists() && store.read() == original)
        store.save(alternate)
        check(OxWakePhrases(context.assets, file).read() == alternate)
        check(runCatching { store.prepare("周望军", "zhōu wàng") }.isFailure)
        check(store.read() == alternate)
        check(scratch.setWritable(false))
        try {
            check(runCatching { store.save(original) }.isFailure)
            check(store.read() == alternate)
        } finally {
            check(scratch.setWritable(true))
        }
        store.save(store.default)
        check(store.read() == original)
        if (android.os.Build.VERSION.SDK_INT >= 29) {
            check(store.prepare("文森特卡索", null) == original)
            check(store.prepare("周望军", null) == alternate)
            report.putBoolean("android_icu_checked", true)
        }
        report.putBoolean("configuration_checked", true)

        val defaultPcm = assetPcm(context, "probe.wav")
        val alternatePcm = assetPcm(context, "probe-alternate.wav")
        val previous = scratch.resolve("ox-wake-engine/run-${UUID.randomUUID()}")
        check(previous.mkdirs())
        val unrelated = scratch.resolve("outside-wake-engine.txt")
        unrelated.writeText("probe")
        val originalHit = detect(context, original, defaultPcm)
        val alternateHit = detect(context, alternate, alternatePcm)
        check(originalHit != null) { "Official 3.wav did not detect the default keyword." }
        check(alternateHit != null) { "Official 5.wav did not detect the alternate keyword." }
        check(detect(context, alternate, defaultPcm) == null) { "The old keyword was still active." }
        check(detect(context, original, alternatePcm) == null) { "The alternate keyword was active in the default profile." }
        check(detect(context, alternate, ShortArray(OxWakeModel.rate * 5)) == null) { "Detected a keyword in silence." }
        check(!previous.exists() && unrelated.isFile)
        check(scratch.resolve("ox-wake-engine").list().orEmpty().isEmpty())
        report.putBoolean("cleanup_checked", true)
        report.putBoolean("old_phrase_excluded", true)
        report.putInt("detected_after_sample", originalHit)
        report.putInt("alternate_detected_after_sample", alternateHit)
        report.putString("wake_phrase", original.phrase)
        report.putString("alternate_phrase", alternate.phrase)
    }

    private fun assetPcm(context: Context, name: String): ShortArray =
        context.assets.open("${OxWakeModel.assetsPath}/$name").use { readPcm(it.readBytes()) }

    private fun detect(context: Context, phrase: OxWakePhrase, pcm: ShortArray): Int? {
        val block = ShortArray(OxWakeModel.blockSamples)
        val total = pcm.size + OxWakeModel.rate * 660 / 1000
        var supplied = 0
        OxWakeModel.create(context, phrase).use { engine ->
            while (supplied < total) {
                val count = minOf(block.size, total - supplied)
                for (i in 0 until count) block[i] = pcm.getOrElse(supplied + i) { 0 }
                supplied += count
                if (engine.accept(block, count)) return supplied
            }
        }
        return null
    }

    private fun readPcm(encoded: ByteArray): ShortArray {
        val bytes = ByteBuffer.wrap(encoded).order(ByteOrder.LITTLE_ENDIAN)
        require(bytes.int == 0x46464952 && bytes.getInt(8) == 0x45564157)
        bytes.position(12)
        var pcmFormat = false
        while (bytes.remaining() >= 8) {
            val chunk = bytes.int
            val size = bytes.int
            val start = bytes.position()
            require(size >= 0 && size <= bytes.remaining())
            if (chunk == 0x20746d66 && size >= 16) {
                pcmFormat = bytes.getShort(start).toInt() == 1 && bytes.getShort(start + 2).toInt() == 1 &&
                    bytes.getInt(start + 4) == OxWakeModel.rate && bytes.getShort(start + 14).toInt() == 16
            } else if (chunk == 0x61746164) {
                require(pcmFormat && size % 2 == 0)
                return ShortArray(size / 2) { bytes.short }
            }
            bytes.position(start + size + (size and 1))
        }
        error("PCM16 data chunk is missing.")
    }
}
