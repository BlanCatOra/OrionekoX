package io.github.blancatora.orionekox.runtime

import android.annotation.TargetApi
import android.app.Activity
import android.app.KeyguardManager
import android.content.Context
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.os.Handler
import android.os.Looper
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel

/** 日记书页使用设备锁验证与当前窗口的隐私保护。 */
class OxAgentDiaryHost(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private val channel = MethodChannel(messenger, "orionekox/agent-diary")
    private val protectedPages = mutableSetOf<String>()
    private var initialSecure = false
    private var pending: MethodChannel.Result? = null
    private var cancellation: CancellationSignal? = null
    private var awaitingFocus = false
    private val main = Handler(Looper.getMainLooper())
    private val focusTimeout = Runnable {
        if (awaitingFocus) pending?.let { complete(it, false) }
    }

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "canAuthenticate" -> result.success(deviceIsSecure())
                "authenticate" -> authenticate(result)
                "protectScreen" -> {
                    val token = call.argument<String>("token")
                    val enabled = call.argument<Boolean>("enabled")
                    if (token.isNullOrBlank() || token.length > 128 || enabled == null) {
                        result.error("DIARY_SCREEN", "日记页面标识无效。", null)
                    } else {
                        result.success(protectScreen(token, enabled))
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    private fun deviceIsSecure(): Boolean =
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.M &&
            activity.getSystemService(KeyguardManager::class.java)?.isDeviceSecure == true

    private fun authenticate(result: MethodChannel.Result) {
        if (pending != null || activity.isFinishing || activity.isDestroyed ||
            !activity.hasWindowFocus() || !deviceIsSecure()
        ) {
            result.success(false)
            return
        }
        pending = result
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
                prompt(result)
            } else {
                openLegacyCredential(result)
            }
        } catch (_: RuntimeException) {
            complete(result, false)
        }
    }

    @TargetApi(Build.VERSION_CODES.R)
    private fun prompt(result: MethodChannel.Result) {
        val signal = CancellationSignal()
        cancellation = signal
        BiometricPrompt.Builder(activity)
            .setTitle("验证设备锁")
            .setSubtitle("打开或管理 Agent 日记")
            .setAllowedAuthenticators(
                BiometricManager.Authenticators.BIOMETRIC_STRONG or
                    BiometricManager.Authenticators.DEVICE_CREDENTIAL
            )
            .build()
            .authenticate(signal, activity.mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
                override fun onAuthenticationSucceeded(authentication: BiometricPrompt.AuthenticationResult) {
                    verified(result)
                }

                override fun onAuthenticationError(errorCode: Int, errString: CharSequence) {
                    complete(result, false)
                }
            })
    }

    @Suppress("DEPRECATION")
    private fun openLegacyCredential(result: MethodChannel.Result) {
        val intent = activity.getSystemService(KeyguardManager::class.java)
            ?.createConfirmDeviceCredentialIntent("验证设备锁", "打开或管理 Agent 日记")
        if (intent == null) {
            complete(result, false)
        } else {
            activity.startActivityForResult(intent, REQUEST)
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != REQUEST) return false
        pending?.let {
            if (resultCode == Activity.RESULT_OK) verified(it) else complete(it, false)
        }
        return true
    }

    private fun verified(result: MethodChannel.Result) {
        if (pending !== result) return
        if (activity.hasWindowFocus()) {
            complete(result, deviceIsSecure())
        } else {
            awaitingFocus = true
            main.postDelayed(focusTimeout, 5000L)
        }
    }

    fun onWindowFocusChanged(hasFocus: Boolean) {
        if (hasFocus && awaitingFocus) pending?.let { complete(it, deviceIsSecure()) }
    }

    private fun complete(result: MethodChannel.Result, ok: Boolean) {
        if (pending !== result) return
        pending = null
        cancellation = null
        awaitingFocus = false
        main.removeCallbacks(focusTimeout)
        result.success(ok)
    }

    private fun protectScreen(token: String, enabled: Boolean): Boolean {
        val flag = WindowManager.LayoutParams.FLAG_SECURE
        if (enabled) {
            if (activity.isFinishing || activity.isDestroyed) return false
            if (protectedPages.isEmpty()) {
                initialSecure = (activity.window.attributes.flags and flag) != 0
                activity.window.addFlags(flag)
            }
            protectedPages.add(token)
        } else if (protectedPages.remove(token) && protectedPages.isEmpty() && !initialSecure) {
            activity.window.clearFlags(flag)
        }
        return true
    }

    fun close() {
        channel.setMethodCallHandler(null)
        val signal = cancellation
        pending?.let { complete(it, false) }
        signal?.cancel()
        if (protectedPages.isNotEmpty() && !initialSecure) {
            activity.window.clearFlags(WindowManager.LayoutParams.FLAG_SECURE)
        }
        protectedPages.clear()
    }

    companion object {
        private const val REQUEST = 0x4f59

        fun directory(context: Context): String =
            context.noBackupFilesDir.resolve("agent-diaries").absolutePath
    }
}
