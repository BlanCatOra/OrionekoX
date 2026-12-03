package io.github.blancatora.orionekox.runtime.assistant

import android.app.Activity
import android.app.KeyguardManager
import android.app.role.RoleManager
import android.content.ActivityNotFoundException
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import android.service.voice.VoiceInteractionService
import androidx.annotation.RequiresApi
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.github.blancatora.orionekox.R
import io.github.blancatora.orionekox.runtime.wake.OxWakeNotifications
import io.github.blancatora.orionekox.runtime.wake.OxWakePermissionRequest
import io.github.blancatora.orionekox.runtime.wake.OxWakeRuntime

internal object OxSystemAssistant {
    private const val PREFERENCES = "ox_system_assistant"
    private const val DISPLAY_NAME = "display_name"
    private const val PRESENTATION = "presentation"
    private const val LISTEN_ON_OPEN = "listen_on_open"
    private const val ROLE_REQUEST = 0x4f55

    private enum class SettingsEntry(val action: String, val key: String) {
        Assistant(Settings.ACTION_VOICE_INPUT_SETTINGS, "assistant"),
        DefaultApps(Settings.ACTION_MANAGE_DEFAULT_APPS_SETTINGS, "defaultApps"),
    }

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun roleManager(context: Context): RoleManager? =
        context.getSystemService(RoleManager::class.java)
            ?.takeIf { it.isRoleAvailable(RoleManager.ROLE_ASSISTANT) }

    fun isDefault(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            roleManager(context)?.let { return it.isRoleHeld(RoleManager.ROLE_ASSISTANT) }
            return VoiceInteractionService.isActiveService(
                context, ComponentName(context, OxAssistantVoiceService::class.java),
            )
        }
        // Android 9 及以下使用系统保存的 ACTION_ASSIST 组件。
        val selected = Settings.Secure.getString(context.contentResolver, "assistant")
            ?: return false
        return ComponentName.unflattenFromString(selected) == ComponentName(
            context, OxAssistActivity::class.java,
        )
    }

    fun isLocked(context: Context): Boolean {
        val keyguard = context.getSystemService(KeyguardManager::class.java)
        val power = context.getSystemService(PowerManager::class.java)
        return keyguard == null || keyguard.isKeyguardLocked || keyguard.isDeviceLocked ||
            power?.isInteractive != true
    }

    fun canOpen(context: Context, source: OxAssistantSource): Boolean =
        !isLocked(context) && (!source.requiresDefault || isDefault(context))

    fun systemActivityIntent(context: Context, intent: Intent): Intent? {
        val activity = context.packageManager.resolveActivity(
            intent, PackageManager.MATCH_DEFAULT_ONLY or PackageManager.MATCH_SYSTEM_ONLY,
        )?.activityInfo ?: return null
        if (!activity.exported || !activity.enabled || !activity.applicationInfo.enabled) return null
        val permission = activity.permission
        if (permission != null && context.checkSelfPermission(permission) != PackageManager.PERMISSION_GRANTED) {
            return null
        }
        return intent.setComponent(ComponentName(activity.packageName, activity.name))
    }

    private fun settingsIntent(context: Context, entry: SettingsEntry): Intent? =
        systemActivityIntent(context, Intent(entry.action))

    @RequiresApi(Build.VERSION_CODES.Q)
    private fun roleRequestIntent(context: Context, roles: RoleManager): Intent? =
        systemActivityIntent(context, roles.createRequestRoleIntent(RoleManager.ROLE_ASSISTANT))

    fun status(context: Context): Map<String, Any?> {
        var canRequestRole = false
        var roleRequestAvailable = false
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
            val roles = roleManager(context)
            canRequestRole = roles != null
            roleRequestAvailable = roles != null && roleRequestIntent(context, roles) != null
        }
        val settingsEntry = SettingsEntry.entries.firstOrNull { settingsIntent(context, it) != null }
        val selected = isDefault(context)
        return mapOf(
            "available" to (selected || canRequestRole || settingsEntry != null),
            "isDefault" to selected,
            "canRequestRole" to canRequestRole,
            "settingsEntry" to settingsEntry?.key,
            "roleRequestAvailable" to roleRequestAvailable,
        )
    }

    fun openSettings(activity: Activity): Boolean {
        for (entry in SettingsEntry.entries) {
            val intent = settingsIntent(activity, entry) ?: continue
            if (tryStart { activity.startActivity(intent) }) return true
        }
        return false
    }

    fun requestDefault(activity: Activity): Boolean {
        if (openSettings(activity)) return true
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return false
        val roles = roleManager(activity) ?: return false
        if (roles.isRoleHeld(RoleManager.ROLE_ASSISTANT)) return false
        val intent = roleRequestIntent(activity, roles) ?: return false
        return tryStart {
            @Suppress("DEPRECATION")
            activity.startActivityForResult(intent, ROLE_REQUEST)
        }
    }

    fun isRoleRequestResult(requestCode: Int): Boolean = requestCode == ROLE_REQUEST

    fun presentation(context: Context): OxAssistantPresentation {
        val saved = context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
            .getString(PRESENTATION, null)
        return OxAssistantPresentation.entries.firstOrNull { it.wireName == saved }
            ?: OxAssistantPresentation.Floating
    }

    fun setPresentation(context: Context, value: String?): Boolean {
        if (OxAssistantPresentation.entries.none { it.wireName == value }) return false
        context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
            .edit().putString(PRESENTATION, value).apply()
        return true
    }

    fun listenOnOpen(context: Context): Boolean =
        context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
            .getBoolean(LISTEN_ON_OPEN, false)

    fun setListenOnOpen(context: Context, value: Boolean): Boolean =
        context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
            .edit().putBoolean(LISTEN_ON_OPEN, value).commit()

    fun shouldListenOnOpen(context: Context, source: OxAssistantSource): Boolean = when (source) {
        OxAssistantSource.VoiceInteraction, OxAssistantSource.QuickSettings,
        OxAssistantSource.VolumeShortcut, OxAssistantSource.LocalWakeNotification -> listenOnOpen(context)
        else -> false
    }

    fun displayName(context: Context): String =
        context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE)
            .getString(DISPLAY_NAME, null) ?: context.getString(R.string.ox_assistant_app_name)

    fun setDisplayName(context: Context, name: String) {
        val trimmed = name.trim()
        val length = trimmed.codePointCount(0, trimmed.length).coerceAtMost(48)
        val value = trimmed.substring(0, trimmed.offsetByCodePoints(0, length))
        val editor = context.getSharedPreferences(PREFERENCES, Context.MODE_PRIVATE).edit()
        if (value.isEmpty()) editor.remove(DISPLAY_NAME) else editor.putString(DISPLAY_NAME, value)
        editor.apply()
    }

    fun tryStart(operation: () -> Unit): Boolean = try {
        operation()
        true
    } catch (_: ActivityNotFoundException) {
        false
    } catch (_: SecurityException) {
        false
    } catch (_: IllegalStateException) {
        false
    }
}

internal class OxSystemAssistantBridge(private val activity: Activity) {
    private var channel: MethodChannel? = null
    private var resumed = false
    private var returnActivationId: String? = null
    private val wakePermission = OxWakePermissionRequest(activity, ::isForeground)
    private val wakeChanged: () -> Unit = { channel?.invokeMethod("wakeStatusChanged", null) }

    fun attach(messenger: BinaryMessenger) {
        detach()
        channel = MethodChannel(messenger, "orionekox/system-assistant").also {
            it.setMethodCallHandler(::handle)
        }
        OxWakeRuntime.observe(wakeChanged)
        notifyActivation()
    }

    fun detach() {
        OxWakeRuntime.remove(wakeChanged)
        channel?.setMethodCallHandler(null)
        channel = null
    }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "getStatus" -> result.success(OxSystemAssistant.status(activity))
            "requestDefault" -> result.success(OxSystemAssistant.requestDefault(activity))
            "openSettings" -> result.success(OxSystemAssistant.openSettings(activity))
            "getPresentation" -> result.success(OxSystemAssistant.presentation(activity).wireName)
            "setPresentation" -> result.success(OxSystemAssistant.setPresentation(activity, call.arguments as? String))
            "getListenOnOpen" -> result.success(OxSystemAssistant.listenOnOpen(activity))
            "setListenOnOpen" -> {
                val enabled = call.arguments as? Boolean
                result.success(enabled != null && OxSystemAssistant.setListenOnOpen(activity, enabled))
            }
            "previewPresentation" -> {
                val intent = OxAssistantOverlayActivity.intent(activity, OxAssistantSource.Preview)
                result.success(isForeground() && intent != null &&
                    OxSystemAssistant.tryStart { activity.startActivity(intent) })
            }
            "phoneSystem" -> {
                val args = call.arguments as? Map<*, *>
                val action = args?.get("action") as? String ?: "status"
                if (action != "status" && !isForeground()) {
                    result.success(mapOf("status" to "not_foreground"))
                } else {
                    result.success(OxPhoneSystemActions.invoke(
                        activity,
                        action,
                        value = args?.get("value"),
                        enabled = args?.get("enabled") as? Boolean,
                        query = args?.get("query") as? String,
                        packageName = args?.get("package_name") as? String,
                    ) {
                        OxSystemAssistant.tryStart { activity.startActivity(it) }
                    })
                }
            }
            "requestAddTile" -> OxAssistantTileService.requestAdd(activity) { result.success(it) }
            "getVolumeShortcut" -> result.success(OxAssistantVolumeService.status(activity))
            "setVolumeShortcut" -> result.success(OxAssistantVolumeService.setSelection(activity, call.arguments as? String ?: ""))
            "openVolumeShortcutSettings" -> result.success(OxSystemAssistant.tryStart {
                activity.startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
            })
            "getWakeStatus" -> result.success(OxWakeRuntime.status(activity))
            "openWakeNotificationSettings" -> result.success(
                OxWakeNotifications.openSettings(activity, call.arguments as? String),
            )
            "previewWakePhrase" -> result.success(OxWakeRuntime.editPhrase(activity, call.arguments, save = false))
            "setWakePhrase" -> result.success(wakePermission.setPhrase(call.arguments))
            "resetWakePhrase" -> result.success(wakePermission.resetPhrase())
            "startWakeListening" -> result.success(wakePermission.start())
            "pauseWakeListening" -> result.success(wakePermission.stop(true))
            "stopWakeListening" -> result.success(wakePermission.stop(false))
            "setDisplayName" -> {
                val name = call.arguments as? String
                if (name == null) {
                    result.error("invalid_name", "助手名称必须为字符串。", null)
                } else {
                    OxSystemAssistant.setDisplayName(activity, name)
                    result.success(null)
                }
            }
            "takePendingActivation" -> result.success(takeActivation())
            "returnToCaller" -> result.success(returnToCaller(call.arguments as? String))
            else -> result.notImplemented()
        }
    }

    private fun takeActivation(): Map<String, Any>? {
        val pending = OxAssistantActivations.pending(activity) ?: return null
        if (!isForeground()) return null
        OxAssistantActivations.clearPending()
        if (returnActivationId == null && pending.canReturnToCaller) {
            returnActivationId = pending.id
        }
        return pending.asMap()
    }

    private fun returnToCaller(id: String?): Boolean {
        if (id == null || id != returnActivationId || !isForeground() ||
            OxSystemAssistant.isLocked(activity)
        ) return false
        returnActivationId = null
        return activity.moveTaskToBack(true)
    }

    fun receive(intent: Intent) {
        if (OxAssistantActivations.receive(activity, intent)) notifyActivation()
    }

    fun onStart() {
        OxAssistantActivations.onMainActivityStarted()
    }

    fun onResume() {
        resumed = true
        wakePermission.onVisible()
        notifyActivation()
    }

    fun onPause() {
        resumed = false
        OxAssistantActivations.pending(activity)
    }

    fun onStop() {
        wakePermission.onStop()
        OxAssistantActivations.onMainActivityStopped()
        if (!activity.isChangingConfigurations) {
            OxAssistantActivations.clearPending()
            returnActivationId = null
        }
    }

    fun onWindowFocusChanged(hasFocus: Boolean) {
        if (hasFocus) {
            wakePermission.onVisible()
            notifyActivation()
        } else {
            OxAssistantActivations.pending(activity)
        }
    }

    fun wakePermissionResult(requestCode: Int): Boolean = wakePermission.result(requestCode)

    private fun isForeground(): Boolean = resumed && activity.hasWindowFocus()

    private fun notifyActivation() {
        if (isForeground() && OxAssistantActivations.pending(activity) != null) {
            channel?.invokeMethod("activationAvailable", null)
        }
    }
}
