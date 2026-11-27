package io.github.blancatora.orionekox.runtime.wake

import android.app.Activity
import android.app.Instrumentation
import android.os.Bundle
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** 使用实际实验 APK 的模型、JNI 和官方 PCM 验证正例及静音对照。 */
class OxWakeInstrumentation : Instrumentation() {
    override fun onCreate(arguments: Bundle?) {
        super.onCreate(arguments)
        start()
    }

    override fun onStart() {
        val report = Bundle()
        val result = try {
            check(OxWakeModel.available(targetContext))
            val pcm = targetContext.assets.open("ox_wake/probe.wav").use { readPcm(it.readBytes()) }
            val block = ShortArray(OxWakeModel.blockSamples)
            val total = pcm.size + OxWakeModel.rate * 660 / 1000
            var supplied = 0
            var hit = false
            OxWakeModel.create(targetContext.assets).use { engine ->
                while (supplied < total && !hit) {
                    val count = minOf(block.size, total - supplied)
                    for (i in 0 until count) block[i] = pcm.getOrElse(supplied + i) { 0 }
                    supplied += count
                    hit = engine.accept(block, count)
                }
            }
            check(hit) { "Official 3.wav did not detect the configured keyword." }
            report.putInt("detected_after_sample", supplied)
            OxWakeModel.create(targetContext.assets).use { engine ->
                block.fill(0)
                repeat(250) {
                    check(!engine.accept(block, block.size)) { "Detected the keyword in silence." }
                }
            }
            report.putString("wake_phrase", OxWakeModel.phrase)
            report.putBoolean("passed", true)
            Activity.RESULT_OK
        } catch (error: Throwable) {
            report.putBoolean("passed", false)
            report.putString("error", error.toString())
            Activity.RESULT_CANCELED
        }
        finish(result, report)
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
