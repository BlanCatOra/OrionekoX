package io.github.blancatora.orionekox.runtime.display

import android.graphics.Bitmap
import java.io.ByteArrayOutputStream
import java.nio.ByteBuffer
import kotlin.math.ceil
import kotlin.math.floor

internal data class OxSecondaryDisplayRegion(
    val left: Double,
    val top: Double,
    val right: Double,
    val bottom: Double,
) {
    fun matches(before: ByteArray, after: ByteArray, width: Int, height: Int): Boolean {
        val firstColumn = floor(left * width).toInt()
        val lastColumn = ceil(right * width).toInt()
        val lastRow = ceil(bottom * height).toInt()
        for (row in floor(top * height).toInt() until lastRow) {
            val start = (row * width + firstColumn) * 4
            val end = (row * width + lastColumn) * 4
            for (offset in start until end) {
                if (before[offset] != after[offset]) return false
            }
        }
        return true
    }
}

/** 帧缓存仅由副屏操作线程访问，发送过的画面保留到下一次实际回传。 */
internal class OxSecondaryDisplayFrame(val width: Int, val height: Int) {
    private val pixels = ByteArray(width * height * 4)
    private var encoded: ByteArray? = null

    fun read(source: ByteBuffer, rowStride: Int) {
        encoded = null
        val rowBytes = width * 4
        if (rowStride == rowBytes) {
            source.get(pixels)
        } else {
            for (row in 0 until height) {
                source.position(row * rowStride)
                source.get(pixels, row * rowBytes, rowBytes)
            }
        }
    }

    fun matches(other: OxSecondaryDisplayFrame, region: OxSecondaryDisplayRegion?): Boolean {
        if (this === other) return true
        if (width != other.width || height != other.height) return false
        return region?.matches(pixels, other.pixels, width, height) ?: pixels.contentEquals(other.pixels)
    }

    fun encodedAs(jpeg: ByteArray): Boolean = encoded?.contentEquals(jpeg) == true

    fun jpeg(): ByteArray? {
        encoded?.let { return it }
        val bitmap = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888)
        try {
            bitmap.copyPixelsFromBuffer(ByteBuffer.wrap(pixels))
            val output = ByteArrayOutputStream()
            return if (bitmap.compress(Bitmap.CompressFormat.JPEG, 76, output)) {
                output.toByteArray().also { encoded = it }
            } else null
        } finally {
            bitmap.recycle()
        }
    }
}
