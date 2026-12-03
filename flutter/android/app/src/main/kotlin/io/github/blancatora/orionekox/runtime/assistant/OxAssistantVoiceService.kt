package io.github.blancatora.orionekox.runtime.assistant

import android.content.Context
import android.content.Intent
import android.graphics.Bitmap
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.service.voice.VoiceInteractionService
import android.service.voice.VoiceInteractionSession
import android.service.voice.VoiceInteractionSessionService
import android.speech.RecognitionService
import android.speech.SpeechRecognizer
import android.view.ContextThemeWrapper
import android.view.View
import android.view.WindowManager
import androidx.annotation.RequiresApi
import io.github.blancatora.orionekox.R
import io.github.blancatora.orionekox.runtime.OxIncomingShares
import io.github.blancatora.orionekox.runtime.wake.OxWakeNotifications
import java.util.UUID

private const val SCREEN_CONTEXT = VoiceInteractionSession.SHOW_WITH_ASSIST or
    VoiceInteractionSession.SHOW_WITH_SCREENSHOT

class OxAssistantVoiceService : VoiceInteractionService() {
    private var destroyed = false

    override fun onReady() {
        super.onReady()
        if (!destroyed) OxWakeNotifications.bind(this)
        try {
            setDisabledShowContext(SCREEN_CONTEXT)
        } catch (_: SecurityException) {
            // 服务可能在系统回调抵达前失去默认助手身份。
        }
    }

    override fun onShutdown() {
        OxWakeNotifications.unbind(this)
        super.onShutdown()
    }

    override fun onDestroy() {
        destroyed = true
        OxWakeNotifications.unbind(this)
        super.onDestroy()
    }

    override fun onShowSessionFailed(args: Bundle) {
        super.onShowSessionFailed(args)
        OxWakeNotifications.fallback(this, args.getString(OxWakeNotifications.ARG_WAKE))
    }
}

// Manifest 通过 values-v31 的资源在 Android 12 起启用此服务。
class OxAssistantSessionService : VoiceInteractionSessionService() {
    override fun onNewSession(args: Bundle?): VoiceInteractionSession {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return VoiceInteractionSession(this)
        return OxAssistantSession(this)
    }
}

@RequiresApi(Build.VERSION_CODES.S)
private class OxAssistantSession(serviceContext: Context) : VoiceInteractionSession(serviceContext) {
    private class ScreenRequest(val id: String) {
        var awaitingImage = false
    }

    private val source = OxAssistantSource.VoiceInteraction
    private val main = Handler(Looper.getMainLooper())
    private var panel: OxAssistantPanel? = null
    private var showPanel = false
    private var screenRequest: ScreenRequest? = null

    private fun ownsScreenRequest(args: Bundle?, flags: Int): Boolean =
        screenRequest?.id?.let { args?.getString(OxAssistantScreen.REQUEST_ID) == it } == true &&
            flags and SHOW_WITH_SCREENSHOT != 0

    override fun onPrepareShow(args: Bundle?, showFlags: Int) {
        super.onPrepareShow(args, showFlags)
        showPanel = OxSystemAssistant.canOpen(context, source) && OxWakeNotifications.allowPanel(args)
        val capturing = ownsScreenRequest(args, showFlags)
        if (!showPanel || !capturing) finishScreenRequest()
        setUiEnabled(showPanel && !capturing && !OxSystemAssistant.shouldListenOnOpen(context, source))
    }

    override fun onCreateContentView(): View {
        val theme = ContextThemeWrapper(context, R.style.OxAssistantTheme)
        val assistant = OxAssistantPanel(
            theme, source, ::openChat, speak = { style ->
                if (!startVoicePanel(style) && showPanel) panel?.showError(R.string.ox_assistant_open_failed)
            }, dismiss = ::hide,
            openSystem = { target -> OxSystemAssistant.tryStart { startAssistantActivity(target) } },
            askScreen = ::askScreen,
            draftHost = OxAssistantLaunchActivity::class.java,
        )
        panel = assistant
        return assistant.view
    }

    private fun startVoicePanel(style: OxAssistantPresentation): Boolean {
        if (!showPanel) return false
        val intent = OxAssistantOverlayActivity.intent(context, source, voiceStyle = style) ?: return false
        if (!OxSystemAssistant.tryStart { startAssistantActivity(intent) }) return false
        showPanel = false
        hide()
        return true
    }

    override fun onShow(args: Bundle?, showFlags: Int) {
        super.onShow(args, showFlags)
        if (!showPanel || !OxSystemAssistant.canOpen(context, source) || !OxWakeNotifications.allowPanel(args)) {
            hide()
            return
        }
        if (ownsScreenRequest(args, showFlags)) {
            screenRequest?.awaitingImage = true
            return
        }
        OxWakeNotifications.panelShown(context, args)
        if (OxSystemAssistant.shouldListenOnOpen(context, source) &&
            startVoicePanel(OxSystemAssistant.presentation(context))) return
        setUiEnabled(true)
        window?.window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        panel?.prepare(window?.window)
    }

    override fun onHide() {
        showPanel = false
        panel?.detachWindow()
        finishScreenRequest()
        super.onHide()
    }

    override fun onDestroy() {
        panel?.detachWindow()
        finishScreenRequest()
        super.onDestroy()
    }

    private fun askScreen() {
        if (!showPanel || screenRequest != null || !OxSystemAssistant.canOpen(context, source)) return
        if (runCatching { getUserDisabledShowContext() }.getOrDefault(SCREEN_CONTEXT) and SCREEN_CONTEXT != 0) {
            panel?.showError(R.string.ox_assistant_screen_disabled)
            return
        }
        val request = ScreenRequest(UUID.randomUUID().toString())
        screenRequest = request
        // 撤下助手窗口的整个画面层，让系统取到之前的前台内容。
        setUiEnabled(false)
        main.postDelayed({
            if (screenRequest !== request) return@postDelayed
            if (!OxSystemAssistant.canOpen(context, source)) {
                finishScreenRequest()
                hide()
                return@postDelayed
            }
            val dispatched = runCatching {
                // Android 系统一并请求应用上下文和截图。应用只从截图回调取图。
                setDisabledShowContext(0)
                try {
                    val args = Bundle().apply { putString(OxAssistantScreen.REQUEST_ID, request.id) }
                    show(args, SCREEN_CONTEXT)
                } finally {
                    setDisabledShowContext(SCREEN_CONTEXT)
                }
            }.isSuccess
            if (!dispatched) finishScreenRequest(R.string.ox_assistant_screen_unavailable)
        }, 80L)
        main.postDelayed({
            if (screenRequest === request) finishScreenRequest(R.string.ox_assistant_screen_unavailable)
        }, 4500L)
    }

    override fun onHandleScreenshot(screenshot: Bitmap?) {
        val request = screenRequest ?: return
        if (!request.awaitingImage) return
        request.awaitingImage = false
        if (!showPanel || !OxSystemAssistant.canOpen(context, source)) {
            finishScreenRequest()
            hide()
            return
        }
        if (screenshot == null) {
            finishScreenRequest(R.string.ox_assistant_screen_unavailable)
            return
        }
        val app = context.applicationContext
        Thread({
            val item = runCatching { OxAssistantScreen.stage(app, request.id, screenshot) }.getOrNull()
            main.post {
                if (screenRequest !== request || !showPanel || !OxSystemAssistant.canOpen(context, source)) {
                    item?.let { OxIncomingShares.discardFiles(app, it) }
                    if (screenRequest === request) {
                        finishScreenRequest()
                        hide()
                    }
                    return@post
                }
                val admission = item?.let { runCatching { OxIncomingShares.add(app, it) }.getOrNull() }
                if (admission == null || admission == OxIncomingShares.Admission.Full) {
                    item?.let { OxIncomingShares.discardFiles(app, it) }
                    finishScreenRequest(R.string.ox_assistant_screen_save_failed)
                    return@post
                }
                val launch = Intent(context, OxAssistantLaunchActivity::class.java).setAction(OxIncomingShares.OPEN)
                if (admission == OxIncomingShares.Admission.Added) {
                    launch.putExtra(OxAssistantScreen.REQUEST_ID, request.id)
                }
                if (OxSystemAssistant.tryStart { startAssistantActivity(launch) }) {
                    hide()
                    finishScreenRequest()
                } else {
                    if (admission == OxIncomingShares.Admission.Added) {
                        runCatching { OxIncomingShares.cancel(app, request.id) }
                    }
                    finishScreenRequest(R.string.ox_assistant_open_failed)
                }
            }
        }, "ox-assistant-screen").start()
    }

    private fun finishScreenRequest(message: Int? = null) {
        if (screenRequest == null) return
        screenRequest = null
        if (message != null && showPanel) {
            setUiEnabled(true)
            panel?.showError(message)
        }
    }

    override fun onComputeInsets(outInsets: Insets) {
        super.onComputeInsets(outInsets)
        outInsets.contentInsets.setEmpty()
    }

    private fun openChat(mode: OxAssistantMode, sessionId: String?): Boolean {
        val intent = OxAssistantActivations.launchIntent(
            context, mode, source, OxAssistantLaunchActivity::class.java, sessionId,
        ) ?: return false
        val started = OxSystemAssistant.tryStart { startAssistantActivity(intent) }
        if (!started) OxAssistantActivations.cancel(intent)
        return started
    }

}

// 系统验证助手服务时需要 recognitionService 元数据。应用的识别由前台聊天处理。
class OxAssistantRecognitionService : RecognitionService() {
    override fun onStartListening(recognizerIntent: Intent, listener: Callback) {
        listener.error(SpeechRecognizer.ERROR_CLIENT)
    }

    override fun onCancel(listener: Callback) = Unit

    override fun onStopListening(listener: Callback) = Unit
}
