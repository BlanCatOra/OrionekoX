package io.github.blancatora.orionekox.runtime.display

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
        val surface: Surface,
        val width: Int,
        val height: Int,
    ) {
        val displayId: Int = display.display.displayId
        var control = OxSecondaryDisplayControl(null, 0)
        var touching = false
    }

    @Synchronized
    override fun attach(clientLifetime: IBinder): Bundle = reply {
        secondaryDisplayUnsupported(context)?.let {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.UNSUPPORTED, it)
        }
        platformCall(OxSecondaryDisplayError.UNSUPPORTED, "系统未开放 Shizuku 副屏和输入能力。") {
            platform
        }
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
            val selected = ComponentName.unflattenFromString(component)
            if (!validId || selected == null || width !in 320..1280 || height !in 320..1600 ||
                density !in 120..480 || !surface.isValid
            ) {
                OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "副屏参数无效。")
            }
            val info = secondaryDisplayLauncherApps(context, selected.packageName)
                .firstOrNull { secondaryDisplayComponent(it.activityInfo) == selected }?.activityInfo
                ?: OxSecondaryDisplayError.fail(
                    OxSecondaryDisplayError.LAUNCH_FAILED, "此应用没有可在副屏创建独立任务的入口。",
                )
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
            val target = ComponentName(info.packageName, info.targetActivity ?: info.name)
            val session = Session(sessionId, name, created, surface, width, height)
            platformCall(OxSecondaryDisplayError.LAUNCH_FAILED, "系统拒绝在副屏启动此应用。") {
                platform.launch(session.displayId, selected, target)
            }
            requireSecondaryDisplayUnlocked(context)
            active = session
            putInt("displayId", session.displayId)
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

    @Synchronized
    override fun isLive(sessionId: String): Boolean = asClient {
        val session = active
        session?.id == sessionId && platform.isLive(session.display, session.name)
    }

    @Synchronized
    override fun setOwner(sessionId: String, agentId: String?, controlEpoch: Long): Bundle = reply {
        val session = requireSession(sessionId)
        if (controlEpoch <= session.control.epoch || agentId?.isBlank() == true ||
            (agentId?.length ?: 0) > 256
        ) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.OWNER_CHANGED, "副屏控制权已变更。")
        }
        session.control = OxSecondaryDisplayControl(agentId, controlEpoch)
    }

    override fun touch(
        sessionId: String,
        agentId: String?,
        controlEpoch: Long,
        x: Float,
        y: Float,
        toX: Float,
        toY: Float,
        swipe: Boolean,
    ): Bundle = reply {
        if (x !in 0f..1f || y !in 0f..1f || toX !in 0f..1f || toY !in 0f..1f) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "触点超出副屏范围。")
        }
        val down = SystemClock.uptimeMillis()
        val session = synchronized(this) {
            requireSession(sessionId).also {
                it.control.requireMatch(agentId, controlEpoch)
                if (it.touching) {
                    OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INPUT_FAILED, "副屏正在处理触摸。")
                }
                motion(it, down, MotionEvent.ACTION_DOWN, x, y)
                it.touching = true
            }
        }
        var lastX = x
        var lastY = y
        try {
            if (swipe) {
                for (step in 1..12) {
                    SystemClock.sleep(20)
                    val fraction = step / 12f
                    synchronized(this) {
                        requireSession(sessionId).control.requireMatch(agentId, controlEpoch)
                        lastX = x + fraction * (toX - x)
                        lastY = y + fraction * (toY - y)
                        motion(session, down, MotionEvent.ACTION_MOVE, lastX, lastY)
                    }
                }
            }
            synchronized(this) {
                requireSession(sessionId).control.requireMatch(agentId, controlEpoch)
                motion(session, down, MotionEvent.ACTION_UP, lastX, lastY)
                session.touching = false
            }
        } finally {
            synchronized(this) {
                if (session.touching && active === session) {
                    session.touching = false
                    // 接管发生在滑动中间时，结束原副屏的手势。
                    runCatching {
                        requireSecondaryDisplayUnlocked(context)
                        if (platform.isLive(session.display, session.name)) {
                            motion(session, down, MotionEvent.ACTION_CANCEL, lastX, lastY)
                        }
                    }
                }
            }
        }
    }

    @Synchronized
    override fun pressBack(sessionId: String, agentId: String?, controlEpoch: Long): Bundle = reply {
        val session = requireSession(sessionId)
        session.control.requireMatch(agentId, controlEpoch)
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

    private fun motion(session: Session, down: Long, action: Int, x: Float, y: Float) {
        val event = MotionEvent.obtain(
            down, SystemClock.uptimeMillis(), action, x * (session.width - 1), y * (session.height - 1), 0,
        )
        try {
            event.source = InputDevice.SOURCE_TOUCHSCREEN
            sendInput(session, event)
        } finally {
            event.recycle()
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
}
