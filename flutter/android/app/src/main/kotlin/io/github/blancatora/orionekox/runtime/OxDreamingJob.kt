package io.github.blancatora.orionekox.runtime

import android.app.ActivityManager
import android.app.job.JobInfo
import android.app.job.JobParameters
import android.app.job.JobScheduler
import android.app.job.JobService
import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.os.BatteryManager
import android.os.Build
import android.os.Handler
import android.os.PowerManager
import android.os.Looper
import android.os.StatFs
import android.os.SystemClock
import android.util.Log
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import java.io.File
import kotlin.math.roundToInt

/** 系统派发的闲时任务。后台引擎与界面分进程，各自对同一 Markdown 取文件锁。 */
class OxDreamingJob : JobService() {
    companion object {
        private const val JOB = 41601
        private const val PERIOD = 15 * 60 * 1000L

        internal fun budgetMillis(tier: OxDeviceTier) =
            minOf(10, tier.dreamingMaxMinutes) * 60_000L

        fun configure(context: Context, enabled: Boolean): Boolean {
            val scheduler = context.getSystemService(JobScheduler::class.java)
            if (!enabled) {
                scheduler.cancel(JOB)
                return true
            }
            if (scheduler.allPendingJobs.any { it.id == JOB }) return true
            val job = JobInfo.Builder(JOB, ComponentName(context, OxDreamingJob::class.java))
                .setRequiresCharging(true)
                .setRequiresDeviceIdle(true)
                .setPeriodic(PERIOD)
                .setPersisted(true)
                .build()
            return scheduler.schedule(job) == JobScheduler.RESULT_SUCCESS
        }
    }

    private val main = Handler(Looper.getMainLooper())
    private var active: JobParameters? = null
    private var engine: FlutterEngine? = null
    private var observing = false
    private var deadline = 0L
    private val timeout = Runnable { finish(true) }
    private val power = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (active != null && !batteryReady(intent)) finish(true)
        }
    }

    private fun batteryReady(intent: Intent?): Boolean {
        val level = intent?.getIntExtra(BatteryManager.EXTRA_LEVEL, -1) ?: -1
        val scale = intent?.getIntExtra(BatteryManager.EXTRA_SCALE, 0) ?: 0
        val plugged = intent?.getIntExtra(BatteryManager.EXTRA_PLUGGED, 0) ?: 0
        return plugged != 0 && getSystemService(BatteryManager::class.java).isCharging &&
            scale > 0 && level * 100L > scale * 30L
    }

    private fun allowed() = active != null && SystemClock.elapsedRealtime() < deadline &&
        !getSystemService(PowerManager::class.java).isInteractive &&
        batteryReady(registerReceiver(null, IntentFilter(Intent.ACTION_BATTERY_CHANGED)))

    private fun deviceTier(): OxDeviceTier {
        val memory = ActivityManager.MemoryInfo()
        getSystemService(ActivityManager::class.java).getMemoryInfo(memory)
        val gib = 1024.0 * 1024.0 * 1024.0
        val abi = Build.SUPPORTED_ABIS.firstOrNull().orEmpty()
        return OxDeviceTier.classify(
            (memory.totalMem / gib).roundToInt(),
            (StatFs(filesDir.path).availableBytes / gib).roundToInt(),
            abi.contains("arm64"),
        )
    }

    override fun onStartJob(params: JobParameters): Boolean {
        val filter = IntentFilter(Intent.ACTION_BATTERY_CHANGED)
        if (getSystemService(PowerManager::class.java).isInteractive ||
            !batteryReady(registerReceiver(null, filter))) return false
        val tier = deviceTier()
        val budget = budgetMillis(tier)
        active = params
        deadline = SystemClock.elapsedRealtime() + budget
        registerReceiver(power, filter)
        observing = true
        main.postDelayed(timeout, budget)
        try {
            val loader = FlutterInjector.instance().flutterLoader()
            loader.startInitialization(applicationContext)
            loader.ensureInitializationComplete(applicationContext, null)
            val worker = FlutterEngine(applicationContext, null, false)
            engine = worker
            MethodChannel(worker.dartExecutor.binaryMessenger, "orionekox/dreaming-worker")
                .setMethodCallHandler { call, result ->
                    when (call.method) {
                        "open" -> result.success(if (!allowed()) null else mapOf(
                            "statePath" to File(filesDir, "orionekox_state.json").absolutePath,
                            "tier" to tier.dreamingTier,
                            "remainingMs" to (deadline - SystemClock.elapsedRealtime()).coerceAtLeast(0L),
                        ))
                        "allowed" -> result.success(allowed())
                        "finished" -> {
                            result.success(null)
                            main.post { if (active === params) finish(call.arguments == true) }
                        }
                        else -> result.notImplemented()
                    }
                }
            worker.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(loader.findAppBundlePath(), "dreamingWorker"))
            return true
        } catch (error: RuntimeException) {
            Log.w("OxDreamingJob", "后台整理引擎暂时不可用", error)
            main.post { if (active === params) finish(true) }
            return true
        }
    }

    private fun clear() {
        active = null
        main.removeCallbacks(timeout)
        if (observing) unregisterReceiver(power)
        observing = false
        engine?.destroy()
        engine = null
    }

    private fun finish(retry: Boolean) {
        val params = active ?: return
        clear()
        jobFinished(params, retry)
    }

    override fun onStopJob(params: JobParameters): Boolean {
        if (active === params || active?.jobId == params.jobId) clear()
        return true
    }

    override fun onDestroy() {
        clear()
        super.onDestroy()
    }
}
