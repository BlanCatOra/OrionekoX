package io.github.blancatora.orionekox.runtime

import android.app.Activity
import android.content.ContentResolver
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Bundle
import android.os.CancellationSignal
import android.os.Process
import android.view.Gravity
import android.widget.Button
import android.widget.LinearLayout
import android.widget.ProgressBar
import android.widget.Toast
import io.github.blancatora.orionekox.MainActivity
import io.github.blancatora.orionekox.runtime.assistant.OxSystemAssistant
import org.json.JSONArray
import org.json.JSONObject
import java.util.UUID

/** 在分享授予的读取期内暂存附件，再打开 Ox 已有任务。 */
class OxShareReceiverActivity : Activity() {
    private lateinit var delivery: String
    private var reader: Thread? = null
    private val cancel = CancellationSignal()

    override fun onCreate(state: Bundle?) {
        super.onCreate(state)
        val fromSelection = intent.action == Intent.ACTION_PROCESS_TEXT
        val multiple = intent.action == Intent.ACTION_SEND_MULTIPLE
        if ((!fromSelection && !multiple && intent.action != Intent.ACTION_SEND) ||
            intent.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY != 0 && state == null) {
            finish()
            return
        }
        if (fromSelection) {
            setResult(RESULT_CANCELED)
            if (OxSystemAssistant.isLocked(this)) {
                finish()
                return
            }
        }
        delivery = state?.getString("delivery") ?: UUID.randomUUID().toString()
        window.decorView.postDelayed({
            if (!isFinishing && !isDestroyed) {
                setContentView(LinearLayout(this).apply {
                    orientation = LinearLayout.VERTICAL
                    gravity = Gravity.CENTER
                    addView(ProgressBar(context).apply { contentDescription = "正在读取分享" })
                    addView(Button(context).apply {
                        text = "取消"
                        setOnClickListener { finish() }
                    })
                })
            }
        }, 250)
        reader = Thread({
            val item = JSONObject().put("id", delivery)
            if (multiple) item.put("batch", true)
            try {
                if (fromSelection) readSelection(item) else readShare(item, multiple)
            } catch (_: OxPickedAttachment.TooLarge) {
                item.put("error", "分享的文件超过 16 MB 上限。")
            } catch (_: Exception) {
                val message = if (fromSelection) {
                    "无法读取选中的文字，请重新选择。"
                } else {
                    "无法读取分享的文件，请从来源应用重新分享。"
                }
                item.put("error", message)
            }
            if (multiple && item.has("error")) item.remove("text")
            if (Thread.currentThread().isInterrupted || isFinishing || isDestroyed) {
                OxIncomingShares.discardFiles(this, item)
                return@Thread
            }
            if (fromSelection && OxSystemAssistant.isLocked(this)) {
                runOnUiThread { finish() }
                return@Thread
            }
            val admission = try { OxIncomingShares.add(this, item) } catch (_: Exception) { null }
            val saved = admission == OxIncomingShares.Admission.Added || admission == OxIncomingShares.Admission.Duplicate
            if (!saved) OxIncomingShares.discardFiles(this, item)
            runOnUiThread {
                val lockedSelection = fromSelection && OxSystemAssistant.isLocked(this)
                if (isFinishing || isDestroyed || lockedSelection) {
                    if (admission == OxIncomingShares.Admission.Added && (isFinishing || lockedSelection)) {
                        Thread({ runCatching { OxIncomingShares.cancel(applicationContext, delivery) } }, "ox-share-cancel").start()
                    }
                    if (lockedSelection && !isFinishing && !isDestroyed) finish()
                    return@runOnUiThread
                }
                if (!saved) {
                    Toast.makeText(this, "未接收这项分享，请先处理已有分享并检查存储空间。", Toast.LENGTH_LONG).show()
                }
                startActivity(Intent(this, MainActivity::class.java).apply {
                    action = OxIncomingShares.OPEN
                    flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP
                })
                finish()
            }
        }, "ox-share-reader").also { it.start() }
    }

    override fun onSaveInstanceState(outState: Bundle) {
        super.onSaveInstanceState(outState)
        if (::delivery.isInitialized) outState.putString("delivery", delivery)
    }

    override fun onDestroy() {
        cancel.cancel()
        reader?.interrupt()
        super.onDestroy()
    }

    private fun readSelection(item: JSONObject) {
        val text = intent.getCharSequenceExtra(Intent.EXTRA_PROCESS_TEXT)
        when {
            (text?.length ?: 0) > MAX_DRAFT_CHARS -> item.put(
                "error", "选中的文字超过草稿的 ${MAX_DRAFT_CHARS} 字符上限，请缩短选区后重试。",
            )
            text.isNullOrBlank() -> item.put("error", "请选择要加入草稿的文字。")
            else -> item.put("text", text.toString())
        }
    }

    @Suppress("DEPRECATION")
    private fun readShare(item: JSONObject, multiple: Boolean) {
        val clip = intent.clipData
        val first = if (clip != null && clip.itemCount > 0) clip.getItemAt(0) else null
        val text = when (val value = intent.extras?.get(Intent.EXTRA_TEXT)) {
            is CharSequence -> value.toString()
            is List<*> -> if (multiple) value.filterIsInstance<CharSequence>().joinToString("\n") else null
            else -> null
        } ?: first?.text?.toString()
        if ((text?.length ?: 0) > MAX_DRAFT_CHARS) {
            item.put("error", "分享的文字超过草稿的 ${MAX_DRAFT_CHARS} 字符上限，请缩短后重新分享。")
            return
        }
        if (!text.isNullOrBlank()) item.put("text", text)
        val streams = if (multiple) {
            intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM).orEmpty()
        } else {
            listOfNotNull(intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))
        }
        val clipped = clip?.let { data ->
            (0 until data.itemCount).asSequence().mapNotNull { data.getItemAt(it).uri }
        } ?: emptySequence()
        val limit = if (multiple) OxIncomingShares.MAX_FILES else 1
        val uris = (streams.asSequence() + clipped).distinct().take(limit + 1).toList()
        if (uris.size > limit) {
            item.put("error", if (multiple) "每次最多分享 $limit 个文件。" else "请每次分享一个文件。")
            return
        }
        if (uris.isEmpty()) {
            if (!item.has("text")) item.put("error", "这项分享没有可加入草稿的文字或文件。")
            return
        }
        val files = mutableListOf<Uri>()
        for (uri in uris) {
            if (uri.scheme != "http" && uri.scheme != "https") {
                checkFileUri(uri)
                files.add(uri)
                continue
            }
            val link = uri.toString()
            val caption = item.optString("text")
            val body = if (caption.isEmpty()) link else if (link in caption) caption else "$caption\n$link"
            if (body.length > MAX_DRAFT_CHARS) {
                item.remove("text")
                item.put("error", "分享的文字和链接超过 ${MAX_DRAFT_CHARS} 字符，请缩短后重新分享。")
                return
            }
            item.put("text", body)
        }
        if (files.isEmpty()) return
        val staged = OxIncomingShares.stageFiles(this, files, intent.type.orEmpty(), cancel)
        if (multiple) {
            item.put("files", JSONArray(staged))
        } else {
            val file = staged.single()
            for (key in file.keys()) item.put(key, file.get(key))
        }
    }

    private fun checkFileUri(uri: Uri) {
        val mode = Intent.FLAG_GRANT_READ_URI_PERMISSION
        val authority = uri.authority.orEmpty().substringAfterLast('@')
        if (uri.scheme != ContentResolver.SCHEME_CONTENT || authority.isEmpty() ||
            intent.flags and mode == 0 || checkUriPermission(uri, Process.myPid(), Process.myUid(), mode) != PackageManager.PERMISSION_GRANTED ||
            packageManager.resolveContentProvider(authority, 0)?.applicationInfo?.uid == Process.myUid()) {
            throw SecurityException()
        }
    }

    companion object {
        private const val MAX_DRAFT_CHARS = 8_000
    }
}
