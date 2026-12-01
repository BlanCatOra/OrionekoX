package io.github.blancatora.orionekox.runtime.assistant

import android.content.Context
import android.graphics.Canvas
import android.graphics.Paint
import android.util.AttributeSet
import android.view.View
import io.github.blancatora.orionekox.R
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

internal class OxAssistantVoiceMeter(context: Context, attrs: AttributeSet) : View(context, attrs) {
    private val paint = Paint(Paint.ANTI_ALIAS_FLAG).apply {
        color = context.getColor(R.color.ox_assistant_accent)
    }
    private val samples = FloatArray(14)

    fun update(levels: List<*>?) {
        val tail = levels.orEmpty().takeLast(samples.size)
        samples.fill(0f)
        tail.forEachIndexed { index, value ->
            val level = (value as? Number)?.toFloat() ?: 0f
            samples[samples.size - tail.size + index] = if (level.isFinite()) level.coerceIn(0f, 1f) else 0f
        }
        invalidate()
    }

    override fun onDraw(canvas: Canvas) {
        super.onDraw(canvas)
        val step = width.toFloat() / samples.size
        val density = resources.displayMetrics.density
        val bar = min(3 * density, step / 2)
        val center = height / 2f
        samples.forEachIndexed { index, level ->
            val x = step * (index + 0.5f)
            val reach = max(density, sqrt(level) * center * 0.82f)
            paint.alpha = (98 + 157 * level).toInt()
            canvas.drawRoundRect(x - bar, center - reach, x + bar, center + reach, bar, bar, paint)
        }
    }
}
