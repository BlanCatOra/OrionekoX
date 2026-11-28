package io.github.blancatora.orionekox.runtime.speech

import android.content.Context
import android.net.Uri
import android.os.OperationCanceledException
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import java.io.File
import java.io.FileOutputStream
import java.io.IOException
import java.io.InputStream
import java.security.MessageDigest
import java.util.concurrent.locks.ReentrantLock
import kotlin.concurrent.withLock

internal class OxLocalSpeechModels(context: Context) {
    private val app = context.applicationContext
    private val store by lazy { Store(File(app.noBackupFilesDir, "ox-local-speech"), MODEL, TOKENS) }

    fun installedFiles(): Pair<File, File>? = store.installedFiles()

    /** 在后台复制系统文件选择器授权目录中的模型和词表。 */
    fun install(uri: Uri) {
        try {
            checkInterrupted()
            val documents = findModelDocuments(uri)
            store.install { name ->
                app.contentResolver.openInputStream(documents.getValue(name))
                    ?: throw ModelException("无法读取 $name。请重新选择模型目录。")
            }
        } catch (error: ModelException) {
            throw error
        } catch (error: OperationCanceledException) {
            throw ModelException("已取消安装本机语音模型。", error)
        } catch (error: SecurityException) {
            throw ModelException("无法访问所选目录。请重新选择模型目录。", error)
        } catch (error: IllegalArgumentException) {
            throw ModelException(FOLDER_REQUIRED, error)
        } catch (error: Exception) {
            checkInterrupted()
            throw ModelException("无法安装本机语音模型。请检查所选文件和设备存储空间后重试。", error)
        }
    }

    fun remove() = store.remove()

    private fun findModelDocuments(tree: Uri): Map<String, Uri> {
        val id = DocumentsContract.getTreeDocumentId(tree)
        val children = DocumentsContract.buildChildDocumentsUriUsingTree(tree, id)
        val columns = arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE)
        val documents = mutableMapOf<String, Uri>()
        app.contentResolver.query(children, columns, null, null, null)?.use { cursor ->
            while (cursor.moveToNext()) {
                checkInterrupted()
                val name = cursor.getString(1) ?: continue
                if (name != MODEL.name && name != TOKENS.name) continue
                if (cursor.getString(2) == Document.MIME_TYPE_DIR) continue
                val documentId = cursor.getString(0) ?: continue
                val document = DocumentsContract.buildDocumentUriUsingTree(tree, documentId)
                if (documents.put(name, document) != null) {
                    throw ModelException("目录中有多个 $name。请选择 SenseVoice INT8 的解压目录。")
                }
            }
        } ?: throw ModelException("无法读取所选目录。请重新选择模型目录。")
        if (documents.size != 2) throw ModelException(FOLDER_REQUIRED)
        return documents
    }

    internal data class Artifact(val name: String, val bytes: Long, val sha256: String)

    internal class Store(private val root: File, private val model: Artifact, private val tokens: Artifact) {
        private val active = File(root, "active")
        private val pending = File(root, "active.new")
        private val slots = listOf(File(root, "a"), File(root, "b"))
        private var recovered = false

        fun installedFiles(): Pair<File, File>? = try {
            if (mutations.tryLock()) {
                try {
                    if (!recovered) recovered = clearUnused(selectedSlot())
                } finally {
                    mutations.unlock()
                }
            }
            synchronized(publication) {
                selectedSlot()?.let { index ->
                    val modelFile = File(slots[index], model.name)
                    val tokensFile = File(slots[index], tokens.name)
                    if (modelFile.isFile && modelFile.length() == model.bytes &&
                        tokensFile.isFile && tokensFile.length() == tokens.bytes
                    ) modelFile to tokensFile else null
                }
            }
        } catch (_: IOException) {
            null
        }

        fun install(openFile: (String) -> InputStream) {
            mutations.withLock {
                checkInterrupted()
                if (!root.isDirectory && !root.mkdirs()) throw ModelException(WRITE_FAILED)
                var selected = selectedSlot()
                val target = if (selected == 0) 1 else 0
                val staging = slots[target]
                try {
                    if (!staging.deleteRecursively() || !staging.mkdir()) throw ModelException(WRITE_FAILED)
                    val buffer = ByteArray(64 * 1024)
                    copyVerified(tokens, staging, buffer, openFile)
                    copyVerified(model, staging, buffer, openFile)
                    FileOutputStream(pending).use { output ->
                        output.write(target)
                        output.fd.sync()
                    }
                    // 同一目录内替换活动记录，使模型和词表同时生效。
                    synchronized(publication) {
                        checkInterrupted()
                        if (!pending.renameTo(active)) throw ModelException(WRITE_FAILED)
                        selected = target
                    }
                } finally {
                    recovered = clearUnused(selected)
                }
            }
        }

        fun remove() {
            mutations.withLock {
                synchronized(publication) {
                    if (active.exists() && !active.delete()) throw ModelException("无法移除本机语音模型。请重试。")
                }
                recovered = clearUnused(null)
                if (!recovered) throw ModelException("本机语音模型的文件未能全部删除。请重试。")
            }
        }

        private fun selectedSlot(): Int? {
            if (!active.isFile) return null
            return active.inputStream().use { input ->
                val index = input.read()
                index.takeIf { it in slots.indices && input.read() == -1 }
            }
        }

        private fun clearUnused(selected: Int?): Boolean {
            var cleared = !pending.exists() || pending.delete()
            for (index in slots.indices) {
                if (index != selected && !slots[index].deleteRecursively()) cleared = false
            }
            return cleared
        }

        private fun copyVerified(
            artifact: Artifact,
            directory: File,
            buffer: ByteArray,
            openFile: (String) -> InputStream,
        ) {
            val mismatch = "${artifact.name} 校验失败。请选择 SenseVoice INT8 的官方解压目录。"
            val digest = MessageDigest.getInstance("SHA-256")
            var size = 0L
            checkInterrupted()
            openFile(artifact.name).use { input ->
                FileOutputStream(File(directory, artifact.name)).use { output ->
                    while (true) {
                        checkInterrupted()
                        val bytes = input.read(buffer)
                        if (bytes < 0) break
                        size += bytes
                        if (size > artifact.bytes) throw ModelException(mismatch)
                        digest.update(buffer, 0, bytes)
                        output.write(buffer, 0, bytes)
                    }
                    if (size != artifact.bytes || digest.digest().joinToString("") { "%02x".format(it) } != artifact.sha256) {
                        throw ModelException(mismatch)
                    }
                    output.fd.sync()
                }
            }
        }

        private companion object {
            val mutations = ReentrantLock()
            val publication = Any()
        }
    }

    private class ModelException(message: String, cause: Throwable? = null) : IOException(message, cause)

    private companion object {
        // sherpa-onnx SenseVoice 2024-07-17 INT8 发布包。
        val MODEL = Artifact("model.int8.onnx", 239_233_841L, "c71f0ce00bec95b07744e116345e33d8cbbe08cef896382cf907bf4b51a2cd51")
        val TOKENS = Artifact("tokens.txt", 315_894L, "f449eb28dc567533d7fa59be34e2abca8784f771850c78a47fb731a31429a1dc")

        const val FOLDER_REQUIRED = "请选择包含 model.int8.onnx 和 tokens.txt 的 SenseVoice INT8 解压目录。"
        const val WRITE_FAILED = "无法保存本机语音模型。请检查设备存储空间后重试。"

        fun checkInterrupted() {
            if (Thread.currentThread().isInterrupted) throw ModelException("已取消安装本机语音模型。")
        }
    }
}
