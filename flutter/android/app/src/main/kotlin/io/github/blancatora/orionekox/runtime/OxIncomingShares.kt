package io.github.blancatora.orionekox.runtime

import android.content.Context
import android.net.Uri
import android.os.CancellationSignal
import android.util.AtomicFile
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileNotFoundException
import java.security.MessageDigest

/** 待确认的系统分享仅保存在本设备。源应用的 URI 和临时授权不进入队列。 */
internal object OxIncomingShares {
    const val CHANNEL = "orionekox/incoming_share"
    const val OPEN = "io.github.blancatora.orionekox.OPEN_SHARED_DRAFT"
    // 与消息的附件数量上限一致。每个文件由 OxPickedAttachment 按读到的字节限量。
    const val MAX_FILES = 8
    private const val MAX_FINISHED_SHARES = 64
    enum class Admission { Added, Duplicate, Full }

    private fun journal(context: Context) = AtomicFile(File(context.noBackupFilesDir, "incoming-chat-shares.json"))

    private fun read(context: Context): JSONObject = try {
        JSONObject(journal(context).openRead().bufferedReader(Charsets.UTF_8).use { it.readText() })
    } catch (_: FileNotFoundException) {
        JSONObject()
    }

    private fun write(context: Context, state: JSONObject, items: JSONArray) {
        val file = journal(context)
        val output = file.startWrite()
        try {
            output.write(state.put("queue", items).toString().toByteArray(Charsets.UTF_8))
            file.finishWrite(output)
        } catch (error: Exception) {
            file.failWrite(output)
            throw error
        }
    }

    private fun findFinished(history: JSONArray, id: String): JSONObject? =
        (history.length() - 1 downTo 0).firstNotNullOfOrNull { index ->
            history.optJSONObject(index)?.takeIf { it.optString("id") == id }
        }

    private fun finishedHistory(state: JSONObject): JSONArray {
        val history = state.optJSONArray("finishedShares") ?: JSONArray()
        val previous = state.optString("finished")
        if (previous.isNotEmpty() && findFinished(history, previous) == null) {
            history.put(JSONObject().put("id", previous))
        }
        return history
    }

    @Synchronized
    fun add(context: Context, share: JSONObject): Admission {
        val id = share.getString("id")
        val state = read(context)
        val items = state.optJSONArray("queue") ?: JSONArray()
        for (i in 0 until items.length()) {
            val other = items.getJSONObject(i)
            if (other.getString("id") == id) {
                val retained = fileEntries(other).map { it.getString("path") }.toSet()
                discardFiles(context, share, retained)
                return Admission.Duplicate
            }
        }
        val finished = findFinished(finishedHistory(state), id)
        if (finished != null) {
            val paths = finished.optJSONArray("keptPaths")
            val kept = if (paths == null) emptySet() else List(paths.length(), paths::getString).toSet()
            discardFiles(context, share, kept)
            return Admission.Duplicate
        }
        if (items.length() >= 8) return Admission.Full
        write(context, state, items.put(share))
        return Admission.Added
    }

    @Synchronized
    fun next(context: Context): Map<String, Any>? {
        val item = read(context).optJSONArray("queue")?.optJSONObject(0) ?: return null
        return channelRecord(item)
    }

    @Synchronized
    fun finish(context: Context, id: String?, keepFile: Boolean): Boolean {
        val state = read(context)
        val items = state.optJSONArray("queue") ?: return true
        val item = items.optJSONObject(0) ?: return true
        val finishedId = item.getString("id")
        if (finishedId != id) return false
        val receipt = JSONObject().put("id", finishedId)
        if (keepFile) {
            receipt.put("keptPaths", JSONArray(fileEntries(item).map { it.getString("path") }))
        }
        val history = finishedHistory(state).put(receipt)
        while (history.length() > MAX_FINISHED_SHARES) history.remove(0)
        items.remove(0)
        write(context, state.put("finished", finishedId).put("finishedShares", history), items)
        if (!keepFile) discardFiles(context, item)
        return true
    }

    /** 读取界面关闭时只撤销这次交付，保留正在查看的其他分享。 */
    @Synchronized
    fun cancel(context: Context, id: String) {
        val state = read(context)
        val items = state.optJSONArray("queue") ?: return
        for (i in 0 until items.length()) {
            val item = items.getJSONObject(i)
            if (item.getString("id") == id) {
                items.remove(i)
                write(context, state, items)
                discardFiles(context, item)
                return
            }
        }
    }

    fun stageFiles(context: Context, uris: List<Uri>, fallbackMime: String, cancel: CancellationSignal): List<JSONObject> {
        require(uris.size in 1..MAX_FILES)
        val copies = mutableListOf<File>()
        try {
            return uris.map { uri ->
                cancel.throwIfCanceled()
                val mime = try { context.contentResolver.getType(uri) } catch (_: Exception) { null }
                val sha = MessageDigest.getInstance("SHA-256")
                val file = OxPickedAttachment.copy(context, uri, sha, cancel)
                copies.add(file)
                cancel.throwIfCanceled()
                JSONObject().put("path", file.path).put("name", file.name).put("bytes", file.length())
                    .put("mime", mime ?: fallbackMime).put("sha256", sha.digest().joinToString("") { "%02x".format(it) })
            }
        } catch (error: Exception) {
            for (file in copies) OxPickedAttachment.discard(context, file)
            throw error
        }
    }

    private fun fileEntries(item: JSONObject): List<JSONObject> {
        if (!item.has("files")) return if (item.has("path")) listOf(item) else emptyList()
        val files = item.getJSONArray("files")
        return List(files.length(), files::getJSONObject)
    }

    fun channelRecord(item: JSONObject): Map<String, Any> {
        fun fields(value: JSONObject) = value.keys().asSequence().associateWith { value.get(it) }
        val record = fields(item)
        return if (item.has("files")) record + ("files" to fileEntries(item).map(::fields)) else record
    }

    fun discardFiles(context: Context, item: JSONObject, retained: Set<String> = emptySet()) {
        for (entry in fileEntries(item)) {
            val path = entry.getString("path")
            if (path !in retained) OxPickedAttachment.discard(context, File(path))
        }
    }
}
