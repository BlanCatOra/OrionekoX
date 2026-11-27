package io.github.blancatora.orionekox.runtime

import android.app.ActivityManager
import android.content.Context
import android.os.Build
import android.os.StatFs
import kotlin.math.roundToInt

internal object OxEmbeddingDevice {
    fun profile(context: Context): Map<String, String> {
        val memory = ActivityManager.MemoryInfo()
        context.getSystemService(ActivityManager::class.java).getMemoryInfo(memory)
        val gib = 1024.0 * 1024 * 1024
        // 句向量引擎仅注册 ONNX Runtime 的 CPU 执行提供程序。
        val tier = OxDeviceTier.classify(
            (memory.totalMem / gib).roundToInt(),
            (StatFs(context.filesDir.path).availableBytes / gib).roundToInt(),
            false,
        )
        val soc = if (Build.VERSION.SDK_INT >= 31) Build.SOC_MODEL else Build.HARDWARE
        return buildMap {
            put("tier", tier.name)
            if (soc.isNotBlank() && !soc.equals("unknown", ignoreCase = true)) put("soc", soc)
        }
    }
}
