package io.github.blancatora.orionekox.runtime.display

import android.content.BroadcastReceiver
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.ServiceConnection
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.graphics.Canvas
import android.graphics.PixelFormat
import android.icu.text.AlphabeticIndex
import android.icu.util.ULocale
import android.media.ImageReader
import android.os.Binder
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.RemoteException
import android.os.SystemClock
import android.view.Display
import android.view.Surface
import android.view.ViewConfiguration
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import rikka.shizuku.Shizuku
import java.io.ByteArrayOutputStream
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

internal class OxSecondaryDisplayBridge(
    private val context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {
    private val main = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(messenger, "orionekox/secondary_display")
    private val actions = Executors.newSingleThreadScheduledExecutor()
    // 接管和停止独立于输入队列，正在运行的手势也会重新检查授权。
    private val controls = Executors.newSingleThreadExecutor()
    private val unsupported = secondaryDisplayUnsupported(context)
    private val notice = OxSecondaryDisplayNotice(context)
    private val clientLifetime = Binder()
    private val args = Shizuku.UserServiceArgs(ComponentName(context, OxSecondaryDisplayUserService::class.java))
        .processNameSuffix("secondary_display").daemon(false).version(15)
    private var connection: Connection? = null
    private var connectionIssue: String? = null
    private var backendUnsupported = false
    private var observing = false
    private var closed = false
    private var starting: String? = null
    private var pendingPreview: String? = null
    private var nextGestureId = 0L
    @Volatile private var active: Session? = null

    private val binderReceived = Shizuku.OnBinderReceivedListener {
        connectionIssue = null
        backendUnsupported = false
        refreshConnection()
        channel.invokeMethod("shizukuStateChanged", null)
    }
    private val binderDead = Shizuku.OnBinderDeadListener {
        disconnect()
        connectionIssue = null
        backendUnsupported = false
        channel.invokeMethod("shizukuStateChanged", null)
    }
    private val permissionResult = Shizuku.OnRequestPermissionResultListener { code, grant ->
        if (code == PermissionRequest) {
            if (grant == PackageManager.PERMISSION_GRANTED) {
                connectionIssue = null
                refreshConnection()
            }
            channel.invokeMethod("shizukuStateChanged", null)
        }
    }
    private val screenOff = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            starting = null
            active?.let { retire(it) }
        }
    }
    private val noticeReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            val session = active ?: return
            if (intent == null || intent.getStringExtra(OxSecondaryDisplayNotice.SESSION) != session.id) return
            val epoch = intent.getLongExtra(OxSecondaryDisplayNotice.EPOCH, -1)
            when (intent.action) {
                OxSecondaryDisplayNotice.STOP -> retire(session)
                OxSecondaryDisplayNotice.TAKE_OVER -> {
                    val control = session.control
                    if (control.agentId != null && epoch == control.ownerEpoch) changeOwner(session, null)
                }
            }
        }
    }

    init {
        notice.clear()
        channel.setMethodCallHandler(this)
    }

    fun receivePreviewIntent(intent: Intent) {
        if (intent.action != OxSecondaryDisplayNotice.OPEN) return
        val session = active ?: return
        if (intent.getStringExtra(OxSecondaryDisplayNotice.SESSION) != session.id) return
        pendingPreview = session.id
        channel.invokeMethod("previewRequested", null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "status" -> status(result)
                "requestPermission" -> requestPermission(result)
                "listApps" -> result.success(listApps())
                "appIcon" -> appIcon(call.required("component"), result)
                "start" -> start(call, result)
                "setOwner" -> setOwner(call, result)
                "rotate" -> rotate(call, result)
                "switchApp" -> switchApp(call, result)
                "openMonitor" -> openMonitor(call, result)
                "watchFrame" -> watchFrame(call, result)
                "capture", "tap", "swipe", "pinch", "longPress", "pressBack", "typeText", "pressKey" -> useSession(call, result)
                "cancelOperation" -> cancelOperation(call, result)
                "stop" -> stop(call, result)
                "takePendingPreview" -> {
                    val requested = pendingPreview
                    pendingPreview = null
                    result.success(requested != null && active?.id == requested && hasPermission())
                }
                else -> result.notImplemented()
            }
        } catch (error: Exception) {
            sendError(result, error)
        }
    }

    private fun observe() {
        if (Build.VERSION.SDK_INT < OX_SECONDARY_DISPLAY_MIN_SDK || observing || unsupported != null) return
        observing = true
        Shizuku.addBinderReceivedListener(binderReceived, main)
        Shizuku.addBinderDeadListener(binderDead, main)
        Shizuku.addRequestPermissionResultListener(permissionResult, main)
        context.registerReceiver(screenOff, IntentFilter(Intent.ACTION_SCREEN_OFF), Context.RECEIVER_NOT_EXPORTED)
        context.registerReceiver(noticeReceiver, OxSecondaryDisplayNotice.actionFilter(), Context.RECEIVER_NOT_EXPORTED)
    }

    private fun hasPermission() = runCatching {
        Shizuku.pingBinder() && Shizuku.checkSelfPermission() == PackageManager.PERMISSION_GRANTED
    }.getOrDefault(false)

    private fun refreshConnection() {
        if (closed || unsupported != null) return
        if (!hasPermission()) {
            if (connection != null) disconnect()
            return
        }
        if (connection != null || connectionIssue != null) return
        val version = runCatching { Shizuku.getVersion() }.getOrDefault(0)
        if (version < 13) {
            backendUnsupported = true
            connectionIssue = "请将 Shizuku 更新到 13 或更新版本。"
            return
        }
        val pending = Connection()
        connection = pending
        controls.execute {
            runCatching { Shizuku.bindUserService(args, pending) }.onFailure {
                main.post { connectionFailed(pending, "Shizuku 未能启动副屏服务。请检查运行状态后重试。") }
            }
        }
        main.postDelayed({
            if (connection === pending && pending.service == null) {
                connectionFailed(pending, "连接副屏服务超时。请检查 Shizuku 的运行状态后重试。")
            }
        }, 12000)
    }

    private inner class Connection : ServiceConnection {
        var service: IOxSecondaryDisplayService? = null
        var textInputAvailable = false

        override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
            if (connection !== this || binder == null) return
            val remote = IOxSecondaryDisplayService.Stub.asInterface(binder)
            controls.execute {
                val attached = runCatching { remote.attach(clientLifetime).requireDisplaySuccess() }
                main.post {
                    if (connection !== this) return@post
                    val error = attached.exceptionOrNull()
                    if (error == null) {
                        textInputAvailable = attached.getOrThrow().getBoolean("textInputAvailable")
                        service = remote
                        channel.invokeMethod("shizukuStateChanged", null)
                    } else {
                        backendUnsupported = error is OxSecondaryDisplayFailure &&
                            error.errorCode == OxSecondaryDisplayError.UNSUPPORTED
                        connectionFailed(this, error.message.takeIf { backendUnsupported }
                            ?: "副屏服务未完成初始化。请检查 Shizuku 后重试。")
                    }
                }
            }
        }

        override fun onServiceDisconnected(name: ComponentName?) {
            connectionFailed(this, "Shizuku 副屏服务已断开。请重新连接。")
        }
    }

    private fun connectionFailed(origin: Connection, message: String) {
        if (connection === origin) {
            connectionIssue = message
            disconnect()
            channel.invokeMethod("shizukuStateChanged", null)
        }
    }

    private fun status(result: MethodChannel.Result) {
        observe()
        refreshConnection()
        val session = active
        if (session == null || session.changing) {
            result.success(snapshot())
            return
        }
        controls.execute {
            val checked = runCatching { inspectForeground(session) }
            main.post {
                if (active !== session) return@post result.success(snapshot())
                val error = checked.exceptionOrNull()
                if (error != null) {
                    if (error is RemoteException || error is OxSecondaryDisplayFailure &&
                        error.errorCode in listOf(OxSecondaryDisplayError.SESSION_EXPIRED, OxSecondaryDisplayError.DEVICE_LOCKED)
                    ) {
                        retire(session)
                    } else return@post sendError(result, error)
                } else {
                    updateForeground(session, checked.getOrThrow())
                }
                result.success(snapshot())
            }
        }
    }

    private fun inspectForeground(session: Session): OxSecondaryDisplayForeground =
        session.service.inspectForeground(session.id).requireDisplaySuccess().displayForeground()

    private fun refreshForeground(session: Session): OxSecondaryDisplayForeground =
        inspectForeground(session).also { current ->
            main.post { updateForeground(session, current) }
        }

    private fun updateForeground(session: Session, current: OxSecondaryDisplayForeground, notify: Boolean = true) {
        if (active !== session || current.epoch < session.foreground.epoch) return
        val previous = session.foreground
        if (current.epoch != previous.epoch) cancelAgentGesture(session)
        session.foreground = current
        val control = session.control
        if (notify && current.label != previous.label && control.agentId != null) {
            notice.show(session.id, control.ownerEpoch, current.label)
        }
    }

    private fun snapshot(): Map<String, Any?> {
        val message: String?
        val state: String
        when {
            unsupported != null -> {
                state = "unavailable"
                message = unsupported
            }
            !Shizuku.pingBinder() -> {
                state = "unavailable"
                message = if (shizukuInstalled()) "请先启动 Shizuku，再返回连接副屏。"
                    else "请安装并启动 Shizuku，再返回连接副屏。"
            }
            !hasPermission() -> {
                state = "permission"
                message = if (runCatching { Shizuku.shouldShowRequestPermissionRationale() }.getOrDefault(false)) {
                    "请在 Shizuku 的授权应用列表中允许 OrionekoX。"
                } else {
                    "请授权 Shizuku 创建并操作手机副屏。"
                }
            }
            connectionIssue != null -> {
                state = "unavailable"
                message = connectionIssue
            }
            connection?.service == null -> {
                state = "connecting"
                message = "正在连接副屏服务。"
            }
            else -> {
                state = "ready"
                message = runCatching { requireSecondaryDisplayUnlocked(context) }.exceptionOrNull()?.message
            }
        }
        val session = active?.takeIf { state == "ready" && message == null }
        return mapOf(
            "supported" to (unsupported == null && !backendUnsupported),
            "connection" to state,
            "message" to message,
            "textInputAvailable" to (state == "ready" && message == null &&
                (session?.textInputAvailable ?: connection?.textInputAvailable ?: false)),
            "monitorAvailable" to (session != null && OxSecondaryDisplayMonitorActivity.supported(context)),
            "switchAppAvailable" to (session?.switchAppAvailable == true),
            "session" to session?.describe(),
        )
    }

    private fun requestPermission(result: MethodChannel.Result) {
        unsupported?.let { OxSecondaryDisplayError.fail(OxSecondaryDisplayError.UNSUPPORTED, it) }
        observe()
        if (!Shizuku.pingBinder()) {
            val manager = context.packageManager.getLaunchIntentForPackage(OX_SHIZUKU_PACKAGE)
                ?: OxSecondaryDisplayError.fail(OxSecondaryDisplayError.NOT_READY, "请先安装并启动 Shizuku。")
            context.startActivity(manager.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
        } else if (!hasPermission()) {
            if (Shizuku.isPreV11() || Shizuku.getVersion() < 13) {
                OxSecondaryDisplayError.fail(OxSecondaryDisplayError.UNSUPPORTED, "请将 Shizuku 更新到 13 或更新版本。")
            }
            if (Shizuku.shouldShowRequestPermissionRationale()) {
                OxSecondaryDisplayError.fail(
                    OxSecondaryDisplayError.NOT_READY, "请在 Shizuku 的授权应用列表中允许 OrionekoX。",
                )
            }
            Shizuku.requestPermission(PermissionRequest)
        } else {
            connectionIssue = null
            backendUnsupported = false
            refreshConnection()
        }
        result.success(null)
    }

    private val appIndex by lazy {
        AlphabeticIndex<Any>(ULocale.SIMPLIFIED_CHINESE)
            .addLabels(ULocale.ENGLISH)
            .buildImmutableIndex()
    }

    private fun listApps(): List<Map<String, String>> = secondaryDisplayLauncherApps(context).map { resolve ->
        val info = resolve.activityInfo
        val label = resolve.loadLabel(context.packageManager).toString().ifBlank { info.packageName }
        val index = appIndex.getBucket(appIndex.getBucketIndex(label)).label
            .takeIf { it.length == 1 && it[0] in 'A'..'Z' } ?: "#"
        mapOf(
            "component" to secondaryDisplayComponent(info).flattenToShortString(),
            "label" to label,
            "index" to index,
        )
    }.distinctBy { it["component"] }.sortedBy { it["label"] }

    private fun appIcon(raw: String, result: MethodChannel.Result) {
        val component = ComponentName.unflattenFromString(raw)
        if (component == null) {
            result.success(null)
            return
        }
        actions.execute {
            val bytes = runCatching {
                val resolve = secondaryDisplayLauncherApps(context, component.packageName)
                    .firstOrNull { secondaryDisplayComponent(it.activityInfo) == component }
                    ?: return@runCatching null
                val icon = resolve.loadIcon(context.packageManager)
                val bitmap = Bitmap.createBitmap(96, 96, Bitmap.Config.ARGB_8888)
                try {
                    icon.setBounds(0, 0, 96, 96)
                    icon.draw(Canvas(bitmap))
                    ByteArrayOutputStream().use { output ->
                        if (bitmap.compress(Bitmap.CompressFormat.PNG, 100, output)) {
                            output.toByteArray()
                        } else null
                    }
                } finally {
                    bitmap.recycle()
                }
            }.getOrNull()
            main.post { result.success(bytes) }
        }
    }

    private fun shizukuInstalled(): Boolean = runCatching {
        context.packageManager.getApplicationInfo(OX_SHIZUKU_PACKAGE, 0)
    }.isSuccess

    private fun start(call: MethodCall, result: MethodChannel.Result) {
        observe()
        refreshConnection()
        requireSecondaryDisplayUnlocked(context)
        val service = connection?.service
            ?: OxSecondaryDisplayError.fail(OxSecondaryDisplayError.NOT_READY, "请先连接 Shizuku 副屏服务。")
        if (starting != null || active != null) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.NOT_READY, "请先关闭当前副屏。")
        }
        val component = call.argument<String>("component").orEmpty()
        val app = if (component.isEmpty()) null else
            listApps().firstOrNull { it["component"] == component }
                ?: OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "请选择可在副屏打开的应用。")
        val id = UUID.randomUUID().toString()
        starting = id
        actions.execute {
            val started = runCatching {
                val reader = ImageReader.newInstance(Width, Height, PixelFormat.RGBA_8888, 3)
                try {
                    val opened = service.start(id, component, Width, Height, Density, reader.surface)
                        .requireDisplaySuccess()
                    val displayId = opened.getInt("displayId")
                    if (displayId <= Display.DEFAULT_DISPLAY) {
                        OxSecondaryDisplayError.fail(OxSecondaryDisplayError.DISPLAY_ERROR, "系统返回的副屏无效。")
                    }
                    Session(
                        id, displayId, component, app?.getValue("label"), service, reader,
                        opened.displayForeground(), opened.getBoolean("switchAppAvailable"),
                    )
                } catch (error: Exception) {
                    runCatching { service.stop(id) }
                    reader.close()
                    throw error
                }
            }
            main.post {
                val session = started.getOrNull()
                if (starting != id || closed) {
                    if (session != null) {
                        if (closed) {
                            session.reader.close()
                        } else {
                            retire(session)
                        }
                    }
                    return@post sendError(result, expired())
                }
                starting = null
                if (session != null) {
                    active = session
                    result.success(snapshot())
                } else {
                    val error = started.exceptionOrNull()
                    if (error is OxSecondaryDisplayFailure && error.errorCode == OxSecondaryDisplayError.UNSUPPORTED) {
                        backendUnsupported = true
                        connectionIssue = error.message
                        disconnect()
                    }
                    sendError(result, error)
                }
            }
        }
    }

    private fun setOwner(call: MethodCall, result: MethodChannel.Result) {
        val session = requireSession(call)
        requireSecondaryDisplayUnlocked(context)
        val owner = call.required("owner")
        val actor = call.optionalActor()
        if ((owner != "user" && owner != "agent") || (owner == "agent") != (actor != null)) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "副屏控制权参数无效。")
        }
        val control = session.control
        if (actor != null) {
            session.requireStableDisplay()
            if (control.agentId != null) throw ownerChanged()
        }
        val expected = if (actor == null && control.agentId != null) control.ownerEpoch else control.epoch
        if (call.controlEpoch() != expected) {
            throw ownerChanged()
        }
        changeOwner(session, actor, result, allowAppSwitch = call.argument<Boolean>("allowAppSwitch") == true)
    }

    private fun openMonitor(call: MethodCall, result: MethodChannel.Result) {
        val session = requireSession(call)
        session.requireStableDisplay()
        if (!OxSecondaryDisplayMonitorActivity.supported(context)) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.UNSUPPORTED, "当前设备不支持画中画。")
        }
        val source = object : OxSecondaryDisplayMonitorActivity.Source {
            override val sessionId = session.id

            override fun capture(deliver: (OxSecondaryDisplayMonitorActivity.Picture?) -> Unit) =
                captureMonitor(session, deliver)

            override fun takeOver(epoch: Long): Boolean {
                val current = monitorPicture(session) ?: return false
                if (current.control.agentId == null || current.control.ownerEpoch != epoch) {
                    return false
                }
                changeOwner(session, null)
                return true
            }
        }
        source.capture { frame ->
            if (frame?.jpeg == null) {
                result.error("not_ready", "副屏画面还未就绪。", null)
                return@capture
            }
            OxSecondaryDisplayMonitorActivity.open(context, source, frame) { opened ->
                if (opened) result.success(null)
                else result.error("monitor_unavailable", "系统未打开画中画。请检查应用的画中画权限。", null)
            }
        }
    }

    private fun monitorPicture(session: Session): OxSecondaryDisplayMonitorActivity.Picture? {
        if (active !== session || !hasPermission() ||
            runCatching { requireSecondaryDisplayUnlocked(context) }.isFailure
        ) return null
        return OxSecondaryDisplayMonitorActivity.Picture(
            session.width, session.height, session.control, foregroundEpoch = session.foreground.epoch,
        )
    }

    private fun captureMonitor(session: Session, deliver: (OxSecondaryDisplayMonitorActivity.Picture?) -> Unit) {
        val before = monitorPicture(session) ?: return deliver(null)
        if (session.changing) return deliver(before)
        actions.execute {
            val sampled = runCatching {
                fun verify() {
                    if (active !== session || !hasPermission()) throw expired()
                    requireSecondaryDisplayUnlocked(context)
                    session.requireStableDisplay()
                    if (session.control != before.control) throw ownerChanged()
                }
                verify()
                val current = refreshForeground(session)
                session.capture(current.epoch, waitForInputFrame = false, checkCurrent = ::verify)
            }
            main.post {
                val current = monitorPicture(session)
                deliver(when {
                    current == null -> null
                    session.changing || current != before -> current
                    sampled.isFailure -> null
                    else -> current.copy(jpeg = sampled.getOrNull())
                })
            }
        }
    }

    private fun requireUserSession(call: MethodCall): Session {
        val session = requireSession(call)
        requireSecondaryDisplayUnlocked(context)
        session.requireStableDisplay()
        if (call.optionalActor() != null) throw ownerChanged()
        session.control.requireMatch(null, call.controlEpoch() ?: -1)
        return session
    }

    private fun rotate(call: MethodCall, result: MethodChannel.Result) {
        val session = requireUserSession(call)
        val width = session.height
        val height = session.width
        if (width == height) return result.success(snapshot())
        updateDisplay(session, width, height, result, apply = { epoch, surface ->
            session.service.rotate(session.id, epoch, surface)
        })
    }

    private fun switchApp(call: MethodCall, result: MethodChannel.Result) {
        val session = requireSession(call)
        requireSecondaryDisplayUnlocked(context)
        session.requireStableDisplay()
        val actor = call.optionalActor()
        val control = session.control
        control.requireMatch(actor?.agentId, call.controlEpoch() ?: -1, actor?.chatSessionId)
        if (!session.switchAppAvailable) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.NOT_READY, "当前设备无法切换副屏应用。")
        }
        val component: String
        val label: String
        if (actor == null) {
            component = call.required("component")
            val app = listApps().firstOrNull { it["component"] == component }
                ?: OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "请选择可在副屏打开的应用。")
            label = app.getValue("label")
        } else {
            if (!control.canSwitchApps) {
                OxSecondaryDisplayError.fail(OxSecondaryDisplayError.OWNER_CHANGED, "请在授权副屏时允许 Agent 切换应用。")
            }
            val app = session.openedApps.entries
                .elementAtOrNull((call.required("appId").toIntOrNull() ?: 0) - 1)
                ?: OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "请选择已授权的副屏应用。")
            component = app.key
            label = app.value
        }
        updateDisplay(
            session, session.width, session.height, result,
            operation = trackOperation(call, session, actor, control.epoch),
            apply = { epoch, surface -> session.service.switchApp(session.id, actor?.agentId, epoch, component, surface) },
            onSuccess = { applied ->
                session.openedApps[component] = label
                updateForeground(session, applied.displayForeground(), notify = false)
            },
        )
    }

    private fun updateDisplay(
        session: Session,
        width: Int,
        height: Int,
        result: MethodChannel.Result,
        operation: AgentOperation? = null,
        apply: (Long, Surface) -> Bundle,
        onSuccess: (Bundle) -> Unit = {},
    ) {
        val control = session.control
        cancelAgentGesture(session)
        session.changing = true
        actions.execute {
            val updated = runCatching {
                if (active !== session || !hasPermission()) throw expired()
                requireSecondaryDisplayUnlocked(context)
                session.control.requireMatch(control.agentId, control.epoch, control.chatSessionId)
                val reader = ImageReader.newInstance(width, height, PixelFormat.RGBA_8888, 3)
                val applied = try {
                    operation?.requireCurrent()
                    apply(control.epoch, reader.surface).requireDisplaySuccess()
                } catch (error: Exception) {
                    reader.close()
                    throw error
                }
                session.replaceReader(reader)
                applied
            }
            main.post {
                operation?.let { session.agentOperations.remove(it.id) }
                val error = updated.exceptionOrNull()
                if (active !== session) return@post sendError(result, error ?: expired())
                if (!hasPermission()) {
                    retire(session)
                    return@post sendError(result, expired())
                }
                session.changing = false
                if (error != null) {
                    if (error is RemoteException || error is OxSecondaryDisplayFailure &&
                        error.errorCode in listOf(OxSecondaryDisplayError.SESSION_EXPIRED, OxSecondaryDisplayError.DEVICE_LOCKED)
                    ) {
                        retire(session)
                    }
                    return@post sendError(result, error)
                }
                session.width = width
                session.height = height
                onSuccess(updated.getOrThrow())
                if (session.control != control) return@post sendError(result, ownerChanged())
                val changed = control.afterDisplayChange()
                session.control = changed
                if (changed.agentId != null) notice.show(session.id, changed.ownerEpoch, session.label)
                if (operation?.cancelled == true) sendError(result, secondaryDisplayInputCancelled())
                else result.success(snapshot())
            }
        }
    }

    private fun changeOwner(
        session: Session,
        actor: OxSecondaryDisplayActor?,
        result: MethodChannel.Result? = null,
        allowAppSwitch: Boolean = false,
    ) {
        val allow = allowAppSwitch && session.switchAppAvailable && session.openedApps.size > 1
        val changed = session.control.changeOwner(actor, session.changing, allow)
        session.control = changed
        cancelAgentGesture(session)
        if (actor == null) notice.clear()
        controls.execute {
            val applied = runCatching {
                if (active !== session || !hasPermission()) throw expired()
                session.service
                    .setOwner(session.id, changed.agentId, changed.epoch, changed.canSwitchApps)
                    .requireDisplaySuccess()
            }
            main.post {
                val error = applied.exceptionOrNull()
                if (error != null && active === session) retire(session)
                when {
                    error != null || active !== session -> result?.let { sendError(it, error ?: expired()) }
                    session.control != changed -> result?.let { sendError(it, ownerChanged()) }
                    else -> {
                        session.control = changed.copy(
                            canSwitchApps = applied.getOrThrow().getBoolean("agentCanSwitchApps"),
                        )
                        if (actor != null) notice.show(session.id, changed.ownerEpoch, session.label)
                        result?.success(snapshot())
                    }
                }
            }
        }
    }

    private fun useSession(call: MethodCall, result: MethodChannel.Result) {
        val session = requireSession(call)
        session.requireStableDisplay()
        val actor = call.optionalActor()
        val control = session.control
        val typing = call.method == "typeText"
        val keyPress = call.method == "pressKey"
        val longPress = call.method == "longPress"
        val pinch = call.method == "pinch"
        val capture = call.method == "capture"
        val userPreview = capture && actor == null
        val observeAfter = !capture && actor != null && call.argument<Boolean>("observeAfter") == true
        val requestedForeground = call.argument<Number>("foregroundEpoch")?.toLong()
        val foregroundEpoch = requestedForeground ?: session.foreground.epoch
        if (!userPreview) {
            val epoch = call.controlEpoch() ?: control.epoch.takeIf {
                call.argument<Any>("controlEpoch") == null && actor == null && !typing && !keyPress && !longPress && !pinch
            }
            control.requireMatch(actor?.agentId, epoch ?: -1, actor?.chatSessionId)
        }
        val touch = call.method == "tap" || call.method == "swipe" || longPress
        val swipe = call.method == "swipe"
        val x = if (touch) call.coordinate("x") else 0f
        val y = if (touch) call.coordinate("y") else 0f
        val toX = if (swipe) call.coordinate("toX") else x
        val toY = if (swipe) call.coordinate("toY") else y
        val from = if (pinch) call.pinchContacts("from") else null
        val to = if (pinch) call.pinchContacts("to") else null
        val viewFrame = if (actor != null && (touch || pinch)) call.argument<ByteArray>("viewFrame") else null
        val text = if (typing) requireSecondaryDisplayText(call.argument("text")) else null
        val key = if (keyPress) call.required("key").also { requireSecondaryDisplayKey(it) } else null
        // 使用 Android 应用进程当前的触摸设置，副屏服务运行在独立进程中。
        val pressTimeout = if (longPress) ViewConfiguration.getLongPressTimeout() else 0
        val operation = trackOperation(call, session, actor, control.epoch)
        val gesture = if (actor != null && (touch || pinch)) {
            AgentGesture(++nextGestureId, control, foregroundEpoch, call.method, operation)
        } else null
        val observer = gesture?.let { observeAgentGesture(session, it) }
        fun verifyControl() {
            session.requireStableDisplay()
            if (userPreview) {
                if (session.control.epoch != control.epoch) throw ownerChanged()
            } else {
                session.control.requireMatch(actor?.agentId, control.epoch, actor?.chatSessionId)
            }
        }
        fun verify() {
            operation?.requireCurrent()
            if (active !== session || !hasPermission()) throw expired()
            requireSecondaryDisplayUnlocked(context)
            verifyControl()
        }
        val textGuard = if (typing) object : IOxSecondaryDisplayTextGuard.Stub() {
            override fun checkCurrent(): Bundle {
                val caller = Binder.getCallingUid()
                if (caller != OX_SHELL_UID && caller != 0) throw SecurityException("Invalid secondary display caller")
                // 在 Binder 回调中读取已发布的状态。前台和设备锁定由副屏服务核对。
                return try {
                    operation?.requireCurrent()
                    if (active !== session) throw expired()
                    verifyControl()
                    Bundle.EMPTY
                } catch (error: OxSecondaryDisplayFailure) {
                    error.toReply()
                }
            }
        } else null
        actions.execute {
            var confirmedTextKeys = 0
            val performed = runCatching {
                verify()
                if (capture) {
                    val before = refreshForeground(session)
                    if ((!userPreview || requestedForeground != null) && before.epoch != foregroundEpoch) {
                        throw secondaryDisplayForegroundChanged()
                    }
                    val jpeg = session.capture(
                        before.epoch, waitForInputFrame = actor != null, allowUnchanged = true, checkCurrent = ::verify,
                        rememberAt = control.epoch.takeIf { actor != null },
                    )
                    if (!userPreview && refreshForeground(session).epoch != before.epoch) {
                        throw secondaryDisplayForegroundChanged()
                    }
                    jpeg
                } else {
                    if (viewFrame != null) {
                        val targets = when {
                            pinch -> requireNotNull(from) + requireNotNull(to)
                            swipe -> floatArrayOf(x, y, toX, toY)
                            else -> floatArrayOf(x, y)
                        }
                        verifyGestureView(session, foregroundEpoch, viewFrame, targets, ::verify)
                    }
                    val inputSequence = operation?.beginInput() ?: 0L
                    val inputStarted = System.nanoTime()
                    val agentId = actor?.agentId
                    var acknowledged = false
                    val dispatchedAt = try {
                        // 先投递手势登记，再调用 Binder。主线程据此核对触点和完成回执。
                        if (gesture != null) main.post {
                            if (isCurrentAgentGesture(session, gesture)) session.agentGesture = gesture
                        }
                        when (call.method) {
                            "typeText" -> session.service.typeText(
                                session.id, agentId, control.epoch, foregroundEpoch, inputSequence,
                                requireNotNull(text), requireNotNull(textGuard),
                            )
                            "pressKey" -> session.service.pressKey(session.id, agentId, control.epoch, foregroundEpoch, inputSequence, requireNotNull(key))
                            "pressBack" -> session.service.pressBack(session.id, agentId, control.epoch, foregroundEpoch, inputSequence)
                            "longPress" -> session.service.longPress(
                                session.id, agentId, control.epoch, foregroundEpoch, inputSequence, x, y, pressTimeout, observer,
                            )
                            "pinch" -> session.service.pinch(
                                session.id, agentId, control.epoch, foregroundEpoch, inputSequence,
                                requireNotNull(from), requireNotNull(to), observer,
                            )
                            else -> session.service.touch(
                                session.id, agentId, control.epoch, foregroundEpoch, inputSequence, x, y, toX, toY, swipe, observer,
                            )
                        }.requireDisplaySuccess()
                        if (text != null) confirmedTextKeys = text.codePointCount(0, text.length)
                        acknowledged = true
                        System.nanoTime()
                    } catch (error: RemoteException) {
                        if (typing) {
                            OxSecondaryDisplayError.fail(
                                OxSecondaryDisplayError.NOT_READY,
                                "Shizuku 副屏服务已断开。文字按键的派发状态未确认，请重新连接后查看副屏。",
                            )
                        }
                        throw error
                    } finally {
                        session.inputApplied(inputStarted)
                        if (gesture != null) main.post {
                            if (session.agentGesture !== gesture) return@post
                            if (acknowledged && runCatching { verify() }.isSuccess && isCurrentAgentGesture(session, gesture)) {
                                session.agentGesture = null
                                val points = when {
                                    pinch -> requireNotNull(to)
                                    swipe -> floatArrayOf(x, y, toX, toY)
                                    else -> floatArrayOf(x, y)
                                }
                                publishAgentGesture(session, gesture, "completed", points)
                            } else {
                                cancelAgentGesture(session)
                            }
                        }
                    }
                    if (observeAfter) {
                        observeDispatchedInput(session, foregroundEpoch, control.epoch, dispatchedAt, ::verify)
                    } else null
                }
            }
            main.post {
                val accepted = performed.mapCatching { value ->
                    verify()
                    if (capture && (!userPreview || requestedForeground != null) &&
                        session.foreground.epoch != foregroundEpoch
                    ) {
                        throw secondaryDisplayForegroundChanged()
                    }
                    if (observeAfter && session.foreground.epoch != foregroundEpoch) null else value
                }
                val error = accepted.exceptionOrNull()?.let {
                    if (confirmedTextKeys > 0 && it is OxSecondaryDisplayFailure) {
                        it.withTextDispatch(confirmedTextKeys, confirmedTextKeys)
                    } else it
                }
                operation?.let { session.agentOperations.remove(it.id) }
                if (active === session && error is OxSecondaryDisplayFailure &&
                    error.errorCode in listOf(OxSecondaryDisplayError.SESSION_EXPIRED, OxSecondaryDisplayError.DEVICE_LOCKED)
                ) {
                    retire(session)
                }
                if (error != null) {
                    sendError(result, error)
                } else {
                    result.success(accepted.getOrNull())
                }
            }
        }
    }

    private fun watchFrame(call: MethodCall, result: MethodChannel.Result) {
        val session = requireSession(call)
        session.requireStableDisplay()
        val actor = call.optionalActor() ?: throw ownerChanged()
        val control = session.control
        control.requireMatch(actor.agentId, call.controlEpoch() ?: -1, actor.chatSessionId)
        val epoch = call.argument<Number>("foregroundEpoch")?.toLong() ?: session.foreground.epoch
        val reference = call.argument<ByteArray>("viewFrame")?.takeIf { it.isNotEmpty() }
            ?: OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "请提供最近一张副屏画面。")
        val region = call.watchRegion()
        val wait = call.argument<Int>("waitMillis")?.takeIf { it in 0..MaxWatchMillis }
            ?: OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "副屏等待时间无效。")
        val operation = trackOperation(call, session, actor, control.epoch)
        val deadline = SystemClock.uptimeMillis() + wait
        data class Observation(val image: ByteArray?)

        fun verify() {
            operation?.requireCurrent()
            if (active !== session || !hasPermission()) throw expired()
            requireSecondaryDisplayUnlocked(context)
            session.requireStableDisplay()
            session.control.requireMatch(actor.agentId, control.epoch, actor.chatSessionId)
        }

        fun verifyForeground() {
            val foreground = refreshForeground(session)
            if (!foreground.hasApp || foreground.epoch != epoch) throw secondaryDisplayForegroundChanged()
        }

        fun finish(sample: Result<Observation>) {
            main.post {
                operation?.let { session.agentOperations.remove(it.id) }
                val accepted = sample.mapCatching {
                    verify()
                    if (session.foreground.epoch != epoch) throw secondaryDisplayForegroundChanged()
                    it
                }
                val error = accepted.exceptionOrNull()
                if (active === session && error is OxSecondaryDisplayFailure &&
                    error.errorCode in listOf(OxSecondaryDisplayError.SESSION_EXPIRED, OxSecondaryDisplayError.DEVICE_LOCKED)
                ) {
                    retire(session)
                }
                if (error == null) result.success(accepted.getOrThrow().image) else sendError(result, error)
            }
        }

        fun sample() {
            val outcome = runCatching<Observation?> {
                verify()
                verifyForeground()
                val frame = session.frameAt(
                    epoch, waitForInputFrame = wait == 0, allowUnchanged = true, checkCurrent = ::verify,
                )
                if (frame != null && !session.matchesView(frame, epoch, control.epoch, reference, region)) {
                    val jpeg = session.encode(frame, epoch, control.epoch)
                        ?: OxSecondaryDisplayError.fail(OxSecondaryDisplayError.NOT_READY, "副屏画面还未就绪。")
                    verifyForeground()
                    Observation(jpeg)
                } else if (SystemClock.uptimeMillis() >= deadline) {
                    if (frame == null) {
                        OxSecondaryDisplayError.fail(OxSecondaryDisplayError.NOT_READY, "副屏画面还未就绪。")
                    }
                    Observation(null)
                } else null
            }
            val error = outcome.exceptionOrNull()
            val observation = outcome.getOrNull()
            when {
                error != null -> finish(Result.failure(error))
                observation != null -> finish(Result.success(observation))
                else -> runCatching {
                    val delay = (deadline - SystemClock.uptimeMillis()).coerceIn(0L, WatchIntervalMillis)
                    actions.schedule({ sample() }, delay, TimeUnit.MILLISECONDS)
                }.onFailure { finish(Result.failure(expired())) }
            }
        }
        // 每次取帧完成即归还操作线程，让预览和其他状态请求继续更新。
        actions.execute { sample() }
    }

    private fun verifyGestureView(
        session: Session, foregroundEpoch: Long, reference: ByteArray, targets: FloatArray, verify: () -> Unit,
    ) {
        val foreground = refreshForeground(session)
        if (!foreground.hasApp || foreground.epoch != foregroundEpoch) throw secondaryDisplayForegroundChanged()
        val frame = session.capture(
            foregroundEpoch, waitForInputFrame = true, allowUnchanged = true, checkCurrent = verify,
        )
            ?: OxSecondaryDisplayError.fail(OxSecondaryDisplayError.NOT_READY, "副屏画面还未就绪。请调用 view 重新定位。")
        if (!secondaryDisplayViewMatches(reference, frame, targets)) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.CONTENT_CHANGED, "触点附近的画面已变化。请调用 view 重新定位。")
        }
        verify()
    }

    private fun observeDispatchedInput(
        session: Session, foregroundEpoch: Long, controlEpoch: Long, dispatchedAt: Long, verify: () -> Unit,
    ): ByteArray? = try {
        verify()
        val before = refreshForeground(session)
        if (!before.hasApp || before.epoch != foregroundEpoch) {
            null
        } else {
            val jpeg = session.capture(
                foregroundEpoch, waitForInputFrame = true, afterDispatch = dispatchedAt, checkCurrent = verify,
                rememberAt = controlEpoch,
            )
            jpeg?.takeIf { refreshForeground(session).epoch == foregroundEpoch }
        }
    } catch (_: Exception) {
        // 输入已派发。读取画面失败时仍交付输入回执，便于先查看再继续操作。
        null
    }

    private fun observeAgentGesture(session: Session, gesture: AgentGesture): IOxSecondaryDisplayGestureObserver =
        object : IOxSecondaryDisplayGestureObserver.Stub() {
            override fun onContacts(points: FloatArray) {
                main.post {
                    if (session.agentGesture === gesture && isCurrentAgentGesture(session, gesture)) {
                        publishAgentGesture(session, gesture, "active", points)
                    }
                }
            }
        }

    private fun isCurrentAgentGesture(session: Session, gesture: AgentGesture): Boolean {
        val control = session.control
        val operation = gesture.operation
        return active === session && !session.changing && control.epoch == gesture.control.epoch &&
            control.ownerEpoch == gesture.control.ownerEpoch && session.foreground.epoch == gesture.foregroundEpoch &&
            session.foreground.hasApp &&
            (operation == null || (!operation.cancelled && session.agentOperations[operation.id] === operation))
    }

    private fun cancelAgentGesture(session: Session) {
        val gesture = session.agentGesture ?: return
        session.agentGesture = null
        publishAgentGesture(session, gesture, "cancelled", floatArrayOf())
    }

    private fun publishAgentGesture(session: Session, gesture: AgentGesture, phase: String, points: FloatArray) {
        if (closed) return
        runCatching {
            channel.invokeMethod("agentGesture", mapOf(
                "sessionId" to session.id,
                "controlEpoch" to gesture.control.epoch,
                "foregroundEpoch" to gesture.foregroundEpoch,
                "operationId" to gesture.id,
                "kind" to gesture.kind,
                "phase" to phase,
                "points" to points.map { it.toDouble() },
            ))
        }
    }

    private fun trackOperation(
        call: MethodCall, session: Session, actor: OxSecondaryDisplayActor?, controlEpoch: Long,
    ): AgentOperation? {
        val id = call.operationId() ?: return null
        if (actor == null || session.agentOperations.containsKey(id)) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "副屏操作标识无效。")
        }
        return AgentOperation(id, ++session.inputSequence, actor, controlEpoch).also {
            session.agentOperations[id] = it
        }
    }

    private fun cancelOperation(call: MethodCall, result: MethodChannel.Result) {
        val session = active
        val operation = call.operationId()?.let { session?.agentOperations?.get(it) }
        if (session == null || session.id != call.required("sessionId") || operation == null ||
            operation.actor != call.optionalActor() || operation.controlEpoch != call.controlEpoch()
        ) {
            result.success(null)
            return
        }
        val inputStarted = operation.cancel()
        if (session.agentGesture?.operation === operation) cancelAgentGesture(session)
        if (!inputStarted) {
            result.success(null)
            return
        }
        controls.execute {
            val cancelled = runCatching {
                if (active === session && hasPermission()) {
                    session.service.cancelInput(
                        session.id, operation.actor.agentId, operation.controlEpoch, operation.sequence,
                    ).requireDisplaySuccess()
                }
            }
            main.post {
                val error = cancelled.exceptionOrNull()
                if (error == null) result.success(null) else sendError(result, error)
            }
        }
    }

    private fun stop(call: MethodCall, result: MethodChannel.Result) {
        val id = call.required("sessionId")
        val session = active
        if (session?.id != id) {
            result.success(null)
            return
        }
        retire(session, result)
    }

    private fun requireSession(call: MethodCall): Session {
        val id = call.required("sessionId")
        val session = active
        if (session?.id != id || !hasPermission()) throw expired()
        return session
    }

    private fun expired() = OxSecondaryDisplayFailure(OxSecondaryDisplayError.SESSION_EXPIRED, "副屏会话已结束。")

    private fun ownerChanged() = OxSecondaryDisplayFailure(OxSecondaryDisplayError.OWNER_CHANGED, "副屏控制权已变更，请确认当前状态。")

    private fun retire(session: Session, result: MethodChannel.Result? = null) {
        if (active === session) {
            active = null
            cancelAgentGesture(session)
            pendingPreview = null
            notice.clear()
        }
        controls.execute {
            val stopped = runCatching { session.service.stop(session.id) }
            if (result != null) main.post {
                val error = stopped.exceptionOrNull()
                if (error != null && error !is RemoteException) sendError(result, error) else result.success(null)
            }
        }
        actions.execute { session.reader.close() }
    }

    private fun disconnect() {
        starting = null
        active?.let { retire(it) }
        val previous = connection ?: return
        connection = null
        controls.execute { runCatching { Shizuku.unbindUserService(args, previous, true) } }
    }

    fun close() {
        if (closed) return
        closed = true
        channel.setMethodCallHandler(null)
        if (observing) {
            Shizuku.removeBinderReceivedListener(binderReceived)
            Shizuku.removeBinderDeadListener(binderDead)
            Shizuku.removeRequestPermissionResultListener(permissionResult)
            context.unregisterReceiver(screenOff)
            context.unregisterReceiver(noticeReceiver)
        }
        disconnect()
        controls.shutdown()
        actions.shutdown()
    }

    private fun MethodCall.required(key: String): String =
        argument<String>(key)?.takeIf { it.isNotBlank() }
            ?: OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "副屏参数不完整。")

    private fun MethodCall.watchRegion(): OxSecondaryDisplayRegion? {
        val value = argument<Any>("watchRegion") ?: return null
        if (value is List<*> && value.size == 4) {
            val points = value.mapNotNull { (it as? Number)?.toDouble()?.takeIf { point -> point in 0.0..1.0 } }
            if (points.size == 4 && points[0] < points[2] && points[1] < points[3]) {
                return OxSecondaryDisplayRegion(points[0], points[1], points[2], points[3])
            }
        }
        OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "副屏观察区域无效。")
    }

    private fun MethodCall.controlEpoch(): Long? = when (val value = argument<Any>("controlEpoch")) {
        is Int -> value.toLong()
        is Long -> value
        else -> null
    }

    private fun MethodCall.operationId(): Long? = when (val value = argument<Any>("operationId")) {
        null -> null
        is Int, is Long -> (value as Number).toLong().takeIf { it > 0 }
            ?: OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "副屏操作标识无效。")
        else -> OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "副屏操作标识无效。")
    }

    private fun MethodCall.optionalActor(): OxSecondaryDisplayActor? {
        val agent = argument<String>("agentId")
        val conversation = argument<String>("chatSessionId")
        if (agent == null && conversation == null) return null
        if (agent.isNullOrBlank() || agent.length > 256 || conversation.isNullOrBlank() || conversation.length > 256) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "副屏授权缺少有效的 Agent 或对话标识。")
        }
        return OxSecondaryDisplayActor(agent, conversation)
    }

    private fun MethodCall.coordinate(key: String): Float = coordinate(argument<Any>(key))

    private fun MethodCall.pinchContacts(key: String): FloatArray {
        val values = argument<Any>(key) as? List<*>
        if (values?.size != 4) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "请给出两个触点坐标。")
        }
        return FloatArray(4) { coordinate(values[it]) }
    }

    private fun coordinate(value: Any?): Float {
        val number = (value as? Number)?.toDouble()
        if (number == null || number !in 0.0..1.0) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.INVALID_ARGUMENT, "触点超出副屏范围。")
        }
        return number.toFloat()
    }

    private fun sendError(result: MethodChannel.Result, error: Throwable?) {
        when (error) {
            is OxSecondaryDisplayFailure -> result.error(OxSecondaryDisplayError.name(error.errorCode), error.message, null)
            is RemoteException -> result.error("not_ready", "Shizuku 副屏服务已断开。请重新连接。", null)
            is ClassCastException -> result.error("invalid_argument", "副屏参数类型无效。", null)
            else -> result.error("display_error", "副屏操作失败。请检查 Shizuku 后重试。", null)
        }
    }

    private class AgentGesture(
        val id: Long,
        val control: OxSecondaryDisplayControl,
        val foregroundEpoch: Long,
        val kind: String,
        val operation: AgentOperation?,
    )

    private class AgentOperation(
        val id: Long, val sequence: Long, val actor: OxSecondaryDisplayActor, val controlEpoch: Long,
    ) {
        @Volatile var cancelled = false
            private set
        private var inputStarted = false

        fun requireCurrent() {
            if (cancelled) throw secondaryDisplayInputCancelled()
        }

        @Synchronized
        fun beginInput(): Long {
            requireCurrent()
            inputStarted = true
            return sequence
        }

        @Synchronized
        fun cancel(): Boolean {
            if (cancelled) return false
            cancelled = true
            return inputStarted
        }
    }

    private class Session(
        val id: String,
        val displayId: Int,
        initialComponent: String,
        initialLabel: String?,
        val service: IOxSecondaryDisplayService,
        var reader: ImageReader,
        @Volatile var foreground: OxSecondaryDisplayForeground,
        val switchAppAvailable: Boolean,
    ) {
        @Volatile var control = OxSecondaryDisplayControl(null, 0)
        @Volatile var changing = false
        val openedApps = linkedMapOf<String, String>().apply {
            if (initialLabel != null) put(initialComponent, initialLabel)
        }
        val agentOperations = mutableMapOf<Long, AgentOperation>()
        var agentGesture: AgentGesture? = null
        var inputSequence = 0L
        val label get() = foreground.label
        val textInputAvailable get() = foreground.textInputAvailable
        var width = reader.width
        var height = reader.height
        private data class View(val frame: OxSecondaryDisplayFrame, val epoch: Long, val control: Long)
        private var frame: OxSecondaryDisplayFrame? = null
        private var frameEpoch: Long? = null
        private var sentView: View? = null
        private var inputTime = 0L
        private var settleUntil = 0L

        fun describe(): Map<String, Any?> = mapOf(
            "id" to id,
            "displayId" to displayId,
            "width" to width,
            "height" to height,
            "owner" to if (control.agentId == null) "user" else "agent",
            "agentId" to control.agentId,
            "chatSessionId" to control.chatSessionId,
            "controlEpoch" to control.epoch,
            "ownerEpoch" to control.ownerEpoch,
            "agentCanSwitchApps" to control.canSwitchApps,
            "changing" to changing,
            "label" to label,
            "component" to foreground.component,
            "foregroundEpoch" to foreground.epoch,
            "hasForegroundApp" to foreground.hasApp,
            "openedApps" to openedApps.entries.mapIndexed { index, app ->
                mapOf("id" to (index + 1).toString(), "component" to app.key, "label" to app.value)
            },
        )

        fun requireStableDisplay() {
            if (changing) {
                OxSecondaryDisplayError.fail(OxSecondaryDisplayError.NOT_READY, "正在调整副屏画面。")
            }
        }

        fun replaceReader(next: ImageReader) {
            val previous = reader
            reader = next
            frame = null
            sentView = null
            inputTime = 0L
            settleUntil = 0L
            previous.close()
        }

        fun inputApplied(started: Long) {
            inputTime = started
            // 输入已进入窗口队列后，给副屏合成器两次刷新机会。
            settleUntil = SystemClock.uptimeMillis() + 35
        }

        fun capture(
            epoch: Long,
            waitForInputFrame: Boolean,
            afterDispatch: Long? = null,
            allowUnchanged: Boolean = false,
            checkCurrent: () -> Unit,
            rememberAt: Long? = null,
        ): ByteArray? {
            val beforeInput = sentView?.takeIf {
                afterDispatch != null && it.epoch == epoch && it.control == rememberAt
            }?.frame
            return frameAt(epoch, waitForInputFrame, afterDispatch, allowUnchanged, checkCurrent, beforeInput)
                ?.let { encode(it, epoch, rememberAt) }
        }

        fun encode(frame: OxSecondaryDisplayFrame, epoch: Long, rememberAt: Long?): ByteArray? =
            frame.jpeg()?.also {
                if (rememberAt != null) sentView = View(frame, epoch, rememberAt)
            }

        fun matchesView(
            candidate: OxSecondaryDisplayFrame, epoch: Long, control: Long,
            reference: ByteArray, region: OxSecondaryDisplayRegion?,
        ): Boolean {
            val view = sentView ?: return false
            return view.epoch == epoch && view.control == control && view.frame.encodedAs(reference) &&
                view.frame.matches(candidate, region)
        }

        fun frameAt(
            epoch: Long,
            waitForInputFrame: Boolean,
            afterDispatch: Long? = null,
            allowUnchanged: Boolean = false,
            checkCurrent: () -> Unit,
            differentFrom: OxSecondaryDisplayFrame? = null,
        ): OxSecondaryDisplayFrame? {
            if (frameEpoch != epoch) {
                frame = null
                sentView = null
                frameEpoch = epoch
            }
            val pending = afterDispatch ?: inputTime
            if (pending == 0L) {
                readFrame(0)
                return frame
            }
            val settle = settleUntil - SystemClock.uptimeMillis()
            if (settle > 0) {
                if (!waitForInputFrame) return frame
                SystemClock.sleep(settle)
            }
            val deadline = settleUntil + 250
            while (true) {
                checkCurrent()
                if (readFrame(pending, requireTimestamp = afterDispatch != null) &&
                    (differentFrom == null || !differentFrom.matches(requireNotNull(frame), region = null))
                ) {
                    inputTime = 0
                    return frame
                }
                if (!waitForInputFrame) {
                    if (afterDispatch == null && SystemClock.uptimeMillis() >= deadline) inputTime = 0
                    return frame
                }
                val remaining = deadline - SystemClock.uptimeMillis()
                if (remaining <= 0) break
                SystemClock.sleep(minOf(16L, remaining))
            }
            if (afterDispatch == null) inputTime = 0
            return if (allowUnchanged) frame else null
        }

        private fun readFrame(notBefore: Long, requireTimestamp: Boolean = false): Boolean {
            val width = reader.width
            val height = reader.height
            val latest = reader.acquireLatestImage() ?: return false
            latest.use { image ->
                if (image.timestamp < notBefore && (requireTimestamp || image.timestamp > 0)) return false
                val plane = image.planes.single()
                val rowBytes = width * 4
                if (image.width != width || image.height != height || plane.pixelStride != 4 ||
                    plane.rowStride < rowBytes
                ) {
                    OxSecondaryDisplayError.fail(OxSecondaryDisplayError.DISPLAY_ERROR, "副屏画面格式已变更。")
                }
                val next = frame?.takeUnless { it === sentView?.frame } ?: OxSecondaryDisplayFrame(width, height)
                next.read(plane.buffer, plane.rowStride)
                frame = next
            }
            return true
        }
    }

    private companion object {
        const val MaxWatchMillis = 5000
        const val WatchIntervalMillis = 100L
        const val PermissionRequest = 1903
        const val Width = 720
        const val Height = 1280
        const val Density = 240
    }
}
