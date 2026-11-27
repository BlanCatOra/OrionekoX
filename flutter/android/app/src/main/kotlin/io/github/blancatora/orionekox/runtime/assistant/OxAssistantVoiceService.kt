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

class OxAssistantVoiceService : VoiceInteractionService() {
    override fun onReady() {
        super.onReady()
        try {
            setDisabledShowContext(
                VoiceInteractionSession.SHOW_WITH_ASSIST or VoiceInteractionSession.SHOW_WITH_SCREENSHOT,
            )
        } catch (_: SecurityException) {
            // 服务可能在系统回调抵达前失去默认助手身份。
        }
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
        showPanel = OxSystemAssistant.canOpen(context, source)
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
        if (!showPanel || !OxSystemAssistant.canOpen(context, source)) {
            hide()
            return
        }
        window?.window?.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        panel?.prepare()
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
