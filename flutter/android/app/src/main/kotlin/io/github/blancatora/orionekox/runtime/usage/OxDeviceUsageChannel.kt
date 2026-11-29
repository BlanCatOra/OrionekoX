package io.github.blancatora.orionekox.runtime.usage

import android.annotation.SuppressLint
import android.app.Activity
import android.app.AppOpsManager
import android.app.KeyguardManager
import android.app.usage.UsageEvents
import android.app.usage.UsageEventsQuery
import android.app.usage.UsageStatsManager
import android.content.Intent
import android.icu.util.Calendar
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.Process
import android.os.UserManager
import android.provider.Settings
import android.text.format.DateUtils
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.text.Collator

internal class OxDeviceUsageChannel(
    private val activity: Activity,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {
    private val context = activity.applicationContext
    private val main = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(
        messenger, "orionekox/device_usage", StandardMethodCodec.INSTANCE,
        messenger.makeBackgroundTaskQueue(),
    )
    @Volatile private var closed = false

    init {
        channel.setMethodCallHandler(this)
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "status" -> result.success(statusResponse(usageStatus()))
            "openSettings" -> {
                if (!main.post { result.success(openSettings()) }) result.success(false)
            }
            "listApps" -> result.success(withUsageAccess(::listApps))
            "queryToday" -> {
                val selection = (call.arguments as? Map<*, *>)?.get("packageNames")
                val packageNames = selectedPackages(selection)
                if (packageNames == null) {
                    result.error("INVALID_SELECTION", "请选择有效的应用。", null)
                } else {
                    result.success(withUsageAccess { queryToday(packageNames) })
                }
            }
            else -> result.notImplemented()
        }
    }

    @Suppress("DEPRECATION")
    private fun usageStatus(): String = try {
        val user = context.getSystemService(UserManager::class.java)
        val keyguard = context.getSystemService(KeyguardManager::class.java)
        val appOps = context.getSystemService(AppOpsManager::class.java)
        when {
            closed || user == null || keyguard == null || appOps == null -> UNAVAILABLE
            !user.isUserUnlocked || keyguard.isDeviceLocked -> "userLocked"
            else -> {
                val op = AppOpsManager.OPSTR_GET_USAGE_STATS
                val uid = Process.myUid()
                val mode = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                    appOps.unsafeCheckOpRawNoThrow(op, uid, context.packageName)
                } else {
                    appOps.checkOpNoThrow(op, uid, context.packageName)
                }
                when {
                    mode != AppOpsManager.MODE_ALLOWED -> "permissionRequired"
                    context.getSystemService(UsageStatsManager::class.java) == null -> UNAVAILABLE
                    else -> AVAILABLE
                }
            }
        }
    } catch (_: RuntimeException) {
        UNAVAILABLE
    }

    private fun withUsageAccess(read: () -> Map<String, Any>): Map<String, Any> {
        val beforeRead = usageStatus()
        if (beforeRead != AVAILABLE) return statusResponse(beforeRead)
        val data = try {
            read()
        } catch (_: RuntimeException) {
            statusResponse(UNAVAILABLE)
        }
        val afterRead = usageStatus()
        return if (afterRead == AVAILABLE) data else statusResponse(afterRead)
    }

    private fun openSettings(): Boolean {
        if (closed || activity.isFinishing || activity.isDestroyed) return false
        return try {
            activity.startActivity(Intent(Settings.ACTION_USAGE_ACCESS_SETTINGS))
            true
        } catch (_: RuntimeException) {
            false
        }
    }

    @Suppress("DEPRECATION")
    private fun listApps(): Map<String, Any> {
        val manager = context.packageManager
        val labels = mutableMapOf<String, String>()
        for (app in manager.queryIntentActivities(launcherIntent(), 0)) {
            val packageName = app.activityInfo?.packageName ?: continue
            labels.getOrPut(packageName) {
                app.loadLabel(manager).toString().trim().ifEmpty { packageName }
            }
        }
        val collator = Collator.getInstance()
        val apps = labels.entries.sortedWith { first, second ->
            val byLabel = collator.compare(first.value, second.value)
            if (byLabel != 0) byLabel else first.key.compareTo(second.key)
        }.map { (packageName, label) ->
            mapOf("packageName" to packageName, "label" to label)
        }
        return mapOf("status" to AVAILABLE, "apps" to apps)
    }

    @Suppress("DEPRECATION")
    private fun queryToday(packageNames: Set<String>): Map<String, Any> {
        val manager = context.packageManager
        val launchable = packageNames.filterTo(mutableSetOf()) { packageName ->
            manager.queryIntentActivities(launcherIntent().setPackage(packageName), 0).isNotEmpty()
        }
        val end = System.currentTimeMillis()
        val start = startOfDay(end)
        val durations = if (launchable.isEmpty() || start == end) {
            emptyMap()
        } else {
            val usageStats = context.getSystemService(UsageStatsManager::class.java)
                ?: return statusResponse(UNAVAILABLE)
            // 午夜前的事件只用于恢复会话状态。读取前重新确认当前用户和系统授权。
            val beforeQuery = usageStatus()
            if (beforeQuery != AVAILABLE) return statusResponse(beforeQuery)
            val events = queryEvents(usageStats, launchable, start - DateUtils.DAY_IN_MILLIS, end)
                ?: return statusResponse(UNAVAILABLE)
            val accumulator = OxForegroundUsage(launchable, start, end)
            readEvents(events, launchable, accumulator)
            accumulator.durations()
        }
        return mapOf(
            "status" to AVAILABLE,
            "windowStartMs" to start,
            "windowEndMs" to end,
            "foregroundMsByPackage" to durations,
        )
    }

    private fun queryEvents(
        usageStats: UsageStatsManager,
        packageNames: Set<String>,
        start: Long,
        end: Long,
    ): UsageEvents? = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM) {
        // 系统的 android 事件用于在关机和开机时结束会话。
        usageStats.queryEvents(
            UsageEventsQuery.Builder(start, end)
                .setPackageNames(*(packageNames + SYSTEM_EVENT_PACKAGE).toTypedArray())
                .setEventTypes(
                    UsageEvents.Event.ACTIVITY_RESUMED, UsageEvents.Event.ACTIVITY_PAUSED,
                    UsageEvents.Event.DEVICE_SHUTDOWN, UsageEvents.Event.DEVICE_STARTUP,
                )
                .build(),
        )
    } else {
        usageStats.queryEvents(start, end)
    }

    @SuppressLint("InlinedApi")
    @Suppress("DEPRECATION")
    private fun readEvents(
        events: UsageEvents,
        packageNames: Set<String>,
        usage: OxForegroundUsage,
    ) {
        val event = UsageEvents.Event()
        while (events.getNextEvent(event)) {
            val packageName = event.packageName
            if (packageName == SYSTEM_EVENT_PACKAGE) {
                when (event.eventType) {
                    UsageEvents.Event.DEVICE_SHUTDOWN -> usage.shutdown(event.timeStamp)
                    UsageEvents.Event.DEVICE_STARTUP -> usage.startup()
                }
            } else if (packageName in packageNames) {
                when (event.eventType) {
                    UsageEvents.Event.MOVE_TO_FOREGROUND ->
                        usage.resume(packageName, event.className, event.timeStamp)
                    UsageEvents.Event.MOVE_TO_BACKGROUND ->
                        usage.pause(packageName, event.className, event.timeStamp)
                }
            }
        }
    }

    private fun launcherIntent() = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)

    private fun selectedPackages(selection: Any?): Set<String>? {
        if (selection !is List<*> || selection.size > MAX_SELECTED_APPS) return null
        val packageNames = mutableSetOf<String>()
        for (item in selection) {
            if (item !is String || item.length > 255 || !PACKAGE_NAME.matches(item)) return null
            packageNames.add(item)
        }
        return packageNames
    }

    private fun startOfDay(time: Long): Long = Calendar.getInstance().apply {
        setRepeatedWallTimeOption(Calendar.WALLTIME_FIRST)
        setSkippedWallTimeOption(Calendar.WALLTIME_NEXT_VALID)
        timeInMillis = time
        set(Calendar.HOUR_OF_DAY, 0)
        set(Calendar.MINUTE, 0)
        set(Calendar.SECOND, 0)
        set(Calendar.MILLISECOND, 0)
    }.timeInMillis

    private fun statusResponse(status: String): Map<String, Any> = mapOf("status" to status)

    private companion object {
        const val MAX_SELECTED_APPS = 20
        const val SYSTEM_EVENT_PACKAGE = "android"
        const val AVAILABLE = "available"
        const val UNAVAILABLE = "unavailable"
        val PACKAGE_NAME = Regex("[A-Za-z0-9_]+(?:\\.[A-Za-z0-9_]+)*")
    }
}

/** 累计所选应用在查询窗口内可观察到的前台区间。同一应用的重叠活动只计一次。 */
internal class OxForegroundUsage(
    packageNames: Set<String>,
    private val start: Long,
    private val end: Long,
) {
    private class AppUsage {
        // 公开 API 提供 Activity 类名。同类实例的前后台事件按次数配对。
        val activeClasses = mutableMapOf<String?, Int>()
        var foregroundSince: Long? = null
        var total = 0L
    }

    private val apps = packageNames.associateWith { AppUsage() }

    fun resume(packageName: String, className: String?, time: Long) {
        val app = apps[packageName] ?: return
        if (app.activeClasses.isEmpty()) app.foregroundSince = time
        app.activeClasses[className] = (app.activeClasses[className] ?: 0) + 1
    }

    fun pause(packageName: String, className: String?, time: Long) {
        val app = apps[packageName] ?: return
        val activeCount = app.activeClasses[className] ?: return
        if (activeCount == 1) {
            app.activeClasses.remove(className)
            if (app.activeClasses.isEmpty()) app.endSession(time)
        } else {
            app.activeClasses[className] = activeCount - 1
        }
    }

    fun shutdown(time: Long) {
        for (app in apps.values) app.endSession(time)
    }

    fun startup() {
        // 若缺少关机事件，未闭合的会话没有可用的结束时间。
        for (app in apps.values) {
            app.activeClasses.clear()
            app.foregroundSince = null
        }
    }

    fun durations(): Map<String, Long> = buildMap {
        for ((packageName, app) in apps) {
            val duration = app.total + app.openDuration(end)
            if (duration > 0) put(packageName, duration)
        }
    }

    private fun AppUsage.endSession(time: Long) {
        total += openDuration(time)
        activeClasses.clear()
        foregroundSince = null
    }

    private fun AppUsage.openDuration(time: Long): Long {
        val since = foregroundSince ?: return 0
        return (minOf(time, end) - maxOf(since, start)).coerceAtLeast(0)
    }
}
