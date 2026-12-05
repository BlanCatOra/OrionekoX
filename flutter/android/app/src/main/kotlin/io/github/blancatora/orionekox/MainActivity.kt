package io.github.blancatora.orionekox

import io.github.blancatora.orionekox.runtime.OxInteractiveTerminals
import io.github.blancatora.orionekox.runtime.OxTerminalBackgroundBridge
import io.github.blancatora.orionekox.runtime.OxTerminalSessionService
import io.github.blancatora.orionekox.runtime.OxReplyNotifications
import android.Manifest
import android.content.ActivityNotFoundException
import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Color
import android.location.Location
import android.location.LocationManager
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.PersistableBundle
import android.provider.Settings
import android.view.Display
import android.view.View
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import io.github.blancatora.orionekox.runtime.OxAgentDiaryHost
import io.github.blancatora.orionekox.runtime.OxContainerRuntime
import io.github.blancatora.orionekox.runtime.OxWorkflowJob
import io.github.blancatora.orionekox.runtime.OxDreamingJob
import io.github.blancatora.orionekox.runtime.OxDeviceDiscoveryRuntime
import io.github.blancatora.orionekox.runtime.OxIncomingShares
import io.github.blancatora.orionekox.runtime.OxFilePickerRuntime
import io.github.blancatora.orionekox.runtime.OxLegacyUserData
import io.github.blancatora.orionekox.runtime.OxOperitScriptRuntime
import io.github.blancatora.orionekox.runtime.OxVoiceAudio
import io.github.blancatora.orionekox.runtime.OxVaultRuntime
import io.github.blancatora.orionekox.runtime.OxWirelessPairingService
import io.github.blancatora.orionekox.runtime.OxAndroidSettings
import io.github.blancatora.orionekox.runtime.OxSharedStorage
import io.github.blancatora.orionekox.runtime.assistant.OxAssistantLauncherShortcut
import io.github.blancatora.orionekox.runtime.assistant.OxSystemAssistant
import io.github.blancatora.orionekox.runtime.assistant.OxSystemAssistantBridge
import io.github.blancatora.orionekox.runtime.display.OxSecondaryDisplayBridge
import io.github.blancatora.orionekox.runtime.music.OxMusicPlaybackChannel
import io.github.blancatora.orionekox.runtime.speech.OxLocalSpeechBridge
import io.github.blancatora.orionekox.runtime.usage.OxDeviceUsageChannel
import kotlin.math.roundToInt

class MainActivity : FlutterActivity() {
    private val mainHandler = Handler(Looper.getMainLooper())
    private var terminalConnection: OxInteractiveTerminals.Connection? = null
    private var terminalBackground: OxTerminalBackgroundBridge? = null
    private var replyNotifications: OxReplyNotifications? = null

    private var incomingShares: MethodChannel? = null
    private var tutorialLinks: MethodChannel? = null
    private var pendingTutorial = false

    /// 文件选择器运行时；onActivityResult 需要转发给它。
    private var filePicker: OxFilePickerRuntime? = null
    private var containerRuntime: OxContainerRuntime? = null
    private var vaultRuntime: OxVaultRuntime? = null
    private var diaryHost: OxAgentDiaryHost? = null
    private var googleWorkspaceAuthorization: OxGoogleWorkspaceAuthorization? = null
    private var operitScripts: OxOperitScriptRuntime? = null
    private var voiceAudio: OxVoiceAudio? = null
    private var localSpeech: OxLocalSpeechBridge? = null
    private var secondaryDisplay: OxSecondaryDisplayBridge? = null
    private var deviceUsage: OxDeviceUsageChannel? = null
    private var musicPlayback: OxMusicPlaybackChannel? = null
    private val systemAssistant = OxSystemAssistantBridge(this)
    private val androidPermissionRequests = OxAndroidSettings.Requests(this)

    override fun onCreate(savedInstanceState: Bundle?) {
        receiveTutorialLink(intent)
        super.onCreate(savedInstanceState)
        filePicker?.restoreSelection(savedInstanceState)
        systemAssistant.receive(intent)
        window.statusBarColor = Color.TRANSPARENT
        window.navigationBarColor = Color.TRANSPARENT
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            window.decorView.defaultFocusHighlightEnabled = false
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            window.isNavigationBarContrastEnforced = false
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
            window.setDecorFitsSystemWindows(false)
        } else {
            @Suppress("DEPRECATION")
            window.decorView.systemUiVisibility = (
                View.SYSTEM_UI_FLAG_LAYOUT_STABLE
                    or View.SYSTEM_UI_FLAG_LAYOUT_FULLSCREEN
                    or View.SYSTEM_UI_FLAG_LAYOUT_HIDE_NAVIGATION
                )
        }
    }

    override fun provideFlutterEngine(context: Context): FlutterEngine? = OxWorkflowJob.adoptEngine()

    override fun shouldDestroyEngineWithHost(): Boolean = true

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        tutorialLinks = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "orionekox/tutorial_link")
            .also { channel ->
                channel.setMethodCallHandler { call, result ->
                    if (call.method == "takePending") {
                        val pending = pendingTutorial
                        pendingTutorial = false
                        result.success(pending)
                    } else {
                        result.notImplemented()
                    }
                }
            }
        OxWorkflowJob.attach(applicationContext, flutterEngine, intent)
        diaryHost?.close()
        diaryHost = OxAgentDiaryHost(this, flutterEngine.dartExecutor.binaryMessenger)
        releaseGoogleWorkspaceAuthorization()
        googleWorkspaceAuthorization = OxGoogleWorkspaceAuthorization(this, flutterEngine.dartExecutor.binaryMessenger)
        systemAssistant.attach(flutterEngine.dartExecutor.binaryMessenger)
        OxSharedStorage.attach(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        voiceAudio = OxVoiceAudio(this, flutterEngine.dartExecutor.binaryMessenger)
        releaseLocalSpeech()
        localSpeech = OxLocalSpeechBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        replyNotifications = OxReplyNotifications(this, flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "orionekox/wireless_pairing")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(OxWirelessPairingService.status(this))
                    "start" -> result.success(OxWirelessPairingService.start(this))
                    "clear" -> result.success(OxWirelessPairingService.clear(this))
                    "notificationSettings" -> result.success(OxWirelessPairingService.notificationSettings(this))
                    else -> result.notImplemented()
                }
            }
        terminalBackground = OxTerminalBackgroundBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        secondaryDisplay?.close()
        secondaryDisplay = OxSecondaryDisplayBridge(applicationContext, flutterEngine.dartExecutor.binaryMessenger)
        deviceUsage?.close()
        deviceUsage = OxDeviceUsageChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        musicPlayback?.close()
        musicPlayback = OxMusicPlaybackChannel(this, flutterEngine.dartExecutor.binaryMessenger)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "orionekox/embedding-device")
            .setMethodCallHandler { call, result ->
                if (call.method == "profile") {
                    result.success(io.github.blancatora.orionekox.runtime.OxEmbeddingDevice.profile(this))
                } else {
                    result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "orionekox/lifecycle")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "moveTaskToBack" -> result.success(moveTaskToBack(true))
                    "hideKeyboard" -> {
                        val imm = getSystemService(Context.INPUT_METHOD_SERVICE) as? android.view.inputmethod.InputMethodManager
                        val token = window?.decorView?.windowToken
                        val hidden = if (imm != null && token != null) {
                            imm.hideSoftInputFromWindow(token, 0)
                        } else {
                            false
                        }
                        result.success(hidden)
                    }
                    "openDeveloperOptions" -> result.success(OxAndroidSettings.wirelessDebugging(this))
                    "permissionState" -> result.success(OxAndroidSettings.state(this))
                    "openPermissionSetting" -> result.success(OxAndroidSettings.permissionSetting(this, call.arguments as? String))
                    "requestDevicePermission" -> androidPermissionRequests.start(call.arguments as? String, result)
                    "openDeviceInfo" -> {
                        val opened = try {
                            startActivity(Intent(Settings.ACTION_DEVICE_INFO_SETTINGS))
                            true
                        } catch (_: ActivityNotFoundException) {
                            false
                        } catch (_: SecurityException) {
                            false
                        }
                        result.success(opened)
                    }
                    else -> result.notImplemented()
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "orionekox/dreaming")
            .setMethodCallHandler { call, result ->
                if (call.method != "schedule" || call.arguments !is Boolean) {
                    result.notImplemented()
                } else if (OxDreamingJob.configure(applicationContext, call.arguments as Boolean)) {
                    result.success(null)
                } else {
                    result.error("schedule", "系统没有接受后台整理任务，请重试。", null)
                }
            }

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "orionekox/storage")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getFilesDir" -> result.success(applicationContext.filesDir.absolutePath)
                    "getAgentDiaryDirectory" -> result.success(OxAgentDiaryHost.directory(applicationContext))
                    "getAgentAccountsDirectory" -> result.success(
                        applicationContext.noBackupFilesDir.resolve("agent-accounts").absolutePath
                    )
                    "getAssessmentDirectory" -> result.success(
                        applicationContext.noBackupFilesDir.resolve("assessments").absolutePath
                    )
                    "getDeviceUsageDirectory" -> result.success(
                        applicationContext.noBackupFilesDir.resolve("device-usage").absolutePath
                    )
                    "getLegacyWorkflows" -> result.success(
                        getSharedPreferences("ox_workflows", Context.MODE_PRIVATE).all["items"] as? String
                    )
                    "getLegacyChatSplitMode" -> result.success(
                        runCatching { OxLegacyUserData.readChatSplitMode(applicationContext) }.getOrNull()
                    )
                    else -> result.notImplemented()
                }
            }

        terminalConnection = OxInteractiveTerminals.Connection(
            applicationContext, flutterEngine.dartExecutor.binaryMessenger,
        ) { installer -> containerRuntime?.ubuntuTerminalBuilder(installer) }

        // 通过 Android NSD 扫描局域网中的 Ox Host。
        val discoveryRuntime = OxDeviceDiscoveryRuntime(applicationContext)
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            OxDeviceDiscoveryRuntime.CHANNEL,
        ).setMethodCallHandler { call, result ->
            discoveryRuntime.handle(call, result)
        }

        // 容器运行时：安装/检查/启动/关闭。
        //
        // 平台类放在 runtime/ 下，这里只做注册。状态一律按磁盘实物判断，
        // 杀进程重启后仍能正确报告「就绪」。
        containerRuntime?.release()
        val container = OxContainerRuntime(applicationContext)
        containerRuntime = container
        val containerMessenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(
            containerMessenger,
            OxContainerRuntime.CHANNEL,
            StandardMethodCodec.INSTANCE,
            containerMessenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler { call, result ->
            container.handle(call, result)
        }

        val messenger = flutterEngine.dartExecutor.binaryMessenger
        incomingShares = MethodChannel(
            messenger, OxIncomingShares.CHANNEL, StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue(),
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                try {
                    when (call.method) {
                        "next" -> result.success(OxIncomingShares.next(
                            applicationContext, call.argument<Boolean>("resumeAssistantDraft") == true,
                        ))
                        "deferAssistantDraft" -> result.success(OxIncomingShares.deferAssistantDraft(
                            applicationContext, call.argument<String>("id"),
                        ))
                        "finish" -> result.success(OxIncomingShares.finish(
                            applicationContext, call.argument<String>("id"), call.argument<Boolean>("keepFile") == true,
                        ))
                        else -> result.notImplemented()
                    }
                } catch (_: Exception) {
                    result.error("SHARE_STORAGE", "无法更新待处理的分享，请重试。", null)
                }
            }
        }
        // 注册系统选件通道，恢复的附件由收件队列交给聊天页确认。
        releaseFilePicker()
        val picker = OxFilePickerRuntime(this, flutterEngine.renderer) {
            incomingShares?.invokeMethod("available", null)
        }
        filePicker = picker
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            OxFilePickerRuntime.CHANNEL,
        ).setMethodCallHandler { call, result ->
            picker.handle(call, result)
        }
        operitScripts?.release()
        val scriptRuntime = OxOperitScriptRuntime(applicationContext).also { operitScripts = it }
        val operitMessenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(
            operitMessenger,
            OxOperitScriptRuntime.CHANNEL,
            StandardMethodCodec.INSTANCE,
            operitMessenger.makeBackgroundTaskQueue(),
        ).setMethodCallHandler(scriptRuntime::handle)

        // AndroidKeyStore AES-GCM 凭据加密桥接。
        vaultRuntime?.release()
        val vault = OxVaultRuntime()
        vaultRuntime = vault
        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            OxVaultRuntime.CHANNEL,
        ).setMethodCallHandler { call, result ->
            if (call.method == "copySecret") {
                val value = call.argument<String>("text")
                val copied = value != null && value.isNotEmpty() && runCatching {
                    val clip = ClipData.newPlainText("OrionekoX", value)
                    if (Build.VERSION.SDK_INT >= 24) {
                        clip.description.extras = PersistableBundle().apply {
                            putBoolean("android.content.extra.IS_SENSITIVE", true)
                        }
                    }
                    getSystemService(ClipboardManager::class.java).setPrimaryClip(clip)
                }.isSuccess
                result.success(copied)
            } else {
                vault.handle(call, result)
            }
        }
        OxLegacyUserData.attach(applicationContext, messenger, vault)

        // 只列出当前分辨率支持的刷新率。
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "orionekox/display")
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "supportedRefreshRates" -> result.success(sameResolutionModes()
                        .map { it.refreshRate.roundToInt() }.distinct().sorted())
                    "setPreferredRefreshRate" -> {
                        val hz = (call.argument<Int>("hz") ?: 0).coerceAtLeast(0)
                        result.success(applyPreferredRefreshRate(hz))
                    }
                    else -> result.notImplemented()
                }
            }

        // 粗略定位通道（仅用于日出日落自动日夜主题切换）。
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "orionekox/location")
            .setMethodCallHandler { call, result ->
                if (call.method == "getLastKnownLocation") {
                    val loc = readLastKnownLocation()
                    if (loc != null) {
                        result.success(
                            mapOf(
                                "latitude" to loc.latitude,
                                "longitude" to loc.longitude,
                            ),
                        )
                    } else {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                            checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) !=
                                PackageManager.PERMISSION_GRANTED
                        ) {
                            requestPermissions(
                                arrayOf(Manifest.permission.ACCESS_COARSE_LOCATION),
                                0x0F22,
                            )
                        }
                        result.success(null)
                    }
                } else {
                    result.notImplemented()
                }
            }
    }

    private fun readLastKnownLocation(): Location? {
        return runCatching {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
                checkSelfPermission(Manifest.permission.ACCESS_COARSE_LOCATION) !=
                    PackageManager.PERMISSION_GRANTED &&
                checkSelfPermission(Manifest.permission.ACCESS_FINE_LOCATION) !=
                    PackageManager.PERMISSION_GRANTED
            ) {
                return@runCatching null
            }
            val lm = getSystemService(Context.LOCATION_SERVICE) as? LocationManager
                ?: return@runCatching null
            val providers = listOf(
                LocationManager.NETWORK_PROVIDER,
                LocationManager.PASSIVE_PROVIDER,
                LocationManager.GPS_PROVIDER,
            )
            providers.mapNotNull { p ->
                runCatching { lm.getLastKnownLocation(p) }.getOrNull()
            }.maxByOrNull { it.time }
        }.getOrNull()
    }

    private fun sameResolutionModes(): List<Display.Mode> {
        @Suppress("DEPRECATION")
        val current = if (Build.VERSION.SDK_INT >= 30) display else windowManager.defaultDisplay
        val active = current?.mode ?: return emptyList()
        return current.supportedModes.filter {
            it.physicalWidth == active.physicalWidth && it.physicalHeight == active.physicalHeight
        }
    }

    private fun applyPreferredRefreshRate(hz: Int): Boolean = runCatching {
        val requested = sameResolutionModes().firstOrNull { it.refreshRate.roundToInt() == hz }
        window.attributes = window.attributes.apply {
            preferredDisplayModeId = requested?.modeId ?: 0
            preferredRefreshRate = requested?.refreshRate ?: 0f
        }
        hz == 0 || requested != null
    }.getOrDefault(false)

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        filePicker?.saveSelection(outState)
    }

    @Deprecated("FlutterActivity 仍走 onActivityResult 转发")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: android.content.Intent?) {
        if (OxSystemAssistant.isRoleRequestResult(requestCode)) return
        if (googleWorkspaceAuthorization?.onActivityResult(requestCode, resultCode, data) == true) return
        if (diaryHost?.onActivityResult(requestCode, resultCode) == true) return
        if (requestCode == OxLocalSpeechBridge.MODEL_PICKER_REQUEST) {
            localSpeech?.modelPickerResult(resultCode, data?.data)
            return
        }
        val picker = filePicker
        if (picker != null && picker.onActivityResult(requestCode, resultCode, data)) {
            return
        }
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        receiveTutorialLink(intent)
        secondaryDisplay?.receivePreviewIntent(intent)
        systemAssistant.receive(intent)
        if (intent.action == OxIncomingShares.OPEN) incomingShares?.invokeMethod("available", null)
        OxWorkflowJob.receive(applicationContext, intent)
        replyNotifications?.receive(intent)
        terminalBackground?.receive(intent)
    }

    private fun receiveTutorialLink(intent: Intent?) {
        val uri = intent?.data ?: return
        if (intent.action != Intent.ACTION_VIEW ||
            uri.scheme != "orionekox" || uri.host != "settings" || uri.path != "/guide"
        ) return
        pendingTutorial = true
        tutorialLinks?.invokeMethod("available", null)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (androidPermissionRequests.complete(requestCode, permissions, grantResults)) return
        if (systemAssistant.wakePermissionResult(requestCode)) return
        if (voiceAudio?.permissionResult(requestCode, grantResults) == true) return
        replyNotifications?.permissionReturned(requestCode)
        terminalBackground?.permissionReturned(requestCode)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        androidPermissionRequests.detach()
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, OxFilePickerRuntime.CHANNEL)
            .setMethodCallHandler(null)
        releaseFilePicker()
        releaseGoogleWorkspaceAuthorization()
        diaryHost?.close()
        diaryHost = null
        systemAssistant.detach()
        secondaryDisplay?.close()
        secondaryDisplay = null
        deviceUsage?.close()
        deviceUsage = null
        musicPlayback?.close()
        musicPlayback = null
        tutorialLinks?.setMethodCallHandler(null)
        tutorialLinks = null
        incomingShares?.setMethodCallHandler(null)
        incomingShares = null
        OxWorkflowJob.detach(flutterEngine)
        releaseVoiceAudio()
        releaseLocalSpeech()
        replyNotifications?.detach()
        replyNotifications = null
        operitScripts?.release()
        operitScripts = null
        releaseVaultRuntime()
        releaseContainerRuntime()
        terminalBackground?.close()
        terminalBackground = null
        terminalConnection?.close()
        terminalConnection = null
        mainHandler.removeCallbacksAndMessages(null)
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onStart() {
        super.onStart()
        filePicker?.workspaceAudioVisible(true)
        systemAssistant.onStart()
        localSpeech?.start()
    }

    override fun onResume() {
        super.onResume()
        systemAssistant.onResume()
        OxAssistantLauncherShortcut.publish(this)
        OxTerminalSessionService.refreshNotificationPermission()
    }

    override fun onPause() {
        systemAssistant.onPause()
        super.onPause()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        systemAssistant.onWindowFocusChanged(hasFocus)
        diaryHost?.onWindowFocusChanged(hasFocus)
    }

    override fun onStop() {
        filePicker?.workspaceAudioVisible(false)
        systemAssistant.onStop()
        voiceAudio?.stop()
        localSpeech?.stop()
        super.onStop()
    }

    override fun onDestroy() {
        releaseFilePicker()
        releaseGoogleWorkspaceAuthorization()
        secondaryDisplay?.close()
        secondaryDisplay = null
        releaseVoiceAudio()
        releaseLocalSpeech()
        operitScripts?.release()
        operitScripts = null
        releaseVaultRuntime()
        releaseContainerRuntime()
        terminalBackground?.close()
        terminalBackground = null
        terminalConnection?.close()
        terminalConnection = null
        mainHandler.removeCallbacksAndMessages(null)
        super.onDestroy()
    }

    private fun releaseFilePicker() {
        filePicker?.closeWorkspaceAudio()
        filePicker = null
    }

    private fun releaseVoiceAudio() {
        voiceAudio?.close()
        voiceAudio = null
    }

    private fun releaseGoogleWorkspaceAuthorization() {
        googleWorkspaceAuthorization?.dispose()
        googleWorkspaceAuthorization = null
    }

    private fun releaseLocalSpeech() {
        localSpeech?.close()
        localSpeech = null
    }

    private fun releaseVaultRuntime() {
        val runtime = vaultRuntime
        vaultRuntime = null
        runtime?.release()
    }

    private fun releaseContainerRuntime() {
        val runtime = containerRuntime
        containerRuntime = null
        runtime?.release()
    }

}
