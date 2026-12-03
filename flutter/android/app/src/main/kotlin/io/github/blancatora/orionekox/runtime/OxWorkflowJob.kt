package io.github.blancatora.orionekox.runtime

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import io.github.blancatora.orionekox.MainActivity
import io.github.blancatora.orionekox.R
import io.github.blancatora.orionekox.runtime.assistant.OxAssistantReplyPort
import java.io.File
import java.util.UUID

/** 单次作业执行最近到期的规则。用户打开应用时接管同一 Dart 引擎与会话运行器。 */
class OxWorkflowJob : JobService() {
    companion object {
        private const val JOB = 41602
        private const val PORT = "orionekox/workflows"
        private const val NOTICE = "ox_workflow_results"
        private const val OPEN = "io.github.blancatora.orionekox.OPEN_WORKFLOW"
        private val main = Handler(Looper.getMainLooper())
        private var owner: EnginePort? = null
        private var service: OxWorkflowJob? = null

        fun adoptEngine(): FlutterEngine? = owner?.takeIf { it.cold }?.engine

        internal fun assistantReply(context: Context, request: OxAssistantReplyPort.Request): Boolean {
            val port = try {
                enginePort(context)
            } catch (_: RuntimeException) {
                return false
            }
            return port.assistant.start(request)
        }

        internal fun decideAssistantReply(id: String, approval: String, approved: Boolean) {
            owner?.assistant?.decide(id, approval, approved)
        }

        internal fun finishAssistantVoice(id: String) {
            owner?.assistant?.finishVoice(id)
        }

        internal fun requestingAssistantVoicePermission(activity: Activity): Boolean =
            owner?.assistant?.requestingVoicePermission(activity) == true

        internal fun assistantVoicePermissionResult(activity: Activity, code: Int, grants: IntArray): Boolean =
            owner?.assistant?.voicePermissionResult(activity, code, grants) == true

        internal fun cancelAssistantReply(id: String) {
            owner?.assistant?.cancel(id)
        }

        internal fun handoffAssistantReply(id: String, toChat: Boolean) {
            owner?.assistant?.handoff(id, toChat)
        }

        private fun enginePort(context: Context): EnginePort {
            owner?.let { return it }
            val app = context.applicationContext
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(app)
            loader.ensureInitializationComplete(app, null)
            val engine = FlutterEngine(app)
            val port = EnginePort(app, engine, true)
            owner = port
            try {
                engine.dartExecutor.executeDartEntrypoint(
                    DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "workflowWorker")
                )
            } catch (error: RuntimeException) {
                owner = null
                port.release(destroy = true)
                throw error
            }
            return port
        }

        private fun closeCold() {
            val port = owner ?: return
            if (service == null && port.cold && !port.attached && !port.assistant.busy) {
                owner = null
                port.release(destroy = true)
            }
        }

        fun attach(context: Context, engine: FlutterEngine, intent: Intent?) {
            val port = owner?.takeIf { it.engine === engine }
                ?: EnginePort(context.applicationContext, engine, false)
            owner = port
            port.attached = true
            port.assistant.attached()
            receive(context, intent)
            if (port.ready && port.cold) port.channel.invokeMethod("showUi", null)
        }

        fun detach(engine: FlutterEngine) {
            val port = owner?.takeIf { it.engine === engine } ?: return
            port.attached = false
            // 真正销毁 Activity 时由 FlutterActivity 销毁引擎，持久回执在下次唤醒时核对。
            service?.finish(true)
            port.release(destroy = false)
            owner = null
        }

        fun receive(context: Context, intent: Intent?) {
            if (intent?.action != OPEN) return
            val run = intent.getStringExtra("run") ?: return
            val nonce = intent.getStringExtra("nonce") ?: return
            val prefs = context.getSharedPreferences(NOTICE, Context.MODE_PRIVATE)
            if (prefs.getString("notice.$run", null) != nonce) return
            prefs.edit().remove("notice.$run").putString("open", run).apply()
            owner?.deliverOpen()
        }

        private fun schedule(context: Context, due: Long?) {
            val scheduler = context.getSystemService(JobScheduler::class.java)
            val pending = scheduler.getPendingJob(JOB)
            if (due == null) {
                scheduler.cancel(JOB)
                return
            }
            if (pending?.extras?.getLong("due", -1L) == due) return
            val wait = (due - System.currentTimeMillis()).coerceAtLeast(0L)
            val extras = PersistableBundle().apply {
                putLong("due", due)
                putString("alarm", UUID.randomUUID().toString())
            }
            val job = JobInfo.Builder(JOB, ComponentName(context, OxWorkflowJob::class.java))
                .setPersisted(true).setMinimumLatency(wait).setOverrideDeadline(wait + 60_000L)
                .setExtras(extras).build()
            if (scheduler.schedule(job) != JobScheduler.RESULT_SUCCESS) {
                throw IllegalStateException("系统没有接受工作流调度。")
            }
        }

        private class EnginePort(val context: Context, val engine: FlutterEngine, val cold: Boolean) {
            val channel = MethodChannel(engine.dartExecutor.binaryMessenger, PORT)
            val assistant = OxAssistantReplyPort(engine.dartExecutor.binaryMessenger) { main.post { closeCold() } }
            var attached = false
            var ready = false
            private val vault = if (cold) OxVaultRuntime() else null
            private val prefs = context.getSharedPreferences(NOTICE, Context.MODE_PRIVATE)

            init {
                if (vault != null) {
                    val messenger = engine.dartExecutor.binaryMessenger
                    MethodChannel(messenger, OxVaultRuntime.CHANNEL)
                        .setMethodCallHandler(vault::handle)
                    OxLegacyUserData.attach(context, messenger, vault)
                    MethodChannel(messenger, "orionekox/storage")
                        .setMethodCallHandler { call, result ->
                            when (call.method) {
                                "getFilesDir" -> result.success(context.filesDir.absolutePath)
                                "getAgentDiaryDirectory" -> result.success(OxAgentDiaryHost.directory(context))
                                "getAgentAccountsDirectory" -> result.success(
                                    context.noBackupFilesDir.resolve("agent-accounts").absolutePath
                                )
                                else -> result.notImplemented()
                            }
                        }
                }
                channel.setMethodCallHandler { call, result ->
                    try {
                        when (call.method) {
                            "files" -> result.success(File(context.filesDir, "orionekox_state.json").absolutePath)
                            "legacyPolicy" -> result.success(legacyPolicy())
                            "ready" -> {
                                ready = true
                                result.success(null)
                                main.post {
                                    if (owner !== this) return@post
                                    if (cold && attached) channel.invokeMethod("showUi", null)
                                    deliverOpen()
                                    service?.dispatch()
                                }
                            }
                            "schedule" -> {
                                val due = (call.arguments as? Number)?.toLong()
                                val edit = prefs.edit()
                                if (due == null) edit.remove("next_due") else edit.putLong("next_due", due)
                                edit.apply()
                                val job = service
                                if (job == null) schedule(context, due) else job.receivedNext = true
                                result.success(null)
                            }
                            "notice" -> result.success(
                                notifyRun(
                                    call.argument<String>("run").orEmpty(),
                                    call.argument<String>("status").orEmpty(),
                                    call.argument<Boolean>("reminder") == true,
                                    call.argument<Boolean>("followUp") == true,
                                    call.argument<Boolean>("proactive") == true,
                                    call.argument<String>("agentName").orEmpty(),
                                )
                            )
                            else -> result.notImplemented()
                        }
                    } catch (e: RuntimeException) {
                        result.error("workflow", e.message ?: "系统工作流服务不可用。", null)
                    }
                }
            }

            private fun legacyPolicy(): Map<String, Any> =
                runCatching { OxLegacyUserData.readWorkflowPolicy(context) }.getOrDefault(emptyMap())

            fun deliverOpen() {
                if (!attached || !ready) return
                val run = prefs.getString("open", null) ?: return
                channel.invokeMethod("openRun", run, object : MethodChannel.Result {
                    override fun success(result: Any?) {
                        if (result == true && prefs.getString("open", null) == run) {
                            prefs.edit().remove("open").apply()
                        }
                    }
                    override fun error(code: String, message: String?, details: Any?) = Unit
                    override fun notImplemented() = Unit
                })
            }

            private fun notifyRun(
                run: String, status: String, reminder: Boolean, followUp: Boolean,
                proactive: Boolean, agentName: String,
            ): String {
                if (!run.matches(Regex("[0-9a-f]{32}"))) return "无有效运行记录"
                val receiptPrefix = when {
                    proactive -> "proactive_posted."
                    followUp -> "follow_up_posted."
                    else -> "reminder_posted."
                }
                val receiptKey = "$receiptPrefix$run"
                val scheduledNotice = reminder || followUp || proactive
                if (scheduledNotice && prefs.contains(receiptKey)) return "已发送系统通知"
                val manager = context.getSystemService(NotificationManager::class.java)
                if (Build.VERSION.SDK_INT >= 33 &&
                    context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
                ) return "未获系统通知权限"
                if (!manager.areNotificationsEnabled()) return "系统通知已关闭"
                val builder = if (Build.VERSION.SDK_INT >= 26) {
                    val channel = if (proactive) "ox_agent_messages" else NOTICE
                    val name = if (proactive) "主动联系" else "工作流"
                    val level = if (proactive) NotificationManager.IMPORTANCE_DEFAULT else NotificationManager.IMPORTANCE_LOW
                    manager.createNotificationChannel(NotificationChannel(channel, name, level))
                    if (manager.getNotificationChannel(channel).importance == NotificationManager.IMPORTANCE_NONE) {
                        return "${name}通知渠道已关闭"
                    }
                    Notification.Builder(context, channel)
                } else {
                    @Suppress("DEPRECATION")
                    Notification.Builder(context)
                }
                val nonce = if (scheduledNotice) {
                    prefs.getString("notice.$run", null) ?: UUID.randomUUID().toString()
                } else {
                    UUID.randomUUID().toString()
                }
                val intent = Intent(context, MainActivity::class.java).setAction(OPEN)
                    .setData(android.net.Uri.fromParts("ox-workflow", run, null))
                    .addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                    .putExtra("run", run).putExtra("nonce", nonce)
                val target = PendingIntent.getActivity(context, 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
                prefs.edit().putString("notice.$run", nonce).apply()
                builder.setSmallIcon(R.drawable.ic_notification).setAutoCancel(true)
                    .setContentTitle(when {
                        proactive -> agentName.trim().lineSequence().first().ifBlank { "Agent" }
                        followUp -> "跟进有新进展"
                        reminder -> "提醒时间到了"
                        else -> "工作流 · $status"
                    })
                    .setContentText(if (proactive) "发来一条消息" else "查看所属会话")
                    .setContentIntent(target)
                if (proactive) {
                    builder.setCategory(Notification.CATEGORY_MESSAGE)
                        .setVisibility(Notification.VISIBILITY_PRIVATE)
                }
                if (scheduledNotice) builder.setOnlyAlertOnce(true)
                manager.notify(run, 1, builder.build())
                if (scheduledNotice) {
                    val now = System.currentTimeMillis()
                    val expiry = now - 7 * 24 * 60 * 60 * 1000L
                    val receipts = prefs.edit().putLong(receiptKey, now)
                    for ((key, value) in prefs.all) {
                        if (key.startsWith(receiptPrefix) && value is Long && value < expiry) {
                            receipts.remove(key)
                        }
                    }
                    receipts.apply()
                }
                return "已发送系统通知"
            }

            fun release(destroy: Boolean) {
                channel.setMethodCallHandler(null)
                assistant.close()
                vault?.release()
                if (destroy) engine.destroy()
            }
        }
    }

    private var params: JobParameters? = null
    private var tag = ""
    private var dispatched = false
    private var receivedNext = false
    private val startupTimeout = Runnable { if (params != null && !dispatched) finish(true) }

    override fun onStartJob(parameters: JobParameters): Boolean {
        params = parameters
        service = this
        tag = UUID.randomUUID().toString()
        dispatched = false
        receivedNext = false
        // 返回系统主线程后初始化 Flutter，同次派发在 ready 后才开始消费。
        main.postDelayed(startupTimeout, 30_000L)
        main.post {
            if (params !== parameters) return@post
            try {
                enginePort(applicationContext)
                dispatch()
            } catch (error: RuntimeException) {
                Log.e("OxWorkflowJob", "无法启动工作流引擎", error)
                finish(true)
            }
        }
        return true
    }

    private fun dispatch() {
        val port = owner ?: return
        if (params == null || !port.ready || dispatched) return
        dispatched = true
        main.removeCallbacks(startupTimeout)
        val delivery = tag
        port.channel.invokeMethod("runDue", delivery, object : MethodChannel.Result {
            override fun success(result: Any?) {
                if (tag == delivery) finish(result != true)
            }
            override fun error(code: String, message: String?, details: Any?) {
                if (tag == delivery) finish(true)
            }
            override fun notImplemented() {
                if (tag == delivery) finish(true)
            }
        })
    }

    private fun finish(retry: Boolean) {
        val parameters = params ?: return
        params = null
        if (service === this) service = null
        main.removeCallbacks(startupTimeout)
        jobFinished(parameters, retry)
        if (!retry && receivedNext) main.post {
            try {
                val prefs = getSharedPreferences(NOTICE, Context.MODE_PRIVATE)
                val due = if (prefs.contains("next_due")) prefs.getLong("next_due", 0L) else null
                schedule(applicationContext, due)
            } catch (e: RuntimeException) {
                Log.w("OxWorkflowJob", "系统未登记下一次触发", e)
            }
        }
        main.post { if (service == null) closeCold() }
    }

    override fun onStopJob(parameters: JobParameters): Boolean {
        val original = params ?: return false
        if (original.jobId != parameters.jobId ||
            original.extras.getString("alarm") != parameters.extras.getString("alarm") ||
            original.extras.getLong("due") != parameters.extras.getLong("due")
        ) return false
        params = null
        if (service === this) service = null
        main.removeCallbacks(startupTimeout)
        val port = owner
        if (port != null && dispatched) {
            val stopped = tag
            port.channel.invokeMethod("stopDue", stopped, object : MethodChannel.Result {
                override fun success(result: Any?) {
                    if (service == null && tag == stopped) closeCold()
                }
                override fun error(code: String, message: String?, details: Any?) = success(null)
                override fun notImplemented() = success(null)
            })
        } else {
            closeCold()
        }
        return true
    }
}
