package io.github.blancatora.orionekox.runtime.assistant

import android.accessibilityservice.AccessibilityService
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.hardware.camera2.CameraAccessException
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CameraManager
import android.media.AudioManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.github.blancatora.orionekox.R
import org.json.JSONException
import org.json.JSONObject
import kotlin.math.roundToInt

/** 当前设备通过 Android 和已连接的无障碍服务提供的操作。 */
internal object OxPhoneSystemActions {
    private val navigation = mapOf(
        "home" to AccessibilityService.GLOBAL_ACTION_HOME,
        "back" to AccessibilityService.GLOBAL_ACTION_BACK,
        "recents" to AccessibilityService.GLOBAL_ACTION_RECENTS,
        "quick_settings" to AccessibilityService.GLOBAL_ACTION_QUICK_SETTINGS,
    )
    private val settings = mapOf(
        "internet" to arrayOf(Settings.Panel.ACTION_INTERNET_CONNECTIVITY, Settings.ACTION_WIFI_SETTINGS),
        "bluetooth" to arrayOf(Settings.ACTION_BLUETOOTH_SETTINGS),
        "display" to arrayOf(Settings.ACTION_DISPLAY_SETTINGS),
        "volume" to arrayOf(Settings.Panel.ACTION_VOLUME, Settings.ACTION_SOUND_SETTINGS),
        "battery" to arrayOf(Settings.ACTION_BATTERY_SAVER_SETTINGS, Intent.ACTION_POWER_USAGE_SUMMARY),
    )
    val shortcuts = mapOf(
        "internet" to R.string.ox_assistant_control_internet,
        "bluetooth" to R.string.ox_assistant_control_bluetooth,
        "display" to R.string.ox_assistant_control_display,
        "volume" to R.string.ox_assistant_control_volume,
        "battery" to R.string.ox_assistant_control_battery,
        "home" to R.string.ox_assistant_control_home,
        "recents" to R.string.ox_assistant_control_recents,
        "quick_settings" to R.string.ox_assistant_control_quick_settings,
    )

    fun approvalLabel(context: Context, arguments: String): String? {
        val args = try {
            JSONObject(arguments)
        } catch (_: JSONException) {
            return null
        }
        val action = args.optString("action")
        val label = when (action) {
            "set_media_volume", "set_brightness" -> {
                val percent = args.opt("value") as? Int ?: return null
                if (percent !in 0..100) return null
                val label = if (action == "set_media_volume") R.string.ox_assistant_action_media_volume
                    else R.string.ox_assistant_action_brightness
                return context.getString(label, percent)
            }
            "set_auto_brightness", "set_flashlight" -> {
                val enabled = args.opt("enabled") as? Boolean ?: return null
                if (action == "set_flashlight") {
                    if (enabled) R.string.ox_assistant_action_flashlight_on
                    else R.string.ox_assistant_action_flashlight_off
                } else {
                    if (enabled) R.string.ox_assistant_action_auto_brightness_on
                    else R.string.ox_assistant_action_auto_brightness_off
                }
            }
            "find_app" -> {
                val query = args.opt("query") as? String ?: return null
                return context.getString(R.string.ox_assistant_action_find_app, query)
            }
            "open_app" -> {
                val target = (args.opt("query") ?: args.opt("package_name")) as? String ?: return null
                return context.getString(R.string.ox_assistant_action_open_app, target)
            }
            "status" -> R.string.ox_assistant_action_status
            "back" -> R.string.ox_assistant_action_back
            else -> shortcuts[action] ?: return null
        }
        return context.getString(label)
    }

    fun available(context: Context, action: String): Boolean {
        val global = navigation[action]
        if (global != null) return OxAssistantVolumeService.supportsAction(global)
        return settingsIntent(context, action) != null
    }

    fun invoke(
        context: Context,
        action: String,
        value: Any? = null,
        enabled: Boolean? = null,
        query: String? = null,
        packageName: String? = null,
        open: (Intent) -> Boolean,
    ): Map<String, Any> {
        if (OxSystemAssistant.isLocked(context)) return result("device_locked")
        val audio = context.getSystemService(AudioManager::class.java)
        if (action == "status") {
            return buildMap {
                put("status", "ready")
                put("default_assistant", OxSystemAssistant.isDefault(context))
                put("shortcuts", (settings.keys + navigation.keys).filter { available(context, it) })
                put("navigation_connected", OxAssistantVolumeService.isConnected())
                put("media_volume_writable", audio != null && !audio.isVolumeFixed)
                audio?.let { put("media_volume_percent", volumeOf(it)) }
                put("brightness_writable", Settings.System.canWrite(context))
                put("automatic_brightness", autoBrightness(context))
                brightnessOf(context)?.let { put("brightness_percent", it) }
                put("flashlight_available", context.packageManager.hasSystemFeature(PackageManager.FEATURE_CAMERA_FLASH))
            }
        }
        if (action == "brightness_access") {
            val intent = Intent(
                Settings.ACTION_MANAGE_WRITE_SETTINGS,
                Uri.fromParts("package", context.packageName, null),
            )
            val target = OxSystemAssistant.systemActivityIntent(context, intent) ?: return result("unavailable")
            return result(if (open(target)) "opened" else "unavailable")
        }
        if (action == "set_brightness" || action == "set_auto_brightness") {
            if (!Settings.System.canWrite(context)) return result("permission_required")
            val applied = try {
                if (action == "set_brightness") {
                    val percent = (value as? Int)?.takeIf { it in 0..100 } ?: return result("invalid_value")
                    if (autoBrightness(context)) return result("automatic_brightness")
                    Settings.System.putInt(
                        context.contentResolver, Settings.System.SCREEN_BRIGHTNESS,
                        1 + (percent * 254.0 / 100).roundToInt(),
                    )
                } else {
                    val automatic = enabled ?: return result("invalid_value")
                    val mode = if (automatic) Settings.System.SCREEN_BRIGHTNESS_MODE_AUTOMATIC
                        else Settings.System.SCREEN_BRIGHTNESS_MODE_MANUAL
                    Settings.System.putInt(context.contentResolver, Settings.System.SCREEN_BRIGHTNESS_MODE, mode)
                }
            } catch (_: SecurityException) {
                return result("permission_required")
            }
            return buildMap {
                put("status", if (applied) "applied" else "unchanged")
                put("automatic_brightness", autoBrightness(context))
                brightnessOf(context)?.let { put("brightness_percent", it) }
            }
        }
        if (action == "set_flashlight") {
            if (enabled == null) return result("invalid_value")
            val camera = context.getSystemService(CameraManager::class.java) ?: return result("unavailable")
            return try {
                val id = camera.cameraIdList.firstOrNull {
                    camera.getCameraCharacteristics(it).get(CameraCharacteristics.FLASH_INFO_AVAILABLE) == true
                } ?: return result("unavailable")
                camera.setTorchMode(id, enabled)
                mapOf("status" to "applied", "enabled" to enabled)
            } catch (_: CameraAccessException) {
                result("unavailable")
            } catch (_: IllegalArgumentException) {
                result("unavailable")
            } catch (_: SecurityException) {
                result("permission_required")
            }
        }
        if (action == "set_media_volume") {
            val percentage = (value as? Int)?.takeIf { it in 0..100 }
                ?: return result("invalid_value")
            if (audio == null || audio.isVolumeFixed) return result("unavailable")
            val stream = AudioManager.STREAM_MUSIC
            val min = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) audio.getStreamMinVolume(stream) else 0
            val max = audio.getStreamMaxVolume(stream)
            val level = min + ((max - min) * percentage / 100.0).roundToInt()
            return try {
                audio.setStreamVolume(stream, level, 0)
                mapOf(
                    "status" to if (audio.getStreamVolume(stream) == level) "applied" else "unchanged",
                    "media_volume_percent" to volumeOf(audio),
                )
            } catch (_: SecurityException) {
                result("permission_required")
            }
        }
        if (action == "find_app") {
            val name = query?.trim()?.takeIf { it.isNotEmpty() && it.length <= 60 }
                ?: return result("invalid_query")
            val apps = launchableApps(context)
                .filter { (packageId, label) ->
                    label.contains(name, ignoreCase = true) || packageId.contains(name, ignoreCase = true)
                }
                .sortedWith(compareBy({ !it.second.equals(name, ignoreCase = true) }, { it.second }))
                .distinctBy { it.first }
                .take(12)
                .map { (packageId, label) -> mapOf("package_name" to packageId, "label" to label) }
            return mapOf("status" to "ready", "apps" to apps)
        }
        if (action == "open_app") {
            val target = if (query == null) {
                if (packageName == null || packageName.length > 255 || !PACKAGE.matches(packageName)) {
                    return result("invalid_package")
                }
                packageName
            } else {
                val name = query.trim()
                if (name.isEmpty() || name.length > 60 || packageName != null) return result("invalid_query")
                val matches = launchableApps(context)
                    .filter { (_, label) -> label.equals(name, ignoreCase = true) }
                    .map { it.first }
                    .distinct()
                if (matches.size > 1) return result("ambiguous_app")
                matches.singleOrNull() ?: return result("not_found")
            }
            val intent = context.packageManager.getLaunchIntentForPackage(target)
                ?: return result("not_found")
            return result(if (open(intent)) "opened" else "unavailable")
        }
        val global = navigation[action]
        if (global != null) {
            if (!OxAssistantVolumeService.isConnected()) return result("accessibility_required")
            return result(if (OxAssistantVolumeService.performAction(global)) "applied" else "unavailable")
        }
        val intent = settingsIntent(context, action) ?: return result("unavailable")
        return result(if (open(intent)) "opened" else "unavailable")
    }

    private fun settingsIntent(context: Context, action: String): Intent? =
        settings[action]?.firstNotNullOfOrNull {
            OxSystemAssistant.systemActivityIntent(context, Intent(it))
        }

    @Suppress("DEPRECATION")
    private fun launchableApps(context: Context): List<Pair<String, String>> {
        val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER)
        val packages = context.packageManager
        return packages.queryIntentActivities(intent, PackageManager.MATCH_ALL)
            .mapNotNull { entry ->
                val name = entry.activityInfo?.packageName ?: return@mapNotNull null
                val label = entry.loadLabel(packages).toString().trim().take(100)
                name to label
            }
    }

    private val PACKAGE = Regex("[A-Za-z0-9_]+(\\.[A-Za-z0-9_]+)+")

    private fun volumeOf(audio: AudioManager): Int {
        val stream = AudioManager.STREAM_MUSIC
        val min = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.P) audio.getStreamMinVolume(stream) else 0
        val max = audio.getStreamMaxVolume(stream)
        val current = audio.getStreamVolume(stream)
        return if (max == min) 0 else ((current - min) * 100.0 / (max - min)).roundToInt()
    }

    private fun autoBrightness(context: Context): Boolean =
        Settings.System.getInt(context.contentResolver, Settings.System.SCREEN_BRIGHTNESS_MODE, 0) ==
            Settings.System.SCREEN_BRIGHTNESS_MODE_AUTOMATIC

    private fun brightnessOf(context: Context): Int? =
        Settings.System.getInt(context.contentResolver, Settings.System.SCREEN_BRIGHTNESS, -1)
            .takeIf { it in 1..255 }?.let { ((it - 1) * 100.0 / 254).roundToInt() }

    private fun result(status: String) = mapOf("status" to status)
}
