package io.github.blancatora.orionekox.runtime.speech

import java.io.Closeable
import java.io.File
import java.lang.reflect.InvocationTargetException

internal data class OxLocalSpeechTiming(
    val text: String,
    val tokens: Array<String>,
    val timestamps: FloatArray,
)

internal interface OxLocalSpeechEngine : Closeable {
    fun recognize(pcm: ByteArray): String
    fun recognizeTimed(pcm: ByteArray): OxLocalSpeechTiming

    companion object {
        const val sampleRate = 16_000

        private val constructor by lazy {
            runCatching {
                Class.forName("io.github.blancatora.orionekox.runtime.speech.OxSherpaLocalSpeechEngine")
                    .asSubclass(OxLocalSpeechEngine::class.java)
                    .getConstructor(File::class.java, File::class.java)
            }.getOrNull()
        }

        val available by lazy {
            constructor != null && runCatching { System.loadLibrary("sherpa-onnx-jni") }.isSuccess
        }

        fun open(model: File, tokens: File): OxLocalSpeechEngine = try {
            checkNotNull(constructor).newInstance(model, tokens)
        } catch (failure: InvocationTargetException) {
            throw failure.targetException
        }
    }
}
