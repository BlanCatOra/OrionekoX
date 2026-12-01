package io.github.blancatora.orionekox.runtime.speech

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.MethodChannel.Result
import java.io.File
import java.util.concurrent.Executors
import java.util.concurrent.Future

internal class OxLocalSpeechBridge(
    private val activity: Activity,
    messenger: BinaryMessenger,
    channelName: String = "orionekox/local-speech",
) {
    private val models = OxLocalSpeechModels(activity.applicationContext)
    private val main = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, channelName)

    // 请求及回复归主线程管理，工作线程只读取本次识别的取消标记。
    private val pending = mutableSetOf<Result>()
    private var recognition: Recognition? = null
    private var modelChange: Result? = null
    private var pickingModel = false
    private var importTask: Future<*>? = null
    private var started = false

    private class Recognition(val ticket: String, val result: Result, val timed: Boolean) {
        @Volatile var cancelled = false
        var task: Future<*>? = null
    }

    private class Failure(val code: String, message: String) : Exception(message)

    init {
        channel.setMethodCallHandler(::handle)
        worker.submit { models.installedFiles() }
    }

    private fun handle(call: MethodCall, result: Result) {
        when (call.method) {
            "status" -> submit(result, "LOCAL_SPEECH_STATUS", "无法读取本机语音模型状态。") {
                mapOf("supported" to OxLocalSpeechEngine.available, "installed" to (models.installedFiles() != null))
            }
            "importModel" -> pickModel(result)
            "removeModel" -> {
                if (beginModelChange(result)) {
                    changeModel(result, "LOCAL_SPEECH_REMOVE", "无法移除本机语音模型。") {
                        models.remove()
                        null
                    }
                }
            }
            "recognize" -> recognize(call, result, timed = false)
            "recognizeTimed" -> recognize(call, result, timed = true)
            "cancel" -> {
                val ticket = (call.arguments as? Map<*, *>)?.get("ticket") as? String
                if (ticket.isNullOrBlank()) {
                    result.error("LOCAL_SPEECH_TICKET", "语音识别请求缺少轮次标识。", null)
                } else {
                    recognition?.takeIf { it.ticket == ticket }?.let(::cancelRecognition)
                    result.success(null)
                }
            }
            else -> result.notImplemented()
        }
    }

    private fun pickModel(result: Result) {
        if (!beginModelChange(result)) return
        worker.execute {
            val supported = OxLocalSpeechEngine.available
            main.post {
                if (modelChange !== result) return@post
                if (!supported) {
                    complete(result) { result.error("LOCAL_SPEECH_UNAVAILABLE", UNAVAILABLE_MESSAGE, null) }
                    return@post
                }
                val intent = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
                    .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    .putExtra(Intent.EXTRA_LOCAL_ONLY, true)
                try {
                    @Suppress("DEPRECATION")
                    activity.startActivityForResult(intent, MODEL_PICKER_REQUEST)
                    pickingModel = true
                } catch (_: RuntimeException) {
                    complete(result) {
                        result.error("LOCAL_SPEECH_PICKER", "无法打开系统目录选择器。", null)
                    }
                }
            }
        }
    }

    fun modelPickerResult(resultCode: Int, uri: Uri?) {
        val result = modelChange?.takeIf { pickingModel } ?: return
        pickingModel = false
        if (resultCode != Activity.RESULT_OK) {
            complete(result) { result.success(false) }
        } else if (uri == null) {
            complete(result) { result.error("LOCAL_SPEECH_PICKER", "未收到模型目录，请重新选择。", null) }
        } else {
            importTask = changeModel(result, "LOCAL_SPEECH_IMPORT", "无法导入本机语音模型。") {
                models.install(uri)
                true
            }
        }
    }

    private fun beginModelChange(result: Result): Boolean {
        if (modelChange != null) {
            result.error("LOCAL_SPEECH_BUSY", "正在管理本机语音模型，请稍后再试。", null)
            return false
        }
        recognition?.let(::cancelRecognition)
        modelChange = result
        pending.add(result)
        return true
    }

    private fun changeModel(result: Result, code: String, message: String, change: () -> Any?): Future<*> =
        submit(result, code, message) {
            releaseEngine()
            try {
                change()
            } catch (failure: Exception) {
                throw Failure(code, failure.message ?: message)
            }
        }

    private fun recognize(call: MethodCall, result: Result, timed: Boolean) {
        val arguments = call.arguments as? Map<*, *>
        val ticket = arguments?.get("ticket") as? String
        val pcm = arguments?.get("pcm") as? ByteArray
        if (ticket.isNullOrBlank()) {
            result.error("LOCAL_SPEECH_TICKET", "语音识别请求缺少轮次标识。", null)
            return
        }
        val maxSeconds = if (timed) 30 else 60
        val maxBytes = OxLocalSpeechEngine.sampleRate * maxSeconds * Short.SIZE_BYTES
        if (pcm == null || pcm.size !in 2..maxBytes || pcm.size % 2 != 0) {
            result.error("LOCAL_SPEECH_FORMAT", "语音识别需要 16 kHz 单声道 PCM 音频，最长 $maxSeconds 秒。", null)
            return
        }
        if (!started) {
            result.error("LOCAL_SPEECH_CANCELLED", "应用已离开前台，语音识别已停止。", null)
            return
        }
        if (!timed) recognition?.takeIf { it.timed }?.let(::cancelRecognition)
        if (recognition != null || modelChange != null) {
            result.error("LOCAL_SPEECH_BUSY", "本机语音识别正忙，请稍后再试。", null)
            return
        }
        val job = Recognition(ticket, result, timed)
        recognition = job
        job.task = submit(result, "LOCAL_SPEECH_RECOGNITION", "本机语音识别失败，请重试。") {
            if (job.cancelled) return@submit null
            if (!OxLocalSpeechEngine.available) throw Failure("LOCAL_SPEECH_UNAVAILABLE", UNAVAILABLE_MESSAGE)
            val files = models.installedFiles() ?: run {
                releaseEngine()
                throw Failure("LOCAL_SPEECH_MODEL", "请先在语音设置中导入本机语音模型。")
            }
            if (job.cancelled) return@submit null
            val engine = openEngine(files)
            if (job.cancelled) return@submit null
            try {
                if (timed) {
                    val transcript = engine.recognizeTimed(pcm)
                    mapOf(
                        "text" to transcript.text.trim(),
                        "tokens" to transcript.tokens.toList(),
                        "timestamps" to transcript.timestamps.map { it.toDouble() },
                    )
                } else {
                    val transcript = engine.recognize(pcm).trim()
                    if (transcript.isEmpty()) {
                        throw Failure("LOCAL_SPEECH_EMPTY", "没有识别到文字，请再说一次。")
                    }
                    transcript
                }
            } catch (failure: Failure) {
                throw failure
            } catch (failure: Throwable) {
                runCatching(::releaseEngine)
                throw failure
            }
        }
    }

    private fun cancelRecognition(job: Recognition) {
        job.cancelled = true
        job.task?.cancel(false)
        complete(job.result) { job.result.error("LOCAL_SPEECH_CANCELLED", "语音识别已取消。", null) }
    }

    private fun submit(result: Result, code: String, message: String, work: () -> Any?): Future<*> {
        pending.add(result)
        return worker.submit {
            val outcome = runCatching(work)
            main.post {
                complete(result) {
                    outcome.fold(result::success) { failure ->
                        val known = failure as? Failure
                        result.error(known?.code ?: code, known?.message ?: message, null)
                    }
                }
            }
        }
    }

    private fun complete(result: Result, reply: () -> Unit) {
        if (!pending.remove(result)) return
        if (recognition?.result === result) recognition = null
        if (modelChange === result) {
            modelChange = null
            importTask = null
        }
        reply()
    }

    fun start() {
        started = true
    }

    fun stop() {
        started = false
        recognition?.let(::cancelRecognition)
        worker.submit(::releaseEngine)
    }

    fun close() {
        channel.setMethodCallHandler(null)
        stop()
        importTask?.cancel(true)
        if (pickingModel) {
            pickingModel = false
            modelChange?.let { complete(it) { it.success(false) } }
            runCatching { activity.finishActivity(MODEL_PICKER_REQUEST) }
        }
        pending.toList().forEach {
            complete(it) { it.error("LOCAL_SPEECH_CLOSED", "语音识别页面已关闭。", null) }
        }
    }

    companion object {
        const val MODEL_PICKER_REQUEST = 0x0F33
        private const val UNAVAILABLE_MESSAGE = "此应用版本不支持本机语音识别。"

        // 引擎在进程内复用。初始化、解码、模型更换和释放均在同一线程执行。
        private val worker = Executors.newSingleThreadExecutor { Thread(it, "ox-local-speech") }
        private var engine: Pair<Pair<File, File>, OxLocalSpeechEngine>? = null

        private fun openEngine(files: Pair<File, File>): OxLocalSpeechEngine {
            engine?.takeIf { it.first == files }?.let { return it.second }
            releaseEngine()
            return OxLocalSpeechEngine.open(files.first, files.second).also { engine = files to it }
        }

        private fun releaseEngine() {
            val previous = engine
            engine = null
            previous?.second?.close()
        }
    }
}
