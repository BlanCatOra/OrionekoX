package io.github.blancatora.orionekox.runtime

import android.app.Activity
import android.content.ClipData
import android.content.Intent
import android.graphics.BitmapFactory
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.CancellationSignal
import android.provider.MediaStore
import android.widget.Toast
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.view.TextureRegistry
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.UUID
import java.util.concurrent.Executor
import java.util.zip.ZipFile
import org.hjson.JsonValue
import org.json.JSONArray
import org.json.JSONObject

/**
 * 文件选择器通道。
 *
 * 对应 Dart 侧 `OxFilePickerService` 的 `orionekox/file_picker`。
 *
 * 用 SAF（Storage Access Framework）而不是直接读路径：
 * Android 10 起分区存储，外部路径基本读不到；SAF 返回 content:// URI，
 * 用户授权什么就能读什么，不需要存储权限。
 *
 * 选中后把内容复制到应用私有目录再返回真实路径——Dart 侧要的是
 * `File(path)` 能读的路径，content:// URI 它读不了。
 *
 * 失败一律用 `result.error` 带明确 code，由 Dart 侧映射成
 * permissionDenied / error，不静默返回空列表假装用户取消。
 */
class OxFilePickerRuntime(
    private val activity: Activity,
    textures: TextureRegistry,
    private val recoveryWorker: Executor = Executor { Thread(it, "ox-recover-attachment").start() },
    private val onRecovered: () -> Unit = {},
) {

    /** 进行中的请求；同一时间只允许一个选择器。 */
    private var pending: MethodChannel.Result? = null
    private var chatSelection: String? = null
    private var resultReceived = false

    // 系统重建时只恢复用途和去重编号。目标会话在收件面板中重新确认。
    internal fun saveSelection(out: Bundle) {
        out.putString(CHAT_SELECTION, chatSelection)
    }

    internal fun restoreSelection(state: Bundle?) {
        chatSelection = state?.getString(CHAT_SELECTION)
    }

    private fun beginSelection(result: MethodChannel.Result, chatAttachment: Boolean = false) {
        pending = result
        chatSelection = if (chatAttachment) UUID.randomUUID().toString() else null
        resultReceived = false
    }

    private enum class TemporaryPhoto { AVATAR, WALLPAPER }
    private var pendingPhoto: TemporaryPhoto? = null
    private var pendingCapture: Pair<File, Uri>? = null
    private val cameraDirectory = File(activity.cacheDir, "camera-attachments")
    private var pendingOperitRoles = false
    private var pendingFileMime = false
    private var pendingDocument: String? = null
    private var textDocumentContents: String? = null
    private var backupContents: String? = null
    private var binaryDocumentContents: ByteArray? = null
    private var returnBackupName = false
    private var originalSnapshot: ((File, File) -> File)? = null
    private val workspaceAudio = OxWorkspaceAudioRuntime(activity.applicationContext, textures)

    /** 请求码，避开 MainActivity 已用的。 */
    private val requestCode = 0x0F11

    init {
        if (File(activity.cacheDir, AVATAR_CACHE).isDirectory) {
            Thread({ prepareAvatarDirectory() }, "ox-avatar-cleanup").start()
        }
        cameraDirectory.listFiles()?.filter { it.lastModified() < System.currentTimeMillis() - 86_400_000L }
            ?.forEach { it.delete() }
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "pickFiles" -> pickFiles(call, result)
            "pickImages", "pickWallpaper" -> pickImages(call, result)
            "capturePhoto" -> capturePhoto(result)
            "releaseAttachmentCopies" -> {
                val paths = call.argument<List<*>>("paths").orEmpty().filterIsInstance<String>()
                for (path in paths) OxPickedAttachment.discard(activity, File(path))
                result.success(null)
            }
            "releaseAvatarSource" -> {
                val path = call.argument<String>("path")
                if (path != null) {
                    val source = File(path)
                    if (source.parentFile == File(activity.cacheDir, AVATAR_CACHE) &&
                        source.name.startsWith("photo-") && source.name.endsWith(".tmp")) {
                        source.delete()
                    }
                }
                result.success(null)
            }
            "openThemeJson", "saveThemeJson", "openTranscript", "saveTranscript",
            "openLegacyLocalBackup" -> pickDocument(call, result)
            "pickJavaMemoryDirectory", "pickJavaMemoryBackup", "pickEmbeddingArchive", "pickGraniteEmbeddingArchive",
            "openOxBackup", "saveOxBackup", "openCharacterCard", "saveCharacterCard" -> pickDocument(call, result)
            "openWorkspaceText", "openWorkspaceFile", "saveWorkspaceText", "saveSharedAttachment", "exportWorkspaceOriginal",
            "exportLegacyGroupAttachment", "pickUbuntuArchive" -> pickDocument(call, result)
            "readWorkspacePdf" -> OxWorkspacePdfText.read(activity, call.arguments, result)
            "readWorkspaceOcr" -> OxWorkspaceOcr.read(activity, call.arguments, result)
            "readWorkspaceFrameOcr" -> OxWorkspaceOcr.readFrame(activity, call.arguments, result)
            "renderWorkspacePdfPage" -> OxWorkspaceOcr.render(activity, call.arguments, result)
            "workspaceAudioInfo", "workspaceAudioPcm", "playWorkspaceAudio",
            "workspaceAudioPlayback", "stopWorkspaceAudio", "workspaceVideoInfo",
            "workspaceVideoSubtitles", "workspaceVideoFrames", "playWorkspaceVideo", "setWorkspaceVideoPaused" -> workspaceAudio.handle(call, result)
            "pickOperitRoleDocuments" -> pickFiles(call, result, operitRoles = true)
            "readOperitToolPackage" -> readOperitToolPackage(call, result)
            "decodeOperitHjson" -> decodeOperitHjson(call, result)
            else -> result.notImplemented()
        }
    }

    internal fun workspaceAudioVisible(visible: Boolean) = workspaceAudio.setVisible(visible)

    internal fun closeWorkspaceAudio() = workspaceAudio.close()

    private fun decodeOperitHjson(call: MethodCall, result: MethodChannel.Result) {
        Thread {
            try {
                val source = call.argument<String>("source") ?: ""
                require(source.length <= 2 * 1024 * 1024)
                val decoded = JsonValue.readHjson(source).asObject().toString()
                activity.runOnUiThread { result.success(decoded) }
            } catch (_: Exception) {
                activity.runOnUiThread { result.error("OPERIT_METADATA_INVALID", "工具包的 JSON 或 HJSON 声明无效", null) }
            } catch (_: StackOverflowError) {
                activity.runOnUiThread { result.error("OPERIT_METADATA_INVALID", "工具包声明层级过深", null) }
            }
        }.start()
    }

    private fun readOperitToolPackage(call: MethodCall, result: MethodChannel.Result) {
        Thread {
            var temporary: File? = null
            try {
                val names = call.argument<List<String>>("entries").orEmpty().toSet()
                val archive = call.argument<ByteArray>("archive")
                val source = if (archive != null) {
                    require(archive.size in 1..16 * 1024 * 1024) { "工具包超过读取上限" }
                    File.createTempFile("operit-", ".zip", activity.cacheDir).also {
                        temporary = it
                        it.writeBytes(archive)
                    }
                } else {
                    val path = call.argument<String>("path") ?: throw IllegalArgumentException("未选择工具包")
                    val picked = File(activity.cacheDir, "picked").canonicalFile
                    File(path).canonicalFile.also { file ->
                        val folder = file.parentFile
                        val inPicker = folder == picked || (folder?.parentFile == picked && folder.name.startsWith("selection-"))
                        require(inPicker && file.isFile && file.length() <= 16L * 1024 * 1024) {
                            "无法读取所选工具包"
                        }
                    }
                }
                require(names.size in 1..32) { "工具包子包数量超过上限" }
                val documents = linkedMapOf<String, ByteArray>()
                var remaining = 2 * 1024 * 1024
                ZipFile(source).use { zip ->
                    require(zip.size() <= 2048) { "工具包文件数量超过上限" }
                    val entries = zip.entries().asSequence().filter { it.name in names }
                    for (entry in entries) {
                        require(!entry.isDirectory && entry.name !in documents && entry.size in 0..remaining.toLong()) {
                            "工具包包含重复或过大的清单文件"
                        }
                        val bytes = ByteArrayOutputStream()
                        zip.getInputStream(entry).use { input ->
                            val buffer = ByteArray(8192)
                            while (true) {
                                val count = input.read(buffer)
                                if (count < 0) break
                                remaining -= count
                                require(remaining >= 0) { "工具包清单超过读取上限" }
                                bytes.write(buffer, 0, count)
                            }
                        }
                        documents[entry.name] = bytes.toByteArray()
                    }
                }
                activity.runOnUiThread { result.success(documents) }
            } catch (error: Exception) {
                val message = if (error is IllegalArgumentException) error.message else "无法读取 ToolPkg 压缩包"
                activity.runOnUiThread { result.error("OPERIT_TOOL_PACKAGE_READ_FAILED", message, null) }
            } finally {
                temporary?.delete()
            }
        }.start()
    }

    private fun capturePhoto(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("ALREADY_PICKING", "已有选择器在进行中", null)
            return
        }
        var target: File? = null
        var uri: Uri? = null
        try {
            cameraDirectory.mkdirs()
            val file = File.createTempFile("capture-", ".jpg", cameraDirectory).also { target = it }
            val output = FileProvider.getUriForFile(activity, "${activity.packageName}.camera", file)
            uri = output
            beginSelection(result)
            pendingCapture = file to output
            activity.startActivityForResult(Intent(MediaStore.ACTION_IMAGE_CAPTURE).apply {
                putExtra(MediaStore.EXTRA_OUTPUT, output)
                clipData = ClipData.newRawUri("Photo", output)
                addFlags(CAMERA_GRANT)
            }, requestCode)
        } catch (_: Exception) {
            pendingCapture = null
            pending = null
            uri?.let { activity.revokeUriPermission(it, CAMERA_GRANT) }
            target?.delete()
            result.error("CAMERA_UNAVAILABLE", "无法打开系统相机。", null)
        }
    }

    private fun completeCapture(capture: Pair<File, Uri>, resultCode: Int, result: MethodChannel.Result) {
        val (file, uri) = capture
        activity.revokeUriPermission(uri, CAMERA_GRANT)
        if (resultCode != Activity.RESULT_OK) {
            file.delete()
            result.success(emptyList<String>())
            return
        }
        Thread({
            try {
                if (file.length() > MAX_SHARED_ATTACHMENT_BYTES) throw OxPickedAttachment.TooLarge()
                val info = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                BitmapFactory.decodeFile(file.path, info)
                val extension = when (info.outMimeType) {
                    "image/jpeg" -> "jpg"
                    "image/png" -> "png"
                    "image/webp" -> "webp"
                    "image/heif", "image/heic" -> "heic"
                    "image/avif" -> "avif"
                    else -> throw IllegalStateException("系统相机未返回可读取的图片。")
                }
                val attachment = OxPickedAttachment.selection(activity, "拍摄照片.$extension") { destination ->
                    file.inputStream().use { OxPickedAttachment.write(it, destination, null) }
                }
                activity.runOnUiThread { result.success(listOf(attachment.absolutePath)) }
            } catch (error: OxPickedAttachment.TooLarge) {
                activity.runOnUiThread { result.error("FILE_TOO_LARGE", error.message, null) }
            } catch (_: Exception) {
                activity.runOnUiThread { result.error("CAMERA_RESULT", "无法读取拍摄的照片。", null) }
            } finally {
                file.delete()
            }
        }, "ox-camera-attachment").start()
    }

    private fun pickImages(call: MethodCall, result: MethodChannel.Result) {
        if (pending != null) {
            result.error("ALREADY_PICKING", "已有选择器在进行中", null)
            return
        }
        val allowMultiple = call.method != "pickWallpaper" && call.argument<Boolean>("allowMultiple") == true
        pendingPhoto = when {
            call.method == "pickWallpaper" -> TemporaryPhoto.WALLPAPER
            call.argument<Boolean>("avatar") == true -> TemporaryPhoto.AVATAR
            else -> null
        }
        beginSelection(result, pendingPhoto == null && call.argument<Boolean>("chatAttachment") == true)
        // Android 13+ 优先唤起原生系统相册 Photo Picker，旧版回退至系统图库 ACTION_PICK
        val intent = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            Intent(MediaStore.ACTION_PICK_IMAGES).apply {
                type = "image/*"
                if (allowMultiple) {
                    putExtra(
                        MediaStore.EXTRA_PICK_IMAGES_MAX,
                        MediaStore.getPickImagesMaxLimit(),
                    )
                }
            }
        } else {
            Intent(Intent.ACTION_PICK, MediaStore.Images.Media.EXTERNAL_CONTENT_URI).apply {
                type = "image/*"
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, allowMultiple)
            }
        }
        try {
            activity.startActivityForResult(intent, requestCode)
        } catch (_: Throwable) {
            // 极少数定制系统缺失图库组件时，优雅降级至图片过滤 SAF
            val fallback = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "image/*"
                putExtra(Intent.EXTRA_ALLOW_MULTIPLE, allowMultiple)
            }
            try {
                activity.startActivityForResult(fallback, requestCode)
            } catch (t: Throwable) {
                pending = null
                pendingPhoto = null
                chatSelection = null
                result.error(
                    "PICKER_UNAVAILABLE",
                    t.message ?: t.javaClass.simpleName,
                    null,
                )
            }
        }
    }

    private fun pickDocument(call: MethodCall, result: MethodChannel.Result) {
        val method = call.method
        if (pending != null) {
            result.error("ALREADY_PICKING", "已有文件选择器在进行中", null)
            return
        }
        val intent = when (method) {
            "openWorkspaceText", "openWorkspaceFile" -> Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = if (method == "openWorkspaceFile" && call.argument<Boolean>("imageOnly") == true) {
                    "image/*"
                } else {
                    "*/*"
                }
            }
            "pickJavaMemoryDirectory" -> Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
            "openCharacterCard" -> Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/json", "image/png", "text/plain", "application/octet-stream"))
            }
            "saveWorkspaceText" -> {
                val name = call.argument<String>("name")
                val bytes = call.argument<ByteArray>("bytes")
                if (!OxWorkspaceTextDocument.validName(name) || bytes == null || bytes.size > OxWorkspaceTextDocument.MAX_BYTES) {
                    result.error("WORKSPACE_DOCUMENT", "文件名无效或文本超过 16 MiB", null)
                    return
                }
                binaryDocumentContents = bytes
                Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = OxWorkspaceTextDocument.mimeType(requireNotNull(name))
                    putExtra(Intent.EXTRA_TITLE, name)
                }
            }
            "exportWorkspaceOriginal" -> {
                val source = OxWorkspaceOriginalExport.parse(call.arguments)
                if (source == null) {
                    result.error("WORKSPACE_ORIGINAL", "原件记录无效，请重新打开该文件。", null)
                    return
                }
                originalSnapshot = source::snapshot
                attachmentDocument(source.name)
            }
            "exportLegacyGroupAttachment" -> {
                val source = OxLegacyGroupAttachmentExport.parse(call.arguments)
                if (source == null) {
                    result.error("LEGACY_GROUP_ATTACHMENT_DOCUMENT", "旧版群聊附件记录无效。", null)
                    return
                }
                originalSnapshot = { files, cache -> source.snapshot(files, cache) }
                attachmentDocument(source.name, source.mime)
            }
            "saveSharedAttachment" -> {
                val name = call.argument<String>("name")
                val bytes = call.argument<ByteArray>("bytes")
                if (name == null || !OxWorkspaceTextDocument.validName(name) ||
                    name.trim() in setOf(".", "..") || name.length > 4096 ||
                    name.toByteArray(Charsets.UTF_8).size > 4096 ||
                    bytes == null || bytes.size !in 1..MAX_SHARED_ATTACHMENT_BYTES) {
                    result.error("SHARED_ATTACHMENT_DOCUMENT", "附件名称或大小无效。每份附件最多 16 MiB。", null)
                    return
                }
                val mime = call.argument<String>("mime")
                binaryDocumentContents = bytes
                attachmentDocument(name, mime)
            }
            "saveCharacterCard" -> {
                val bytes = call.argument<ByteArray>("bytes")
                if (bytes == null || bytes.size !in 1..(8 * 1024 * 1024)) {
                    result.error("CHARACTER_CARD_DOCUMENT", "角色卡数据为空或超过 8 MB", null)
                    return
                }
                val png = call.argument<Boolean>("png") == true
                binaryDocumentContents = bytes
                Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = if (png) "image/png" else "application/json"
                    putExtra(Intent.EXTRA_TITLE, call.argument<String>("suggestedName"))
                }
            }
            "openLegacyLocalBackup" -> Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/zip", "application/x-zip-compressed", "application/octet-stream"))
            }
            "openThemeJson", "openTranscript" -> Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
                val types = if (method == "openTranscript") {
                    arrayOf(
                        "application/json", "application/jsonl", "application/x-ndjson", "text/plain", "text/markdown", "application/zip",
                        "application/x-zip-compressed", "application/vnd.sqlite3",
                        "application/x-sqlite3", "application/octet-stream"
                    )
                } else {
                    arrayOf(
                        "application/json", "text/plain", "application/zip",
                        "application/x-zip-compressed", "application/octet-stream"
                    )
                }
                putExtra(Intent.EXTRA_MIME_TYPES, types)
            }
            "saveTranscript" -> {
                val contents = call.argument<String>("contents")
                if (contents == null) {
                    result.error("TRANSCRIPT_DOCUMENT", "缺少对话内容", null)
                    return
                }
                textDocumentContents = contents
                Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = if (call.argument<Boolean>("json") == true) "application/json" else "text/markdown"
                    putExtra(Intent.EXTRA_TITLE, call.argument<String>("suggestedName"))
                }
            }
            "saveThemeJson" -> {
                val text = call.argument<String>("contents")
                if (text == null || text.length > MAX_THEME_BYTES) {
                    result.error("THEME_DOCUMENT", "主题文件大小无效", null)
                    return
                }
                textDocumentContents = text
                Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "application/json"
                    putExtra(Intent.EXTRA_TITLE, "orionekox-theme.json")
                }
            }
            "saveOxBackup" -> {
                val contents = call.argument<String>("contents")
                if (contents == null) {
                    result.error("BACKUP_DOCUMENT", "快照内容为空", null)
                    return
                }
                backupContents = contents
                returnBackupName = call.argument<Boolean>("returnDisplayName") == true
                Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
                    addCategory(Intent.CATEGORY_OPENABLE)
                    type = "application/octet-stream"
                    putExtra(Intent.EXTRA_TITLE, "orionekox.oxbak")
                }
            }
            "openOxBackup", "pickUbuntuArchive" -> Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "*/*"
            }
            else -> Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE)
                type = "application/zip"
                putExtra(Intent.EXTRA_MIME_TYPES, arrayOf("application/zip", "application/x-zip-compressed"))
            }
        }
        beginSelection(result)
        pendingDocument = method
        try {
            activity.startActivityForResult(intent, requestCode)
        } catch (_: Exception) {
            pending = null
            pendingDocument = null
            textDocumentContents = null
            backupContents = null
            binaryDocumentContents = null
            originalSnapshot = null
            result.error("PICKER_UNAVAILABLE", "无法打开系统文件选择器", null)
        }
    }

    private fun attachmentDocument(name: String, mime: String? = null): Intent =
        Intent(Intent.ACTION_CREATE_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = mime?.takeIf { it.length <= 120 && ATTACHMENT_DOCUMENT_MIME.matches(it) }
                ?: "application/octet-stream"
            putExtra(Intent.EXTRA_TITLE, name)
        }

    private fun pickFiles(
        call: MethodCall,
        result: MethodChannel.Result,
        operitRoles: Boolean = false,
    ) {
        if (pending != null) {
            // 已有选择器在前台：不叠开第二个，如实报忙。
            result.error("ALREADY_PICKING", "已有文件选择器在进行中", null)
            return
        }
        val allowMultiple = !operitRoles && (call.argument<Boolean>("allowMultiple") ?: true)
        beginSelection(result, !operitRoles && call.argument<Boolean>("chatAttachment") == true)
        pendingOperitRoles = operitRoles
        pendingFileMime = !operitRoles && call.argument<Boolean>("includeMime") == true
        val intent = Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
            addCategory(Intent.CATEGORY_OPENABLE)
            type = "*/*"
            putExtra(Intent.EXTRA_ALLOW_MULTIPLE, allowMultiple)
        }
        try {
            activity.startActivityForResult(intent, requestCode)
        } catch (t: Throwable) {
            pending = null
            pendingOperitRoles = false
            pendingFileMime = false
            chatSelection = null
            result.error(
                "PICKER_UNAVAILABLE",
                t.message ?: t.javaClass.simpleName,
                null,
            )
        }
    }

    /**
     * 由 MainActivity 的 onActivityResult 转发。
     *
     * @return true 表示这次结果属于本通道。
     */
    fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?): Boolean {
        if (requestCode != this.requestCode) return false
        if (resultReceived) return true
        resultReceived = true
        val delivery = chatSelection
        chatSelection = null
        val result = pending
        if (result == null) {
            if (resultCode == Activity.RESULT_OK) recoverSelection(delivery, data)
            return true
        }
        pendingCapture?.let { capture ->
            pendingCapture = null
            pending = null
            completeCapture(capture, resultCode, result)
            return true
        }
        val document = pendingDocument
        val snapshotOriginal = originalSnapshot
        originalSnapshot = null
        val includeBackupName = returnBackupName
        returnBackupName = false
        val contents = backupContents
        val textDocument = textDocumentContents
        textDocumentContents = null
        val documentBytes = binaryDocumentContents
        binaryDocumentContents = null
        backupContents = null
        pendingDocument = null
        val photo = pendingPhoto
        pendingPhoto = null
        val operitRoles = pendingOperitRoles
        val includeMime = pendingFileMime
        pending = null
        pendingOperitRoles = false
        pendingFileMime = false

        if (resultCode == Activity.RESULT_OK && data?.data == null) {
            val code = when (document) {
                "saveSharedAttachment" -> "SHARED_ATTACHMENT_DOCUMENT"
                "exportWorkspaceOriginal" -> "WORKSPACE_ORIGINAL"
                "exportLegacyGroupAttachment" -> "LEGACY_GROUP_ATTACHMENT_DOCUMENT"
                else -> null
            }
            if (code != null) {
                result.error(code, "系统未返回保存位置，请重新选择。", null)
                return true
            }
        }
        if (resultCode != Activity.RESULT_OK || data == null) {
            result.success(if (document != null || photo == TemporaryPhoto.WALLPAPER) null else emptyList<String>())
            return true
        }

        if (document != null) {
            val uri = data.data
            if (uri == null) {
                result.success(null)
                return true
            }
            Thread {
                val embeddingLimit = when (document) {
                    "pickEmbeddingArchive" -> 26L * 1024 * 1024
                    "pickGraniteEmbeddingArchive" -> GRANITE_ARCHIVE_BYTES
                    else -> null
                }
                try {
                    val value: Any = when (document) {
                        "exportWorkspaceOriginal", "exportLegacyGroupAttachment" -> {
                            val snapshot = requireNotNull(snapshotOriginal)(activity.filesDir, activity.cacheDir)
                            try {
                                val output = activity.contentResolver.openOutputStream(uri, "wt")
                                    ?: throw IllegalStateException("无法打开保存位置")
                                output.use { stream ->
                                    snapshot.inputStream().use { it.copyTo(stream, 64 * 1024) }
                                }
                                true
                            } finally {
                                snapshot.delete()
                            }
                        }
                        "pickUbuntuArchive" -> {
                            val release = OxUbuntuRelease.current()
                            release.verifyDocument(activity, uri)
                            val name = displayName(uri)?.let { File(it).name }?.take(200)
                            mapOf("uri" to uri.toString(), "name" to name.orEmpty().ifBlank { release.filename },
                                "release" to release.label)
                        }
                        "openTranscript" -> OxJavaMemoryFiles.copyBackup(activity, uri, 64L * 1024 * 1024)
                        "openLegacyLocalBackup" -> OxJavaMemoryFiles.copyBackup(activity, uri, 512L * 1024 * 1024)
                        "openThemeJson" -> OxJavaMemoryFiles.copyBackup(activity, uri, MAX_THEME_BYTES.toLong())
                        "saveThemeJson", "saveTranscript" -> {
                            val output = activity.contentResolver.openOutputStream(uri, "wt")
                                ?: throw IllegalStateException("无法打开保存位置")
                            output.bufferedWriter(Charsets.UTF_8).use { it.write(requireNotNull(textDocument)) }
                            true
                        }
                        "pickJavaMemoryDirectory" -> OxJavaMemoryFiles.readDirectory(activity, uri)
                        "openWorkspaceText" -> OxWorkspaceTextDocument.read(activity.contentResolver, uri, displayName(uri))
                        "openWorkspaceFile" -> OxWorkspaceFileDocument.read(activity, uri, displayName(uri))
                        "openCharacterCard" -> OxJavaMemoryFiles.copyBackup(activity, uri, 8L * 1024 * 1024)
                        "saveWorkspaceText", "saveCharacterCard", "saveSharedAttachment" -> {
                            val output = activity.contentResolver.openOutputStream(uri, "wt")
                                ?: throw IllegalStateException("无法打开保存位置")
                            output.use { it.write(requireNotNull(documentBytes)) }
                            true
                        }
                        "saveOxBackup" -> {
                            val output = activity.contentResolver.openOutputStream(uri, "wt")
                                ?: throw IllegalStateException("无法打开保存位置")
                            output.bufferedWriter(Charsets.UTF_8).use { it.write(requireNotNull(contents)) }
                            if (includeBackupName) displayName(uri).orEmpty() else true
                        }
                        else -> OxJavaMemoryFiles.copyBackup(activity, uri, embeddingLimit)
                    }
                    activity.runOnUiThread { result.success(value) }
                } catch (error: Exception) {
                    val embedding = embeddingLimit != null
                    val archive = document == "openOxBackup" || document == "saveOxBackup" ||
                        document == "openLegacyLocalBackup"
                    activity.runOnUiThread {
                        if (document == "openThemeJson" || document == "saveThemeJson") {
                            result.error("THEME_DOCUMENT", "主题文件无法读写或超过大小上限", null)
                            return@runOnUiThread
                        }
                        result.error(
                            when {
                                document == "openCharacterCard" || document == "saveCharacterCard" -> "CHARACTER_CARD_DOCUMENT"
                                document == "openTranscript" || document == "saveTranscript" -> "TRANSCRIPT_DOCUMENT"
                                document == "openWorkspaceText" || document == "openWorkspaceFile" ||
                                    document == "saveWorkspaceText" -> "WORKSPACE_DOCUMENT"
                                document == "saveSharedAttachment" -> "SHARED_ATTACHMENT_DOCUMENT"
                                document == "exportWorkspaceOriginal" -> "WORKSPACE_ORIGINAL"
                                document == "exportLegacyGroupAttachment" -> "LEGACY_GROUP_ATTACHMENT_DOCUMENT"
                                archive -> "BACKUP_DOCUMENT"
                                document == "pickUbuntuArchive" -> "UBUNTU_ARCHIVE_READ"
                                embedding -> "EMBEDDING_ARCHIVE_READ"
                                else -> "JAVA_MEMORY_READ"
                            },
                            when {
                                document == "openWorkspaceText" || document == "openWorkspaceFile" ->
                                    if (error is IllegalArgumentException) error.message else "无法读取所选文件"
                                document == "saveWorkspaceText" -> "无法保存文件，请检查目标位置"
                                document == "saveSharedAttachment" -> "无法保存附件副本，请检查保存位置。"
                                document == "exportWorkspaceOriginal" -> "无法导出原件，请检查原件和保存位置。"
                                document == "exportLegacyGroupAttachment" -> "无法导出旧版群聊附件，请检查原件和保存位置。"
                                document == "openTranscript" -> "无法读取对话文件，请选择聊天 JSON、JSONL、Markdown 或 ZIP、SQLite 备份"
                                document == "saveTranscript" -> "对话文件未保存，请重新选择位置"
                                archive -> "无法完成备份文件操作"
                                document == "pickUbuntuArchive" -> error.message ?: "无法读取 Ubuntu 归档，请重新选择"
                                document == "openCharacterCard" || document == "saveCharacterCard" ->
                                    error.message ?: "无法完成角色卡文件操作"
                                else -> error.message ?: if (embedding) "无法读取模型 ZIP" else "无法读取旧版记忆"
                            },
                            null,
                        )
                    }
                }
            }.start()
            return true
        }

        val uris = mutableListOf<Uri>()
        val clip = data.clipData
        if (clip != null) {
            for (i in 0 until clip.itemCount) uris.add(clip.getItemAt(i).uri)
        } else {
            data.data?.let { uris.add(it) }
        }
        if (uris.isEmpty()) {
            result.success(if (photo == TemporaryPhoto.WALLPAPER) null else emptyList<String>())
            return true
        }
        if (operitRoles) {
            readOperitRoleDocuments(uris.first(), result)
            return true
        }

        pending = result
        Thread({
            val files = mutableListOf<File>()
            var current: Uri? = null
            try {
                val records = mutableListOf<Map<String, String>>()
                for (uri in if (photo != null) uris.take(1) else uris) {
                    current = uri
                    val file = copyToCache(uri, temporary = photo != null)
                    files.add(file)
                    if (includeMime) {
                        records.add(mapOf("path" to file.absolutePath, "mime" to OxPickedAttachment.mime(activity, uri, file)))
                    }
                }
                val payload = if (photo == TemporaryPhoto.WALLPAPER) {
                    val name = displayName(uris.first())?.let { File(it).name }?.takeIf { it.isNotBlank() }
                    mapOf("path" to files.single().absolutePath, "name" to (name ?: "自定义图片"))
                } else if (includeMime) {
                    records
                } else {
                    files.map { it.absolutePath }
                }
                activity.runOnUiThread {
                    pending = null
                    result.success(payload)
                }
            } catch (error: Exception) {
                files.forEach { discardIncompleteCopy(it) }
                val details = OxPickedAttachment.failureDetails(current?.let(::displayName))
                val (code, message) = when (error) {
                    is SecurityException -> "PERMISSION_DENIED" to "没有读取所选文件的权限。"
                    is OxPickedAttachment.TooLarge -> "FILE_TOO_LARGE" to error.message
                    else -> "COPY_FAILED" to "无法读取所选文件，请重新选择。"
                }
                activity.runOnUiThread {
                    pending = null
                    result.error(code, message, details)
                }
            }
        }, "ox-picked-file").start()
        return true
    }

    private fun recoverSelection(delivery: String?, data: Intent?) {
        val context = activity.applicationContext
        if (delivery == null || data == null) {
            Toast.makeText(context, RESELECT, Toast.LENGTH_LONG).show()
            return
        }
        recoveryWorker.execute {
            val error = stageSelection(delivery, data)
            activity.runOnUiThread {
                if (error == null) onRecovered()
                else Toast.makeText(context, error, Toast.LENGTH_LONG).show()
            }
        }
    }

    private fun stageSelection(delivery: String, data: Intent): String? {
        val context = activity.applicationContext
        val item = JSONObject().put("id", delivery).put("source", "recoveredAttachment").put("batch", true)
        try {
            val clip = data.clipData
            val uris = if (clip == null) listOfNotNull(data.data) else {
                if (clip.itemCount > OxIncomingShares.MAX_FILES) return "一次最多添加 8 个附件，请重新选择。"
                List(clip.itemCount) { requireNotNull(clip.getItemAt(it).uri) }
            }
            require(uris.isNotEmpty() && uris.all { it.scheme == "content" })
            item.put("files", JSONArray(OxIncomingShares.stageFiles(context, uris, data.type.orEmpty(), CancellationSignal())))
            if (OxIncomingShares.add(context, item) != OxIncomingShares.Admission.Full) return null
            OxIncomingShares.discardFiles(context, item)
            return "待处理的分享已满，请先处理后再选择附件。"
        } catch (error: Exception) {
            OxIncomingShares.discardFiles(context, item)
            return if (error is OxPickedAttachment.TooLarge) "单个附件不能超过 16 MB，请重新选择。" else RESELECT
        }
    }

    private fun readOperitRoleDocuments(uri: Uri, result: MethodChannel.Result) {
        Thread({
            try {
                val documents = activity.contentResolver.openInputStream(uri)?.use { input ->
                    OxOperitRoleArchive.read(input, activity.cacheDir, OxOperitRoleDatabase::read)
                } ?: throw IllegalArgumentException("无法打开所选角色卡文件")
                activity.runOnUiThread { result.success(documents) }
            } catch (error: Exception) {
                val message = when (error) {
                    is SecurityException -> "无法读取所选文件，请重新选择角色卡"
                    is IllegalArgumentException -> error.message ?: "所选角色卡格式无效"
                    else -> "无法读取角色卡，请检查 ZIP、SQLite 或 UTF-8 JSON 文件是否完整"
                }
                activity.runOnUiThread { result.error("OPERIT_ROLE_READ_FAILED", message, null) }
            }
        }, "ox-operit-role-import").start()
    }

    /**
     * 把 content:// URI 复制到应用私有目录，返回真实路径。
     *
     * 文件名优先取 SAF 提供的显示名；取不到就用 URI 末段。
     * 每个选择结果拥有独立目录，同名文件保留各自的显示名。
     */
    private fun prepareAvatarDirectory(): File = synchronized(avatarLock) {
        val dir = File(activity.cacheDir, AVATAR_CACHE)
        if (!avatarCachePrepared) {
            dir.listFiles()?.filter { it.name.startsWith("photo-") && it.name.endsWith(".tmp") }
                ?.forEach { it.delete() }
            avatarCachePrepared = true
        }
        dir
    }

    private fun discardIncompleteCopy(file: File) {
        if (file.parentFile == File(activity.cacheDir, AVATAR_CACHE)) file.delete()
        else OxPickedAttachment.discard(activity, file)
    }

    private fun copyToCache(uri: Uri, temporary: Boolean): File {
        if (!temporary) return OxPickedAttachment.copy(activity, uri)
        val target = File.createTempFile("photo-", ".tmp", prepareAvatarDirectory().apply { mkdirs() })
        try {
            OxPickedAttachment.copyInto(activity, uri, target)
            return target
        } catch (error: Exception) {
            target.delete()
            throw error
        }
    }

    private fun displayName(uri: Uri): String? = OxPickedAttachment.displayName(activity, uri)

    companion object {
        private const val CHAT_SELECTION = "orionekox.chatSelection"
        private const val RESELECT = "应用重新打开后无法恢复这次选择，请重新选择文件。"
        private const val CAMERA_GRANT = Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION
        private const val MAX_SHARED_ATTACHMENT_BYTES = 16 * 1024 * 1024
        private const val GRANITE_ARCHIVE_BYTES = 123_549_550L + 2 * 1024 * 1024
        private val ATTACHMENT_DOCUMENT_MIME =
            Regex("^[a-z0-9][a-z0-9!#\$&^_.+-]*/[a-z0-9][a-z0-9!#\$&^_.+-]*$")
        private const val MAX_THEME_BYTES = 16 * 1024 * 1024 + ((16 * 1024 * 1024 + 2) / 3) * 4
        private const val AVATAR_CACHE = "avatar-selections"
        private val avatarLock = Any()
        private var avatarCachePrepared = false
        const val CHANNEL = "orionekox/file_picker"
        const val REQUEST_CODE = 0x0F11
    }
}
