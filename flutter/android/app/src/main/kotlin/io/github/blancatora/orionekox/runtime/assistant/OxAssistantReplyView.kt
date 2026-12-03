package io.github.blancatora.orionekox.runtime.assistant

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.view.View
import android.view.Window
import android.view.inputmethod.EditorInfo
import android.view.inputmethod.InputMethodManager
import android.widget.Button
import android.widget.EditText
import android.widget.ImageButton
import android.widget.LinearLayout
import android.widget.TextView
import androidx.core.view.WindowCompat
import androidx.core.view.WindowInsetsCompat
import io.github.blancatora.orionekox.R
import io.github.blancatora.orionekox.runtime.OxWorkflowJob
import java.util.UUID

internal class OxAssistantReplyView(
    private val context: Context,
    private val view: View,
    private val isVisible: () -> Boolean,
    private val openSystem: (Intent) -> Boolean,
    private val openChat: (String?) -> Unit,
    private val openKeyboard: () -> Unit,
) {
    private val section = view.findViewById<View>(R.id.ox_assistant_reply)
    private val composer = view.findViewById<View>(R.id.ox_assistant_composer)
    private val voiceRow = view.findViewById<View>(R.id.ox_assistant_voice_reply)
    private val meter = view.findViewById<OxAssistantVoiceMeter>(R.id.ox_assistant_voice_meter)
    private val voiceTurn = view.findViewById<Button>(R.id.ox_assistant_voice_turn)
    private val voiceKeyboard = view.findViewById<Button>(R.id.ox_assistant_voice_keyboard)
    private val prompt = view.findViewById<EditText>(R.id.ox_assistant_prompt)
    private val send = view.findViewById<ImageButton>(R.id.ox_assistant_send)
    private val question = view.findViewById<TextView>(R.id.ox_assistant_question)
    private val answer = view.findViewById<TextView>(R.id.ox_assistant_answer)
    private val space = view.findViewById<View>(R.id.ox_assistant_reply_space)
    private val status = view.findViewById<TextView>(R.id.ox_assistant_reply_status)
    private val approval = view.findViewById<View>(R.id.ox_assistant_approval)
    private val detail = view.findViewById<TextView>(R.id.ox_assistant_approval_detail)
    private val confirm = view.findViewById<Button>(R.id.ox_assistant_confirm)
    private val decline = view.findViewById<Button>(R.id.ox_assistant_decline)
    private val stop = view.findViewById<Button>(R.id.ox_assistant_stop)
    private var request: String? = null
    private var approvalId: String? = null
    private var destination: Map<*, *>? = null
    private var lookup: String? = null
    private val name = view.findViewById<TextView>(R.id.ox_assistant_name)
    private val title = view.findViewById<TextView>(R.id.ox_assistant_session)
    private val chatButton = view.findViewById<Button>(R.id.ox_assistant_open_chat)
    private var voiceHost: Activity? = null
    val visible: Boolean get() = section.visibility == View.VISIBLE

    init {
        send.setOnClickListener { send() }
        prompt.setOnEditorActionListener { _, action, _ ->
            if (action != EditorInfo.IME_ACTION_SEND) return@setOnEditorActionListener false
            send()
            true
        }
        confirm.setOnClickListener { decide(true) }
        decline.setOnClickListener { decide(false) }
        stop.setOnClickListener { request?.let(OxWorkflowJob::cancelAssistantReply) }
        voiceTurn.setOnClickListener {
            val active = request
            if (active == null) voiceHost?.let(::showVoice) else OxWorkflowJob.finishAssistantVoice(active)
        }
        voiceKeyboard.setOnClickListener { if (request == null) openKeyboard() }
        chatButton.setOnClickListener { openChat(destination?.get("sessionId") as? String) }
    }

    fun loadDestination() {
        if (lookup != null) return
        val id = UUID.randomUUID().toString()
        lookup = id
        displayDestination(null)
        val started = OxWorkflowJob.assistantReply(context, OxAssistantReplyPort.Request(
            id = id,
            prompt = null,
            destination = null,
            context = context.applicationContext,
            isVisible = { lookup == id },
            openSystem = { false },
            render = { update ->
                if (lookup == id) {
                    lookup = null
                    displayDestination(update["destination"] as? Map<*, *>)
                    if (voiceHost != null && isVisible()) {
                        if (destination != null) begin(null) else renderVoice(null, null)
                    }
                }
            },
        ))
        if (!started) {
            lookup = null
            displayDestination(null)
            renderVoice(null, null)
        }
    }

    private fun displayDestination(target: Map<*, *>?) {
        destination = target
        name.text = target?.get("agentName") as? String ?: OxSystemAssistant.displayName(context)
        title.text = (target?.get("sessionTitle") as? String) ?: context.getString(when {
            lookup != null -> R.string.ox_assistant_session_loading
            target == null -> R.string.ox_assistant_session_unavailable
            else -> R.string.ox_assistant_session_new
        })
        chatButton.isEnabled = lookup == null
        send.isEnabled = lookup == null && prompt.isEnabled
    }

    fun show() {
        if (voiceHost != null) setText(status, null)
        voiceHost = null
        composer.visibility = View.VISIBLE
        renderVoice(null, null)
        section.visibility = View.VISIBLE
    }

    fun showVoice(activity: Activity) {
        if (request != null || !isVisible()) return
        voiceHost = activity
        hideKeyboard()
        composer.visibility = View.GONE
        voiceRow.visibility = View.GONE
        section.visibility = View.VISIBLE
        if (destination != null) begin(null) else loadDestination()
    }

    fun showKeyboard(window: Window) {
        if (visible && isVisible() && prompt.requestFocus()) {
            WindowCompat.getInsetsController(window, prompt).show(WindowInsetsCompat.Type.ime())
        }
    }

    fun setFullscreen(full: Boolean) {
        answer.maxLines = if (full) Int.MAX_VALUE else 8
        val params = section.layoutParams as LinearLayout.LayoutParams
        val height = if (full) 0 else LinearLayout.LayoutParams.WRAP_CONTENT
        if (params.height != height) {
            params.height = height
            params.weight = if (full) 1f else 0f
            section.layoutParams = params
            space.visibility = if (full) View.VISIBLE else View.GONE
        }
    }

    fun unsentText(): String = prompt.text.toString()

    fun setTransferring(active: Boolean) {
        prompt.isEnabled = !active && request == null
        send.isEnabled = prompt.isEnabled
    }

    fun handoff(toChat: Boolean) {
        request?.let { OxWorkflowJob.handoffAssistantReply(it, toChat) }
        request = null
    }

    fun reset() {
        request?.let(OxWorkflowJob::cancelAssistantReply)
        request = null
        val pending = lookup
        lookup = null
        pending?.let(OxWorkflowJob::cancelAssistantReply)
        destination = null
        voiceHost = null
        hideKeyboard()
        section.visibility = View.GONE
        setBusy(false)
        setText(question, null)
        setText(answer, null)
        setText(status, null)
        renderApproval(emptyMap<Any, Any>())
        renderVoice(null, null)
        prompt.text.clear()
    }

    private fun send() {
        if (request != null || !isVisible()) return
        val text = prompt.text.toString()
        if (text.isBlank()) return
        if (destination == null) loadDestination() else begin(text)
    }

    private fun begin(text: String?) {
        val id = UUID.randomUUID().toString()
        request = id
        hideKeyboard()
        setBusy(true)
        renderVoice(null, null)
        setText(question, text)
        setText(answer, null)
        val capable = if (text == null) R.string.ox_assistant_voice_starting else R.string.ox_assistant_reply_waiting
        setText(status, context.getString(capable))
        val started = OxWorkflowJob.assistantReply(
            context,
            OxAssistantReplyPort.Request(
                id = id,
                prompt = text,
                destination = destination,
                context = context.applicationContext,
                isVisible = { request == id && isVisible() },
                openSystem = openSystem,
                render = { update -> if (request == id) render(update, text) },
                voiceActivity = voiceHost,
            ),
        )
        if (started && text != null) prompt.text.clear()
        if (!started) render(mapOf("state" to "unavailable", "terminal" to true), text)
    }

    private fun decide(approved: Boolean) {
        val id = request ?: return
        val gate = approvalId ?: return
        OxWorkflowJob.decideAssistantReply(id, gate, approved)
    }

    private fun render(update: Map<*, *>, submittedText: String?) {
        val state = update["state"]
        val target = destination
        if (update.containsKey("destination")) {
            displayDestination(update["destination"] as? Map<*, *>)
        } else if (target != null && update["sessionId"] is String &&
            (target["sessionId"] != update["sessionId"] || target["sessionTitle"] != update["sessionTitle"])) {
            displayDestination(mapOf(
                "agentId" to target["agentId"], "agentName" to target["agentName"],
                "sessionId" to update["sessionId"], "sessionTitle" to update["sessionTitle"],
            ))
        }
        if (update.containsKey("text")) setText(answer, update["text"] as? String)
        if (update.containsKey("heard")) setText(question, update["heard"] as? String)
        renderApproval(update)
        if (update["terminal"] == true) {
            request = null
            setBusy(false)
            if (submittedText != null &&
                (state == "unavailable" || state == "failed") && answer.visibility != View.VISIBLE) {
                prompt.setText(submittedText)
                prompt.setSelection(prompt.length())
            }
        }
        val message = when (state) {
            "voiceStarting" -> context.getString(R.string.ox_assistant_voice_starting)
            "listening" -> context.getString(R.string.ox_assistant_voice_listening)
            "transcribing" -> context.getString(R.string.ox_assistant_voice_transcribing)
            "synthesizing" -> context.getString(R.string.ox_assistant_voice_synthesizing)
            "speaking" -> context.getString(R.string.ox_assistant_voice_speaking)
            "streaming" -> if (answer.visibility == View.VISIBLE) null
                else context.getString(R.string.ox_assistant_reply_waiting)
            "continueInChat" -> context.getString(R.string.ox_assistant_reply_follow_up)
            "interrupted" -> context.getString(R.string.ox_assistant_reply_stopped)
            "unavailable", "failed" -> (update["message"] as? String)?.takeIf { it.isNotBlank() }
                ?: context.getString(R.string.ox_assistant_reply_unavailable)
            "sent" -> if (answer.visibility == View.VISIBLE) null
                else context.getString(R.string.ox_assistant_reply_empty)
            else -> null
        }
        setText(status, message)
        renderVoice(state, update["levels"] as? List<*>)
    }

    private fun renderVoice(state: Any?, levels: List<*>?) {
        val listening = state == "listening"
        val idleVoice = voiceHost != null && request == null
        voiceRow.visibility = if (listening || idleVoice) View.VISIBLE else View.GONE
        voiceKeyboard.visibility = if (idleVoice) View.VISIBLE else View.GONE
        meter.visibility = if (listening) View.VISIBLE else View.GONE
        if (listening) meter.update(levels)
        voiceTurn.setText(if (listening) R.string.ox_assistant_voice_finish else R.string.ox_assistant_voice_again)
    }
    private fun renderApproval(update: Map<*, *>) {
        approvalId = update["approval"] as? String
        approval.visibility = if (approvalId != null) View.VISIBLE else View.GONE
        if (approvalId == null) return
        val title = update["title"] as? String
        val arguments = (update["detail"] as? String).orEmpty()
        val action = if (update["phoneSystem"] == true) {
            OxPhoneSystemActions.approvalLabel(context, arguments)
        } else null
        detail.text = action ?: listOfNotNull(title, arguments).filter { it.isNotBlank() }.joinToString("\n")
        val accepting = update["submitting"] != true
        confirm.isEnabled = accepting
        decline.isEnabled = accepting
    }

    private fun setBusy(active: Boolean) {
        prompt.isEnabled = !active
        send.isEnabled = !active
        send.alpha = if (active) 0.45f else 1f
        stop.visibility = if (active) View.VISIBLE else View.GONE
    }

    private fun hideKeyboard() {
        if (!prompt.isFocused) return
        context.getSystemService(InputMethodManager::class.java)
            .hideSoftInputFromWindow(prompt.windowToken, 0)
        prompt.clearFocus()
    }

    private fun setText(label: TextView, text: String?) {
        if (label.text.toString() != text.orEmpty()) label.text = text.orEmpty()
        val visibility = if (text.isNullOrBlank()) View.GONE else View.VISIBLE
        if (label.visibility != visibility) label.visibility = visibility
    }
}
