package io.github.blancatora.orionekox.runtime

import android.content.Context
import android.util.AtomicFile
import org.json.JSONArray
import org.json.JSONObject
import java.io.File
import java.io.FileNotFoundException

/** 待确认的系统分享仅保存在本设备。源应用的 URI 和临时授权不进入队列。 */
internal object OxIncomingShares {
    const val CHANNEL = "orionekox/incoming_share"
    const val OPEN = "io.github.blancatora.orionekox.OPEN_SHARED_DRAFT"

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

    @Synchronized
    fun add(context: Context, share: JSONObject): Boolean {
        val state = read(context)
        val items = state.optJSONArray("queue") ?: JSONArray()
        for (i in 0 until items.length()) {
            val other = items.getJSONObject(i)
            if (other.getString("id") == share.getString("id") ||
                listOf("text", "name", "mime", "sha256", "error").all { other.optString(it) == share.optString(it) }) {
                discardFile(context, share)
                return true
            }
        }
        if (state.optString("finished") == share.getString("id")) {
            discardFile(context, share)
            return true
        }
        if (items.length() >= 8) return false
        write(context, state, items.put(share))
        return true
    }

    @Synchronized
    fun next(context: Context): Map<String, Any>? {
        val item = read(context).optJSONArray("queue")?.optJSONObject(0) ?: return null
        return item.keys().asSequence().associateWith { item.get(it) }
    }

    @Synchronized
    fun finish(context: Context, id: String?, keepFile: Boolean): Boolean {
        val state = read(context)
        val items = state.optJSONArray("queue") ?: return true
        val item = items.optJSONObject(0) ?: return true
        if (item.optString("id") != id) return false
        items.remove(0)
        write(context, state.put("finished", id), items)
        if (!keepFile) discardFile(context, item)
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
                discardFile(context, item)
                return
            }
        }
    }

    fun discardFile(context: Context, item: JSONObject) {
        if (item.has("path")) OxPickedAttachment.discard(context, File(item.getString("path")))
    }
}
