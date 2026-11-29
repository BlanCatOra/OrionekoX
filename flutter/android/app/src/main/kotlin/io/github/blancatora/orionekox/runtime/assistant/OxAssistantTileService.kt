package io.github.blancatora.orionekox.runtime.assistant

import android.annotation.SuppressLint
import android.app.Activity
import android.app.PendingIntent
import android.app.StatusBarManager
import android.content.ComponentName
import android.content.Intent
import android.graphics.drawable.Icon
import android.os.Build
import android.service.quicksettings.Tile
import android.service.quicksettings.TileService
import io.github.blancatora.orionekox.R

class OxAssistantTileService : TileService() {
    override fun onStartListening() {
        super.onStartListening()
        qsTile?.apply {
            state = Tile.STATE_INACTIVE
            updateTile()
        }
    }

    override fun onClick() {
        super.onClick()
        if (isLocked || OxSystemAssistant.isLocked(this)) {
            unlockAndRun(::openVoiceChat)
        } else {
            openVoiceChat()
        }
    }

    private fun openVoiceChat() {
        val launch = OxAssistantActivations.launchIntent(
            this, OxAssistantMode.Voice, OxAssistantSource.QuickSettings,
        ) ?: return
        val started = OxSystemAssistant.tryStart {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
                val pendingIntent = PendingIntent.getActivity(
                    this, 0, launch,
                    PendingIntent.FLAG_CANCEL_CURRENT or PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_ONE_SHOT,
                )
                startActivityAndCollapse(pendingIntent)
            } else {
                startLegacyActivityAndCollapse(launch)
            }
        }
        if (!started) OxAssistantActivations.cancel(launch)
    }

    // Android 13 及以下只提供 Intent 重载，Android 14 起使用 PendingIntent。
    @SuppressLint("StartActivityAndCollapseDeprecated")
    @Suppress("DEPRECATION")
    private fun startLegacyActivityAndCollapse(intent: Intent) = startActivityAndCollapse(intent)

    companion object {
        internal fun requestAdd(activity: Activity, complete: (String) -> Unit) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
                complete("manual")
                return
            }
            val statusBar = activity.getSystemService(StatusBarManager::class.java)
            if (statusBar == null) {
                complete("manual")
                return
            }
            val started = OxSystemAssistant.tryStart {
                statusBar.requestAddTileService(
                    ComponentName(activity, OxAssistantTileService::class.java),
                    activity.getString(R.string.ox_assistant_tile_label),
                    Icon.createWithResource(activity, R.drawable.ox_assistant_tile),
                    activity.mainExecutor,
                ) { result ->
                    complete(
                        when (result) {
                            StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ADDED -> "added"
                            StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ALREADY_ADDED -> "alreadyAdded"
                            StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_NOT_ADDED -> "notAdded"
                            StatusBarManager.TILE_ADD_REQUEST_ERROR_NO_STATUS_BAR_SERVICE -> "manual"
                            else -> "unavailable"
                        },
                    )
                }
            }
            if (!started) complete("manual")
        }
    }
}
