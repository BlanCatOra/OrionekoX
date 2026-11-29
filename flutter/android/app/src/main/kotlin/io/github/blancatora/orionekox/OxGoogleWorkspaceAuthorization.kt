package io.github.blancatora.orionekox

import android.accounts.Account
import android.app.Activity
import android.content.Intent
import com.google.android.gms.auth.api.identity.AuthorizationClient
import com.google.android.gms.auth.api.identity.AuthorizationRequest
import com.google.android.gms.auth.api.identity.AuthorizationResult
import com.google.android.gms.auth.api.identity.Identity
import com.google.android.gms.common.ConnectionResult
import com.google.android.gms.common.GoogleApiAvailability
import com.google.android.gms.common.api.ApiException
import com.google.android.gms.common.api.CommonStatusCodes
import com.google.android.gms.common.api.Scope
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.util.concurrent.atomic.AtomicInteger

internal class OxGoogleWorkspaceAuthorization(
    private val activity: Activity,
    messenger: BinaryMessenger,
) {
    private class PendingAuthorization(
        val id: String,
        val client: AuthorizationClient,
        val result: MethodChannel.Result,
        val interactive: Boolean,
        var resolutionCode: Int? = null,
    )

    private val channel = MethodChannel(messenger, "orionekox/google_workspace_auth")
    private var pending: PendingAuthorization? = null
    private var disposed = false

    init {
        channel.setMethodCallHandler(::handle)
    }

    private fun available(): Boolean = !disposed && !activity.isFinishing && !activity.isDestroyed &&
        GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(activity) == ConnectionResult.SUCCESS

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        val args = call.arguments as? Map<*, *>
        val requestId = args?.get("requestId") as? String
        when (call.method) {
            "available" -> result.success(available())
            "authorize" -> {
                val interactive = args?.get("interactive") as? Boolean
                val accountHint = args?.get("accountHint") as? String ?: ""
                if (requestId == null || !operationId.matches(requestId) || interactive == null ||
                    (accountHint.isNotEmpty() && !validAccount(accountHint)) ||
                    (!interactive && accountHint.isEmpty())) {
                    result.error("failed", "Gmail 授权参数无效。", null)
                } else {
                    authorize(requestId, interactive, accountHint, result)
                }
            }
            "cancel" -> {
                if (requestId != null && pending?.id == requestId) cancelPending()
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun authorize(
        requestId: String,
        interactive: Boolean,
        accountHint: String,
        result: MethodChannel.Result,
    ) {
        if (!available()) {
            result.error("unavailable", "Google Play 服务暂不可用。", null)
            return
        }
        if (pending != null) {
            result.error("busy", "已有 Gmail 授权操作正在进行。", null)
            return
        }
        try {
            val client = Identity.getAuthorizationClient(activity)
            val options = AuthorizationRequest.builder().setRequestedScopes(listOf(Scope(readonlyScope)))
            if (accountHint.isNotEmpty()) options.setAccount(Account(accountHint, "com.google"))
            val request = PendingAuthorization(requestId, client, result, interactive)
            pending = request
            client.authorize(options.build())
                .addOnSuccessListener { authorization -> accept(request, authorization) }
                .addOnFailureListener { failure -> fail(request, codeFor(failure)) }
                .addOnCanceledListener { fail(request, "cancelled") }
        } catch (failure: Exception) {
            val code = codeFor(failure)
            val current = pending
            if (current?.id == requestId) {
                fail(current, code)
            } else {
                result.error(code, "暂时无法完成 Gmail 授权。", null)
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun accept(request: PendingAuthorization, authorization: AuthorizationResult) {
        if (pending !== request || disposed) return
        if (!authorization.hasResolution()) {
            complete(request, authorization)
            return
        }
        if (!request.interactive) {
            fail(request, "reauthorize")
            return
        }
        val sender = authorization.pendingIntent?.intentSender
        if (sender == null || activity.isFinishing || activity.isDestroyed) {
            fail(request, "failed")
            return
        }
        val code = resolutionStart + (nextResolution.getAndIncrement() and resolutionMask)
        request.resolutionCode = code
        try {
            activity.startIntentSenderForResult(sender, code, null, 0, 0, 0)
        } catch (failure: Exception) {
            fail(request, codeFor(failure))
        }
    }

    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode !in resolutionStart..(resolutionStart + resolutionMask)) return false
        val request = pending?.takeIf { it.resolutionCode == requestCode } ?: return true
        if (resultCode != Activity.RESULT_OK || data == null) {
            fail(request, if (resultCode == Activity.RESULT_CANCELED) "cancelled" else "failed")
            return true
        }
        try {
            complete(request, request.client.getAuthorizationResultFromIntent(data))
        } catch (failure: Exception) {
            fail(request, codeFor(failure))
        }
        return true
    }

    private fun complete(request: PendingAuthorization, authorization: AuthorizationResult) {
        if (pending !== request) return
        val accessToken = authorization.accessToken
        val scopes = authorization.grantedScopes.orEmpty()
        if (accessToken.isNullOrBlank() || readonlyScope !in scopes) {
            fail(request, "reauthorize")
            return
        }
        pending = null
        request.result.success(mapOf("accessToken" to accessToken, "scopes" to scopes))
    }

    private fun fail(request: PendingAuthorization, code: String) {
        if (pending !== request) return
        pending = null
        request.result.error(code, "暂时无法完成 Gmail 授权。", null)
    }

    private fun cancelPending() {
        val request = pending ?: return
        fail(request, "cancelled")
        request.resolutionCode?.let { runCatching { activity.finishActivity(it) } }
    }

    fun dispose() {
        if (disposed) return
        disposed = true
        channel.setMethodCallHandler(null)
        cancelPending()
    }

    companion object {
        private const val readonlyScope = "https://www.googleapis.com/auth/gmail.readonly"
        private const val resolutionStart = 0x6D00
        private const val resolutionMask = 0x00FF
        private val nextResolution = AtomicInteger()
        private val operationId = Regex("^[A-Za-z0-9_-]{24}$")
        private val email = Regex("^[^@\\s\\x00-\\x1f\\x7f]+@[^@\\s\\x00-\\x1f\\x7f]+$")

        private fun validAccount(account: String): Boolean = account.length <= 512 && email.matches(account)

        private fun codeFor(failure: Exception): String = when ((failure as? ApiException)?.statusCode) {
            CommonStatusCodes.CANCELED -> "cancelled"
            CommonStatusCodes.SIGN_IN_REQUIRED, CommonStatusCodes.RESOLUTION_REQUIRED -> "reauthorize"
            CommonStatusCodes.DEVELOPER_ERROR -> "configuration"
            else -> "failed"
        }
    }
}
