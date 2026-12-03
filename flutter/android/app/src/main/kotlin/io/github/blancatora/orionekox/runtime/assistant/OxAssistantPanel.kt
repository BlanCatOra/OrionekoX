package io.github.blancatora.orionekox.runtime.assistant

import android.animation.ValueAnimator
import android.app.Activity
import android.content.Context
import android.content.Intent
import android.graphics.Color
import android.graphics.drawable.GradientDrawable
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.transition.AutoTransition
import android.transition.TransitionManager
import android.view.Gravity
import android.view.LayoutInflater
import android.view.View
import android.view.Window
import android.view.WindowInsets
import android.view.WindowManager
import android.view.animation.PathInterpolator
import android.widget.Button
import android.widget.FrameLayout
import android.widget.ImageButton
import android.widget.LinearLayout
import android.widget.ScrollView
import android.widget.TextView
import io.github.blancatora.orionekox.MainActivity
import io.github.blancatora.orionekox.R
import io.github.blancatora.orionekox.runtime.OxIncomingShares
import io.github.blancatora.orionekox.runtime.OxWorkflowJob
import java.util.UUID
import java.util.function.Consumer
import kotlin.math.roundToInt

internal enum class OxAssistantPresentation(val wireName: String) {
    Floating("floating"),
    Fullscreen("fullscreen"),
}

internal class OxAssistantPanel(
    private val context: Context,
    private val source: OxAssistantSource,
    private val open: (OxAssistantMode, String?) -> Boolean,
    private val speak: (OxAssistantPresentation) -> Unit,
    private val dismiss: () -> Unit,
    private val openSystem: (Intent) -> Boolean,
    askScreen: (() -> Unit)? = null,
    private val draftHost: Class<out Activity> = MainActivity::class.java,
) {
    val view = LayoutInflater.from(context).inflate(R.layout.ox_assistant_panel, null) as FrameLayout
    private val surface = view.findViewById<ScrollView>(R.id.ox_assistant_surface)
    private val name = view.findViewById<TextView>(R.id.ox_assistant_name)
    private val error = view.findViewById<TextView>(R.id.ox_assistant_error)
    private val voice = view.findViewById<Button>(R.id.ox_assistant_voice)
    private val voiceStage = view.findViewById<FrameLayout>(R.id.ox_assistant_voice_stage)
    private val text = view.findViewById<Button>(R.id.ox_assistant_text)
    private val screen = view.findViewById<Button>(R.id.ox_assistant_screen)
    private val expand = view.findViewById<ImageButton>(R.id.ox_assistant_expand)
    private val controls = view.findViewById<LinearLayout>(R.id.ox_assistant_controls)
    private val entryActions = view.findViewById<View>(R.id.ox_assistant_entry_actions)
    private var opening = false
    private var transferId: String? = null
    private var presentation = OxAssistantPresentation.Floating
    private var hostWindow: Window? = null
    private var canBlur = false
    private val blurChanged = Consumer<Boolean> { enabled ->
        canBlur = enabled
        styleWindow()
    }
    private val reply = OxAssistantReplyView(
        context, view,
        isVisible = { hostWindow != null && view.isShown && OxSystemAssistant.canOpen(context, source) },
        openSystem = ::openReplySystemScreen,
        openChat = { sessionId -> launch(OxAssistantMode.Text, sessionId) },
        openKeyboard = ::beginTyping,
    )

    init {
        view.setOnClickListener { dismiss() }
        view.findViewById<ImageButton>(R.id.ox_assistant_close).setOnClickListener { dismiss() }
        expand.setOnClickListener {
            presentation = if (presentation == OxAssistantPresentation.Floating) {
                OxAssistantPresentation.Fullscreen
            } else {
                OxAssistantPresentation.Floating
            }
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O || ValueAnimator.areAnimatorsEnabled()) {
                TransitionManager.beginDelayedTransition(view, AutoTransition().apply {
                    duration = 240L
                    interpolator = PathInterpolator(0.20f, 0f, 0.1f, 1f)
                })
            }
            renderPresentation()
        }
        voice.setOnClickListener { speak(presentation) }
        view.findViewById<ImageButton>(R.id.ox_assistant_full_voice)
            .setOnClickListener { speak(presentation) }
        text.setOnClickListener { beginTyping() }
        if (askScreen != null) {
            screen.visibility = View.VISIBLE
            screen.setOnClickListener { askScreen() }
        }
        view.setOnApplyWindowInsetsListener { root, insets ->
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val fixed = WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout()
                val types = if (reply.visible) fixed or WindowInsets.Type.ime() else fixed
                val safe = insets.getInsets(types)
                root.setPadding(safe.left, safe.top, safe.right, safe.bottom)
            } else {
                @Suppress("DEPRECATION")
                root.setPadding(
                    insets.systemWindowInsetLeft, insets.systemWindowInsetTop,
                    insets.systemWindowInsetRight, insets.systemWindowInsetBottom,
                )
            }
            insets
        }
        view.addOnLayoutChangeListener { _, left, _, right, _, oldLeft, _, oldRight, _ ->
            if (right - left != oldRight - oldLeft) renderPresentation()
        }
    }

    private fun beginTyping() {
        val window = hostWindow ?: return
        if (!OxSystemAssistant.canOpen(context, source)) {
            dismiss()
            return
        }
        error.visibility = View.GONE
        reply.show()
        window.clearFlags(WindowManager.LayoutParams.FLAG_ALT_FOCUSABLE_IM)
        @Suppress("DEPRECATION")
        window.setSoftInputMode(WindowManager.LayoutParams.SOFT_INPUT_ADJUST_RESIZE)
        reply.showKeyboard(window)
        renderPresentation()
    }

    private fun launch(mode: OxAssistantMode, sessionId: String? = null) {
        if (opening || transferId != null) return
        if (!OxSystemAssistant.canOpen(view.context, source)) {
            dismiss()
            return
        }
        val draft = reply.unsentText()
        if (mode == OxAssistantMode.Text && draft.isNotBlank()) {
            transferDraft(sessionId, draft)
            return
        }
        opening = true
        if (open(mode, sessionId)) {
            if (mode == OxAssistantMode.Text) reply.handoff(toChat = true)
            dismiss()
        } else {
            opening = false
            showError(R.string.ox_assistant_open_failed)
        }
    }

    private fun transferDraft(sessionId: String?, draft: String) {
        val id = UUID.randomUUID().toString()
        transferId = id
        reply.setTransferring(true)
        val app = context.applicationContext
        val main = Handler(Looper.getMainLooper())
        Thread({
            val admission = runCatching {
                OxIncomingShares.addAssistantDraft(app, id, sessionId, draft)
            }.getOrNull()
            main.post {
                if (transferId != id) return@post
                transferId = null
                if (admission == null || admission == OxIncomingShares.Admission.Full) {
                    reply.setTransferring(false)
                    showError(R.string.ox_assistant_draft_save_failed)
                    return@post
                }
                // 正文已存入应用私有队列。启动失败时，下次打开应用仍可处理。
                opening = true
                reply.handoff(toChat = true)
                val intent = Intent(context, draftHost).setAction(OxIncomingShares.OPEN)
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                if (OxSystemAssistant.canOpen(context, source) && !openSystem(intent)) {
                    android.widget.Toast.makeText(context, R.string.ox_assistant_draft_saved, android.widget.Toast.LENGTH_LONG).show()
                }
                dismiss()
            }
        }, "ox-assistant-draft").start()
    }

    private fun openReplySystemScreen(intent: Intent): Boolean {
        if (!openSystem(intent)) return false
        reply.handoff(toChat = false)
        dismiss()
        return true
    }

    fun showError(message: Int) {
        error.setText(message)
        error.visibility = View.VISIBLE
    }

    fun startVoice(activity: Activity, style: OxAssistantPresentation) {
        if (hostWindow == null || !OxSystemAssistant.canOpen(context, source)) return
        error.visibility = View.GONE
        presentation = style
        reply.showVoice(activity)
        renderPresentation()
    }

    fun prepare(window: Window?) {
        opening = false
        name.text = OxSystemAssistant.displayName(view.context)
        error.visibility = View.GONE
        if (!reply.visible) {
            presentation = OxSystemAssistant.presentation(context)
            loadSystemControls()
        }
        attachWindow(window)
        renderPresentation()
    }

    fun detachWindow() {
        val window = hostWindow
        hostWindow = null
        transferId = null
        reply.reset()
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            window?.windowManager?.removeCrossWindowBlurEnabledListener(blurChanged)
        }
        canBlur = false
    }

    private fun attachWindow(window: Window?) {
        if (hostWindow === window) return
        detachWindow()
        hostWindow = window
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            val manager = window?.windowManager
            canBlur = manager?.isCrossWindowBlurEnabled == true
            manager?.addCrossWindowBlurEnabledListener(context.mainExecutor, blurChanged)
        }
    }

    private fun renderPresentation() {
        val full = presentation == OxAssistantPresentation.Fullscreen
        val params = surface.layoutParams as FrameLayout.LayoutParams
        val margin = dp(if (full) 8 else 16)
        val available = (view.width - view.paddingLeft - view.paddingRight - 2 * margin).coerceAtLeast(0)
        val width = if (full || available == 0) FrameLayout.LayoutParams.MATCH_PARENT
            else minOf(available, dp(520))
        val height = if (full) FrameLayout.LayoutParams.MATCH_PARENT else FrameLayout.LayoutParams.WRAP_CONTENT
        if (params.width != width || params.height != height || params.leftMargin != margin) {
            params.width = width
            params.height = height
            params.gravity = Gravity.BOTTOM or Gravity.CENTER_HORIZONTAL
            params.setMargins(margin, margin, margin, margin)
            surface.layoutParams = params
        }
        surface.isFillViewport = full
        val typing = reply.visible
        reply.setFullscreen(full)
        entryActions.visibility = if (typing) View.GONE else View.VISIBLE
        voiceStage.visibility = if (full && !typing) View.VISIBLE else View.GONE
        voice.visibility = if (full) View.GONE else View.VISIBLE
        screen.visibility = if (!typing && screen.hasOnClickListeners()) View.VISIBLE else View.GONE
        val textParams = text.layoutParams as LinearLayout.LayoutParams
        val textMargin = if (full) 0 else dp(12)
        if (textParams.marginStart != textMargin) {
            textParams.marginStart = textMargin
            text.layoutParams = textParams
        }
        controls.visibility = if (full && !typing && controls.childCount != 0) View.VISIBLE else View.GONE
        expand.setImageResource(if (full) R.drawable.ox_assistant_collapse else R.drawable.ox_assistant_expand)
        expand.contentDescription = context.getString(
            if (full) R.string.ox_assistant_collapse else R.string.ox_assistant_expand,
        )
        styleWindow()
    }

    private fun styleWindow() {
        val full = presentation == OxAssistantPresentation.Fullscreen
        val fill = context.getColor(R.color.ox_assistant_surface)
        surface.background = GradientDrawable().apply {
            cornerRadius = dp(if (full) 24 else 30).toFloat()
            val opacity = if (canBlur && !full) 235 else 255
            setColor(Color.argb(opacity, Color.red(fill), Color.green(fill), Color.blue(fill)))
            setStroke(dp(1), context.getColor(R.color.ox_assistant_border))
        }
        val window = hostWindow ?: return
        window.addFlags(WindowManager.LayoutParams.FLAG_DIM_BEHIND)
        window.setDimAmount(if (full || !canBlur) 0.22f else 0.12f)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            window.addFlags(WindowManager.LayoutParams.FLAG_BLUR_BEHIND)
            window.attributes = window.attributes.apply { blurBehindRadius = if (canBlur && !full) dp(18) else 0 }
        }
    }

    private fun loadSystemControls() {
        controls.removeAllViews()
        val actions = OxPhoneSystemActions.shortcuts.entries
            .filter { OxPhoneSystemActions.available(context, it.key) }
        if (actions.isEmpty()) return
        controls.addView(TextView(context).apply {
            setText(R.string.ox_assistant_system_controls)
            textSize = 14f
            setTextColor(context.getColor(R.color.ox_assistant_ink))
            setPadding(0, 0, 0, dp(10))
        })
        for (pair in actions.chunked(2)) {
            val row = LinearLayout(context).apply { orientation = LinearLayout.HORIZONTAL }
            for ((action, label) in pair) {
                val control = Button(context, null, android.R.attr.borderlessButtonStyle).apply {
                    setText(label)
                    isAllCaps = false
                    stateListAnimator = null
                    minHeight = dp(48)
                    setTextColor(context.getColor(R.color.ox_assistant_ink))
                    setBackgroundResource(R.drawable.ox_assistant_secondary)
                    setOnClickListener {
                        when (OxPhoneSystemActions.invoke(context, action, open = openSystem)["status"]) {
                            "opened", "applied" -> dismiss()
                            else -> showError(R.string.ox_assistant_control_unavailable)
                        }
                    }
                }
                row.addView(control, LinearLayout.LayoutParams(0, LinearLayout.LayoutParams.WRAP_CONTENT, 1f).apply {
                    if (row.childCount > 0) marginStart = dp(10)
                    bottomMargin = dp(10)
                })
            }
            if (pair.size == 1) row.addView(View(context), LinearLayout.LayoutParams(0, 1, 1f))
            controls.addView(row)
        }
    }

    private fun dp(value: Int): Int = (value * context.resources.displayMetrics.density).roundToInt()
}

open class OxAssistActivity : Activity() {
    private var source = OxAssistantSource.AssistIntent
    private var panel: OxAssistantPanel? = null
    private var initialVoice: OxAssistantPresentation? = null

    internal open fun sourceFor(intent: Intent): OxAssistantSource? =
        OxAssistantSource.AssistIntent.takeIf { intent.action == Intent.ACTION_ASSIST }

    internal open fun voicePresentation(intent: Intent): OxAssistantPresentation? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val activation = sourceFor(intent)
        if (activation == null || !OxSystemAssistant.canOpen(this, activation)) {
            finish()
            return
        }
        source = activation
        if (savedInstanceState == null) {
            initialVoice = voicePresentation(intent) ?: if (OxSystemAssistant.shouldListenOnOpen(this, source))
                OxSystemAssistant.presentation(this) else null
        }
        if (source != OxAssistantSource.Preview) window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        val assistant = OxAssistantPanel(
            this, source, ::openChat, speak = { panel?.startVoice(this, it) }, dismiss = ::finish,
            openSystem = { target -> OxSystemAssistant.tryStart { startActivity(target) } },
        )
        panel = assistant
        setContentView(assistant.view)
    }

    override fun onResume() {
        super.onResume()
        if (OxSystemAssistant.canOpen(this, source)) panel?.prepare(window) else finish()
    }

    override fun onPause() {
        if (!OxWorkflowJob.requestingAssistantVoicePermission(this)) panel?.detachWindow()
        super.onPause()
    }

    override fun onStop() {
        panel?.detachWindow()
        super.onStop()
    }

    override fun onWindowFocusChanged(hasFocus: Boolean) {
        super.onWindowFocusChanged(hasFocus)
        if (hasFocus) initialVoice?.let { style ->
            initialVoice = null
            panel?.startVoice(this, style)
        }
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<String>, grants: IntArray) {
        super.onRequestPermissionsResult(code, permissions, grants)
        OxWorkflowJob.assistantVoicePermissionResult(this, code, grants)
    }

    private fun openChat(mode: OxAssistantMode, sessionId: String?): Boolean {
        val intent = OxAssistantActivations.launchIntent(this, mode, source, sessionId = sessionId)
            ?: return false
        val started = OxSystemAssistant.tryStart { startActivity(intent) }
        if (!started) OxAssistantActivations.cancel(intent)
        return started
    }
}

class OxAssistantOverlayActivity : OxAssistActivity() {
    override fun sourceFor(intent: Intent): OxAssistantSource? =
        OxAssistantSource.entries.firstOrNull { it.wireName == intent.getStringExtra(SOURCE) }

    override fun voicePresentation(intent: Intent): OxAssistantPresentation? =
        OxAssistantPresentation.entries.firstOrNull { it.wireName == intent.getStringExtra(VOICE_STYLE) }

    internal companion object {
        private const val SOURCE = "assistant_overlay_source"
        private const val VOICE_STYLE = "assistant_voice_style"

        fun intent(
            context: Context,
            source: OxAssistantSource,
            voiceStyle: OxAssistantPresentation? = null,
        ): Intent? {
            if (!OxSystemAssistant.canOpen(context, source)) return null
            return Intent(context, OxAssistantOverlayActivity::class.java)
                .putExtra(SOURCE, source.wireName)
                .putExtra(VOICE_STYLE, voiceStyle?.wireName)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        }
    }
}
