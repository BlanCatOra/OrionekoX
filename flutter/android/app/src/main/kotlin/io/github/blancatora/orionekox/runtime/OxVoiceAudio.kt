package io.github.blancatora.orionekox.runtime

import android.Manifest
import android.app.Activity
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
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
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.LifecycleOwner
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.github.blancatora.orionekox.runtime.assistant.OxSystemAssistant
import io.github.blancatora.orionekox.runtime.wake.OxWakeMicrophone
import io.github.blancatora.orionekox.runtime.wake.OxWakeRuntime
import java.util.concurrent.Executors
import kotlin.math.max

/** 语音轮次持有系统中断监听，录音和各段播报分别持有音频设备。 */
class OxVoiceAudio(
    private val activity: Activity,
    messenger: BinaryMessenger,
    channelName: String = "orionekox/voice-audio",
    private val canUseAudio: () -> Boolean = { true },
) {
    private val channel = MethodChannel(messenger, channelName)
    private val main = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private val audio = activity.getSystemService(Context.AUDIO_SERVICE) as AudioManager
    private val attributes = AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_MEDIA)
        .setContentType(AudioAttributes.CONTENT_TYPE_SPEECH).build()

    // 主线程更新轮次与设备状态，音频线程读取 Job.live。
    private var turn: Turn? = null
    private var active: Job? = null
    private var permissionDialog = false
    val requestingPermission: Boolean get() = permissionDialog
    private var closed = false

    private class Turn(val ticket: String) {
        var pendingPermission: MethodChannel.Result? = null
        var unwatchMode: (() -> Unit)? = null
    }

    private class Job(val turn: Turn, val recording: Boolean, var result: MethodChannel.Result?) {
        @Volatile var live = true
        var drainingCapture = false
        var releaseFocus: (() -> Unit)? = null
        var noisyReceiver: BroadcastReceiver? = null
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
            "capture" -> requestCapture(ticket, result)
            "play", "preview" -> {
                val samples = call.argument<ByteArray>("pcm")
                val channels = call.argument<Int>("channels") ?: 0
                val rate = call.argument<Int>("rate") ?: 0
                if (samples == null || channels !in 1..2 || rate !in 8000..96000 || samples.isEmpty() ||
                    samples.size > 16 * 1024 * 1024 || samples.size % (channels * 2) != 0) {
                    result.error("VOICE_FORMAT", "无法播放此音频格式。", null)
                } else {
                    val preview = call.method == "preview"
                    if (preview && (turn != null || active != null || permissionDialog || OxSystemAssistant.isLocked(activity))) {
                        result.error("VOICE_BUSY", "当前无法试听，请结束语音对话后重试。", null)
                        return
                    }
                    val owner = if (preview) Turn(ticket).also { turn = it } else turn?.takeIf { it.ticket == ticket }
                    start(owner, false, result) { play(it, samples, rate, channels) }
                    if (preview && active?.turn !== owner) owner?.let { endTurn(it) }
                }
            }
            "endCapture", "cancel" -> {
                val cancel = call.method == "cancel"
                val job = active
                if (cancel) {
                    // 确认本轮结束前处理尚未派发的系统模式变化。
                    turn?.takeIf { it.ticket == ticket }?.let { endTurn(it, currentModeInterruption()) }
                }
                if (job != null && job.turn.ticket == ticket && (job.recording || cancel)) {
                    job.waiting += result
                    if (!cancel && job.live) job.drainingCapture = true
                    job.live = false
                } else result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun requestCapture(ticket: String, result: MethodChannel.Result) {
        val state = (activity as? LifecycleOwner)?.lifecycle?.currentState
        if (!canUseAudio() || state?.isAtLeast(Lifecycle.State.STARTED) == false) {
            result.error("VOICE_CLOSED", BACKGROUND_INTERRUPTION, null)
            return
        }
        if (OxSystemAssistant.isLocked(activity)) {
            result.error("VOICE_LOCKED", UNLOCK_TO_RECORD, null)
            return
        }
        if (!checkAudioMode(result)) return
        if (active != null || permissionDialog) {
            result.error("VOICE_BUSY", "系统音频操作仍在进行。", null)
            return
        }
        turn?.let { endTurn(it) }
        val next = Turn(ticket)
        turn = next
        try {
            watchAudioMode(next)
        } catch (_: RuntimeException) {
            endTurn(next)
            result.error("VOICE_AUDIO", "无法监听系统音频状态。", null)
            return
        }
        if (activity.checkSelfPermission(Manifest.permission.RECORD_AUDIO) == PackageManager.PERMISSION_GRANTED) {
            start(next, true, result, ::capture)
        } else if (checkAudioMode(result)) {
            next.pendingPermission = result
            permissionDialog = true
            try {
                activity.requestPermissions(arrayOf(Manifest.permission.RECORD_AUDIO), RECORD_PERMISSION)
            } catch (_: RuntimeException) {
                permissionDialog = false
                next.pendingPermission = null
                endTurn(next)
                result.error("VOICE_PERMISSION", "无法请求麦克风权限。", null)
            }
        }
    }

    fun permissionResult(requestCode: Int, results: IntArray): Boolean {
        if (requestCode != RECORD_PERMISSION) return false
        permissionDialog = false
        val owner = turn ?: return true
        val pending = owner.pendingPermission ?: return true
        owner.pendingPermission = null
        if (!closed && results.firstOrNull() == PackageManager.PERMISSION_GRANTED) {
            start(owner, true, pending, ::capture)
        } else {
            endTurn(owner)
            pending.error("VOICE_PERMISSION", "没有麦克风权限，可在系统设置中授权后重试。", null)
        }
        return true
    }

    private fun watchAudioMode(owner: Turn) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val listener = AudioManager.OnModeChangedListener { mode ->
                modeInterruption(mode)?.let { endTurn(owner, it) }
            }
            audio.addOnModeChangedListener(activity.mainExecutor, listener)
            owner.unwatchMode = { audio.removeOnModeChangedListener(listener) }
        } else {
            val poll = object : Runnable {
                override fun run() {
                    if (turn !== owner) return
                    val reason = currentModeInterruption()
                    if (reason != null) endTurn(owner, reason)
                    else main.postDelayed(this, MODE_POLL_MS)
                }
            }
            owner.unwatchMode = { main.removeCallbacks(poll) }
            main.postDelayed(poll, MODE_POLL_MS)
        }
    }

    private fun modeInterruption(mode: Int): String? = when (mode) {
        AudioManager.MODE_NORMAL -> null
        AudioManager.MODE_RINGTONE -> "来电响铃，语音已停止。"
        AudioManager.MODE_IN_CALL, AudioManager.MODE_IN_COMMUNICATION -> "系统正在通话，语音已停止。"
        else -> "系统音频模式已更改，语音已停止。"
    }

    private fun currentModeInterruption(): String? = try {
        modeInterruption(audio.mode)
    } catch (_: RuntimeException) {
        "无法读取系统音频状态，语音已停止。"
    }

    private fun checkAudioMode(result: MethodChannel.Result): Boolean {
        val reason = currentModeInterruption() ?: return true
        turn?.let { endTurn(it, reason) }
        result.error("VOICE_AUDIO", reason, null)
        return false
    }

    private fun start(owner: Turn?, recording: Boolean, result: MethodChannel.Result, run: (Job) -> Unit) {
        if (!checkAudioMode(result)) return
        if (owner == null || turn !== owner) {
            result.error("VOICE_CANCELLED", "语音轮次已结束。", null)
            return
        }
        if (!canUseAudio()) {
            endTurn(owner)
            result.error("VOICE_CLOSED", BACKGROUND_INTERRUPTION, null)
            return
        }
        if (active != null || permissionDialog || closed) {
            result.error("VOICE_BUSY", "系统音频设备仍在使用。", null)
            return
        }
        if (recording && OxSystemAssistant.isLocked(activity)) {
            endTurn(owner)
            result.error("VOICE_LOCKED", UNLOCK_TO_RECORD, null)
            return
        }
        OxWakeRuntime.pauseForChat(activity)
        val job = Job(owner, recording, result)
        active = job
        val focus = AudioManager.OnAudioFocusChangeListener { change ->
            main.post {
                if (change < 0 && active === job && job.live) {
                    endTurn(owner, "音频焦点已转移，语音已停止。")
                }
            }
        }
        try {
            val granted = if (Build.VERSION.SDK_INT >= 26) {
                val request = AudioFocusRequest.Builder(AudioManager.AUDIOFOCUS_GAIN_TRANSIENT)
                    .setAudioAttributes(attributes).setOnAudioFocusChangeListener(focus, main)
                    .setWillPauseWhenDucked(!recording).build()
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
            if (!recording) watchPlaybackRoute(job)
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

    private fun watchPlaybackRoute(job: Job) {
        val receiver = object : BroadcastReceiver() {
            override fun onReceive(context: Context, intent: Intent) {
                if (intent.action == AudioManager.ACTION_AUDIO_BECOMING_NOISY && active === job && job.live) {
                    endTurn(job.turn, "音频输出设备已断开，语音已停止。")
                }
            }
        }
        val filter = IntentFilter(AudioManager.ACTION_AUDIO_BECOMING_NOISY)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            activity.registerReceiver(receiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            activity.registerReceiver(receiver, filter)
        }
        job.noisyReceiver = receiver
    }

    private fun unwatchPlaybackRoute(job: Job) {
        val receiver = job.noisyReceiver ?: return
        job.noisyReceiver = null
        try { activity.unregisterReceiver(receiver) } catch (_: RuntimeException) { }
    }

    private fun canStartAudio(job: Job): Boolean {
        if (!job.live) return false
        val reason = currentModeInterruption() ?: return job.live
        main.post { endTurn(job.turn, reason) }
        return false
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
            val echoOn = try {
                if (AcousticEchoCanceler.isAvailable()) echo = AcousticEchoCanceler.create(input.audioSessionId)
                echo?.enabled = true
                echo?.enabled == true
            } catch (_: RuntimeException) { false }
            if (OxSystemAssistant.isLocked(activity)) throw DeviceLockedException()
            if (!canStartAudio(job)) return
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
                    if (active === job && (job.live || job.drainingCapture)) {
                        job.result?.success(mapOf("aec" to echoOn, "rate" to 16000))
                        job.result = null
                        channel.invokeMethod("frame", mapOf("ticket" to job.turn.ticket, "pcm" to frame))
                    }
                }
            }
        } finally {
            try { if (input.recordingState == AudioRecord.RECORDSTATE_RECORDING) input.stop() } finally {
                try { echo?.release() } finally { input.release() }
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
            if (!canStartAudio(job)) return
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

    private fun endTurn(owner: Turn, reason: String? = null) {
        if (turn !== owner) return
        turn = null
        active?.takeIf { it.turn === owner }?.let {
            it.live = false
            it.drainingCapture = false
            unwatchPlaybackRoute(it)
        }
        try { owner.unwatchMode?.invoke() } catch (_: RuntimeException) { }
        owner.unwatchMode = null
        if (reason != null) channel.invokeMethod("lost", mapOf("ticket" to owner.ticket, "reason" to reason))
        owner.pendingPermission?.error("VOICE_CANCELLED", reason ?: "录音已取消。", null)
        owner.pendingPermission = null
    }

    private fun finish(job: Job, error: String?) {
        if (active !== job) return
        active = null
        val wasLive = job.live
        job.live = false
        unwatchPlaybackRoute(job)
        try {
            job.releaseFocus?.invoke()
        } catch (_: RuntimeException) { }
        if (error != null && wasLive) {
            val result = job.result
            endTurn(job.turn, if (result == null) error else null)
            result?.error("VOICE_AUDIO", error, null)
        } else if (job.recording && job.result != null) {
            endTurn(job.turn)
            job.result?.error("VOICE_CANCELLED", "录音已取消。", null)
        } else job.result?.success(null)
        job.waiting.forEach { it.success(null) }
        job.waiting.clear()
    }

    fun stop() {
        turn?.let { endTurn(it, BACKGROUND_INTERRUPTION) }
    }

    fun close() {
        stop()
        closed = true
        channel.setMethodCallHandler(null)
        worker.shutdown()
    }

    companion object {
        private const val RECORD_PERMISSION = 0x4f56
        private const val MODE_POLL_MS = 160L
        private const val UNLOCK_TO_RECORD = "解锁设备后才能开始录音。"
        private const val BACKGROUND_INTERRUPTION = "应用已离开前台，语音已停止。"
    }
}
