package io.github.blancatora.orionekox.runtime.assistant

import android.app.Activity
import android.content.Context
import android.content.Intent
import android.os.Build
import android.os.Bundle
import android.view.LayoutInflater
import android.view.View
import android.view.WindowInsets
import android.view.WindowManager
import android.widget.Button
import android.widget.TextView
import io.github.blancatora.orionekox.R

internal class OxAssistantPanel(
    context: Context,
    private val source: OxAssistantSource,
    private val open: (OxAssistantMode) -> Boolean,
    private val dismiss: () -> Unit,
    askScreen: (() -> Unit)? = null,
) {
    val view: View = LayoutInflater.from(context).inflate(R.layout.ox_assistant_panel, null)
    private val name = view.findViewById<TextView>(R.id.ox_assistant_name)
    private val error = view.findViewById<TextView>(R.id.ox_assistant_error)
    private val voice = view.findViewById<Button>(R.id.ox_assistant_voice)
    private val text = view.findViewById<Button>(R.id.ox_assistant_text)
    private val screen = view.findViewById<Button>(R.id.ox_assistant_screen)
    private var opening = false

    init {
        view.setOnClickListener { dismiss() }
        view.findViewById<Button>(R.id.ox_assistant_close).setOnClickListener { dismiss() }
        voice.setOnClickListener { launch(OxAssistantMode.Voice) }
        text.setOnClickListener { launch(OxAssistantMode.Text) }
        if (askScreen != null) {
            screen.visibility = View.VISIBLE
            screen.setOnClickListener { askScreen() }
        }
        view.setOnApplyWindowInsetsListener { root, insets ->
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                val safe = insets.getInsets(WindowInsets.Type.systemBars() or WindowInsets.Type.displayCutout())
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
    }

    private fun launch(mode: OxAssistantMode) {
        if (opening) return
        if (!OxSystemAssistant.canOpen(view.context, source)) {
            dismiss()
            return
        }
        opening = true
        if (open(mode)) {
            dismiss()
        } else {
            opening = false
            showError(R.string.ox_assistant_open_failed)
        }
    }

    fun showError(message: Int) {
        error.setText(message)
        error.visibility = View.VISIBLE
    }

    fun prepare() {
        opening = false
        name.text = OxSystemAssistant.displayName(view.context)
        error.visibility = View.GONE
    }
}

class OxAssistActivity : Activity() {
    private val source = OxAssistantSource.AssistIntent
    private var panel: OxAssistantPanel? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (intent.action != Intent.ACTION_ASSIST || !OxSystemAssistant.canOpen(this, source)) {
            finish()
            return
        }
        window.addFlags(WindowManager.LayoutParams.FLAG_SECURE)
        val assistant = OxAssistantPanel(this, source, ::openChat, ::finish)
        panel = assistant
        setContentView(assistant.view)
    }

    override fun onResume() {
        super.onResume()
        if (OxSystemAssistant.canOpen(this, source)) panel?.prepare() else finish()
    }

    private fun openChat(mode: OxAssistantMode): Boolean {
        val intent = OxAssistantActivations.launchIntent(this, mode, source) ?: return false
        val started = OxSystemAssistant.tryStart { startActivity(intent) }
        if (!started) OxAssistantActivations.cancel(intent)
        return started
    }
}
