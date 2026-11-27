package io.github.blancatora.orionekox.runtime.assistant

import android.content.Context
import android.content.Intent
import android.os.Bundle
import android.service.voice.VoiceInteractionService
import android.service.voice.VoiceInteractionSession
import android.service.voice.VoiceInteractionSessionService
import android.speech.RecognitionService
import android.speech.SpeechRecognizer
import android.view.ContextThemeWrapper
import android.view.View
import android.view.WindowManager
import io.github.blancatora.orionekox.R
import io.github.blancatora.orionekox.runtime.wake.OxWakeNotifications

class OxAssistantVoiceService : VoiceInteractionService() {
    private var destroyed = false

    override fun onReady() {
        super.onReady()
        if (!destroyed) OxWakeNotifications.bind(this)
        try {
            setDisabledShowContext(
                VoiceInteractionSession.SHOW_WITH_ASSIST or VoiceInteractionSession.SHOW_WITH_SCREENSHOT,
            )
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

class OxAssistantSessionService : VoiceInteractionSessionService() {
    override fun onNewSession(args: Bundle?): VoiceInteractionSession = OxAssistantSession(this)
}

private class OxAssistantSession(serviceContext: Context) : VoiceInteractionSession(serviceContext) {
    private val source = OxAssistantSource.VoiceInteraction
    private var panel: OxAssistantPanel? = null
    private var showPanel = false

    override fun onPrepareShow(args: Bundle?, showFlags: Int) {
        super.onPrepareShow(args, showFlags)
        showPanel = OxSystemAssistant.canOpen(context, source) && OxWakeNotifications.allowPanel(args)
        setUiEnabled(showPanel)
    }

    override fun onCreateContentView(): View {
        val theme = ContextThemeWrapper(context, R.style.OxAssistantTheme)
        val assistant = OxAssistantPanel(theme, source, ::openChat, ::hide)
        panel = assistant
        return assistant.view
    }

    override fun onShow(args: Bundle?, showFlags: Int) {
        super.onShow(args, showFlags)
        if (!showPanel || !OxSystemAssistant.canOpen(context, source) || !OxWakeNotifications.allowPanel(args)) {
            hide()
            return
        }
        window?.window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        panel?.prepare()
        OxWakeNotifications.panelShown(context, args)
    }

    override fun onComputeInsets(outInsets: Insets) {
        super.onComputeInsets(outInsets)
        outInsets.contentInsets.setEmpty()
    }

    private fun openChat(mode: OxAssistantMode): Boolean {
        val intent = OxAssistantActivations.launchIntent(
            context, mode, source, OxAssistantLaunchActivity::class.java,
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
