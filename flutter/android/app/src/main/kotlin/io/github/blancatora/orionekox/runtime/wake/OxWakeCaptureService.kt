package io.github.blancatora.orionekox.runtime.wake

import android.Manifest
import android.app.Service
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.media.AudioFormat
import android.media.AudioManager
import android.media.AudioRecord
import android.media.MediaRecorder
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import io.github.blancatora.orionekox.runtime.assistant.OxSystemAssistant
import java.util.concurrent.atomic.AtomicBoolean

class OxWakeCaptureService : Service() {
    private val main = Handler(Looper.getMainLooper())
    private lateinit var audio: AudioManager
    private var job: Capture? = null
    private var modeListener: AudioManager.OnModeChangedListener? = null

    private class Capture(val id: Int, val startId: Int, val phrase: OxWakePhrase) {
        val active = AtomicBoolean(true)
    }

    private val screenOff = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            OxWakeRuntime.stop(context, true, "locked")
        }
    }

    override fun onCreate() {
        super.onCreate()
        audio = getSystemService(AudioManager::class.java)
        val filter = IntentFilter(Intent.ACTION_SCREEN_OFF)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            registerReceiver(screenOff, filter, RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            registerReceiver(screenOff, filter)
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            modeListener = AudioManager.OnModeChangedListener { mode ->
                if (mode != AudioManager.MODE_NORMAL && job != null) {
                    OxWakeRuntime.stop(this, true, "audioModeChanged")
                }
            }.also { audio.addOnModeChangedListener(mainExecutor, it) }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val id = intent?.getIntExtra(RUN_ID, -1) ?: -1
        when (intent?.action) {
            START -> startCapture(id, startId)
            PAUSE, STOP -> {
                if (job?.id == id && OxWakeRuntime.matches(id)) {
                    OxWakeRuntime.stop(this, intent.action == PAUSE)
                } else if (job == null) stopSelfResult(startId)
            }
            else -> stopSelfResult(startId)
        }
        return START_NOT_STICKY
    }

    private fun startCapture(id: Int, startId: Int) {
        val phrase = OxWakeRuntime.connect(this, id)
        if (phrase == null) {
            if (job == null) {
                // 停止发生在服务创建前时仍须处理本次前台启动请求。
                runCatching { promote(id) }
                stopForeground(STOP_FOREGROUND_REMOVE)
                stopSelfResult(startId)
            }
            return
        }
        job?.active?.set(false)
        val capture = Capture(id, startId, phrase)
        job = capture
        try {
            promote(id)
            Thread({ record(capture) }, "ox-wake-record").start()
        } catch (_: RuntimeException) {
            if (OxWakeRuntime.microphoneGranted(this)) {
                finish(capture, "error", "serviceUnavailable")
            } else {
                finish(capture, "paused", "microphoneDenied")
            }
        }
    }

    private fun promote(id: Int) {
        val notification = OxWakeNotifications.listening(this, id)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            startForeground(OxWakeNotifications.LISTENING_ID, notification, ServiceInfo.FOREGROUND_SERVICE_TYPE_MICROPHONE)
        } else {
            startForeground(OxWakeNotifications.LISTENING_ID, notification)
        }
    }

    private fun interrupted(input: AudioRecord? = null): String? {
        if (OxSystemAssistant.isLocked(this)) return "locked"
        if (!OxWakeRuntime.microphoneGranted(this)) return "microphoneDenied"
        if (!OxWakeNotifications.allowed(this)) return "notificationsDenied"
        if (audio.mode != AudioManager.MODE_NORMAL) return "audioModeChanged"
        if (audio.isMicrophoneMute) return "microphoneMuted"
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q &&
            input?.activeRecordingConfiguration?.isClientSilenced == true
        ) return "microphoneBusy"
        if (audio.activeRecordingConfigurations.any {
                it.clientAudioSessionId != input?.audioSessionId &&
                    (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q || !it.isClientSilenced)
            }
        ) return "microphoneBusy"
        return null
    }

    private fun record(capture: Capture) {
        if (!OxWakeMicrophone.tryAcquireWake()) {
            main.post { finish(capture, "paused", "microphoneBusy") }
            return
        }
        var next = "paused"
        var reason: String? = null
        try {
            reason = interrupted()
            if (capture.active.get() && reason == null) {
                OxWakeModel.create(this, capture.phrase).use { engine ->
                    reason = interrupted()
                    if (capture.active.get() && reason == null) {
                        withRecorder { input ->
                            reason = interrupted(input)
                            if (!capture.active.get() || reason != null) return@withRecorder
                            input.startRecording()
                            check(input.recordingState == AudioRecord.RECORDSTATE_RECORDING)
                            main.post { if (capture.active.get()) OxWakeRuntime.started(capture.id) }
                            val pcm = ShortArray(OxWakeModel.blockSamples)
                            var nextCheck = 0L
                            while (capture.active.get()) {
                                val now = SystemClock.elapsedRealtime()
                                if (now >= nextCheck) {
                                    reason = interrupted(input)
                                    if (reason != null) break
                                    nextCheck = now + 160L
                                }
                                val count = input.read(pcm, 0, pcm.size, AudioRecord.READ_NON_BLOCKING)
                                check(count >= 0)
                                if (count == 0) {
                                    SystemClock.sleep(10)
                                    continue
                                }
                                if (engine.accept(pcm, count) && capture.active.get()) {
                                    reason = interrupted(input)
                                    if (reason == null) next = "detected"
                                    break
                                }
                            }
                        }
                    }
                }
            }
        } catch (_: OxWakeEngineError) {
            next = "error"
            reason = "engineUnavailable"
        } catch (error: Exception) {
            if (error is SecurityException || !OxWakeRuntime.microphoneGranted(this)) {
                next = "paused"
                reason = "microphoneDenied"
            } else {
                next = "error"
                reason = if (OxWakeModel.available(this)) "audioUnavailable" else "engineUnavailable"
            }
        } catch (_: LinkageError) {
            next = "error"
            reason = "engineUnavailable"
        } finally {
            OxWakeMicrophone.release()
            main.post { finish(capture, next, reason) }
        }
    }

    private fun withRecorder(block: (AudioRecord) -> Unit) {
        val rate = OxWakeModel.rate
        val channels = AudioFormat.CHANNEL_IN_MONO
        val encoding = AudioFormat.ENCODING_PCM_16BIT
        val minimum = AudioRecord.getMinBufferSize(rate, channels, encoding)
        check(minimum > 0)
        if (checkSelfPermission(Manifest.permission.RECORD_AUDIO) != PackageManager.PERMISSION_GRANTED) {
            throw SecurityException("录音需要麦克风权限")
        }
        val input = AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, rate, channels, encoding,
            maxOf(minimum, OxWakeModel.blockSamples * 4))
        try {
            check(input.state == AudioRecord.STATE_INITIALIZED)
            block(input)
        } finally {
            try {
                if (input.recordingState == AudioRecord.RECORDSTATE_RECORDING) input.stop()
            } finally {
                input.release()
            }
        }
    }

    private fun finish(capture: Capture, next: String, reason: String?) {
        if (job !== capture) return
        job = null
        val notify = capture.active.getAndSet(false) && OxWakeRuntime.matches(capture.id) && next == "detected"
        OxWakeRuntime.ended(this, capture.id, next, reason)
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelfResult(capture.startId)
        if (notify) OxWakeNotifications.detected(this)
    }

    internal fun cancelCapture() {
        val capture = job
        job = null
        capture?.active?.set(false)
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        if (job != null) OxWakeRuntime.stop(this, true, "taskRemoved")
        super.onTaskRemoved(rootIntent)
    }

    override fun onDestroy() {
        job?.let { capture ->
            capture.active.set(false)
            OxWakeRuntime.ended(this, capture.id, "stopped", "serviceStopped")
        }
        job = null
        unregisterReceiver(screenOff)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            modeListener?.let { audio.removeOnModeChangedListener(it) }
        }
        super.onDestroy()
    }

    companion object {
        internal const val START = "io.github.blancatora.orionekox.WAKE_START"
        internal const val PAUSE = "io.github.blancatora.orionekox.WAKE_PAUSE"
        internal const val STOP = "io.github.blancatora.orionekox.WAKE_STOP"
        internal const val RUN_ID = "ox_wake_run_id"
    }
}
