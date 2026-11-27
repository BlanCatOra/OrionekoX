package io.github.blancatora.orionekox.runtime.assistant

import android.annotation.TargetApi
import android.app.Activity
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.content.pm.ShortcutManager
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.util.Log
import io.github.blancatora.orionekox.R
import java.util.concurrent.atomic.AtomicBoolean

internal object OxAssistantLauncherShortcut {
    private const val ID = "orionekox.voice_assistant"
    private const val TAG = "OxAssistantShortcut"
    private val publishing = AtomicBoolean(false)

    fun publish(activity: Activity) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.N_MR1 || !publishing.compareAndSet(false, true)) {
            return
        }
        val context = activity.applicationContext
        val launcher = activity.componentName
        Thread({
            try {
                update(context, launcher)
            } catch (exception: RuntimeException) {
                Log.w(TAG, "Could not publish the voice assistant shortcut: ${exception.javaClass.simpleName}")
            } finally {
                publishing.set(false)
            }
        }, TAG).start()
    }

    @TargetApi(Build.VERSION_CODES.N_MR1)
    private fun update(context: Context, launcher: ComponentName) {
        val manager = context.getSystemService(ShortcutManager::class.java) ?: return
        val shortLabel = context.getString(R.string.ox_assistant_launcher_label)
        val longLabel = context.getString(R.string.ox_assistant_tile_label)
        val intent = Intent(context, OxExternalAssistantShortcutActivity::class.java)
            .setAction(Intent.ACTION_VIEW)
            .setData(Uri.parse("orionekox://assistant/open?mode=voice"))
        val current = manager.dynamicShortcuts.firstOrNull { it.id == ID }
        if (current != null && current.shortLabel.toString() == shortLabel &&
            current.longLabel?.toString() == longLabel && current.intent?.filterEquals(intent) == true) {
            return
        }
        val shortcut = ShortcutInfo.Builder(context, ID)
            .setActivity(launcher)
            .setShortLabel(shortLabel)
            .setLongLabel(longLabel)
            .setIcon(Icon.createWithResource(context, R.mipmap.ic_launcher))
            .setIntent(intent)
            .build()
        manager.addDynamicShortcuts(listOf(shortcut))
    }
}
