package io.github.blancatora.orionekox.runtime

import android.content.Context
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMetadataRetriever
import android.media.MediaPlayer
import android.os.Build
import android.os.Handler
import android.os.HandlerThread
import android.os.ParcelFileDescriptor
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.ArrayBlockingQueue
import java.util.concurrent.RejectedExecutionException
import java.util.concurrent.ThreadPoolExecutor
import java.util.concurrent.TimeUnit
import kotlin.math.abs
import kotlin.math.ceil
import kotlin.math.floor
import kotlin.math.roundToInt

internal class OxWorkspaceAudioRuntime(private val context: Context) {
    private data class Source(val digest: String, val bytes: Long)
    private data class Track(val index: Int, val mime: String, val format: MediaFormat)
    private data class Visibility(val foreground: Boolean, val generation: Long)
    private data class PlaybackStatus(val positionMs: Int, val durationMs: Int, val playing: Boolean) {
        fun payload() = mapOf("positionMs" to positionMs, "durationMs" to durationMs, "playing" to playing)
    }

    private enum class Problem(val code: String, val message: String) {
        ARGUMENTS("WORKSPACE_AUDIO_ARGUMENTS", "无法读取音频请求。"),
        ORIGINAL("WORKSPACE_AUDIO_ORIGINAL", "无法读取音频原件，请重新导入。"),
        FORMAT("WORKSPACE_AUDIO_FORMAT", "无法解码此音频格式。"),
        RANGE("WORKSPACE_AUDIO_RANGE", "播放位置或识别范围超出音频时长。"),
        DECODE("WORKSPACE_AUDIO_DECODE", "无法读取所选音频片段。"),
        LIMIT("WORKSPACE_AUDIO_LIMIT", "读取音频片段超过处理上限。"),
        PLAYBACK("WORKSPACE_AUDIO_PLAYBACK", "无法播放这段音频。"),
        BUSY("WORKSPACE_AUDIO_BUSY", "已有音频片段正在处理，请稍后重试。"),
        CANCELED("WORKSPACE_AUDIO_CANCELED", "音频操作已取消。"),
    }

    private class Failed(val problem: Problem) : Exception()

    private val decoder = ThreadPoolExecutor(
        1, 1, 0, TimeUnit.MILLISECONDS, ArrayBlockingQueue(4),
    ) { work -> Thread(work, "ox-workspace-audio-decode") }
    private var player: PlayerQueue? = null
    @Volatile private var visibility = Visibility(false, 0)
    @Volatile private var closed = false

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            if (closed) throw Failed(Problem.CANCELED)
            val args = call.arguments as? Map<*, *> ?: throw Failed(Problem.ARGUMENTS)
            when (call.method) {
                "workspaceAudioInfo" -> {
                    val source = parseSource(args)
                    submit(result) {
                        withTrack(source) { _, track, fd ->
                            mapOf("durationMs" to durationMs(track, fd, source.bytes))
                        }
                    }
                }
                "workspaceAudioPcm" -> {
                    val source = parseSource(args)
                    val startMs = timestamp(args["startMs"])
                    val endMs = timestamp(args["endMs"])
                    if (endMs - startMs !in 1..MAX_SLICE_MS) throw Failed(Problem.RANGE)
                    submit(result) { decode(source, startMs, endMs) }
                }
                "playWorkspaceAudio" -> {
                    val source = parseSource(args)
                    val startMs = timestamp(args["startMs"])
                    val ticket = ticket(args)
                    val requested = visibility
                    if (!requested.foreground) throw Failed(Problem.CANCELED)
                    val queue = player ?: PlayerQueue().also { player = it }
                    queue.play(source, ticket, startMs, requested, result)
                }
                "workspaceAudioPlayback" -> {
                    val ticket = ticket(args)
                    val queue = player
                    if (queue == null) result.success(null) else queue.status(ticket, result)
                }
                "stopWorkspaceAudio" -> {
                    val ticket = ticket(args)
                    val queue = player
                    if (queue == null) result.success(null) else queue.stop(ticket, result)
                }
                else -> result.notImplemented()
            }
        } catch (error: Failed) {
            reject(result, error.problem)
        }
    }

    fun setVisible(foreground: Boolean) {
        if (closed || visibility.foreground == foreground) return
        visibility = Visibility(foreground, visibility.generation + 1)
        if (!foreground) player?.cancelPlayback()
    }

    fun close() {
        if (closed) return
        closed = true
        decoder.shutdownNow().forEach { (it as DecodeTask).cancel() }
        player?.close()
        player = null
    }

    private fun reject(result: MethodChannel.Result, problem: Problem) =
        result.error(problem.code, problem.message, null)

    private fun number(value: Any?): Long? = when (value) {
        is Int -> value.toLong()
        is Long -> value
        else -> null
    }

    private fun parseSource(args: Map<*, *>): Source {
        val digest = args["digest"] as? String ?: throw Failed(Problem.ARGUMENTS)
        val bytes = number(args["byteCount"]) ?: throw Failed(Problem.ARGUMENTS)
        if (!DIGEST.matches(digest) || bytes !in 1L..OxWorkspaceFileDocument.MAX_BYTES) {
            throw Failed(Problem.ARGUMENTS)
        }
        return Source(digest, bytes)
    }

    private fun timestamp(value: Any?): Int {
        val millis = number(value) ?: throw Failed(Problem.ARGUMENTS)
        if (millis !in 0L..Int.MAX_VALUE.toLong()) throw Failed(Problem.ARGUMENTS)
        return millis.toInt()
    }

    private fun ticket(args: Map<*, *>): String =
        (args["ticket"] as? String)?.takeIf { it.length in 1..128 && it.isNotBlank() }
            ?: throw Failed(Problem.ARGUMENTS)

    private fun openOriginal(source: Source): ParcelFileDescriptor {
        try {
            val root = File(context.filesDir.canonicalFile, "oxworkspace-documents")
            val file = File(root, source.digest)
            if (file.canonicalFile != file) throw Failed(Problem.ORIGINAL)
            var flags = OsConstants.O_RDONLY or OsConstants.O_NOFOLLOW or OsConstants.O_NONBLOCK
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) flags = flags or OsConstants.O_CLOEXEC
            val fd = Os.open(file.path, flags, 0)
            try {
                val stat = Os.fstat(fd)
                if (!OsConstants.S_ISREG(stat.st_mode) || stat.st_size != source.bytes ||
                    file.canonicalFile != file
                ) {
                    throw Failed(Problem.ORIGINAL)
                }
                return ParcelFileDescriptor.dup(fd)
            } finally {
                Os.close(fd)
            }
        } catch (_: ErrnoException) {
            throw Failed(Problem.ORIGINAL)
        } catch (_: IOException) {
            throw Failed(Problem.ORIGINAL)
        } catch (_: SecurityException) {
            throw Failed(Problem.ORIGINAL)
        }
    }

    private inner class DecodeTask(
        private val result: MethodChannel.Result,
        private val action: () -> Any,
    ) : Runnable {
        fun cancel() = reject(result, Problem.CANCELED)

        override fun run() {
            val value = try {
                checkWorker()
                action().also { checkWorker() }
            } catch (error: Failed) {
                reject(result, error.problem)
                return
            } catch (_: Exception) {
                reject(result, if (closed) Problem.CANCELED else Problem.DECODE)
                return
            }
            result.success(value)
        }
    }

    private fun submit(result: MethodChannel.Result, action: () -> Any) {
        try {
            decoder.execute(DecodeTask(result, action))
        } catch (_: RejectedExecutionException) {
            reject(result, if (closed) Problem.CANCELED else Problem.BUSY)
        }
    }

    private fun checkWorker() {
        if (closed || Thread.currentThread().isInterrupted) throw Failed(Problem.CANCELED)
    }

    private fun <T> withTrack(
        source: Source,
        read: (MediaExtractor, Track, ParcelFileDescriptor) -> T,
    ): T = openOriginal(source).use { fd ->
        val extractor = MediaExtractor()
        try {
            try {
                extractor.setDataSource(fd.fileDescriptor, 0L, source.bytes)
            } catch (_: IOException) {
                throw Failed(Problem.FORMAT)
            }
            val count = extractor.trackCount.coerceAtMost(64)
            for (index in 0 until count) {
                val format = extractor.getTrackFormat(index)
                val mime = format.getString(MediaFormat.KEY_MIME)
                if (mime?.startsWith("audio/") == true) {
                    return@use read(extractor, Track(index, mime, format), fd)
                }
            }
            throw Failed(Problem.FORMAT)
        } finally {
            extractor.release()
        }
    }

    private fun durationMs(track: Track, fd: ParcelFileDescriptor, bytes: Long): Int {
        val micros = if (track.format.containsKey(MediaFormat.KEY_DURATION)) {
            track.format.getLong(MediaFormat.KEY_DURATION)
        } else {
            0L
        }
        val millis = if (micros > 0) {
            (micros / 1000).coerceAtLeast(1)
        } else {
            val metadata = MediaMetadataRetriever()
            try {
                metadata.setDataSource(fd.fileDescriptor, 0L, bytes)
                metadata.extractMetadata(MediaMetadataRetriever.METADATA_KEY_DURATION)?.toLongOrNull() ?: 0L
            } finally {
                metadata.release()
            }
        }
        if (millis !in 1L..Int.MAX_VALUE.toLong()) throw Failed(Problem.FORMAT)
        return millis.toInt()
    }

    private fun decode(source: Source, startMs: Int, endMs: Int): ByteArray =
        withTrack(source) { extractor, track, fd ->
            if (endMs > durationMs(track, fd, source.bytes)) throw Failed(Problem.RANGE)
            val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(18)
            validateTrackLayout(track.format)
            extractor.selectTrack(track.index)
            extractor.seekTo((startMs * 1000L - PREROLL_US).coerceAtLeast(0), MediaExtractor.SEEK_TO_PREVIOUS_SYNC)
            val codec = try {
                MediaCodec.createDecoderByType(track.mime)
            } catch (_: IOException) {
                throw Failed(Problem.FORMAT)
            } catch (_: IllegalArgumentException) {
                throw Failed(Problem.FORMAT)
            }
            try {
                codec.configure(track.format, null, null, 0)
                codec.start()
                decodeSlice(extractor, codec, OxAudioPcmSlice(startMs, endMs), endMs * 1000L, deadline)
            } finally {
                codec.release()
            }
        }

    private fun decodeSlice(
        extractor: MediaExtractor,
        codec: MediaCodec,
        slice: OxAudioPcmSlice,
        endUs: Long,
        deadline: Long,
    ): ByteArray {
        val info = MediaCodec.BufferInfo()
        var pendingInput = true
        var packets = 0
        var decodedUs = 0L
        var output: OxAudioPcmFormat? = null
        while (!slice.filled) {
            checkWorker()
            if (System.nanoTime() - deadline >= 0) throw Failed(Problem.LIMIT)
            var fedInput = false
            if (pendingInput) {
                val index = codec.dequeueInputBuffer(0)
                if (index >= 0) {
                    fedInput = true
                    val timeUs = extractor.sampleTime
                    if (extractor.sampleTrackIndex < 0 || timeUs > endUs + PREROLL_US) {
                        codec.queueInputBuffer(index, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
                        pendingInput = false
                    } else {
                        if (++packets > MAX_PACKETS) throw Failed(Problem.LIMIT)
                        val flags = extractor.sampleFlags
                        if (flags and MediaExtractor.SAMPLE_FLAG_ENCRYPTED != 0) {
                            throw Failed(Problem.FORMAT)
                        }
                        val input = codec.getInputBuffer(index) ?: throw Failed(Problem.DECODE)
                        input.clear()
                        val size = extractor.readSampleData(input, 0)
                        if (size !in 1..input.capacity()) throw Failed(Problem.DECODE)
                        val partial = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                            flags and MediaExtractor.SAMPLE_FLAG_PARTIAL_FRAME != 0
                        ) MediaCodec.BUFFER_FLAG_PARTIAL_FRAME else 0
                        codec.queueInputBuffer(index, 0, size, timeUs, partial)
                        extractor.advance()
                    }
                }
            }
            val index = codec.dequeueOutputBuffer(info, if (fedInput) 0 else 5_000)
            if (index == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED) {
                output = pcmFormat(codec.outputFormat)
            } else if (index >= 0) {
                try {
                    if (info.size > 0 && info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG == 0) {
                        val format = output ?: pcmFormat(codec.getOutputFormat(index)).also { output = it }
                        val buffer = codec.getOutputBuffer(index) ?: throw Failed(Problem.DECODE)
                        if (info.offset < 0 || info.size > buffer.capacity() - info.offset ||
                            info.size % format.frameBytes != 0
                        ) {
                            throw Failed(Problem.DECODE)
                        }
                        decodedUs += (info.size / format.frameBytes) * 1000000L / format.sampleRate
                        if (decodedUs > MAX_DECODED_US) throw Failed(Problem.LIMIT)
                        buffer.limit(info.offset + info.size)
                        buffer.position(info.offset)
                        slice.append(buffer.slice().order(ByteOrder.nativeOrder()), format, info.presentationTimeUs)
                    }
                } finally {
                    codec.releaseOutputBuffer(index, false)
                }
                if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) break
            }
        }
        return slice.finish() ?: throw Failed(Problem.DECODE)
    }

    private fun validateTrackLayout(format: MediaFormat) {
        if ((format.containsKey(MediaFormat.KEY_SAMPLE_RATE) &&
                format.getInteger(MediaFormat.KEY_SAMPLE_RATE) !in 4000..192000) ||
            (format.containsKey(MediaFormat.KEY_CHANNEL_COUNT) &&
                format.getInteger(MediaFormat.KEY_CHANNEL_COUNT) !in 1..8)
        ) throw Failed(Problem.FORMAT)
    }

    private fun pcmFormat(format: MediaFormat): OxAudioPcmFormat {
        val rate = format.getInteger(MediaFormat.KEY_SAMPLE_RATE)
        val channels = format.getInteger(MediaFormat.KEY_CHANNEL_COUNT)
        val encoding = if (format.containsKey(MediaFormat.KEY_PCM_ENCODING)) {
            format.getInteger(MediaFormat.KEY_PCM_ENCODING)
        } else {
            AudioFormat.ENCODING_PCM_16BIT
        }
        if (rate !in 4000..192000 || channels !in 1..8) throw Failed(Problem.FORMAT)
        val pcm = if (encoding == AudioFormat.ENCODING_DEFAULT) AudioFormat.ENCODING_PCM_16BIT else encoding
        return OxAudioPcmFormat.create(rate, channels, pcm) ?: throw Failed(Problem.FORMAT)
    }

    private class Session(
        val ticket: String,
        val visibility: Visibility,
        val player: MediaPlayer,
        val startMs: Int,
        var starting: MethodChannel.Result?,
    ) {
        var durationMs = 0
        var timeout: Runnable? = null
    }

    private inner class PlayerQueue {
        private val thread = HandlerThread("ox-workspace-audio-player").apply { start() }
        private val handler = Handler(thread.looper)
        private var active: Session? = null
        private var finished: Pair<String, PlaybackStatus>? = null

        fun play(
            source: Source,
            ticket: String,
            startMs: Int,
            requested: Visibility,
            result: MethodChannel.Result,
        ) {
            handler.post {
                if (!stillVisible(requested)) {
                    reject(result, Problem.CANCELED)
                    return@post
                }
                val session = try {
                    openOriginal(source).use { fd ->
                        val media = MediaPlayer()
                        try {
                            media.setAudioAttributes(AudioAttributes.Builder()
                                .setUsage(AudioAttributes.USAGE_MEDIA)
                                .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH)
                                .build())
                            media.setDataSource(fd.fileDescriptor, 0L, source.bytes)
                            Session(ticket, requested, media, startMs, result)
                        } catch (error: Exception) {
                            media.release()
                            throw error
                        }
                    }
                } catch (error: Failed) {
                    reject(result, error.problem)
                    return@post
                } catch (_: Exception) {
                    reject(result, Problem.PLAYBACK)
                    return@post
                }
                if (!stillVisible(requested)) {
                    session.player.release()
                    reject(result, Problem.CANCELED)
                    return@post
                }
                dismiss(Problem.CANCELED)
                finished = null
                active = session
                prepare(session)
            }
        }

        private fun stillVisible(requested: Visibility): Boolean =
            !closed && requested.foreground && visibility == requested

        private fun prepare(session: Session) {
            val media = session.player
            media.setOnPreparedListener { advance(session) { prepared(session) } }
            media.setOnSeekCompleteListener { advance(session) { start(session) } }
            media.setOnErrorListener { _, _, _ ->
                if (active === session) dismiss(Problem.PLAYBACK)
                true
            }
            media.setOnCompletionListener {
                if (active === session) {
                    if (stillVisible(session.visibility) && session.starting == null) {
                        finished = session.ticket to PlaybackStatus(session.durationMs, session.durationMs, false)
                        dismiss()
                    } else {
                        dismiss(Problem.CANCELED)
                    }
                }
            }
            val timeout = Runnable { if (active === session) dismiss(Problem.PLAYBACK) }
            session.timeout = timeout
            handler.postDelayed(timeout, 15_000)
            advance(session) { media.prepareAsync() }
        }

        private fun advance(session: Session, action: () -> Unit) {
            if (active !== session) return
            if (!stillVisible(session.visibility)) {
                dismiss(Problem.CANCELED)
                return
            }
            try {
                action()
            } catch (error: Failed) {
                dismiss(error.problem)
            } catch (_: Exception) {
                dismiss(Problem.PLAYBACK)
            }
        }

        private fun prepared(session: Session) {
            val media = session.player
            val duration = media.duration
            if (duration <= 0 || media.trackInfo.none { it.trackType == MediaPlayer.TrackInfo.MEDIA_TRACK_TYPE_AUDIO }) {
                throw Failed(Problem.FORMAT)
            }
            if (session.startMs >= duration) throw Failed(Problem.RANGE)
            session.durationMs = duration
            if (session.startMs == 0) {
                start(session)
            } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                media.seekTo(session.startMs.toLong(), MediaPlayer.SEEK_CLOSEST)
            } else {
                @Suppress("DEPRECATION")
                media.seekTo(session.startMs)
            }
        }

        private fun start(session: Session) {
            val result = session.starting ?: return
            val media = session.player
            media.start()
            val position = media.currentPosition.coerceIn(0, session.durationMs)
            if (!stillVisible(session.visibility)) throw Failed(Problem.CANCELED)
            session.timeout?.let(handler::removeCallbacks)
            session.timeout = null
            session.starting = null
            result.success(PlaybackStatus(position, session.durationMs, true).payload())
        }

        fun status(ticket: String, result: MethodChannel.Result) {
            handler.post {
                val session = active
                if (session?.ticket == ticket && stillVisible(session.visibility) && session.starting == null) {
                    val status = try {
                        PlaybackStatus(
                            session.player.currentPosition.coerceIn(0, session.durationMs),
                            session.durationMs,
                            session.player.isPlaying,
                        )
                    } catch (_: Exception) {
                        dismiss(Problem.PLAYBACK)
                        null
                    }
                    result.success(status?.payload())
                } else {
                    result.success(finished?.takeIf { it.first == ticket }?.second?.payload())
                }
            }
        }

        fun stop(ticket: String, result: MethodChannel.Result) {
            handler.post {
                if (active?.ticket == ticket) dismiss(Problem.CANCELED)
                if (finished?.first == ticket) finished = null
                result.success(null)
            }
        }

        fun cancelPlayback() {
            handler.post {
                dismiss(Problem.CANCELED)
                finished = null
            }
        }

        fun close() {
            cancelPlayback()
            handler.post { thread.quit() }
        }

        private fun dismiss(problem: Problem = Problem.PLAYBACK) {
            val session = active ?: return
            active = null
            session.timeout?.let(handler::removeCallbacks)
            runCatching { session.player.release() }
            session.starting?.let { reject(it, problem) }
            session.starting = null
        }
    }

    private companion object {
        val DIGEST = Regex("[0-9a-f]{64}")
        const val MAX_SLICE_MS = 30_000
        const val MAX_DECODED_US = 42_000_000L
        const val MAX_PACKETS = 32_768
        const val PREROLL_US = 250_000L
    }
}

internal class OxAudioPcmFormat private constructor(
    val sampleRate: Int,
    private val channels: Int,
    private val encoding: Int,
    private val sampleBytes: Int,
) {
    val frameBytes = channels * sampleBytes

    fun mono(buffer: ByteBuffer, frame: Int): Double {
        var sum = 0.0
        val offset = frame * frameBytes
        for (channel in 0 until channels) {
            val at = offset + channel * sampleBytes
            sum += when (encoding) {
                AudioFormat.ENCODING_PCM_8BIT -> ((buffer.get(at).toInt() and 255) - 128) * 256.0
                AudioFormat.ENCODING_PCM_16BIT -> buffer.getShort(at).toDouble()
                AudioFormat.ENCODING_PCM_24BIT_PACKED -> {
                    val first = buffer.get(at).toInt() and 255
                    val second = buffer.get(at + 1).toInt() and 255
                    val third = buffer.get(at + 2).toInt()
                    ((third shl 16) or (second shl 8) or first) / 256.0
                }
                AudioFormat.ENCODING_PCM_32BIT -> buffer.getInt(at) / 65536.0
                else -> buffer.getFloat(at).let { if (it.isFinite()) it.coerceIn(-1f, 1f) * 32768.0 else 0.0 }
            }
        }
        return sum / channels
    }

    companion object {
        fun create(rate: Int, channels: Int, encoding: Int): OxAudioPcmFormat? {
            val bytes = when (encoding) {
                AudioFormat.ENCODING_PCM_8BIT -> 1
                AudioFormat.ENCODING_PCM_16BIT -> 2
                AudioFormat.ENCODING_PCM_24BIT_PACKED -> 3
                AudioFormat.ENCODING_PCM_32BIT, AudioFormat.ENCODING_PCM_FLOAT -> 4
                else -> return null
            }
            return OxAudioPcmFormat(rate, channels, encoding, bytes)
        }
    }
}

/** 按音轨时间戳重采样，跨缓冲区保留相邻采样点。 */
internal class OxAudioPcmSlice(startMs: Int, endMs: Int) {
    private val startUs = startMs * 1000.0
    private val frames = (endMs - startMs) * 16
    private val bytes = ByteArray(frames * 2)
    private var next = 0
    private var written = 0
    private var previous = 0.0
    private var expectedUs = Double.NaN
    private var previousRate = 0
    val filled: Boolean get() = next == frames

    fun append(buffer: ByteBuffer, format: OxAudioPcmFormat, timeUs: Long) {
        val count = buffer.remaining() / format.frameBytes
        if (count == 0) return
        val step = 1_000_000.0 / format.sampleRate
        // 解码器的时间戳以整数微秒表示，连贯的 PCM 仍沿其采样时钟推进。
        val continuous = format.sampleRate == previousRate && abs(timeUs - expectedUs) <= maxOf(2.0, step / 2)
        val first = if (continuous) expectedUs else timeUs.toDouble()
        if (!continuous) extendFinalSample(minOf(first, expectedUs))
        val origin = if (continuous) first - step else first
        next = maxOf(next, ceil((origin - startUs) / STEP_OUT_US - EPSILON).toInt().coerceIn(0, frames))
        val last = first + (count - 1) * step
        while (!filled && targetUs() <= last + EPSILON) {
            val input = ((targetUs() - first) / step).coerceIn(if (continuous) -1.0 else 0.0, count - 1.0)
            val lower = floor(input).toInt()
            val base = if (lower < 0) previous else format.mono(buffer, lower)
            val sample = if (lower == count - 1) base else {
                val upper = format.mono(buffer, lower + 1)
                base + (upper - base) * (input - lower)
            }
            put(sample)
        }
        previous = format.mono(buffer, count - 1)
        expectedUs = first + count * step
        previousRate = format.sampleRate
    }

    fun finish(): ByteArray? {
        extendFinalSample(expectedUs)
        return bytes.takeIf { written > 0 && frames - next <= MAX_TRAILING_FRAMES }
    }

    private fun targetUs() = startUs + next * STEP_OUT_US

    private fun extendFinalSample(endUs: Double) {
        while (!filled && targetUs() < endUs - EPSILON) put(previous)
    }

    private fun put(value: Double) {
        val sample = value.roundToInt().coerceIn(-32768, 32767)
        bytes[next * 2] = sample.toByte()
        bytes[next * 2 + 1] = (sample shr 8).toByte()
        next++
        written++
    }

    private companion object {
        const val STEP_OUT_US = 62.5
        const val EPSILON = 0.0001
        // 容器时长的取整和有损编码的尾帧可能没有对应的 PCM 采样点。
        const val MAX_TRAILING_FRAMES = 16 * 80
    }
}
