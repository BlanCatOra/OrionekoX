package io.github.blancatora.orionekox.runtime.wake

import android.content.Context
import android.content.pm.PackageManager
import android.content.res.AssetManager
import java.io.Closeable
import java.util.concurrent.TimeUnit
import java.util.concurrent.locks.ReentrantLock

internal interface OxWakeEngine : Closeable {
    fun accept(samples: ShortArray, count: Int): Boolean
}

internal object OxWakeModel {
    const val phrase = "文森特卡索"
    const val rate = 16_000
    const val blockSamples = 320
    const val assetsPath = "ox_wake"

    private val constructor by lazy {
        runCatching {
            Class.forName("io.github.blancatora.orionekox.runtime.wake.OxSherpaWakeEngine")
                .asSubclass(OxWakeEngine::class.java).getConstructor(AssetManager::class.java)
        }.getOrNull()
    }
    private val nativeAvailable by lazy {
        constructor != null && runCatching {
            System.loadLibrary("sherpa-onnx-jni")
        }.isSuccess
    }
    @Volatile private var failed = false

    fun available(context: Context): Boolean =
        !failed && nativeAvailable &&
            context.packageManager.hasSystemFeature(PackageManager.FEATURE_MICROPHONE) &&
            listOf("encoder.onnx", "decoder.onnx", "joiner.onnx", "tokens.txt", "keywords.txt").all { file ->
                runCatching { context.assets.open("$assetsPath/$file").use { it.read() >= 0 } }.getOrDefault(false)
            }

    fun create(assets: AssetManager): OxWakeEngine = try {
        checkNotNull(constructor).newInstance(assets)
    } catch (error: ReflectiveOperationException) {
        failed = true
        throw error
    } catch (error: LinkageError) {
        failed = true
        throw error
    }
}

/** 唤醒服务与聊天录音在各自的工作线程持有同一麦克风锁。 */
internal object OxWakeMicrophone {
    private val recorder = ReentrantLock()

    fun tryAcquireWake(): Boolean = recorder.tryLock()

    fun acquireChat(): Boolean = recorder.tryLock(1_500, TimeUnit.MILLISECONDS)

    fun release() = recorder.unlock()
}
