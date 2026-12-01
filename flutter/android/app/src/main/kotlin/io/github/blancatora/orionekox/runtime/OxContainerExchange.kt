package io.github.blancatora.orionekox.runtime

import android.content.Context
import java.io.File
import java.io.IOException

internal class OxContainerExchange(private val context: Context) {
    fun binding(): String {
        val dir = File(context.filesDir, "ubuntu-exchange")
        if (!dir.isDirectory && !dir.mkdirs() && !dir.isDirectory) {
            throw IOException("无法创建 Ubuntu 共享目录")
        }
        return "${dir.absolutePath}:/mnt/ox"
    }
}
