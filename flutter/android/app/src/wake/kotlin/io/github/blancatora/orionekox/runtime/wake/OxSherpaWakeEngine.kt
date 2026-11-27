package io.github.blancatora.orionekox.runtime.wake

import android.content.Context
import com.k2fsa.sherpa.onnx.FeatureConfig
import com.k2fsa.sherpa.onnx.KeywordSpotter
import com.k2fsa.sherpa.onnx.KeywordSpotterConfig
import com.k2fsa.sherpa.onnx.OnlineModelConfig
import com.k2fsa.sherpa.onnx.OnlineTransducerModelConfig
import java.io.File
import java.util.UUID

internal class OxSherpaWakeEngine(context: Context, private val phrase: OxWakePhrase) : OxWakeEngine {
    private val directory = OxWakeRunFiles.acquire(context)
    private val detector = try {
        listOf("encoder.onnx", "decoder.onnx", "joiner.onnx", "tokens.txt").forEach { name ->
            context.assets.open("${OxWakeModel.assetsPath}/$name").use { asset ->
                directory.resolve(name).outputStream().use { asset.copyTo(it) }
            }
        }
        val keywords = directory.resolve("keywords.txt")
        keywords.writeText(phrase.keywordLine + "\n")
        KeywordSpotter(
            null,
            KeywordSpotterConfig(
                featConfig = FeatureConfig(sampleRate = OxWakeModel.rate, featureDim = 80, dither = 0f),
                modelConfig = OnlineModelConfig(
                    transducer = OnlineTransducerModelConfig(
                        encoder = directory.resolve("encoder.onnx").path,
                        decoder = directory.resolve("decoder.onnx").path,
                        joiner = directory.resolve("joiner.onnx").path,
                    ),
                    tokens = directory.resolve("tokens.txt").path,
                    provider = "cpu",
                    numThreads = 1,
                ),
                maxActivePaths = 4,
                keywordsFile = keywords.path,
                keywordsScore = 1f,
                keywordsThreshold = 0.25f,
                numTrailingBlanks = 1,
            ),
        )
    } catch (error: Throwable) {
        OxWakeRunFiles.release(directory)
        throw error
    }
    private val stream = try {
        detector.createStream()
    } catch (error: Throwable) {
        try {
            detector.release()
        } finally {
            OxWakeRunFiles.release(directory)
        }
        throw error
    }

    override fun accept(samples: ShortArray, count: Int): Boolean {
        stream.acceptWaveform(FloatArray(count) { samples[it] / 32768f }, OxWakeModel.rate)
        while (detector.isReady(stream)) {
            detector.decode(stream)
            if (detector.getResult(stream).keyword == phrase.phrase) return true
        }
        return false
    }

    override fun close() {
        try {
            try {
                stream.release()
            } finally {
                detector.release()
            }
        } finally {
            OxWakeRunFiles.release(directory)
        }
    }
}

/** 每次监听只暂存模型、词表和当前词。下次启动时清理此前中止留下的目录。 */
private object OxWakeRunFiles {
    private val running = mutableSetOf<File>()
    private val runName = Regex("run-[0-9a-f-]{36}")

    @Synchronized
    fun acquire(context: Context): File {
        val root = context.cacheDir.canonicalFile.resolve("ox-wake-engine")
        check(root.canonicalFile == root)
        check(root.isDirectory || root.mkdirs())
        root.listFiles()?.forEach { previous ->
            if (previous !in running && runName.matches(previous.name) &&
                previous.isDirectory && previous.canonicalFile == previous
            ) {
                previous.deleteRecursively()
            }
        }
        return root.resolve("run-${UUID.randomUUID()}").also {
            check(it.mkdir())
            running.add(it)
        }
    }

    @Synchronized
    fun release(directory: File) {
        running.remove(directory)
        directory.deleteRecursively()
    }
}
