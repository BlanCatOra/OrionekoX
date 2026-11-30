package io.github.blancatora.orionekox.runtime

import android.graphics.Bitmap
import android.graphics.ImageFormat
import android.graphics.Matrix
import android.media.Image
import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Build
import java.io.ByteArrayOutputStream
import java.io.IOException
import kotlin.math.abs
import kotlin.math.roundToInt

internal object OxWorkspaceVideoFrames {
    const val MAX_FRAMES = 8
    private const val MAX_EDGE = 960
    private const val MAX_JPEG_BYTES = 256 * 1024
    private const val MAX_PACKETS = 4_800
    private const val MAX_SAMPLE_BYTES = 16 * 1024 * 1024
    private const val OUTPUT_LOOKAHEAD_FRAMES = 16
    private const val SAMPLE_COLUMNS = 24
    private const val SAMPLE_ROWS = 16
    private const val SCENE_CHANGE_SCORE = 18
    private const val SCENE_SEPARATION_US = 500_000L

    enum class Issue { FORMAT, DECODE, LIMIT }
    class Failed(val issue: Issue) : Exception()
    data class Frame(val timeMs: Int, val jpeg: ByteArray) {
        fun payload() = mapOf("timeMs" to timeMs, "jpeg" to jpeg)
    }

    internal data class Signature(val timeUs: Long, val pixels: IntArray)

    fun read(
        extractor: MediaExtractor,
        picture: OxWorkspaceVideoTracks.Picture,
        startMs: Int,
        endMs: Int,
        limit: Int,
        checkActive: () -> Unit,
    ): List<Frame> {
        if (!picture.playable) throw Failed(Issue.LIMIT)
        val track = (0 until extractor.trackCount).firstOrNull {
            extractor.getTrackFormat(it).getString(MediaFormat.KEY_MIME)?.startsWith("video/") == true
        } ?: throw Failed(Issue.FORMAT)
        val format = extractor.getTrackFormat(track)
        val mime = format.getString(MediaFormat.KEY_MIME) ?: throw Failed(Issue.FORMAT)
        if (format.containsKey(MediaFormat.KEY_MAX_INPUT_SIZE) &&
            format.getInteger(MediaFormat.KEY_MAX_INPUT_SIZE) > MAX_SAMPLE_BYTES
        ) throw Failed(Issue.LIMIT)
        format.setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible)
        extractor.selectTrack(track)

        val startUs = startMs * 1000L
        val endUs = endMs * 1000L
        val frames = ArrayList<Frame>(limit)
        val observations = ArrayList<Signature>()
        decode(extractor, format, mime, startUs, endUs, checkActive) { codec, index, timeUs ->
            if (limit == 1) {
                frames.add(encodeFrame(codec, index, timeUs, picture.rotation, checkActive))
                true
            } else {
                val image = codec.getOutputImage(index) ?: throw Failed(Issue.DECODE)
                image.use { observations.add(Signature(timeUs, Pixels(it).signature())) }
                false
            }
        }
        if (observations.isEmpty()) return frames

        // 按解码输出的显示时间选择原帧。第二遍只对选中的画面做缩放和 JPEG 编码。
        val pending = select(observations, endUs, limit).toMutableSet()
        observations.clear()
        checkActive()
        decode(extractor, format, mime, pending.min(), endUs, checkActive) { codec, index, timeUs ->
            if (pending.remove(timeUs)) {
                frames.add(encodeFrame(codec, index, timeUs, picture.rotation, checkActive))
            }
            pending.isEmpty()
        }
        if (pending.isNotEmpty()) throw Failed(Issue.DECODE)
        return frames.sortedBy { it.timeMs }
    }

    private fun decode(
        extractor: MediaExtractor,
        format: MediaFormat,
        mime: String,
        startUs: Long,
        endUs: Long,
        checkActive: () -> Unit,
        onFrame: (MediaCodec, Int, Long) -> Boolean,
    ) {
        checkActive()
        extractor.seekTo(startUs, MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
        if (extractor.sampleTrackIndex < 0) return
        val codec = try {
            MediaCodec.createDecoderByType(mime)
        } catch (_: IOException) {
            throw Failed(Issue.FORMAT)
        } catch (_: IllegalArgumentException) {
            throw Failed(Issue.FORMAT)
        }
        try {
            codec.configure(format, null, null, 0)
            codec.start()
            val info = MediaCodec.BufferInfo()
            var packets = 0
            var outputs = 0
            var afterRange = 0
            var inputEnded = false
            var inputInRange = false
            var outputInRange = false
            while (true) {
                checkActive()
                val input = if (inputEnded) -1 else codec.dequeueInputBuffer(0)
                if (input >= 0) {
                    if (extractor.sampleTrackIndex < 0) {
                        codec.queueInputBuffer(input, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        inputEnded = true
                    } else {
                        if (++packets > MAX_PACKETS) throw Failed(Issue.LIMIT)
                        val timeUs = extractor.sampleTime
                        inputInRange = inputInRange || timeUs in startUs until endUs
                        queueSample(extractor, codec, input, timeUs)
                        extractor.advance()
                    }
                }
                val output = codec.dequeueOutputBuffer(info, if (input >= 0) 0 else 5_000)
                if (output < 0) continue
                try {
                    if (info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                        if (++outputs > MAX_PACKETS) throw Failed(Issue.LIMIT)
                        val timeUs = info.presentationTimeUs
                        if (timeUs >= endUs) {
                            if (++afterRange == OUTPUT_LOOKAHEAD_FRAMES) break
                        } else {
                            afterRange = 0
                            if (timeUs >= startUs) {
                                outputInRange = true
                                if (onFrame(codec, output, timeUs)) return
                            }
                        }
                    }
                } finally {
                    codec.releaseOutputBuffer(output, false)
                }
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
            }
            if (inputInRange && !outputInRange) throw Failed(Issue.DECODE)
        } finally {
            codec.release()
        }
    }

    private fun queueSample(extractor: MediaExtractor, codec: MediaCodec, index: Int, timeUs: Long) {
        val flags = extractor.sampleFlags
        if (flags and MediaExtractor.SAMPLE_FLAG_ENCRYPTED != 0) throw Failed(Issue.FORMAT)
        val input = codec.getInputBuffer(index) ?: throw Failed(Issue.DECODE)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P &&
            extractor.sampleSize > minOf(input.capacity(), MAX_SAMPLE_BYTES)
        ) throw Failed(Issue.LIMIT)
        input.clear()
        val size = extractor.readSampleData(input, 0)
        if (size !in 1..minOf(input.capacity(), MAX_SAMPLE_BYTES)) throw Failed(Issue.DECODE)
        val partial = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            flags and MediaExtractor.SAMPLE_FLAG_PARTIAL_FRAME != 0
        ) MediaCodec.BUFFER_FLAG_PARTIAL_FRAME else 0
        codec.queueInputBuffer(index, 0, size, timeUs, partial)
    }

    internal fun select(samples: List<Signature>, endUs: Long, limit: Int): List<Long> {
        val ordered = samples.sortedBy { it.timeUs }.distinctBy { it.timeUs / 1000 }
        val first = ordered.firstOrNull() ?: return emptyList()
        val selected = arrayListOf(first.timeUs)
        val cutTimes = ArrayList<Long>()
        val cuts = ordered.zipWithNext { before, after ->
            after.timeUs to changeScore(before.pixels, after.pixels)
        }.filter { it.second >= SCENE_CHANGE_SCORE }.sortedByDescending { it.second }
        for ((time, _) in cuts) {
            if (selected.size == limit) break
            if (cutTimes.all { abs(time - it) >= SCENE_SEPARATION_US }) {
                cutTimes.add(time)
                selected.add(time)
            }
        }
        while (selected.size < minOf(limit, ordered.size)) {
            val sample = ordered.asSequence().filter { it.timeUs !in selected }.maxBy { candidate ->
                selected.fold(endUs - candidate.timeUs) { gap, time -> minOf(gap, abs(time - candidate.timeUs)) }
            }
            selected.add(sample.timeUs)
        }
        return selected.sorted()
    }

    private fun changeScore(before: IntArray, after: IntArray): Int {
        var total = 0
        for (index in before.indices) {
            val a = before[index]
            val b = after[index]
            val y = abs((a shr 16) - (b shr 16))
            val u = abs((a shr 8 and 255) - (b shr 8 and 255))
            val v = abs((a and 255) - (b and 255))
            val distance = y + (u + v) / 2
            total += distance + if (distance >= 32) 32 else 0
        }
        return total / before.size
    }

    private fun encodeFrame(
        codec: MediaCodec,
        index: Int,
        timeUs: Long,
        rotation: Int,
        checkActive: () -> Unit,
    ): Frame {
        val format = codec.getOutputFormat(index)
        val image = codec.getOutputImage(index) ?: throw Failed(Issue.DECODE)
        val bitmap = image.use { Pixels(it).bitmap(ColorMatrix.of(format), checkActive) }
        val oriented = try {
            if (rotation == 0) bitmap else {
                val matrix = Matrix().apply { setRotate(rotation.toFloat()) }
                Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, false)
            }
        } finally {
            if (rotation != 0) bitmap.recycle()
        }
        try {
            val jpeg = jpeg(oriented, checkActive)
            return Frame((timeUs / 1000).toInt(), jpeg)
        } finally {
            oriented.recycle()
        }
    }

    private fun jpeg(bitmap: Bitmap, checkActive: () -> Unit): ByteArray {
        val output = ByteArrayOutputStream(32 * 1024)
        var scaled = bitmap
        try {
            while (true) {
                for (quality in intArrayOf(84, 68, 52)) {
                    checkActive()
                    output.reset()
                    if (!scaled.compress(Bitmap.CompressFormat.JPEG, quality, output)) throw Failed(Issue.DECODE)
                    if (output.size() in 1..MAX_JPEG_BYTES) return output.toByteArray()
                }
                val width = (scaled.width * 3 / 4).coerceAtLeast(1)
                val height = (scaled.height * 3 / 4).coerceAtLeast(1)
                if (width == scaled.width && height == scaled.height) throw Failed(Issue.LIMIT)
                val smaller = Bitmap.createScaledBitmap(scaled, width, height, true)
                if (scaled !== bitmap) scaled.recycle()
                scaled = smaller
            }
        } finally {
            if (scaled !== bitmap) scaled.recycle()
        }
    }

    private class Pixels(image: Image) {
        private val crop = image.cropRect
        private val y: Plane
        private val u: Plane
        private val v: Plane

        init {
            if (image.format != ImageFormat.YUV_420_888 || crop.left < 0 || crop.top < 0 ||
                crop.right > image.width || crop.bottom > image.height || crop.isEmpty
            ) throw Failed(Issue.FORMAT)
            val planes = image.planes
            if (planes.size != 3) throw Failed(Issue.FORMAT)
            y = Plane(planes[0], crop.right - 1, crop.bottom - 1)
            u = Plane(planes[1], (crop.right - 1) / 2, (crop.bottom - 1) / 2)
            v = Plane(planes[2], (crop.right - 1) / 2, (crop.bottom - 1) / 2)
        }

        fun signature(): IntArray = IntArray(SAMPLE_COLUMNS * SAMPLE_ROWS) { index ->
            val x = crop.left + sourcePixel(index % SAMPLE_COLUMNS, SAMPLE_COLUMNS, crop.width())
            val row = crop.top + sourcePixel(index / SAMPLE_COLUMNS, SAMPLE_ROWS, crop.height())
            (y.get(x, row) shl 16) or (u.get(x / 2, row / 2) shl 8) or v.get(x / 2, row / 2)
        }

        fun bitmap(colors: ColorMatrix, checkActive: () -> Unit): Bitmap {
            val scale = minOf(1.0, MAX_EDGE.toDouble() / maxOf(crop.width(), crop.height()))
            val width = (crop.width() * scale).roundToInt().coerceAtLeast(1)
            val height = (crop.height() * scale).roundToInt().coerceAtLeast(1)
            val columns = IntArray(width) { crop.left + sourcePixel(it, width, crop.width()) }
            val rgb = IntArray(width * height)
            for (row in 0 until height) {
                if (row % 32 == 0) checkActive()
                val sourceRow = crop.top + sourcePixel(row, height, crop.height())
                val chromaRow = sourceRow / 2
                for (column in 0 until width) {
                    val x = columns[column]
                    rgb[row * width + column] = colors.rgb(y.get(x, sourceRow), u.get(x / 2, chromaRow), v.get(x / 2, chromaRow))
                }
            }
            return Bitmap.createBitmap(rgb, width, height, Bitmap.Config.ARGB_8888)
        }
    }

    private fun sourcePixel(index: Int, size: Int, sourceSize: Int) =
        ((index * 2L + 1) * sourceSize / (size * 2)).toInt()

    private class Plane(plane: Image.Plane, maxX: Int, maxY: Int) {
        private val data = plane.buffer
        private val base = data.position()
        private val rows = plane.rowStride
        private val pixels = plane.pixelStride

        init {
            val last = base + rows.toLong() * maxY + pixels.toLong() * maxX
            if (rows <= 0 || pixels <= 0 || last >= data.limit()) throw Failed(Issue.DECODE)
        }

        fun get(x: Int, y: Int) = data.get(base + y * rows + x * pixels).toInt() and 255
    }

    private class ColorMatrix(
        private val yOffset: Int,
        private val yGain: Int,
        private val redV: Int,
        private val greenU: Int,
        private val greenV: Int,
        private val blueU: Int,
    ) {
        fun rgb(y: Int, u: Int, v: Int): Int {
            val luma = (y - yOffset) * yGain + 128
            val cb = u - 128
            val cr = v - 128
            val red = ((luma + redV * cr) shr 8).coerceIn(0, 255)
            val green = ((luma - greenU * cb - greenV * cr) shr 8).coerceIn(0, 255)
            val blue = ((luma + blueU * cb) shr 8).coerceIn(0, 255)
            return (255 shl 24) or (red shl 16) or (green shl 8) or blue
        }

        companion object {
            fun of(format: MediaFormat): ColorMatrix {
                val full = format.containsKey(MediaFormat.KEY_COLOR_RANGE) &&
                    format.getInteger(MediaFormat.KEY_COLOR_RANGE) == MediaFormat.COLOR_RANGE_FULL
                val standard = if (format.containsKey(MediaFormat.KEY_COLOR_STANDARD)) {
                    format.getInteger(MediaFormat.KEY_COLOR_STANDARD)
                } else 0
                return when (standard) {
                    MediaFormat.COLOR_STANDARD_BT709 -> if (full) ColorMatrix(0, 256, 403, 48, 120, 475)
                        else ColorMatrix(16, 298, 459, 55, 136, 541)
                    MediaFormat.COLOR_STANDARD_BT2020 -> if (full) ColorMatrix(0, 256, 377, 42, 146, 482)
                        else ColorMatrix(16, 298, 430, 48, 167, 548)
                    else -> if (full) ColorMatrix(0, 256, 359, 88, 183, 454)
                        else ColorMatrix(16, 298, 409, 100, 208, 516)
                }
            }
        }
    }
}
