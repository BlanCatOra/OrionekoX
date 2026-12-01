package io.github.blancatora.orionekox.runtime.display

import android.annotation.TargetApi
import android.content.ComponentName
import android.content.Context
import android.hardware.display.VirtualDisplay
import android.os.Binder
import android.os.Bundle
import android.os.IBinder
import android.os.Process
import android.os.SystemClock
import android.util.Log
import android.view.InputDevice
import android.view.KeyCharacterMap
import android.view.KeyEvent
import android.view.MotionEvent
import android.view.Surface
import java.util.UUID
import kotlin.system.exitProcess

class OxSecondaryDisplayUserService(private val context: Context) : IOxSecondaryDisplayService.Stub() {
    private val clientUid = context.applicationInfo.uid
    private val platform by lazy { OxSecondaryDisplayPlatform(context, clientUid) }
    private var client: IBinder? = null
    private var clientDeath: IBinder.DeathRecipient? = null
    private var active: Session? = null

    private class Session(
        val id: String,
        val name: String,
        val display: VirtualDisplay,
        var surface: Surface,
        var width: Int,
        var height: Int,
        val density: Int,
        opened: OpenedTask?,
    ) {
        val displayId: Int = display.display.displayId
        val appTasks = mutableMapOf<ComponentName, OpenedTask>().apply {
            if (opened != null) put(opened.app.entry, opened)
        }
        var foreground: ObservedForeground? = null
        var control = OxSecondaryDisplayControl(null, 0)
        var touch: Touch? = null
        var cancelledInputThrough = 0L

        fun requireInput(agentId: String?, controlEpoch: Long, sequence: Long) {
            control.requireMatch(agentId, controlEpoch)
            if (sequence > 0 && sequence <= cancelledInputThrough) {
                throw secondaryDisplayInputCancelled()
            }
        }
    }

    private data class App(val entry: ComponentName, val target: ComponentName, val uid: Int, val label: String)
    private data class OpenedTask(val app: App, val id: Int)
    private data class ObservedForeground(
        val target: Pair<Int, ComponentName>?,
        val app: App?,
        val state: OxSecondaryDisplayForeground,
    )

    private data class Contact(val x: Float, val y: Float) {
        val isInBounds: Boolean get() = x in 0f..1f && y in 0f..1f

        fun toward(end: Contact, fraction: Float) = Contact(
            x + fraction * (end.x - x), y + fraction * (end.y - y),
        )
    }

    private class Touch(
        val down: Long,
        val sequence: Long,
        val observer: IOxSecondaryDisplayGestureObserver?,
        var first: Contact,
        var second: Contact? = null,
    )

    @Synchronized
    override fun attach(clientLifetime: IBinder): Bundle = reply {
        secondaryDisplayUnsupported(context)?.let {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.UNSUPPORTED, it)
        }
        val backend = platformCall(OxSecondaryDisplayError.UNSUPPORTED, "系统未开放 Shizuku 副屏和输入能力。") {
            platform
        }
        putBoolean("textInputAvailable", backend.textInputAvailable)
        if (client == clientLifetime) return@reply
        detachClient()
        val death = IBinder.DeathRecipient {
            synchronized(this) {
                if (client == clientLifetime) detachClient()
            }
        }
        clientLifetime.linkToDeath(death, 0)
        client = clientLifetime
        clientDeath = death
    }

    @Synchronized
    override fun start(
        sessionId: String,
        component: String,
        width: Int,
        height: Int,
        density: Int,
        surface: Surface,
    ): Bundle = reply {
        var display: VirtualDisplay? = null
        try {
            requireAttached()
            requireSecondaryDisplayUnlocked(context)
            if (active != null) {
                OxSecondaryDisplayError.fail(OxSecondaryDisplayError.NOT_READY, "请先关闭当前副屏。")
            }
            val validId = runCatching { UUID.fromString(sessionId).toString() == sessionId }.getOrDefault(false)
            val selected = component.takeIf { it.isNotEmpty() }?.let(ComponentName::unflattenFromString)
            if (!validId || (component.isNotEmpty() && selected == null) ||
                width !in 320..1280 || height !in 320..1600 ||
                density !in 120..480 || !surface.isValid
            ) {
                OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "副屏参数无效。")
            }
            val app = selected?.let(::resolveApp)
            if (app == null && !platform.switchAppAvailable) {
                OxSecondaryDisplayError.fail(OxSecondaryDisplayError.NOT_READY, "此设备需选择应用后启动副屏。")
            }
            val name = "OrionekoX-$sessionId"
            val created = platformCall(
                OxSecondaryDisplayError.DISPLAY_ERROR, "系统未能创建独立副屏。请检查 Shizuku 后重试。",
            ) {
                platform.create(name, width, height, density, surface)
            }
            display = created
            if (!platform.isLive(created, name)) {
                OxSecondaryDisplayError.fail(
                    OxSecondaryDisplayError.UNSUPPORTED, "系统未启用副屏的独立焦点或任务清理能力。",
                )
            }
            requireSecondaryDisplayUnlocked(context)
            val displayId = created.display.displayId
            val opened = app?.let {
                val task = platformCall(OxSecondaryDisplayError.LAUNCH_FAILED, "系统拒绝在副屏启动此应用。") {
                    platform.launch(displayId, it.entry, it.target)
                }
                OpenedTask(it, task)
            }
            requireSecondaryDisplayUnlocked(context)
            val session = Session(sessionId, name, created, surface, width, height, density, opened)
            foreground(session).state.pack(this)
            active = session
            putInt("displayId", displayId)
            putBoolean("switchAppAvailable", platform.switchAppAvailable)
        } finally {
            if (active?.surface !== surface) {
                try {
                    display?.release()
                } finally {
                    surface.release()
                }
            }
        }
    }

    private fun resolveApp(component: ComponentName): App {
        val launcher = secondaryDisplayLauncherApps(context, component.packageName)
            .firstOrNull { secondaryDisplayComponent(it.activityInfo) == component }
            ?: OxSecondaryDisplayError.fail(
                OxSecondaryDisplayError.LAUNCH_FAILED, "此应用没有可在副屏创建独立任务的入口。",
            )
        val info = launcher.activityInfo
        val label = launcher.loadLabel(context.packageManager).toString().ifBlank { info.packageName }
        return App(component, ComponentName(info.packageName, info.targetActivity ?: info.name), info.applicationInfo.uid, label)
    }

    // Session 由通过 Android 版本检查的用户服务创建。
    @TargetApi(OX_SECONDARY_DISPLAY_MIN_SDK)
    private fun foreground(session: Session, opening: OpenedTask? = null): ObservedForeground {
        val task = platformCall(OxSecondaryDisplayError.DISPLAY_ERROR, "无法读取副屏当前应用。") {
            platform.frontVisibleTask(session.displayId)
        }
        val top = task?.topActivity
        val target = if (task != null && top != null) task.taskId to top else null
        val app = if (task != null && top != null) {
            fun matches(opened: OpenedTask): Boolean =
                opened.id == task.taskId && opened.app.entry.packageName == top.packageName &&
                    (task.baseIntent?.component == opened.app.entry || task.baseActivity == opened.app.target)
            val opened = opening?.takeIf(::matches) ?: session.appTasks.values.firstOrNull(::matches)
            opened?.app
        } else null
        val previous = session.foreground
        if (previous != null && previous.target == target && previous.app == app) return previous
        val label = app?.label ?: top?.packageName?.let { name ->
            val packages = context.packageManager
            runCatching { packages.getApplicationLabel(packages.getApplicationInfo(name, 0)).toString() }
                .getOrNull()?.ifBlank { name } ?: name
        } ?: "未打开应用"
        val state = OxSecondaryDisplayForeground(
            (previous?.state?.epoch ?: 0) + 1, target != null,
            app?.entry?.flattenToShortString(), label,
            app != null && platform.isTextTarget(app.entry.packageName, app.uid),
        )
        return ObservedForeground(target, app, state).also { session.foreground = it }
    }

    @Synchronized
    override fun inspectForeground(sessionId: String): Bundle = reply {
        foreground(requireSession(sessionId)).state.pack(this)
    }

    @Synchronized
    override fun setOwner(
        sessionId: String, agentId: String?, controlEpoch: Long, allowAppSwitch: Boolean,
    ): Bundle = reply {
        val session = requireSession(sessionId)
        if (controlEpoch <= session.control.epoch || agentId?.isBlank() == true ||
            (agentId?.length ?: 0) > 256
        ) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.OWNER_CHANGED, "副屏控制权已变更。")
        }
        session.control = OxSecondaryDisplayControl(
            agentId, controlEpoch,
            canSwitchApps = agentId != null && allowAppSwitch &&
                platform.switchAppAvailable && session.appTasks.size > 1,
        )
        cancelTouch(session)
        putBoolean("agentCanSwitchApps", session.control.canSwitchApps)
    }

    @Synchronized
    override fun rotate(sessionId: String, controlEpoch: Long, surface: Surface): Bundle = reply {
        try {
            val session = requireSession(sessionId)
            session.control.requireMatch(null, controlEpoch)
            if (!surface.isValid) {
                OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "副屏画面缓冲区无效。")
            }
            cancelTouch(session)
            val width = session.height
            val height = session.width
            try {
                platformCall(OxSecondaryDisplayError.DISPLAY_ERROR, "暂时无法切换副屏方向。") {
                    platform.resize(session.display, width, height, session.density, surface)
                }
                requireSecondaryDisplayUnlocked(context)
            } catch (error: Exception) {
                if (error is OxSecondaryDisplayFailure && error.errorCode == OxSecondaryDisplayError.DEVICE_LOCKED) {
                    releaseDisplay()
                    throw error
                }
                val restored = runCatching {
                    platform.resize(session.display, session.width, session.height, session.density, session.surface)
                }.isSuccess
                if (!restored) {
                    releaseDisplay()
                    OxSecondaryDisplayError.fail(OxSecondaryDisplayError.SESSION_EXPIRED, "无法恢复副屏画面，请重新打开应用。")
                }
                throw error
            }
            val previousSurface = session.surface
            session.surface = surface
            session.width = width
            session.height = height
            session.control = session.control.afterDisplayChange()
            previousSurface.release()
        } finally {
            if (active?.surface !== surface) surface.release()
        }
    }

    @Synchronized
    override fun switchApp(
        sessionId: String, agentId: String?, controlEpoch: Long, component: String, surface: Surface,
    ): Bundle = reply {
        try {
            val session = requireSession(sessionId)
            session.control.requireMatch(agentId, controlEpoch)
            if (!platform.switchAppAvailable || !surface.isValid) {
                OxSecondaryDisplayError.fail(OxSecondaryDisplayError.NOT_READY, "当前设备无法切换副屏应用。")
            }
            val selected = ComponentName.unflattenFromString(component)
                ?: OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "副屏应用无效。")
            val remembered = session.appTasks[selected]?.id
            if (agentId != null && (!session.control.canSwitchApps || remembered == null)) {
                OxSecondaryDisplayError.fail(OxSecondaryDisplayError.OWNER_CHANGED, "未授权 Agent 切换至此应用。")
            }
            val app = resolveApp(selected)
            cancelTouch(session)
            val previousTask = platform.frontTask(session.displayId)
            val (task, current) = try {
                platformCall(OxSecondaryDisplayError.LAUNCH_FAILED, "系统未切换到所选副屏应用。") {
                    val task = if (remembered != null &&
                        platform.hasTask(session.displayId, remembered, app.entry, app.target)
                    ) {
                        platform.revealTask(session.displayId, remembered)
                        remembered
                    } else if (agentId != null) {
                        OxSecondaryDisplayError.fail(
                            OxSecondaryDisplayError.LAUNCH_FAILED, "此应用任务已结束，请在副屏重新打开。",
                        )
                    } else {
                        platform.launch(session.displayId, app.entry, app.target)
                    }
                    requireSecondaryDisplayUnlocked(context)
                    val observed = foreground(session, OpenedTask(app, task)).state
                    // 新读取队列从所选任务开始，旧帧随原缓冲区释放。
                    session.display.surface = surface
                    task to observed
                }
            } catch (error: Exception) {
                if (error is OxSecondaryDisplayFailure && error.errorCode == OxSecondaryDisplayError.DEVICE_LOCKED) {
                    releaseDisplay()
                    throw error
                }
                val restored = runCatching {
                    if (previousTask != null) {
                        platform.revealTask(session.displayId, previousTask)
                    } else {
                        check(platform.frontTask(session.displayId) == null)
                    }
                    session.display.surface = session.surface
                }.isSuccess
                if (!restored) {
                    releaseDisplay()
                    OxSecondaryDisplayError.fail(OxSecondaryDisplayError.SESSION_EXPIRED, "无法恢复原副屏，请重新打开应用。")
                }
                throw error
            }
            val previousSurface = session.surface
            session.surface = surface
            session.appTasks[selected] = OpenedTask(app, task)
            session.control = session.control.afterDisplayChange()
            previousSurface.release()
            current.pack(this)
        } finally {
            if (active?.surface !== surface) surface.release()
        }
    }

    override fun touch(
        sessionId: String,
        agentId: String?,
        controlEpoch: Long,
        foregroundEpoch: Long,
        inputSequence: Long,
        x: Float,
        y: Float,
        toX: Float,
        toY: Float,
        swipe: Boolean,
        observer: IOxSecondaryDisplayGestureObserver?,
    ): Bundle = reply {
        val from = Contact(x, y)
        val to = Contact(toX, toY)
        if (!to.isInBounds) invalidContact()
        gesture(
            sessionId, agentId, controlEpoch, foregroundEpoch, inputSequence, observer,
            from, end = to.takeIf { swipe },
        )
    }

    override fun longPress(
        sessionId: String,
        agentId: String?,
        controlEpoch: Long,
        foregroundEpoch: Long,
        inputSequence: Long,
        x: Float,
        y: Float,
        timeoutMs: Int,
        observer: IOxSecondaryDisplayGestureObserver?,
    ): Bundle = reply {
        val holdMs = timeoutMs.coerceIn(0, 2500) + 80L
        gesture(
            sessionId, agentId, controlEpoch, foregroundEpoch, inputSequence, observer,
            Contact(x, y), holdMs = holdMs,
        )
    }

    override fun pinch(
        sessionId: String,
        agentId: String?,
        controlEpoch: Long,
        foregroundEpoch: Long,
        inputSequence: Long,
        from: FloatArray,
        to: FloatArray,
        observer: IOxSecondaryDisplayGestureObserver?,
    ): Bundle = reply {
        if (from.size != 4 || to.size != 4) invalidContact()
        val start = Contact(from[0], from[1])
        val secondStart = Contact(from[2], from[3])
        val end = Contact(to[0], to[1])
        val secondEnd = Contact(to[2], to[3])
        if (start == secondStart || end == secondEnd) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "两个触点需要分开。")
        }
        gesture(
            sessionId, agentId, controlEpoch, foregroundEpoch, inputSequence, observer,
            start, end, secondStart to secondEnd,
        )
    }

    private fun gesture(
        sessionId: String,
        agentId: String?,
        controlEpoch: Long,
        foregroundEpoch: Long,
        inputSequence: Long,
        observer: IOxSecondaryDisplayGestureObserver?,
        start: Contact,
        end: Contact? = null,
        secondPath: Pair<Contact, Contact>? = null,
        holdMs: Long = 0,
    ) {
        if (listOfNotNull(start, end, secondPath?.first, secondPath?.second).any { !it.isInBounds }) {
            invalidContact()
        }
        fun requireCurrent(): Session = requireSession(sessionId).also {
            it.requireInput(agentId, controlEpoch, inputSequence)
            requireForeground(it, foregroundEpoch)
        }
        val touch = Touch(SystemClock.uptimeMillis(), inputSequence, observer.takeIf { agentId != null }, start)
        val session = synchronized(this) {
            requireCurrent().also {
                if (it.touch != null) {
                    OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INPUT_FAILED, "副屏正在处理触摸。")
                }
                motion(it, touch, MotionEvent.ACTION_DOWN)
                it.touch = touch
            }
        }
        try {
            if (secondPath != null) {
                synchronized(this) {
                    requireCurrent()
                    touch.second = secondPath.first
                    motion(session, touch, MotionEvent.ACTION_POINTER_DOWN or SecondPointer)
                }
            }
            if (holdMs > 0) {
                val deadline = SystemClock.uptimeMillis() + holdMs
                while (SystemClock.uptimeMillis() < deadline) {
                    SystemClock.sleep(minOf(24L, (deadline - SystemClock.uptimeMillis()).coerceAtLeast(0L)))
                    synchronized(this) { requireCurrent() }
                }
            }
            if (end != null) {
                for (step in 1..12) {
                    SystemClock.sleep(20)
                    val fraction = step / 12f
                    synchronized(this) {
                        requireCurrent()
                        touch.first = start.toward(end, fraction)
                        touch.second = secondPath?.let { (from, to) -> from.toward(to, fraction) }
                        motion(session, touch, MotionEvent.ACTION_MOVE)
                    }
                }
            }
            synchronized(this) {
                requireCurrent()
                if (touch.second != null) {
                    motion(session, touch, MotionEvent.ACTION_POINTER_UP or SecondPointer)
                    touch.second = null
                }
                motion(session, touch, MotionEvent.ACTION_UP)
                session.touch = null
            }
        } finally {
            synchronized(this) {
                if (active === session && session.touch === touch) cancelTouch(session)
            }
        }
    }

    @Synchronized
    override fun cancelInput(sessionId: String, agentId: String, controlEpoch: Long, inputSequence: Long): Bundle = reply {
        val session = requireSession(sessionId)
        session.control.requireMatch(agentId, controlEpoch)
        if (inputSequence <= 0) return@reply
        // 输入队列按序提交，停止信号可以先于该次输入到达 Binder。
        session.cancelledInputThrough = maxOf(session.cancelledInputThrough, inputSequence)
        if (session.touch?.sequence == inputSequence) cancelTouch(session)
    }

    private fun cancelTouch(session: Session) {
        val touch = session.touch ?: return
        session.touch = null
        runCatching {
            requireSecondaryDisplayUnlocked(context)
            if (platform.isLive(session.display, session.name)) {
                motion(session, touch, MotionEvent.ACTION_CANCEL)
            }
        }
    }

    @Synchronized
    override fun pressBack(
        sessionId: String, agentId: String?, controlEpoch: Long, foregroundEpoch: Long, inputSequence: Long,
    ): Bundle = reply {
        val session = requireSession(sessionId)
        session.requireInput(agentId, controlEpoch, inputSequence)
        requireForeground(session, foregroundEpoch)
        val down = SystemClock.uptimeMillis()
        for (action in listOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP)) {
            requireSession(sessionId)
            val event = KeyEvent(
                down, SystemClock.uptimeMillis(), action, KeyEvent.KEYCODE_BACK, 0, 0,
                KeyCharacterMap.VIRTUAL_KEYBOARD, 0, 0, InputDevice.SOURCE_KEYBOARD,
            )
            sendInput(session, event)
        }
    }

    override fun typeText(
        sessionId: String, agentId: String?, controlEpoch: Long, foregroundEpoch: Long, inputSequence: Long,
        text: String, guard: IOxSecondaryDisplayTextGuard,
    ): Bundle = reply {
        synchronized(this) {
            requireSession(sessionId).requireInput(agentId, controlEpoch, inputSequence)
        }
        if (!platform.textInputAvailable) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.TEXT_INPUT_UNAVAILABLE, "系统未开放定向的副屏键盘输入。")
        }
        val value = requireSecondaryDisplayText(text)
        val keys = platformCall(OxSecondaryDisplayError.TEXT_INPUT_FAILED, "系统未能处理副屏按键。") {
            secondaryDisplayTextKeys(value)
        }
        // 锁外回查主进程的控制权和取消信号，副屏服务仍可处理接管或停止。
        dispatchSecondaryDisplayTextKeys(keys, checkCurrent = {
            platformCall(OxSecondaryDisplayError.SESSION_EXPIRED, "副屏文字操作已结束。") {
                guard.checkCurrent().requireDisplaySuccess()
            }
        }) { key, onDispatch ->
            synchronized(this) {
                val session = requireSession(sessionId)
                session.requireInput(agentId, controlEpoch, inputSequence)
                sendTextKey(session, foregroundEpoch, key.keyCode, key.metaState, key.scanCode, onDispatch)
            }
        }
    }

    @Synchronized
    override fun pressKey(
        sessionId: String, agentId: String?, controlEpoch: Long, foregroundEpoch: Long, inputSequence: Long, key: String,
    ): Bundle = reply {
        val session = requireSession(sessionId)
        session.requireInput(agentId, controlEpoch, inputSequence)
        sendTextKey(session, foregroundEpoch, requireSecondaryDisplayKey(key))
    }

    private fun sendTextKey(
        session: Session, foregroundEpoch: Long, keyCode: Int, metaState: Int = 0, scanCode: Int = 0,
        onDispatch: () -> Unit = {},
    ) {
        val app = requireForeground(session, foregroundEpoch).app
        if (app == null || !platform.isTextTarget(app.entry.packageName, app.uid)) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.TEXT_TARGET_UNAVAILABLE, "系统无法将按键限定在所选应用。")
        }
        val down = SystemClock.uptimeMillis()
        onDispatch()
        for (action in listOf(KeyEvent.ACTION_DOWN, KeyEvent.ACTION_UP)) {
            val event = KeyEvent(
                down, SystemClock.uptimeMillis(), action, keyCode, 0, metaState,
                KeyCharacterMap.VIRTUAL_KEYBOARD, scanCode, 0, InputDevice.SOURCE_KEYBOARD,
            )
            platformCall(OxSecondaryDisplayError.TEXT_INPUT_FAILED, "系统未确认副屏按键派发。") {
                platform.injectTextKey(session.displayId, app.uid, event)
            }
        }
    }

    private fun requireForeground(session: Session, expected: Long): ObservedForeground {
        val current = foreground(session)
        if (current.state.epoch != expected || !current.state.hasApp) {
            throw secondaryDisplayForegroundChanged()
        }
        return current
    }

    @Synchronized
    override fun stop(sessionId: String) = asClient {
        if (active?.id == sessionId) releaseDisplay()
    }

    @Synchronized
    override fun destroy() {
        if (Binder.getCallingUid() != Process.myUid()) {
            throw SecurityException("Invalid Shizuku service caller")
        }
        try {
            detachClient()
        } finally {
            exitProcess(0)
        }
    }

    private fun invalidContact(): Nothing =
        OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "触点超出副屏范围。")

    private fun motion(session: Session, touch: Touch, action: Int) {
        val contacts = listOfNotNull(touch.first, touch.second)
        val properties = Array(contacts.size) { index ->
            MotionEvent.PointerProperties().apply {
                id = index
                toolType = MotionEvent.TOOL_TYPE_FINGER
            }
        }
        val coords = Array(contacts.size) { index ->
            MotionEvent.PointerCoords().apply {
                x = contacts[index].x * (session.width - 1)
                y = contacts[index].y * (session.height - 1)
                pressure = 1f
                size = 1f
            }
        }
        val event = MotionEvent.obtain(
            touch.down, SystemClock.uptimeMillis(), action, contacts.size, properties, coords,
            0, 0, 1f, 1f, 0, 0, InputDevice.SOURCE_TOUCHSCREEN, 0,
        )
        try {
            sendInput(session, event)
        } finally {
            event.recycle()
        }
        val observer = touch.observer ?: return
        when (action and MotionEvent.ACTION_MASK) {
            MotionEvent.ACTION_DOWN, MotionEvent.ACTION_POINTER_DOWN, MotionEvent.ACTION_MOVE -> runCatching {
                val points = FloatArray(contacts.size * 2)
                contacts.forEachIndexed { index, contact ->
                    points[index * 2] = contact.x
                    points[index * 2 + 1] = contact.y
                }
                observer.onContacts(points)
            }
        }
    }

    private fun sendInput(session: Session, event: android.view.InputEvent) {
        platformCall(OxSecondaryDisplayError.INPUT_FAILED, "系统拒绝向副屏发送输入。") {
            platform.inject(session.displayId, event)
        }
    }

    private inline fun <T> asClient(run: () -> T): T {
        if (Binder.getCallingUid() != clientUid) throw SecurityException("Invalid secondary display caller")
        val identity = Binder.clearCallingIdentity()
        try {
            return run()
        } finally {
            Binder.restoreCallingIdentity(identity)
        }
    }

    private inline fun reply(run: Bundle.() -> Unit): Bundle = asClient {
        try {
            Bundle().apply(run)
        } catch (error: OxSecondaryDisplayFailure) {
            error.toReply()
        }
    }

    private inline fun <T> platformCall(code: Int, message: String, run: () -> T): T = try {
        run()
    } catch (error: OxSecondaryDisplayFailure) {
        throw error
    } catch (error: Exception) {
        Log.w("OxSecondaryDisplay", "$message ${error.javaClass.simpleName}")
        OxSecondaryDisplayError.fail(code, message)
    }

    private fun requireAttached() {
        if (client?.isBinderAlive != true) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.NOT_READY, "副屏控制服务未连接。")
        }
    }

    private fun requireSession(sessionId: String): Session {
        requireAttached()
        requireSecondaryDisplayUnlocked(context)
        val session = active
        if (session?.id != sessionId || !platform.isLive(session.display, session.name)) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.SESSION_EXPIRED, "副屏会话已结束。")
        }
        return session
    }

    private fun detachClient() {
        clientDeath?.let { death -> runCatching { client?.unlinkToDeath(death, 0) } }
        client = null
        clientDeath = null
        releaseDisplay()
    }

    private fun releaseDisplay() {
        val session = active ?: return
        active = null
        try {
            session.display.release()
        } finally {
            session.surface.release()
        }
    }

    private companion object {
        const val SecondPointer = 1 shl MotionEvent.ACTION_POINTER_INDEX_SHIFT
    }
}
