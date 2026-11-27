package io.github.blancatora.orionekox.runtime

import android.Manifest
import android.app.Activity
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioFocusRequest
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.AudioTrack
import android.media.MediaRecorder
import android.media.audiofx.AcousticEchoCanceler
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.github.blancatora.orionekox.runtime.assistant.OxSystemAssistant
import io.github.blancatora.orionekox.runtime.wake.OxWakeMicrophone
import io.github.blancatora.orionekox.runtime.wake.OxWakeRuntime
import java.util.concurrent.Executors
import kotlin.math.max

/** 录音及播放由本次前台操作持有。停止后，迟到的音频帧不会进入下一轮。 */
class OxVoiceAudio(private val activity: Activity, messenger: BinaryMessenger) {
    private val channel = MethodChannel(messenger, "orionekox/voice-audio")
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private val audio = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build()
    private var active: Job? = null
    private var permission: Pair<String, MethodChannel.Result>? = null
    private var permissionDialog = false
    private var closed = false

    private class Job(val ticket: String, val recording: Boolean, var result: MethodChannel.Result?) {
        @Volatile var live = true
        var releaseFocus: (() -> Unit)? = null
        val waiting = mutableListOf<MethodChannel.Result>()
    }

    private class DeviceLockedException : IllegalStateException()

    init { channel.setMethodCallHandler(::handle) }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val ticket = call.argument<String>("ticket")
        if (closed || ticket.isNullOrEmpty()) {
            result.error("VOICE_CLOSED", "音频操作已结束。", null)
            return
        }
        when (call.method) {
            "capture" -> {
                if (OxSystemAssistant.isLocked(activity)) {
                    result.error("VOICE_LOCKED", UNLOCK_TO_RECORD, null)
                } else if (active != null || permissionDialog) {
                    result.error("VOICE_BUSY", "系统音频操作仍在进行。", null)
                } else if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
                    permission = ticket to result
                    permissionDialog = true
                    activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), RECORD_PERMISSION)
                } else start(ticket, true, result) { job -> capture(job) }
            }
            "play" -> {
                val samples = call.argument<ByteArray>("pcm")
                val channels = call.argument<Int>("channels") ?: 0
                val rate = call.argument<Int>("rate") ?: 0
                if (samples == null || channels !in 1..2 || rate !in 8000..96000 || samples.isEmpty() ||
                    samples.size > 16 * 1024 * 1024 || samples.size % (channels * 2) != 0) {
                    result.error("VOICE_FORMAT", "无法播放此音频格式。", null)
                } else start(ticket, false, result) { play(it, samples, rate, channels) }
            }
            "endCapture", "cancel" -> {
                val job = active
                if (call.method == "cancel" && permission?.first == ticket) {
                    permission?.second?.error("VOICE_CANCELLED", "录音已取消。", null)
                    permission = null
                }
                if (job != null && job.ticket == ticket && (job.recording || call.method == "cancel")) {
                    job.waiting += result
                    job.live = false
                } else result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    fun permissionResult(requestCode: Int, results: IntArray): Boolean {
        if (requestCode != RECORD_PERMISSION) return false
        permissionDialog = false
        val pending = permission ?: return true
        permission = null
        if (!closed && results.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            start(pending.first, true, pending.second) { capture(it) }
        } else pending.second.error("VOICE_PERMISSION", "没有麦克风权限，可在系统设置中授权后重试。", null)
        return true
    }

    private fun start(ticket: String, recording: Boolean, result: MethodChannel.Result, run: (Job) -> Unit) {
        if (active != null || permissionDialog || closed) {
            result.error("VOICE_BUSY", "系统音频设备仍在使用。", null)
            return
        }
        if (recording && OxSystemAssistant.isLocked(activity)) {
            result.error("VOICE_LOCKED", UNLOCK_TO_RECORD, null)
            return
        }
        OxWakeRuntime.pauseForChat(activity)
        val job = Job(ticket, recording, result)
        active = job
        val focus = AudioManager.OnAudioFocusChangeListener { change ->
            main.post {
                if (change < 0 && active === job && job.live) {
                    lose(job, "音频焦点已转移，语音已停止。")
                }
            }
        }
        try {
            val granted = if (Build.VERSION.SDK_INT >= 26) {
                val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                    .setAudioAttributes(attributes).setOnAudioFocusChangeListener(focus, main).build()
                job.releaseFocus = { audio.abandonAudioFocusRequest(request) }
                audio.requestAudioFocus(request)
            } else {
                @Suppress("DEPRECATION")
                job.releaseFocus = { audio.abandonAudioFocus(focus) }
                @Suppress("DEPRECATION")
                audio.requestAudioFocus(focus, AudioManager.STREAM_MUSIC, AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
            }
            if (granted != AudioManager.AUDIOFOCUS_REQUEST_GRANTED) {
                finish(job, "系统未授予音频焦点。")
                return
            }
            worker.execute {
                val error = try {
                    if (job.live) run(job)
                    null
                } catch (_: DeviceLockedException) {
                    UNLOCK_TO_RECORD
                } catch (_: SecurityException) {
                    "麦克风权限已被系统收回。"
                } catch (_: Exception) {
                    if (job.recording) "录音设备不可用。" else "播放设备不可用。"
                }
                main.post { finish(job, error) }
            }
        } catch (_: Exception) {
            finish(job, "无法打开系统音频设备。")
        }
    }

    private fun capture(job: Job) {
        check(OxWakeMicrophone.acquireChat())
        try {
            if (job.live) record(job)
        } finally {
            OxWakeMicrophone.release()
        }
    }

    private fun record(job: Job) {
        if (OxSystemAssistant.isLocked(activity)) throw DeviceLockedException()
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            throw SecurityException("RECORD_AUDIO")
        }
        val min = AudioRecord.getMinBufferSize(16000, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
        require(min > 0)
        val input = AudioRecord(MediaRecorder.AudioSource.VOICE_COMMUNICATION, 16000,
            AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT, max(min, 6400))
        var echo: AcousticEchoCanceler? = null
        try {
            check(input.state == AudioRecord.STATE_INITIALIZED)
            echo = try {
                if (AcousticEchoCanceler.isAvailable()) AcousticEchoCanceler.create(input.audioSessionId)?.also { it.enabled = true } else null
            } catch (_: RuntimeException) { null }
            val echoOn = echo?.enabled == true
            if (!job.live) return
            if (OxSystemAssistant.isLocked(activity)) throw DeviceLockedException()
            input.startRecording()
            check(input.recordingState == AudioRecord.RECORDSTATE_RECORDING)
            val startupDeadline = SystemClock.elapsedRealtime() + 8000
            var received = false
            val block = ByteArray(640)
            while (job.live) {
                val count = input.read(block, 0, block.size, AudioRecord.READ_NON_BLOCKING)
                if (count < 0) error("AudioRecord read")
                if (count == 0) {
                    check(received || SystemClock.elapsedRealtime() < startupDeadline)
                    SystemClock.sleep(8)
                    continue
                }
                received = true
                val frame = block.copyOf(count)
                main.post {
                    if (active === job && job.live) {
                        job.result?.success(mapOf("aec" to echoOn, "rate" to 16000))
                        job.result = null
                        channel.invokeMethod("frame", mapOf("ticket" to job.ticket, "pcm" to frame))
                    }
                }
            }
        } finally {
            try { if (input.recordingState == AudioRecord.RECORDSTATE_RECORDING) input.stop() } finally {
                echo?.release()
                input.release()
            }
        }
    }

    private fun play(job: Job, pcm: ByteArray, rate: Int, channels: Int) {
        val mask = if (channels == 1) AudioFormat.CHANNEL_OUT_MONO else AudioFormat.CHANNEL_OUT_STEREO
        val min = AudioTrack.getMinBufferSize(rate, mask, AudioFormat.ENCODING_PCM_16BIT)
        require(min > 0)
        val buffer = max(min, 4096)
        val shortClip = pcm.size <= buffer
        val track = AudioTrack.Builder().setAudioAttributes(attributes)
            .setAudioFormat(AudioFormat.Builder().setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                .setSampleRate(rate).setChannelMask(mask).build())
            .setBufferSizeInBytes(if (shortClip) pcm.size else buffer)
            .setTransferMode(if (shortClip) AudioTrack.MODE_STATIC else AudioTrack.MODE_STREAM).build()
        try {
            var offset = 0
            if (shortClip) {
                check(track.state == AudioTrack.STATE_NO_STATIC_DATA)
                offset = track.write(pcm, 0, pcm.size, AudioTrack.WRITE_BLOCKING)
                check(offset == pcm.size)
            }
            check(track.state == AudioTrack.STATE_INITIALIZED)
            track.play()
            val frames = pcm.size / (channels * 2)
            val deadline = SystemClock.elapsedRealtime() + frames * 1000L / rate + 8000L
            while (job.live && (track.playbackHeadPosition.toLong() and 0xffffffffL) < frames) {
                check(SystemClock.elapsedRealtime() < deadline)
                if (offset < pcm.size) {
                    val count = track.write(pcm, offset, minOf(pcm.size - offset, 8192), AudioTrack.WRITE_NON_BLOCKING)
                    check(count >= 0)
                    offset += count
                    if (count > 0) continue
                }
                SystemClock.sleep(8)
            }
        } finally {
            try {
                if (track.playState == AudioTrack.PLAYSTATE_PLAYING) track.pause()
                if (!shortClip) track.flush()
            } finally { track.release() }
        }
    }

    private fun lose(job: Job, reason: String) {
        job.live = false
        channel.invokeMethod("lost", mapOf("ticket" to job.ticket, "reason" to reason))
    }

    private fun finish(job: Job, error: String?) {
        if (active !== job) return
        active = null
        val wasLive = job.live
        job.live = false
        try {
            job.releaseFocus?.invoke()
        } catch (_: RuntimeException) { }
        if (error != null && wasLive) {
            if (job.result != null) job.result?.error("VOICE_AUDIO", error, null)
            else channel.invokeMethod("lost", mapOf("ticket" to job.ticket, "reason" to error))
        } else if (job.recording && job.result != null) {
            job.result?.error("VOICE_CANCELLED", "录音已取消。", null)
        } else job.result?.success(null)
        job.waiting.forEach { it.success(null) }
        job.waiting.clear()
    }

    fun stop() {
        permission?.second?.error("VOICE_CANCELLED", "录音已取消。", null)
        permission = null
        active?.takeIf { it.live }?.let { lose(it, "应用已离开前台，语音已停止。") }
    }

    fun close() {
        stop()
        closed = true
        channel.setMethodCallHandler(null)
        worker.shutdown()
    }

    companion object {
        private const val RECORD_PERMISSION = 0x4f56
        private const val UNLOCK_TO_RECORD = "解锁设备后才能开始录音。"
    }
}
