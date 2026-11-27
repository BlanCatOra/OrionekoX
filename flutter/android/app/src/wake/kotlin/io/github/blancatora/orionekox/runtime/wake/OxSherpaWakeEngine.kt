package io.github.blancatora.orionekox.runtime.wake

import android.content.res.AssetManager
import com.k2fsa.sherpa.onnx.FeatureConfig
import com.k2fsa.sherpa.onnx.KeywordSpotter
import com.k2fsa.sherpa.onnx.KeywordSpotterConfig
import com.k2fsa.sherpa.onnx.OnlineModelConfig
import com.k2fsa.sherpa.onnx.OnlineTransducerModelConfig

internal class OxSherpaWakeEngine(assets: AssetManager) : OxWakeEngine {
    private val path = OxWakeModel.assetsPath
    private val detector = KeywordSpotter(
        assets,
        KeywordSpotterConfig(
            featConfig = FeatureConfig(sampleRate = OxWakeModel.rate, featureDim = 80, dither = 0f),
            modelConfig = OnlineModelConfig(
                transducer = OnlineTransducerModelConfig(
                    encoder = "$path/encoder.onnx",
                    decoder = "$path/decoder.onnx",
                    joiner = "$path/joiner.onnx",
                ),
                tokens = "$path/tokens.txt",
                provider = "cpu",
                numThreads = 1,
            ),
            maxActivePaths = 4,
            keywordsFile = "$path/keywords.txt",
            keywordsScore = 1f,
            keywordsThreshold = 0.25f,
            numTrailingBlanks = 1,
        ),
    )
    private val stream = try {
        detector.createStream()
    } catch (error: Throwable) {
        detector.release()
        throw error
    }

    override fun accept(samples: ShortArray, count: Int): Boolean {
        stream.acceptWaveform(FloatArray(count) { samples[it] / 32768f }, OxWakeModel.rate)
        while (detector.isReady(stream)) {
            detector.decode(stream)
            if (detector.getResult(stream).keyword == OxWakeModel.phrase) return true
        }
        return false
    }

    override fun close() {
        try {
            stream.release()
        } finally {
            detector.release()
        }
    }
}
