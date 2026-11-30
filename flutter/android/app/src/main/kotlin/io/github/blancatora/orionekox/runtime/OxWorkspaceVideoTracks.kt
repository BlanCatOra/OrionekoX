package io.github.blancatora.orionekox.runtime

import android.media.MediaExtractor
import android.media.MediaFormat
import android.os.Build
import java.nio.ByteBuffer
import java.nio.charset.CharacterCodingException
import java.nio.charset.CodingErrorAction
import java.nio.charset.StandardCharsets
import java.util.Locale
import java.util.concurrent.TimeUnit

internal object OxWorkspaceVideoTracks {
    enum class Issue { FORMAT, SUBTITLES, LIMIT }
    class Failed(val issue: Issue) : Exception()

    data class Picture(val width: Int, val height: Int, val rotation: Int) {
        private val portraitRotation get() = rotation == 90 || rotation == 270
        val displayWidth get() = if (portraitRotation) height else width
        val displayHeight get() = if (portraitRotation) width else height
        val playable get() = width in 1..8192 && height in 1..8192 && width.toLong() * height <= 4096L * 2304
    }

    data class Subtitle(val id: Int, val label: String, val trackEndUs: Long?)
    data class Video(
        val durationUs: Long,
        val hasAudio: Boolean,
        val audioDurationUs: Long?,
        val picture: Picture?,
        val tracks: List<Subtitle>,
    )

    data class Cue(val startMs: Int, val endMs: Int, val text: String) {
        fun payload() = mapOf("startMs" to startMs, "endMs" to endMs, "text" to text)
    }

    fun inspect(extractor: MediaExtractor): Video {
        val count = extractor.trackCount
        if (count > MAX_TRACKS) throw Failed(Issue.LIMIT)
        var video: MediaFormat? = null
        var durationUs = 0L
        var hasAudio = false
        var audioDurationUs: Long? = null
        val subtitles = ArrayList<Subtitle>()
        for (id in 0 until count) {
            val track = extractor.getTrackFormat(id)
            val mime = track.getString(MediaFormat.KEY_MIME).orEmpty()
            when {
                mime.startsWith("video/") -> {
                    if (video == null) video = track
                    durationUs = maxOf(durationUs, trackDuration(track) ?: 0L)
                }
                mime.startsWith("audio/") -> {
                    val length = trackDuration(track)
                    if (!hasAudio) audioDurationUs = length
                    hasAudio = true
                    durationUs = maxOf(durationUs, length ?: 0L)
                }
                mime == TX3G -> {
                    val language = track.getString(MediaFormat.KEY_LANGUAGE)
                    val label = listOfNotNull("字幕 " + (subtitles.size + 1), languageLabel(language))
                        .joinToString(" · ")
                    subtitles.add(Subtitle(id, label, trackDuration(track)))
                }
            }
        }
        val main = video ?: throw Failed(Issue.FORMAT)
        return Video(durationUs, hasAudio, audioDurationUs, picture(main), subtitles)
    }

    private fun picture(track: MediaFormat): Picture? {
        if (!track.containsKey(MediaFormat.KEY_WIDTH) || !track.containsKey(MediaFormat.KEY_HEIGHT)) return null
        val width = track.getInteger(MediaFormat.KEY_WIDTH)
        val height = track.getInteger(MediaFormat.KEY_HEIGHT)
        if (width <= 0 || height <= 0) return null
        val rotation = if (track.containsKey(MediaFormat.KEY_ROTATION)) {
            Math.floorMod(track.getInteger(MediaFormat.KEY_ROTATION), 360)
        } else {
            0
        }
        return Picture(width, height, if (rotation % 90 == 0) rotation else 0)
    }

    private fun languageLabel(value: String?): String? =
        value?.takeIf {
            LANGUAGE.matches(it) && !it.equals("und", ignoreCase = true)
        }?.let {
            Locale.forLanguageTag(it).getDisplayLanguage(Locale.SIMPLIFIED_CHINESE)
                .ifBlank { it }
        }

    internal fun trackDuration(format: MediaFormat): Long? =
        if (format.containsKey(MediaFormat.KEY_DURATION)) {
            format.getLong(MediaFormat.KEY_DURATION).takeIf { it > 0 }
        } else {
            null
        }

    fun read(
        extractor: MediaExtractor,
        subtitle: Subtitle,
        durationMs: Int,
        checkActive: () -> Unit,
    ): List<Cue> {
        val deadline = System.nanoTime() + TimeUnit.SECONDS.toNanos(10)
        val buffer = ByteBuffer.allocateDirect(MAX_SAMPLE_BYTES)
        val timeline = Timeline(durationMs)
        var packets = 0
        extractor.selectTrack(subtitle.id)
        while (extractor.sampleTrackIndex == subtitle.id) {
            checkActive()
            if (++packets > MAX_PACKETS || System.nanoTime() - deadline >= 0) throw Failed(Issue.LIMIT)
            if (extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_ENCRYPTED != 0) {
                throw Failed(Issue.SUBTITLES)
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P && extractor.sampleSize > MAX_SAMPLE_BYTES) {
                throw Failed(Issue.LIMIT)
            }
            val timeUs = extractor.sampleTime
            buffer.clear()
            val size = extractor.readSampleData(buffer, 0)
            if (size !in 0..buffer.capacity()) throw Failed(Issue.SUBTITLES)
            buffer.limit(size)
            buffer.position(0)
            timeline.append(timeUs, parseTx3g(buffer))
            extractor.advance()
        }
        return timeline.finish(subtitle.trackEndUs)
    }

    /** tx3g 的前两个字节给出文字长度，其后的样式区块由播放器处理。 */
    internal fun parseTx3g(sample: ByteBuffer): String? {
        val start = sample.position()
        val length = sample.remaining()
        if (length == 0) return null
        if (length < 2) throw Failed(Issue.SUBTITLES)
        val textBytes = ((sample.get(start).toInt() and 255) shl 8) or (sample.get(start + 1).toInt() and 255)
        if (textBytes == 0) return null
        if (textBytes > length - 2) throw Failed(Issue.SUBTITLES)
        val text = sample.duplicate().apply {
            position(start + 2)
            limit(start + 2 + textBytes)
        }
        val bom = if (textBytes >= 2) {
            ((text.get(text.position()).toInt() and 255) shl 8) or (text.get(text.position() + 1).toInt() and 255)
        } else {
            0
        }
        val charset = if (bom == 0xfeff || bom == 0xfffe) StandardCharsets.UTF_16 else StandardCharsets.UTF_8
        val parsed = try {
            charset.newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
                .decode(text)
                .toString()
        } catch (_: CharacterCodingException) {
            throw Failed(Issue.SUBTITLES)
        }
        if ('\u0000' in parsed) throw Failed(Issue.SUBTITLES)
        val normalized = parsed.removePrefix("\uFEFF").replace("\r\n", "\n").replace('\r', '\n').trim()
        if (normalized.length > MAX_CUE_CHARS) throw Failed(Issue.LIMIT)
        return normalized.takeIf(String::isNotEmpty)
    }

    /** 清屏样本也会结束上一条字幕，最后一个文字样本使用轨道的实际结束时间。 */
    internal class Timeline(durationMs: Int) {
        private val durationUs = durationMs * 1000L
        private var previous: Long? = null
        private var activeText: String? = null
        private var characters = 0
        private val cues = ArrayList<Cue>()

        fun append(timeUs: Long, text: String?) {
            val opened = previous
            if (timeUs !in -MAX_TS_US..MAX_TS_US || (opened != null && timeUs < opened)) {
                throw Failed(Issue.SUBTITLES)
            }
            if (opened != null) finishCue(opened, timeUs)
            previous = timeUs
            activeText = text
        }

        fun finish(trackEndUs: Long?): List<Cue> {
            val opened = previous
            if (opened != null && activeText != null && opened < durationUs) {
                if (trackEndUs == null || trackEndUs <= opened) throw Failed(Issue.SUBTITLES)
                finishCue(opened, trackEndUs)
            }
            return cues
        }

        private fun finishCue(startUs: Long, endUs: Long) {
            val text = activeText ?: return
            val start = (startUs.coerceIn(0, durationUs) / 1000).toInt()
            val end = (endUs.coerceIn(0, durationUs) / 1000).toInt()
            if (end <= start) return
            characters += text.length
            if (cues.size >= MAX_CUES || characters > MAX_TRACK_CHARS) throw Failed(Issue.LIMIT)
            cues.add(Cue(start, end, text))
        }
    }

    private const val TX3G = "text/3gpp-tt"
    private const val MAX_TRACKS = 64
    private const val MAX_PACKETS = 20_000
    private const val MAX_CUES = 4_096
    private const val MAX_CUE_CHARS = 4_096
    private const val MAX_TRACK_CHARS = 512 * 1024
    private const val MAX_SAMPLE_BYTES = 96 * 1024
    private const val MAX_TS_US = Int.MAX_VALUE * 1000L + 999
    private val LANGUAGE = Regex("[A-Za-z]{2,8}(?:-[A-Za-z0-9]{1,8}){0,2}")
}
