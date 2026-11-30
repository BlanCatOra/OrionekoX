package io.github.blancatora.orionekox.runtime.speech

import com.k2fsa.sherpa.onnx.FeatureConfig
import com.k2fsa.sherpa.onnx.OfflineModelConfig
import com.k2fsa.sherpa.onnx.OfflineRecognizer
import com.k2fsa.sherpa.onnx.OfflineRecognizerConfig
import com.k2fsa.sherpa.onnx.OfflineRecognizerResult
import com.k2fsa.sherpa.onnx.OfflineSenseVoiceModelConfig
import java.io.File
import java.nio.ByteBuffer
import java.nio.ByteOrder

internal class OxSherpaLocalSpeechEngine(model: File, tokens: File) : OxLocalSpeechEngine {
    private val recognizer = OfflineRecognizer(
        null,
        OfflineRecognizerConfig(
            featConfig = FeatureConfig(sampleRate = OxLocalSpeechEngine.sampleRate, featureDim = 80, dither = 0f),
            modelConfig = OfflineModelConfig(
                senseVoice = OfflineSenseVoiceModelConfig(
                    model = model.path,
                    language = "zh",
                    useInverseTextNormalization = true,
                ),
                tokens = tokens.path,
                modelType = "sense_voice",
                provider = "cpu",
                numThreads = 1,
            ),
            decodingMethod = "greedy_search",
        ),
    )

    override fun recognize(pcm: ByteArray): String = decode(pcm).text

    override fun recognizeTimed(pcm: ByteArray): OxLocalSpeechTiming {
        val result = decode(pcm)
        return OxLocalSpeechTiming(result.text, result.tokens, result.timestamps)
    }

    private fun decode(pcm: ByteArray): OfflineRecognizerResult {
        val buffer = ByteBuffer.wrap(pcm).order(ByteOrder.LITTLE_ENDIAN)
        val samples = FloatArray(pcm.size / Short.SIZE_BYTES) { buffer.short / 32768f }
        val stream = recognizer.createStream()
        try {
            stream.acceptWaveform(samples, OxLocalSpeechEngine.sampleRate)
            recognizer.decode(stream)
            return recognizer.getResult(stream)
        } finally {
            stream.release()
        }
    }

    override fun close() = recognizer.release()
}
