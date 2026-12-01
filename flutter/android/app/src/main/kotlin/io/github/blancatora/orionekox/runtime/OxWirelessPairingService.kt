package io.github.blancatora.orionekox.runtime

import android.Manifest
import android.app.Activity
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.RemoteInput
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import io.github.blancatora.orionekox.R
import io.github.muntashirakon.adb.OxLoopbackPairing
import io.github.muntashirakon.adb.android.AdbMdns
import java.net.Socket
import java.security.KeyPairGenerator
import java.security.KeyStore
import java.util.UUID
import java.util.concurrent.Executors
import javax.security.auth.x500.X500Principal

/** One user-started pairing attempt, with code entry while system settings remains open. */
class OxWirelessPairingService : Service() {
    private val handler = Handler(Looper.getMainLooper())
    private val worker = Executors.newSingleThreadExecutor()
    private val manager by lazy { getSystemService(NotificationManager::class.java) }
    private var discovery: AdbMdns? = null
    private var attempt: String? = null
    private var port = 0
    private var socket: Socket? = null
    private var pairing = false
    private val expire = Runnable { finish("expired", "配对已超时") }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            START -> if (attempt == null) begin()
            SUBMIT -> {
                if (attempt == null) stopSelf(startId)
                else if (intent.getStringExtra(ATTEMPT) == attempt && !pairing &&
                    port > 0 && intent.getIntExtra(PORT, 0) == port) {
                    val code = RemoteInput.getResultsFromIntent(intent)?.getCharSequence(CODE)?.toString()?.trim()
                    if (code != null && code.matches(Regex("[0-9]{6}"))) submit(code)
                    else publish("code", "请输入系统显示的六位数字")
                }
            }
            CANCEL -> {
                if (attempt == null) stopSelf(startId)
                else if (intent.getStringExtra(ATTEMPT) == attempt) finish("idle")
            }
            else -> stopSelf(startId)
        }
        return START_NOT_STICKY
    }

    private fun begin() {
        if (Build.VERSION.SDK_INT < 30 || !notificationsAllowed(this)) {
            stopSelf()
            return
        }
        ensureChannel(this)
        val token = UUID.randomUUID().toString()
        attempt = token
        stage = "searching"
        try {
            val notice = notice("等待无线调试配对码", ongoing = true)
            if (Build.VERSION.SDK_INT >= 34) {
                startForeground(ID, notice, ServiceInfo.FOREGROUND_SERVICE_TYPE_SHORT_SERVICE)
            } else startForeground(ID, notice)
            discovery = AdbMdns(this, AdbMdns.SERVICE_TYPE_TLS_PAIRING) { _, found ->
                handler.post {
                    if (attempt != token || pairing || port == found) return@post
                    port = found.coerceAtLeast(0)
                    if (port > 0) publish("code", "输入系统显示的配对码")
                    else publish("searching", "等待无线调试配对码")
                }
            }.also { it.start() }
            handler.postDelayed(expire, 120_000)
        } catch (_: RuntimeException) {
            finish("failed", "无线调试发现未启动")
        }
    }

    private fun submit(code: String) {
        val token = attempt ?: return
        val selectedPort = port
        val connection = Socket()
        socket = connection
        pairing = true
        publish("pairing", "正在配对")
        val began = SystemClock.elapsedRealtime()
        worker.execute {
            val pin = code.toByteArray(Charsets.US_ASCII)
            val success = try {
                connection.use { OxLoopbackPairing.pair(it, selectedPort, pin, identity()) }
                true
            } catch (_: Exception) {
                false
            } catch (_: LinkageError) {
                false
            } finally {
                pin.fill(0)
            }
            handler.post {
                if (attempt != token || socket !== connection) return@post
                socket = null
                pairing = false
                if (success) {
                    val saved = prefs(this).edit().putBoolean("paired", true).remove("pairedPort").commit()
                    if (saved) finish("paired", "已配对")
                    else finish("failed", "配对回执未保存")
                } else if (SystemClock.elapsedRealtime() - began >= 7000) {
                    publish("code", "配对未完成，请重新打开系统配对码")
                } else {
                    publish("code", "配对未通过，请核对配对码")
                }
            }
        }
    }

    private fun publish(status: String, text: String) {
        stage = status
        runCatching { manager.notify(ID, notice(text, ongoing = true)) }
    }

    private fun notice(text: String, ongoing: Boolean): Notification {
        val builder = Notification.Builder(this, CHANNEL)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle("无线调试配对")
            .setContentText(text)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setOngoing(ongoing)
            .setOnlyAlertOnce(true)
        val token = attempt
        if (ongoing && token != null) {
            if (port > 0 && !pairing) {
                val input = RemoteInput.Builder(CODE).setLabel("六位配对码").build()
                val reply = action(SUBMIT, token).putExtra(PORT, port)
                val flags = PendingIntent.FLAG_ONE_SHOT or
                    (if (Build.VERSION.SDK_INT >= 31) PendingIntent.FLAG_MUTABLE else 0)
                val pending = PendingIntent.getService(this, port, reply, flags)
                builder.addAction(Notification.Action.Builder(null, "输入配对码", pending)
                    .addRemoteInput(input)
                    .setSemanticAction(Notification.Action.SEMANTIC_ACTION_REPLY)
                    .setAllowGeneratedReplies(false)
                    .build())
            }
            builder.addAction(Notification.Action.Builder(null, "取消配对", PendingIntent.getService(
                this, 0, action(CANCEL, token), PendingIntent.FLAG_IMMUTABLE,
            )).build())
        } else {
            val opening = packageManager.getLaunchIntentForPackage(packageName)
                ?.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            if (opening != null) builder.setContentIntent(PendingIntent.getActivity(
                this, ID, opening, PendingIntent.FLAG_IMMUTABLE,
            ))
            builder.setAutoCancel(true).setTimeoutAfter(120_000)
        }
        return builder.build()
    }

    private fun action(action: String, token: String) = Intent(this, OxWirelessPairingService::class.java)
        .setAction(action).putExtra(ATTEMPT, token).setIdentifier(token)

    private fun finish(status: String, text: String? = null) {
        if (attempt == null) {
            stopSelf()
            return
        }
        releaseAttempt()
        stage = status
        stopForeground(STOP_FOREGROUND_REMOVE)
        if (text != null) runCatching { manager.notify(ID, notice(text, ongoing = false)) }
        stopSelf()
    }

    private fun releaseAttempt() {
        attempt = null
        port = 0
        pairing = false
        handler.removeCallbacks(expire)
        runCatching { discovery?.stop() }
        discovery = null
        runCatching { socket?.close() }
        socket = null
    }

    override fun onTimeout(startId: Int) { finish("expired", "配对已超时") }
    override fun onTimeout(startId: Int, fgsType: Int) { finish("expired", "配对已超时") }

    override fun onDestroy() {
        if (attempt != null) stage = "idle"
        releaseAttempt()
        worker.shutdownNow()
        super.onDestroy()
    }

    companion object {
        private const val CHANNEL = "ox_wireless_pairing"
        private const val ID = 0x4F5841
        private const val ALIAS = "orionekox_adb_pairing_key"
        private const val START = "io.github.blancatora.orionekox.pairing.START"
        private const val SUBMIT = "io.github.blancatora.orionekox.pairing.SUBMIT"
        private const val CANCEL = "io.github.blancatora.orionekox.pairing.CANCEL"
        private const val ATTEMPT = "attempt"
        private const val PORT = "port"
        private const val CODE = "pairing_code"
        private var stage = "idle"

        private fun prefs(context: Context) = context.getSharedPreferences(CHANNEL, Context.MODE_PRIVATE)

        private fun keystore() = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }

        private fun identity(): KeyStore.PrivateKeyEntry {
            val keys = keystore()
            val current = keys.getEntry(ALIAS, null) as? KeyStore.PrivateKeyEntry
            if (current != null) return current
            val spec = KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_SIGN or KeyProperties.PURPOSE_VERIFY)
                .setKeySize(2048)
                .setDigests(KeyProperties.DIGEST_NONE, KeyProperties.DIGEST_SHA256, KeyProperties.DIGEST_SHA384, KeyProperties.DIGEST_SHA512)
                .setSignaturePaddings(KeyProperties.SIGNATURE_PADDING_RSA_PKCS1, KeyProperties.SIGNATURE_PADDING_RSA_PSS)
                // Conscrypt supplies the TLS signature padding before delegating the RSA operation.
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setCertificateSubject(X500Principal("CN=OrionekoX"))
                .build()
            KeyPairGenerator.getInstance(KeyProperties.KEY_ALGORITHM_RSA, "AndroidKeyStore").apply {
                initialize(spec)
                generateKeyPair()
            }
            return keys.getEntry(ALIAS, null) as KeyStore.PrivateKeyEntry
        }

        private fun ensureChannel(context: Context) {
            val manager = context.getSystemService(NotificationManager::class.java)
            if (manager.getNotificationChannel(CHANNEL) == null) {
                manager.createNotificationChannel(NotificationChannel(CHANNEL, "无线调试配对", NotificationManager.IMPORTANCE_LOW))
            }
        }

        private fun notificationsAllowed(context: Context): Boolean =
            (Build.VERSION.SDK_INT < 33 || context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) &&
                context.getSystemService(NotificationManager::class.java).run {
                    areNotificationsEnabled() && getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE
                }

        fun start(activity: Activity): String {
            if (Build.VERSION.SDK_INT < 30) return "unsupported"
            if (!notificationsAllowed(activity)) return "permission"
            val started = runCatching {
                activity.startForegroundService(Intent(activity, OxWirelessPairingService::class.java).setAction(START))
            }.isSuccess
            if (!started) return "failed"
            OxAndroidSettings.wirelessDebugging(activity)
            return "started"
        }

        fun notificationSettings(activity: Activity): Boolean = runCatching {
            ensureChannel(activity)
            activity.startActivity(Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, activity.packageName)
                .putExtra(Settings.EXTRA_CHANNEL_ID, CHANNEL))
        }.isSuccess

        fun status(context: Context): Map<String, Any> {
            if (Build.VERSION.SDK_INT < 30) return mapOf("state" to "unsupported")
            if (stage == "searching" || stage == "code" || stage == "pairing") return mapOf("state" to stage)
            val receipt = prefs(context)
            val paired = receipt.getBoolean("paired", receipt.getInt("pairedPort", 0) in 1..65535)
            if (paired && runCatching { keystore().containsAlias(ALIAS) }.getOrDefault(false)) {
                return mapOf("state" to "paired")
            }
            return mapOf("state" to if (stage == "paired") "idle" else stage)
        }

        fun clear(context: Context): Boolean {
            if (stage == "searching" || stage == "code" || stage == "pairing") return false
            return runCatching {
                keystore().deleteEntry(ALIAS)
                val removed = prefs(context).edit().remove("paired").remove("pairedPort").commit()
                if (removed) {
                    stage = "idle"
                    context.getSystemService(NotificationManager::class.java).cancel(ID)
                }
                removed
            }.getOrDefault(false)
        }
    }
}
