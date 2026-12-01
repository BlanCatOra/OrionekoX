package io.github.blancatora.orionekox.runtime.display

import android.annotation.SuppressLint
import android.annotation.TargetApi
import android.app.ActivityManager
import android.app.ActivityOptions
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.display.DisplayManager
import android.hardware.display.VirtualDisplay
import android.hardware.input.InputManager
import android.os.Build
import android.os.Bundle
import android.os.IBinder
import android.os.Process
import android.os.SystemClock
import android.os.UserHandle
import android.view.Display
import android.view.InputEvent
import android.view.KeyEvent
import android.view.Surface
import java.lang.reflect.InvocationTargetException
import java.lang.reflect.Method

internal const val OX_SHELL_UID = 2000

@TargetApi(OX_SECONDARY_DISPLAY_MIN_SDK)
internal class OxSecondaryDisplayPlatform(appContext: Context, clientUid: Int) {
    init {
        require(Build.VERSION.SDK_INT >= OX_SECONDARY_DISPLAY_MIN_SDK)
    }

    private val shellContext = appContext.createPackageContext(SHELL_PACKAGE, 0)
    private val displays = requireNotNull(shellContext.getSystemService(DisplayManager::class.java))
    private val activities = requireNotNull(shellContext.getSystemService(ActivityManager::class.java))
    private val input = requireNotNull(shellContext.getSystemService(InputManager::class.java))
    private val user = UserHandle.getUserHandleForUid(clientUid)
    private val userId = UserHandle::class.java.getMethod("getIdentifier").invoke(user) as Int
    private val removeMode = Display::class.java.getMethod("getRemoveMode")
    private val setInputDisplay = InputEvent::class.java.getMethod("setDisplayId", Int::class.javaPrimitiveType)
    private val getInputDisplay = InputEvent::class.java.getMethod("getDisplayId")
    private val injectInput = InputManager::class.java.getMethod(
        "injectInputEvent", InputEvent::class.java, Int::class.javaPrimitiveType,
    )
    private val injectTargetedInput = runCatching {
        InputManager::class.java.getMethod(
            "injectInputEvent", InputEvent::class.java, Int::class.javaPrimitiveType, Int::class.javaPrimitiveType,
        )
    }.getOrNull()
    private val taskDisplayId = ActivityManager.RunningTaskInfo::class.java.getField("displayId")
    private val taskUserId = ActivityManager.RunningTaskInfo::class.java.getField("userId")
    private val activityTasks = Class.forName("android.app.ActivityTaskManager").getMethod("getService").invoke(null)
    private val taskManager = Class.forName("android.app.IActivityTaskManager")
    private val applicationThread = Class.forName("android.app.IApplicationThread")
    private val startActivity = taskManager.getMethod(
        "startActivityAsUser",
        applicationThread,
        String::class.java,
        String::class.java,
        Intent::class.java,
        String::class.java,
        IBinder::class.java,
        String::class.java,
        Int::class.javaPrimitiveType,
        Int::class.javaPrimitiveType,
        Class.forName("android.app.ProfilerInfo"),
        Bundle::class.java,
        Int::class.javaPrimitiveType,
    )
    private val moveTaskToFront = runCatching {
        taskManager.getMethod(
            "moveTaskToFront", applicationThread, String::class.java,
            Int::class.javaPrimitiveType, Int::class.javaPrimitiveType, Bundle::class.java,
        )
    }.getOrNull()

    init {
        check(Process.myUid() == OX_SHELL_UID || Process.myUid() == 0)
        check(shellContext.checkSelfPermission("android.permission.ADD_TRUSTED_DISPLAY") ==
            PackageManager.PERMISSION_GRANTED)
        check(shellContext.checkSelfPermission("android.permission.INJECT_EVENTS") ==
            PackageManager.PERMISSION_GRANTED)
        check(shellContext.checkSelfPermission("android.permission.REAL_GET_TASKS") ==
            PackageManager.PERMISSION_GRANTED)
    }

    val textInputAvailable = injectTargetedInput != null &&
        shellContext.checkSelfPermission("android.permission.QUERY_ALL_PACKAGES") == PackageManager.PERMISSION_GRANTED
    val switchAppAvailable = moveTaskToFront != null &&
        shellContext.checkSelfPermission("android.permission.REORDER_TASKS") == PackageManager.PERMISSION_GRANTED

    fun isTextTarget(packageName: String, uid: Int): Boolean =
        textInputAvailable && Process.isApplicationUid(uid) &&
            runCatching {
                shellContext.packageManager.getPackagesForUid(uid)?.singleOrNull() == packageName
            }.getOrDefault(false)

    // 具备 ADD_TRUSTED_DISPLAY 的用户服务设置系统旗标，创建后由 isLive 核对副屏。
    @SuppressLint("WrongConstant")
    fun create(name: String, width: Int, height: Int, density: Int, surface: Surface): VirtualDisplay {
        val flags = DisplayManager.VIRTUAL_DISPLAY_FLAG_OWN_CONTENT_ONLY or
            SUPPORTS_TOUCH or DESTROY_CONTENT_ON_REMOVAL or TRUSTED or TOUCH_FEEDBACK_DISABLED or
            OWN_FOCUS or STEAL_TOP_FOCUS_DISABLED
        return displays.createVirtualDisplay(name, width, height, density, surface, flags)
            ?: OxSecondaryDisplayError.fail(OxSecondaryDisplayError.DISPLAY_ERROR, "系统未能创建副屏。")
    }

    fun resize(display: VirtualDisplay, width: Int, height: Int, density: Int, surface: Surface) {
        display.resize(width, height, density)
        display.surface = surface
        val deadline = SystemClock.uptimeMillis() + 800
        do {
            val geometry = display.display?.mode
            if (geometry?.physicalWidth == width && geometry.physicalHeight == height) return
            SystemClock.sleep(25)
        } while (SystemClock.uptimeMillis() < deadline)
        OxSecondaryDisplayError.fail(OxSecondaryDisplayError.DISPLAY_ERROR, "系统未更新副屏尺寸。")
    }

    fun isLive(display: VirtualDisplay, name: String): Boolean {
        val current = display.display
        if (current == null || current.displayId <= Display.DEFAULT_DISPLAY || !current.isValid) {
            return false
        }
        return current.name == name && current.flags and REQUIRED_DISPLAY_FLAGS == REQUIRED_DISPLAY_FLAGS &&
            current.flags and Display.FLAG_SECURE == 0 && removeMode.call(current) == REMOVE_CONTENT_DESTROY
    }

    fun launch(displayId: Int, component: ComponentName, target: ComponentName): Int {
        check(displayId > Display.DEFAULT_DISPLAY)
        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
            .setComponent(component)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_MULTIPLE_TASK or
                Intent.FLAG_ACTIVITY_EXCLUDE_FROM_RECENTS or Intent.FLAG_ACTIVITY_NO_USER_ACTION)
        if (!activities.isActivityStartAllowedOnDisplay(shellContext, displayId, intent)) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.LAUNCH_FAILED, "系统限制此应用在副屏运行。")
        }
        val existingTasks = displayTasks(displayId).mapTo(mutableSetOf()) { it.taskId }
        val options = ActivityOptions.makeBasic().setLaunchDisplayId(displayId)
        val started = startActivity.call(
            activityTasks, null, SHELL_PACKAGE, null, intent, null, null, null, -1, 0, null,
            options.toBundle(), userId,
        )
        if (started != START_SUCCESS) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.LAUNCH_FAILED, "系统未在副屏创建独立应用任务。")
        }
        return awaitFrontTask(displayId, timeoutMs = 2400) {
            it.taskId !in existingTasks && matchesAppTask(it, component, target)
        }
    }

    @Suppress("DEPRECATION")
    private fun displayTasks(displayId: Int): List<ActivityManager.RunningTaskInfo> {
        check(displayId > Display.DEFAULT_DISPLAY)
        return activities.getRunningTasks(64).filter {
            taskDisplayId.getInt(it) == displayId && taskUserId.getInt(it) == userId
        }
    }

    fun matchesAppTask(
        task: ActivityManager.RunningTaskInfo,
        component: ComponentName,
        target: ComponentName,
    ): Boolean {
        val packageName = component.packageName
        if (task.topActivity?.packageName != packageName) return false
        val entry = task.baseIntent?.component
        val base = task.baseActivity
        // 部分启动器入口会结束自身，再在同一副屏创建同包的实际任务。
        return entry == component || base == target ||
            (entry?.packageName == packageName && base?.packageName == packageName)
    }

    fun frontTask(displayId: Int): Int? = displayTasks(displayId).firstOrNull()?.taskId

    fun frontVisibleTask(displayId: Int): ActivityManager.RunningTaskInfo? =
        displayTasks(displayId).firstOrNull { it.isVisible && it.isRunning && it.topActivity != null }

    fun hasTask(displayId: Int, taskId: Int, component: ComponentName, target: ComponentName) =
        displayTasks(displayId).any { it.taskId == taskId && matchesAppTask(it, component, target) }

    fun revealTask(displayId: Int, taskId: Int) {
        val tasks = displayTasks(displayId)
        if (tasks.firstOrNull { it.isVisible && it.topActivity != null }?.taskId == taskId) return
        val move = moveTaskToFront
        if (move == null || !switchAppAvailable || tasks.none { it.taskId == taskId }) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.LAUNCH_FAILED, "此副屏任务当前不可用。")
        }
        // Shizuku 用户服务使用 Shell UID，调用包由系统按此 UID 核对。
        move.call(
            activityTasks, null, SHELL_PACKAGE, taskId, ActivityManager.MOVE_TASK_NO_USER_ACTION,
            ActivityOptions.makeBasic().setLaunchDisplayId(displayId).toBundle(),
        )
        awaitFrontTask(displayId) { it.taskId == taskId }
    }

    private fun awaitFrontTask(
        displayId: Int,
        timeoutMs: Long = 1000,
        matches: (ActivityManager.RunningTaskInfo) -> Boolean,
    ): Int {
        val deadline = SystemClock.uptimeMillis() + timeoutMs
        do {
            val front = frontVisibleTask(displayId)
            if (front != null && front.topActivity != null && matches(front)) return front.taskId
            SystemClock.sleep(40)
        } while (SystemClock.uptimeMillis() < deadline)
        OxSecondaryDisplayError.fail(OxSecondaryDisplayError.LAUNCH_FAILED, "系统未让所选应用显示在副屏。")
    }

    fun inject(displayId: Int, event: InputEvent) {
        if (!assignInputDisplay(displayId, event) || injectInput.call(input, event, WAIT_FOR_RESULT) != true) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INPUT_FAILED, "系统没有接受副屏输入。")
        }
    }

    fun injectTextKey(displayId: Int, uid: Int, event: KeyEvent) {
        val inject = requireNotNull(injectTargetedInput)
        if (!assignInputDisplay(displayId, event) || inject.call(input, event, WAIT_FOR_RESULT, uid) != true) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.TEXT_INPUT_FAILED, "系统未确认副屏按键派发。")
        }
    }

    private fun assignInputDisplay(displayId: Int, event: InputEvent): Boolean {
        check(displayId > Display.DEFAULT_DISPLAY)
        setInputDisplay.call(event, displayId)
        return getInputDisplay.call(event) == displayId
    }

    private fun Method.call(receiver: Any?, vararg arguments: Any?): Any? = try {
        invoke(receiver, *arguments)
    } catch (error: InvocationTargetException) {
        throw error.targetException
    }

    private companion object {
        const val SHELL_PACKAGE = "com.android.shell"
        const val START_SUCCESS = 0
        const val WAIT_FOR_RESULT = 1
        const val REMOVE_CONTENT_DESTROY = 1

        // Android 14 起可组合使用这些 DisplayManager 旗标。创建后校验系统实际设置的 Display 旗标。
        const val SUPPORTS_TOUCH = 1 shl 6
        const val DESTROY_CONTENT_ON_REMOVAL = 1 shl 8
        const val TRUSTED = 1 shl 10
        const val TOUCH_FEEDBACK_DISABLED = 1 shl 13
        const val OWN_FOCUS = 1 shl 14
        const val STEAL_TOP_FOCUS_DISABLED = 1 shl 16
        const val REQUIRED_DISPLAY_FLAGS = Display.FLAG_PRIVATE or (1 shl 7) or (1 shl 11) or (1 shl 12)
    }
}
