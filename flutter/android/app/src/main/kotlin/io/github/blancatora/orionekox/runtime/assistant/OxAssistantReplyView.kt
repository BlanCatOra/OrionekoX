package io.github.blancatora.orionekox.runtime.assistant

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
) {
    private val section = view.findViewById<View>(R.id.ox_assistant_reply)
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
    private var sessionId: String? = null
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
        view.findViewById<Button>(R.id.ox_assistant_open_chat).setOnClickListener { openChat(sessionId) }
    }

    fun show() {
        section.visibility = View.VISIBLE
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

    fun handoff(toChat: Boolean) {
        request?.let { OxWorkflowJob.handoffAssistantReply(it, toChat) }
        request = null
    }

    fun reset() {
        request?.let(OxWorkflowJob::cancelAssistantReply)
        request = null
        sessionId = null
        hideKeyboard()
        section.visibility = View.GONE
        setBusy(false)
        setText(question, null)
        setText(answer, null)
        setText(status, null)
        renderApproval(emptyMap<Any, Any>())
        prompt.text.clear()
    }

    private fun send() {
        if (request != null || !isVisible()) return
        val text = prompt.text.toString().trim()
        if (text.isEmpty()) return
        val id = UUID.randomUUID().toString()
        request = id
        hideKeyboard()
        setBusy(true)
        setText(question, text)
        setText(answer, null)
        setText(status, context.getString(R.string.ox_assistant_reply_waiting))
        val started = OxWorkflowJob.assistantReply(
            context,
            OxAssistantReplyPort.Request(
                id = id,
                prompt = text,
                context = context.applicationContext,
                isVisible = { request == id && isVisible() },
                openSystem = openSystem,
                render = { update -> if (request == id) render(update, text) },
            ),
        )
        if (started) prompt.text.clear()
        else render(mapOf("state" to "unavailable", "terminal" to true), text)
    }

    private fun decide(approved: Boolean) {
        val id = request ?: return
        val gate = approvalId ?: return
        OxWorkflowJob.decideAssistantReply(id, gate, approved)
    }

    private fun render(update: Map<*, *>, submittedText: String) {
        val state = update["state"]
        (update["sessionId"] as? String)?.let { sessionId = it }
        if (update.containsKey("text")) setText(answer, update["text"] as? String)
        renderApproval(update)
        if (update["terminal"] == true) {
            request = null
            setBusy(false)
            if ((state == "unavailable" || state == "failed") && answer.visibility != View.VISIBLE) {
                prompt.setText(submittedText)
                prompt.setSelection(prompt.length())
            }
        }
        val message = when (state) {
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
