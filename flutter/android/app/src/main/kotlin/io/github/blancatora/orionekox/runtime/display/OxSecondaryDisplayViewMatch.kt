package io.github.blancatora.orionekox.runtime.display

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import kotlin.math.abs
import kotlin.math.roundToInt

internal fun secondaryDisplayViewMatches(before: ByteArray, after: ByteArray, contacts: FloatArray): Boolean {
    if (before.contentEquals(after)) return true
    val options = BitmapFactory.Options().apply { inSampleSize = 4 }
    val reference = BitmapFactory.decodeByteArray(before, 0, before.size, options) ?: return false
    try {
        val current = BitmapFactory.decodeByteArray(after, 0, after.size, options) ?: return false
        try {
            if (reference.width != current.width || reference.height != current.height) return false
            return contacts.indices.step(2).all { index ->
                patchMatches(reference, current, contacts[index], contacts[index + 1])
            }
        } finally {
            current.recycle()
        }
    } finally {
        reference.recycle()
    }
}

private fun patchMatches(reference: Bitmap, current: Bitmap, x: Float, y: Float): Boolean {
    val centerX = (x * (reference.width - 1)).roundToInt()
    val centerY = (y * (reference.height - 1)).roundToInt()
    // 采样后横向保留图标两侧的内容，纵向覆盖触点所在的控件行。
    val left = maxOf(0, centerX - 22)
    val top = maxOf(0, centerY - 10)
    val width = minOf(reference.width, centerX + 23) - left
    val height = minOf(reference.height, centerY + 11) - top
    val before = IntArray(width * height)
    val after = IntArray(width * height)
    reference.getPixels(before, 0, width, left, top, width, height)
    current.getPixels(after, 0, width, left, top, width, height)
    var changed = 0
    for (index in before.indices) {
        val a = before[index]
        val b = after[index]
        val delta = abs((a shr 16 and 255) - (b shr 16 and 255)) +
            abs((a shr 8 and 255) - (b shr 8 and 255)) + abs((a and 255) - (b and 255))
        // 容许 JPEG 色差和少量边缘像素波动。
        if (delta >= 60 && ++changed >= 6) return false
    }
    return true
}
