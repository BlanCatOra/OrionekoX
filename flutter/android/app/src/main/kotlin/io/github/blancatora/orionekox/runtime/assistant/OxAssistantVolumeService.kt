package io.github.blancatora.orionekox.runtime.assistant

import android.accessibilityservice.AccessibilityService
import android.content.ComponentName
import android.content.Context
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.KeyEvent
import android.view.accessibility.AccessibilityEvent

class OxAssistantVolumeService : AccessibilityService() {
    private val handler = Handler(Looper.getMainLooper())
    private var held = KeyEvent.KEYCODE_UNKNOWN
    private var fired = false
    private val openAssistant = Runnable { trigger() }

    override fun onKeyEvent(event: KeyEvent): Boolean {
        val code = event.keyCode
        if (code != KeyEvent.KEYCODE_VOLUME_UP && code != KeyEvent.KEYCODE_VOLUME_DOWN) return false
        if (event.action == KeyEvent.ACTION_UP || code != chosenKey(this)) {
            clearPress()
            return false
        }
        if (event.action != KeyEvent.ACTION_DOWN) return false
        if (event.repeatCount == 0) {
            clearPress()
            if (!OxSystemAssistant.canOpen(this, OxAssistantSource.VolumeShortcut)) return false
            held = code
            handler.postDelayed(openAssistant, HOLD_MS)
        } else if (event.isLongPress && code == held) trigger()
        return false
    }

    private fun trigger() {
        if (fired || held == KeyEvent.KEYCODE_UNKNOWN || held != chosenKey(this)) return
        fired = true
        val launch = OxAssistantActivations.launchIntent(this, OxAssistantMode.Voice, OxAssistantSource.VolumeShortcut)
            ?: return
        if (!OxSystemAssistant.tryStart { startActivity(launch) }) OxAssistantActivations.cancel(launch)
    }

    private fun clearPress() {
        handler.removeCallbacks(openAssistant)
        held = KeyEvent.KEYCODE_UNKNOWN
        fired = false
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) = Unit
    override fun onInterrupt() = clearPress()
    override fun onDestroy() {
        clearPress()
        super.onDestroy()
    }

    companion object {
        private const val HOLD_MS = 650L
        private const val PREFS = "ox_assistant_shortcut"
        private const val KEY = "volume_key"

        private fun selection(context: Context): String =
            context.getSharedPreferences(PREFS, MODE_PRIVATE).getString(KEY, "off") ?: "off"

        private fun chosenKey(context: Context): Int = when (selection(context)) {
            "up" -> KeyEvent.KEYCODE_VOLUME_UP
            "down" -> KeyEvent.KEYCODE_VOLUME_DOWN
            else -> KeyEvent.KEYCODE_UNKNOWN
        }

        internal fun setSelection(context: Context, value: String): Boolean {
            if (value !in setOf("off", "up", "down")) return false
            context.getSharedPreferences(PREFS, MODE_PRIVATE).edit().putString(KEY, value).apply()
            return true
        }

        internal fun status(context: Context): Map<String, Any> {
            val name = ComponentName(context, OxAssistantVolumeService::class.java)
            val enabled = Settings.Secure.getString(context.contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES)
                ?.split(':')?.any { ComponentName.unflattenFromString(it) == name } == true
            return mapOf("key" to selection(context), "enabled" to enabled)
        }
    }
}
