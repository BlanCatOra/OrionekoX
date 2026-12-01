package io.github.blancatora.orionekox.runtime.assistant

import android.accessibilityservice.AccessibilityService
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.media.AudioManager
import android.os.Build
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

    override fun onServiceConnected() {
        super.onServiceConnected()
        connected = this
    }

    override fun onKeyEvent(event: KeyEvent): Boolean {
        val code = event.keyCode
        if (code != KeyEvent.KEYCODE_VOLUME_UP && code != KeyEvent.KEYCODE_VOLUME_DOWN) return false
        if (event.action == KeyEvent.ACTION_UP && code == held) {
            val shortPress = !fired && !event.isCanceled
            clearPress()
            if (shortPress) {
                val direction = if (code == KeyEvent.KEYCODE_VOLUME_UP) AudioManager.ADJUST_RAISE
                    else AudioManager.ADJUST_LOWER
                runCatching {
                    getSystemService(AudioManager::class.java)?.adjustVolume(direction, AudioManager.FLAG_SHOW_UI)
                }
            }
            return true
        }
        if (event.action != KeyEvent.ACTION_DOWN || code != chosenKey(this)) return false
        if (event.repeatCount == 0) {
            clearPress()
            if (!OxSystemAssistant.canOpen(this, OxAssistantSource.VolumeShortcut)) return false
            held = code
            handler.postDelayed(openAssistant, HOLD_MS)
        } else if (event.isLongPress && code == held) trigger()
        return code == held
    }

    private fun trigger() {
        if (fired || held == KeyEvent.KEYCODE_UNKNOWN || held != chosenKey(this)) return
        fired = true
        val launch = OxAssistantOverlayActivity.intent(this, OxAssistantSource.VolumeShortcut) ?: return
        OxSystemAssistant.tryStart { startActivity(launch) }
    }

    private fun clearPress() {
        handler.removeCallbacks(openAssistant)
        held = KeyEvent.KEYCODE_UNKNOWN
        fired = false
    }

    override fun onAccessibilityEvent(event: AccessibilityEvent?) = Unit
    override fun onInterrupt() = clearPress()
    override fun onUnbind(intent: Intent?): Boolean {
        if (connected === this) connected = null
        clearPress()
        return super.onUnbind(intent)
    }
    override fun onDestroy() {
        if (connected === this) connected = null
        clearPress()
        super.onDestroy()
    }

    companion object {
        private const val HOLD_MS = 650L
        private const val PREFS = "ox_assistant_shortcut"
        private const val KEY = "volume_key"
        private var connected: OxAssistantVolumeService? = null

        internal fun isConnected(): Boolean = connected != null

        internal fun supportsAction(action: Int): Boolean {
            val service = connected ?: return false
            return Build.VERSION.SDK_INT < Build.VERSION_CODES.R ||
                service.systemActions.any { it.id == action }
        }

        internal fun performAction(action: Int): Boolean =
            supportsAction(action) && connected?.performGlobalAction(action) == true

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
