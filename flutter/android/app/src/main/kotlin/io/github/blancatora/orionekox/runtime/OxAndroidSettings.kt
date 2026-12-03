package io.github.blancatora.orionekox.runtime

import android.Manifest
import android.app.Activity
import android.content.ActivityNotFoundException
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.plugin.common.MethodChannel

object OxAndroidSettings {
    private fun open(activity: Activity, intent: Intent): Boolean = try {
        activity.startActivity(intent)
        true
    } catch (_: ActivityNotFoundException) {
        false
    } catch (_: SecurityException) {
        false
    }

    fun wirelessDebugging(activity: Activity): Boolean {
        val intent = Intent(Settings.ACTION_APPLICATION_DEVELOPMENT_SETTINGS)
        if (Build.VERSION.SDK_INT >= 30) {
            intent.putExtra(":settings:fragment_args_key", "toggle_adb_wireless")
        }
        return open(activity, intent)
    }

    private val xiaomi: Boolean
        get() = Build.MANUFACTURER.equals("Xiaomi", ignoreCase = true)

    private fun granted(activity: Activity, permission: String): Boolean =
        activity.checkSelfPermission(permission) == PackageManager.PERMISSION_GRANTED

    private val photoPermission: String
        get() = if (Build.VERSION.SDK_INT >= 33) Manifest.permission.READ_MEDIA_IMAGES
            else Manifest.permission.READ_EXTERNAL_STORAGE

    fun state(activity: Activity): Map<String, Boolean> = mapOf(
        "xiaomi" to xiaomi,
        "unrestricted" to activity.getSystemService(PowerManager::class.java)
            .isIgnoringBatteryOptimizations(activity.packageName),
        "microphone" to granted(activity, Manifest.permission.RECORD_AUDIO),
        "photos" to granted(activity, photoPermission),
        "selectedPhotos" to (Build.VERSION.SDK_INT >= 34 &&
            granted(activity, Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED)),
        "sharedStorage" to OxSharedStorage.canRead(activity),
    )

    fun permissionSetting(activity: Activity, target: String?): Boolean {
        val app = Uri.fromParts("package", activity.packageName, null)
        val appDetails = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, app)
        return when (target) {
            "app" -> open(activity, appDetails)
            "notifications" -> if (Build.VERSION.SDK_INT >= 26) {
                open(activity, Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                    .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName))
            } else open(activity, appDetails)
            "sharedStorage" -> if (Build.VERSION.SDK_INT >= 30) {
                open(activity, Intent(Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION, app)) ||
                    open(activity, Intent(Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION))
            } else open(activity, appDetails)
            "accessibility" -> open(activity, Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
            "battery" -> if (xiaomi) {
                open(activity, appDetails)
            } else {
                open(activity, Intent(Settings.ACTION_IGNORE_BATTERY_OPTIMIZATION_SETTINGS))
            }
            "xiaomiPermissions" -> xiaomi && (
                open(
                    activity,
                    Intent("miui.intent.action.APP_PERM_EDITOR")
                        .setPackage("com.miui.securitycenter")
                        .putExtra("extra_pkgname", activity.packageName),
                ) || open(activity, appDetails)
            )
            else -> false
        }
    }

    class Requests(private val activity: Activity) {
        private var pending: MethodChannel.Result? = null

        fun start(target: String?, result: MethodChannel.Result) {
            if (pending != null) {
                result.success(false)
                return
            }
            val permissions = when (target) {
                "microphone" -> arrayOf(Manifest.permission.RECORD_AUDIO)
                "photos" -> if (Build.VERSION.SDK_INT >= 34)
                    arrayOf(photoPermission, Manifest.permission.READ_MEDIA_VISUAL_USER_SELECTED)
                else arrayOf(photoPermission)
                "sharedStorage" -> if (Build.VERSION.SDK_INT < 30) arrayOf(photoPermission) else emptyArray()
                else -> emptyArray()
            }
            if (permissions.isEmpty() || permissions.all { granted(activity, it) }) {
                val page = if (target == "photos" || target == "microphone") "app" else target
                result.success(permissionSetting(activity, page))
                return
            }
            pending = result
            try {
                activity.requestPermissions(permissions, REQUEST)
            } catch (_: RuntimeException) {
                pending = null
                result.success(false)
            }
        }

        fun complete(request: Int, permissions: Array<String>, results: IntArray): Boolean {
            if (request != REQUEST) return false
            val result = pending
            pending = null
            val blocked = results.isNotEmpty() && permissions.size == results.size &&
                results.all { it == PackageManager.PERMISSION_DENIED } &&
                permissions.none { activity.shouldShowRequestPermissionRationale(it) }
            if (blocked) {
                result?.error("permission_settings", null, null)
            } else {
                result?.success(true)
            }
            return true
        }

        fun detach() {
            pending?.success(false)
            pending = null
        }

        private companion object { const val REQUEST = 19371 }
    }
}
