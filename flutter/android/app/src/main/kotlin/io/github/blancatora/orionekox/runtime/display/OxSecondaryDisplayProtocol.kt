package io.github.blancatora.orionekox.runtime.display

import android.app.KeyguardManager
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.content.pm.ResolveInfo
import android.os.Build
import android.os.Bundle
import android.os.PowerManager

internal const val OX_SHIZUKU_PACKAGE = "moe.shizuku.privileged.api"

internal class OxSecondaryDisplayFailure(val errorCode: Int, message: String) : RuntimeException(message) {
    fun toReply() = Bundle().apply {
        putInt("error", errorCode)
        putString("message", message)
    }

    fun withTextDispatch(confirmed: Int, total: Int, uncertain: Boolean = false): OxSecondaryDisplayFailure {
        if (confirmed == 0 && !uncertain) return this
        val pending = if (uncertain) "第 ${confirmed + 1} 个字符的按键派发状态未确认。" else ""
        return OxSecondaryDisplayFailure(
            errorCode,
            "${message.orEmpty()}系统已确认 ${confirmed}/${total} 个字符的按键派发请求。${pending}请核对副屏输入框再继续。",
        )
    }
}

internal fun Bundle.requireDisplaySuccess(): Bundle {
    val code = getInt("error")
    if (code != 0) throw OxSecondaryDisplayFailure(code, getString("message").orEmpty())
    return this
}

internal object OxSecondaryDisplayError {
    const val UNSUPPORTED = 1
    const val NOT_READY = 2
    const val INVALID_ARGUMENT = 3
    const val SESSION_EXPIRED = 4
    const val OWNER_CHANGED = 5
    const val DEVICE_LOCKED = 6
    const val LAUNCH_FAILED = 7
    const val DISPLAY_ERROR = 8
    const val INPUT_FAILED = 9
    const val TEXT_INPUT_UNAVAILABLE = 10
    const val TEXT_TARGET_UNAVAILABLE = 11
    const val TEXT_UNMAPPABLE = 12
    const val TEXT_INPUT_FAILED = 13
    const val FOREGROUND_CHANGED = 14
    const val CANCELLED = 15
    const val CONTENT_CHANGED = 16

    fun fail(code: Int, message: String): Nothing = throw OxSecondaryDisplayFailure(code, message)

    fun name(code: Int) = when (code) {
        UNSUPPORTED -> "unsupported"
        NOT_READY -> "not_ready"
        INVALID_ARGUMENT -> "invalid_argument"
        SESSION_EXPIRED -> "session_expired"
        OWNER_CHANGED -> "owner_changed"
        DEVICE_LOCKED -> "device_locked"
        LAUNCH_FAILED -> "launch_failed"
        INPUT_FAILED -> "input_failed"
        TEXT_INPUT_UNAVAILABLE -> "text_input_unavailable"
        TEXT_TARGET_UNAVAILABLE -> "text_target_unavailable"
        TEXT_UNMAPPABLE -> "text_unmappable"
        TEXT_INPUT_FAILED -> "text_input_failed"
        FOREGROUND_CHANGED -> "foreground_changed"
        CANCELLED -> "cancelled"
        CONTENT_CHANGED -> "content_changed"
        else -> "display_error"
    }
}

internal data class OxSecondaryDisplayControl(
    val agentId: String?,
    val epoch: Long,
    val ownerEpoch: Long = epoch,
    val canSwitchApps: Boolean = false,
    // 桥接端复核对话归属。副屏服务校验调用方 UID、Agent 和控制代次。
    val chatSessionId: String? = null,
) {
    fun afterDisplayChange() = copy(epoch = epoch + 1)

    // 控制权更新为正在提交的画面变更预留一个代次。
    fun changeOwner(actor: OxSecondaryDisplayActor?, displayChanging: Boolean, allowAppSwitch: Boolean) =
        OxSecondaryDisplayControl(
            actor?.agentId, epoch + if (displayChanging) 2 else 1,
            canSwitchApps = actor != null && allowAppSwitch,
            chatSessionId = actor?.chatSessionId,
        )

    fun requireMatch(actor: String?, revision: Long, conversation: String? = null) {
        if (actor != agentId || revision != epoch || conversation != chatSessionId) {
            OxSecondaryDisplayError.fail(OxSecondaryDisplayError.OWNER_CHANGED, "副屏控制权已变更。")
        }
    }
}

internal data class OxSecondaryDisplayActor(val agentId: String, val chatSessionId: String)

internal data class OxSecondaryDisplayForeground(
    val epoch: Long,
    val hasApp: Boolean,
    val component: String?,
    val label: String,
    val textInputAvailable: Boolean,
) {
    fun pack(bundle: Bundle) {
        bundle.putLong("foregroundEpoch", epoch)
        bundle.putBoolean("hasForegroundApp", hasApp)
        bundle.putString("component", component)
        bundle.putString("label", label)
        bundle.putBoolean("textInputAvailable", textInputAvailable)
    }
}

internal fun Bundle.displayForeground() = OxSecondaryDisplayForeground(
    getLong("foregroundEpoch"),
    getBoolean("hasForegroundApp"),
    getString("component"),
    getString("label") ?: "未打开应用",
    getBoolean("textInputAvailable"),
)

internal fun secondaryDisplayForegroundChanged() =
    OxSecondaryDisplayFailure(OxSecondaryDisplayError.FOREGROUND_CHANGED, "副屏应用已变化，请确认当前画面。")

internal fun secondaryDisplayInputCancelled() =
    OxSecondaryDisplayFailure(OxSecondaryDisplayError.CANCELLED, "副屏操作已取消。")

internal const val OX_SECONDARY_DISPLAY_MIN_SDK = Build.VERSION_CODES.UPSIDE_DOWN_CAKE

internal fun secondaryDisplayUnsupported(context: Context): String? = when {
    Build.VERSION.SDK_INT < OX_SECONDARY_DISPLAY_MIN_SDK ->
        "手机副屏需要 Android 14 或更新版本。"
    !context.packageManager.hasSystemFeature(PackageManager.FEATURE_ACTIVITIES_ON_SECONDARY_DISPLAYS) ->
        "这台设备的系统未开放在副屏启动应用。"
    else -> null
}

internal fun requireSecondaryDisplayUnlocked(context: Context) {
    val keyguard = context.getSystemService(KeyguardManager::class.java)
    val power = context.getSystemService(PowerManager::class.java)
    if (power?.isInteractive != true || keyguard == null || keyguard.isKeyguardLocked || keyguard.isDeviceLocked) {
        OxSecondaryDisplayError.fail(OxSecondaryDisplayError.DEVICE_LOCKED, "解锁手机后可使用副屏。")
    }
}

@Suppress("DEPRECATION")
internal fun secondaryDisplayLauncherApps(context: Context, packageName: String? = null): List<ResolveInfo> {
    val intent = Intent(Intent.ACTION_MAIN).addCategory(Intent.CATEGORY_LAUNCHER).setPackage(packageName)
    return context.packageManager.queryIntentActivities(intent, 0)
        .filter { entry ->
            val info = entry.activityInfo
            info != null && info.exported && info.enabled &&
                (info.permission.isNullOrEmpty() ||
                    context.packageManager.checkPermission(info.permission, context.packageName) ==
                    PackageManager.PERMISSION_GRANTED) &&
                info.packageName != context.packageName && info.packageName != OX_SHIZUKU_PACKAGE &&
                info.launchMode != ActivityInfo.LAUNCH_SINGLE_TASK &&
                info.launchMode != ActivityInfo.LAUNCH_SINGLE_INSTANCE &&
                (info.documentLaunchMode != ActivityInfo.DOCUMENT_LAUNCH_NEVER ||
                    info.launchMode == ActivityInfo.LAUNCH_SINGLE_INSTANCE_PER_TASK)
        }
}

internal fun secondaryDisplayComponent(info: ActivityInfo) = ComponentName(info.packageName, info.name)
