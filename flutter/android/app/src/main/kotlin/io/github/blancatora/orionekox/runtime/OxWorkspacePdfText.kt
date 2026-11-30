package io.github.blancatora.orionekox.runtime

import android.app.Activity
import android.graphics.pdf.PdfRenderer
import android.graphics.pdf.PdfRendererPreV
import android.os.Build
import android.os.ParcelFileDescriptor
import android.os.ext.SdkExtensions
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import androidx.annotation.RequiresApi
import androidx.annotation.RequiresExtension
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.IOException
import java.util.concurrent.Executors

internal object OxWorkspacePdfText {
    private const val PDF_EXTENSION_VERSION = 13
    private const val MAX_PAGES = 200
    private const val MAX_TEXT_CHARS = 256 * 1024
    private val digestPattern = Regex("[0-9a-f]{64}")
    private val worker = Executors.newSingleThreadExecutor { task ->
        Thread(task, "ox-workspace-pdf")
    }

    private data class Source(val digest: String, val byteCount: Long)
    private data class Text(val pages: List<String>, val partial: Boolean)

    private enum class Problem(val code: String, val description: String) {
        ORIGINAL("PDF_ORIGINAL_UNAVAILABLE", "无法读取 PDF 原件，请重新导入。"),
        UNAVAILABLE("PDF_TEXT_UNAVAILABLE", "当前系统无法提取 PDF 正文。"),
        ENCRYPTED("PDF_ENCRYPTED", "PDF 已加密或需要密码。"),
        INVALID("PDF_INVALID", "无法解析 PDF，请检查文件是否完整。"),
    }

    private class OriginalUnavailable : Exception()
    private class TextUnavailable : Exception()

    fun read(activity: Activity, arguments: Any?, result: MethodChannel.Result) {
        val source = parseSource(arguments)
        if (source == null) {
            result.error(Problem.ORIGINAL.code, Problem.ORIGINAL.description, null)
            return
        }
        val application = activity.applicationContext
        worker.execute {
            val text = try {
                extract(application.filesDir, source)
            } catch (error: Exception) {
                val problem = when (error) {
                    is OriginalUnavailable -> Problem.ORIGINAL
                    is TextUnavailable, is UnsupportedOperationException -> Problem.UNAVAILABLE
                    is SecurityException -> Problem.ENCRYPTED
                    else -> Problem.INVALID
                }
                activity.runOnUiThread { result.error(problem.code, problem.description, null) }
                return@execute
            } catch (_: LinkageError) {
                activity.runOnUiThread {
                    result.error(Problem.UNAVAILABLE.code, Problem.UNAVAILABLE.description, null)
                }
                return@execute
            }
            activity.runOnUiThread {
                result.success(mapOf("pages" to text.pages, "partial" to text.partial))
            }
        }
    }

    private fun parseSource(arguments: Any?): Source? {
        val values = arguments as? Map<*, *> ?: return null
        val digest = values["digest"] as? String ?: return null
        val size = when (val count = values["byteCount"]) {
            is Int -> count.toLong()
            is Long -> count
            else -> return null
        }
        if (!digestPattern.matches(digest) || size !in 1L..OxWorkspaceFileDocument.MAX_BYTES) {
            return null
        }
        return Source(digest, size)
    }

    private fun extract(files: File, source: Source): Text = when {
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.VANILLA_ICE_CREAM ->
            openOriginal(files, source).use { PlatformPdf.read(it) }
        Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
            SdkExtensions.getExtensionVersion(Build.VERSION_CODES.S) >= PDF_EXTENSION_VERSION ->
            openOriginal(files, source).use { ExtensionPdf.read(it) }
        else -> throw TextUnavailable()
    }

    @RequiresApi(Build.VERSION_CODES.S)
    private fun openOriginal(files: File, source: Source): ParcelFileDescriptor {
        try {
            val directory = File(files.canonicalFile, "oxworkspace-documents")
            val original = File(directory, source.digest)
            if (original.canonicalFile != original) throw OriginalUnavailable()
            val flags = OsConstants.O_RDONLY or OsConstants.O_CLOEXEC or
                OsConstants.O_NOFOLLOW or OsConstants.O_NONBLOCK
            val fd = Os.open(original.path, flags, 0)
            try {
                val stat = Os.fstat(fd)
                if (!OsConstants.S_ISREG(stat.st_mode) || stat.st_size != source.byteCount ||
                    original.canonicalFile != original
                ) {
                    throw OriginalUnavailable()
                }
                return ParcelFileDescriptor.dup(fd)
            } finally {
                Os.close(fd)
            }
        } catch (_: ErrnoException) {
            throw OriginalUnavailable()
        } catch (_: IOException) {
            throw OriginalUnavailable()
        } catch (_: SecurityException) {
            throw OriginalUnavailable()
        }
    }

    @RequiresApi(Build.VERSION_CODES.VANILLA_ICE_CREAM)
    private object PlatformPdf {
        fun read(original: ParcelFileDescriptor): Text = PdfRenderer(original).use { renderer ->
            readPages(renderer.pageCount) { index ->
                renderer.openPage(index).use { page -> page.textContents.map { it.text } }
            }
        }
    }

    @RequiresExtension(extension = Build.VERSION_CODES.S, version = PDF_EXTENSION_VERSION)
    private object ExtensionPdf {
        fun read(original: ParcelFileDescriptor): Text = PdfRendererPreV(original).use { renderer ->
            readPages(renderer.pageCount) { index ->
                renderer.openPage(index).use { page -> page.textContents.map { it.text } }
            }
        }
    }

    private fun readPages(pageCount: Int, blocks: (Int) -> List<String>): Text {
        val selected = minOf(pageCount, MAX_PAGES)
        val pages = ArrayList<String>(selected)
        var remaining = MAX_TEXT_CHARS
        for (index in 0 until selected) {
            val page = StringBuilder()
            for (block in blocks(index)) {
                if (block.isEmpty()) continue
                val separator = if (page.isEmpty()) 0 else 1
                val available = remaining - separator
                if (block.length > available) {
                    var count = available.coerceAtLeast(0)
                    if (count > 0 && block[count - 1].isHighSurrogate()) count--
                    if (count > 0) {
                        if (separator > 0) page.append('\n')
                        page.append(block, 0, count)
                    }
                    pages.add(page.toString())
                    return Text(pages, partial = true)
                }
                if (separator > 0) page.append('\n')
                page.append(block)
                remaining -= separator + block.length
            }
            pages.add(page.toString())
        }
        return Text(pages, partial = selected < pageCount)
    }
}
