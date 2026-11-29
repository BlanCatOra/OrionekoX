package io.github.blancatora.orionekox.runtime

import android.os.Handler
import android.os.Looper
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.nio.charset.StandardCharsets
import java.security.KeyStore
import java.security.SecureRandom
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Android Keystore 凭据加解密运行时桥接。
 *
 * 与原生 `OxVault` 使用相同的 Keystore 别名（`orioneko_ox_vault`）和密文格式
 * （`ox1:` + Base64(12 字节 IV || AES-256-GCM 密文与 128 位认证标签)）。
 * 主密钥由 AndroidKeyStore 生成并持有，不导出密钥材料。
 * 所有加解密请求在单线程执行器内串行运行，完成后切回主线程回传通道结果。
 */
class OxVaultRuntime {

    companion object {
        const val CHANNEL = "orionekox/vault"
        private const val ANDROID_KEYSTORE = "AndroidKeyStore"
        private const val KS_ALIAS = "orioneko_ox_vault"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
        private const val PREFIX = "ox1:"
        private const val GCM_IV_BYTES = 12
        private const val GCM_TAG_BITS = 128
        private const val MIN_WRAPPED_BYTES = GCM_IV_BYTES + (GCM_TAG_BITS / 8)
    }

    private val vaultLock = Any()
    private val secureRandom = SecureRandom()
    private val released = AtomicBoolean(false)
    private val mainHandler = Handler(Looper.getMainLooper())
    private val executor = Executors.newSingleThreadExecutor { runnable ->
        Thread(runnable, "ox-vault").apply { isDaemon = true }
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        if (released.get()) {
            result.success(
                mapOf(
                    "ok" to false,
                    "code" to "VAULT_RELEASED",
                    "error" to "凭据加密运行时已释放",
                ),
            )
            return
        }
        when (call.method) {
            "isAvailable" -> submit(result) { checkAvailable() }
            "wrap" -> {
                val plaintext = call.argument<String>("plaintext") ?: ""
                submit(result) { wrapSingle(plaintext) }
            }
            "unwrap" -> {
                val value = call.argument<String>("value") ?: ""
                submit(result) { unwrapSingle(value) }
            }
            "wrapBatch" -> {
                val rawEntries = call.argument<Map<*, *>>("entries")
                val entries = LinkedHashMap<String, String>()
                rawEntries?.forEach { (k, v) ->
                    if (k != null && v is String) {
                        entries[k.toString()] = v
                    }
                }
                submit(result) { wrapBatch(entries) }
            }
            "unwrapBatch" -> {
                val rawEntries = call.argument<Map<*, *>>("entries")
                val entries = LinkedHashMap<String, String>()
                rawEntries?.forEach { (k, v) ->
                    if (k != null && v is String) {
                        entries[k.toString()] = v
                    }
                }
                submit(result) { unwrapBatch(entries) }
            }
            else -> result.notImplemented()
        }
    }

    fun release() {
        if (!released.compareAndSet(false, true)) return
        executor.shutdown()
    }

    /** 验证旧版密文，缺少密钥或解封失败的槽位返回 null。 */
    internal fun unwrapLegacyCredentials(values: Map<String, String>, result: MethodChannel.Result) {
        submit(result, reportFailure = { _, _ ->
            result.error("LEGACY_VAULT_UNAVAILABLE", "旧版凭据读取服务不可用。", null)
        }) {
            val key = if (values.values.any(::isWrapped)) {
                try {
                    existingSecretKey(openKeyStore())
                } catch (_: Exception) {
                    null
                }
            } else null
            values.mapValues { (_, value) ->
                if (key == null || !isWrapped(value)) null else {
                    try {
                        unwrapRaw(value, key)
                    } catch (_: Exception) {
                        null
                    }
                }
            }
        }
    }

    private fun submit(
        result: MethodChannel.Result,
        reportFailure: (String, Throwable) -> Unit = { code, cause ->
            val message = if (code == "VAULT_EXCEPTION") {
                "${cause.javaClass.simpleName}: ${cause.message ?: "unknown"}"
            } else {
                cause.message ?: cause.javaClass.simpleName
            }
            result.success(mapOf("ok" to false, "code" to code, "error" to message))
        },
        task: () -> Map<String, Any?>,
    ) {
        try {
            executor.execute {
                val outcome = runCatching { synchronized(vaultLock) { task() } }
                mainHandler.post {
                    outcome.fold(result::success) { reportFailure("VAULT_EXCEPTION", it) }
                }
            }
        } catch (t: Throwable) {
            reportFailure("VAULT_REJECTED", t)
        }
    }

    private fun checkAvailable(): Map<String, Any> {
        return try {
            getOrCreateSecretKey()
            mapOf("ok" to true)
        } catch (t: Throwable) {
            mapOf(
                "ok" to false,
                "code" to "KEYSTORE_UNAVAILABLE",
                "error" to "${t.javaClass.simpleName}: ${t.message ?: "Keystore unavailable"}",
            )
        }
    }

    private fun isWrapped(value: String?): Boolean =
        value != null && value.startsWith(PREFIX)

    private fun wrapRaw(plaintext: String, key: SecretKey): String {
        if (plaintext.isEmpty()) return ""
        if (isWrapped(plaintext)) {
            // 对已封装密文先校验结构与可解密性，避免重复封装或透传损坏密文。
            unwrapRaw(plaintext, key)
            return plaintext
        }
        val iv = ByteArray(GCM_IV_BYTES)
        secureRandom.nextBytes(iv)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, key, GCMParameterSpec(GCM_TAG_BITS, iv))
        val ciphertext = cipher.doFinal(plaintext.toByteArray(StandardCharsets.UTF_8))
        val combined = ByteArray(iv.size + ciphertext.size)
        System.arraycopy(iv, 0, combined, 0, iv.size)
        System.arraycopy(ciphertext, 0, combined, iv.size, ciphertext.size)
        return PREFIX + Base64.encodeToString(combined, Base64.NO_WRAP)
    }

    private fun unwrapRaw(wrapped: String, key: SecretKey): String {
        val encoded = wrapped.substring(PREFIX.length)
        if (encoded.isBlank()) {
            throw IllegalArgumentException("Empty ciphertext payload")
        }
        val all = Base64.decode(encoded, Base64.NO_WRAP)
        if (all.size < MIN_WRAPPED_BYTES) {
            throw IllegalArgumentException("Truncated ciphertext payload (${all.size} bytes)")
        }
        val iv = ByteArray(GCM_IV_BYTES)
        System.arraycopy(all, 0, iv, 0, GCM_IV_BYTES)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(GCM_TAG_BITS, iv))
        val plainBytes = cipher.doFinal(all, GCM_IV_BYTES, all.size - GCM_IV_BYTES)
        return String(plainBytes, StandardCharsets.UTF_8)
    }

    private fun wrapSingle(plaintext: String): Map<String, Any> {
        if (plaintext.isEmpty()) {
            return mapOf("ok" to true, "wrapped" to "")
        }
        return try {
            val key = getOrCreateSecretKey()
            val wrapped = wrapRaw(plaintext, key)
            mapOf("ok" to true, "wrapped" to wrapped)
        } catch (t: Throwable) {
            mapOf(
                "ok" to false,
                "code" to "WRAP_FAILED",
                "error" to "${t.javaClass.simpleName}: ${t.message ?: "encrypt failed"}",
            )
        }
    }

    private fun unwrapSingle(value: String): Map<String, Any> {
        if (value.isEmpty()) {
            return mapOf("ok" to true, "status" to "empty", "value" to "")
        }
        if (!isWrapped(value)) {
            return mapOf("ok" to true, "status" to "plaintext", "value" to value)
        }
        return try {
            val key = getOrCreateSecretKey()
            val plain = unwrapRaw(value, key)
            mapOf("ok" to true, "status" to "ok", "value" to plain)
        } catch (t: Throwable) {
            mapOf(
                "ok" to false,
                "status" to "corrupted",
                "code" to "UNWRAP_FAILED",
                "error" to "${t.javaClass.simpleName}: ${t.message ?: "decrypt failed"}",
            )
        }
    }

    private fun wrapBatch(entries: Map<String, String>): Map<String, Any> {
        if (entries.isEmpty()) {
            return mapOf("ok" to true, "entries" to emptyMap<String, String>())
        }
        return try {
            val key = getOrCreateSecretKey()
            val out = LinkedHashMap<String, String>(entries.size)
            for ((slot, plaintext) in entries) {
                out[slot] = if (plaintext.isEmpty()) "" else wrapRaw(plaintext, key)
            }
            mapOf("ok" to true, "entries" to out)
        } catch (t: Throwable) {
            mapOf(
                "ok" to false,
                "code" to "WRAP_FAILED",
                "error" to "${t.javaClass.simpleName}: ${t.message ?: "batch encrypt failed"}",
            )
        }
    }

    private fun unwrapBatch(entries: Map<String, String>): Map<String, Any> {
        if (entries.isEmpty()) {
            return mapOf("ok" to true, "entries" to emptyMap<String, Any>())
        }
        val key: SecretKey = try {
            getOrCreateSecretKey()
        } catch (t: Throwable) {
            return mapOf(
                "ok" to false,
                "code" to "KEYSTORE_UNAVAILABLE",
                "error" to "${t.javaClass.simpleName}: ${t.message ?: "Keystore unavailable"}",
            )
        }
        val out = LinkedHashMap<String, Map<String, Any>>(entries.size)
        for ((slot, raw) in entries) {
            if (raw.isEmpty()) {
                out[slot] = mapOf("status" to "empty", "value" to "")
            } else if (!isWrapped(raw)) {
                out[slot] = mapOf("status" to "plaintext", "value" to raw)
            } else {
                try {
                    val plain = unwrapRaw(raw, key)
                    out[slot] = mapOf("status" to "ok", "value" to plain)
                } catch (t: Throwable) {
                    out[slot] = mapOf(
                        "status" to "corrupted",
                        "error" to "${t.javaClass.simpleName}: ${t.message ?: "decrypt failed"}",
                    )
                }
            }
        }
        return mapOf("ok" to true, "entries" to out)
    }

    private fun openKeyStore(): KeyStore = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }

    private fun existingSecretKey(keyStore: KeyStore): SecretKey? =
        (keyStore.getEntry(KS_ALIAS, null) as? KeyStore.SecretKeyEntry)?.secretKey

    private fun getOrCreateSecretKey(): SecretKey {
        existingSecretKey(openKeyStore())?.let { return it }
        val generator = KeyGenerator.getInstance(
            KeyProperties.KEY_ALGORITHM_AES,
            ANDROID_KEYSTORE,
        )
        val spec = KeyGenParameterSpec.Builder(
            KS_ALIAS,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setRandomizedEncryptionRequired(false)
            .build()
        generator.init(spec)
        return generator.generateKey()
    }
}
