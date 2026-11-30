package io.github.blancatora.orionekox.runtime

import android.app.Activity
import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Matrix
import android.graphics.Paint
import android.graphics.Rect
import android.graphics.RectF
import android.graphics.pdf.PdfRenderer
import android.os.Build
import android.os.ParcelFileDescriptor
import android.system.ErrnoException
import android.system.Os
import android.system.OsConstants
import androidx.exifinterface.media.ExifInterface
import com.googlecode.tesseract.android.TessBaseAPI
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayInputStream
import java.io.ByteArrayOutputStream
import java.io.File
import java.io.IOException
import java.io.InputStream
import java.security.MessageDigest
import java.util.concurrent.Executors
import kotlin.math.roundToInt
import kotlin.math.sqrt

internal object OxWorkspaceOcr {
    private const val BATCH_PAGES = 4
    private const val OCR_EDGE = 2400
    private const val OCR_PIXELS = 3_600_000L
    private const val FRAME_EDGE = 960
    private const val FRAME_BYTES = 256 * 1024
    private const val PREVIEW_EDGE = 1200
    private const val PREVIEW_PIXELS = 900_000L
    private const val PREVIEW_BYTES = 1_500_000
    private const val MAX_LINES = 2400
    private const val MAX_TEXT_CHARS = 64 * 1024
    private const val MODEL_ASSETS = "ox-workspace-ocr/tessdata"
    private val digestPattern = Regex("[0-9a-f]{64}")
    private val worker = Executors.newSingleThreadExecutor { task ->
        Thread(task, "ox-workspace-ocr")
    }

    private data class Original(val digest: String, val bytes: Long)
    private data class Model(val file: String, val bytes: Long, val digest: String)
    private data class Size(val width: Int, val height: Int)
    private data class PageSelection(val numbers: List<Int>, val partial: Boolean)
    private class Budget {
        var lines = MAX_LINES
        var chars = MAX_TEXT_CHARS
        var truncated = false
    }

    private enum class Problem(val code: String, val message: String) {
        ARGUMENTS("OCR_INVALID_ARGUMENTS", "无法读取识别请求。"),
        SOURCE("OCR_ORIGINAL_UNAVAILABLE", "无法读取原件，请重新导入。"),
        ENGINE("OCR_ENGINE_UNAVAILABLE", "本机 OCR 模型不可用。"),
        IMAGE("OCR_IMAGE_INVALID", "无法解码图片原件。"),
        FRAME("OCR_FRAME_INVALID", "无法解码视频帧。"),
        PDF("OCR_PDF_INVALID", "无法打开 PDF，请检查文件是否完整。"),
        ENCRYPTED("OCR_PDF_ENCRYPTED", "PDF 已加密或需要密码。"),
        PAGE("OCR_PAGE_OUT_OF_RANGE", "所选页码超出文档范围。"),
        RENDER("OCR_RENDER_FAILED", "无法生成 PDF 页面预览。"),
        RECOGNITION("OCR_RECOGNITION_FAILED", "无法识别原件中的文字。"),
    }

    private class Failed(val problem: Problem) : Exception()

    private val models = listOf(
        Model("chi_sim.traineddata", 2_469_156L, "a5fcb6f0db1e1d6d8522f39db4e848f05984669172e584e8d76b6b3141e1f730"),
        Model("eng.traineddata", 4_113_088L, "7d4322bd2a7749724879683fc3912cb542f19906c83bcc1a52132556427170b2"),
    )

    fun read(activity: Activity, arguments: Any?, result: MethodChannel.Result) =
        submit(activity, result, Problem.RECOGNITION) { context ->
            val values = arguments as? Map<*, *> ?: throw Failed(Problem.ARGUMENTS)
            val original = parseOriginal(values)
            val pdf = values["pdf"] as? Boolean ?: throw Failed(Problem.ARGUMENTS)
            val requested = parseRequestedPages(values["pages"])
            openOriginal(context.filesDir, original).use { descriptor ->
                if (pdf) {
                    withPdf(descriptor) { renderer ->
                        readPages(context, renderer.pageCount, requested) { number ->
                            renderer.openPage(number - 1).use { page -> rasterize(page, OCR_EDGE, OCR_PIXELS) }
                        }
                    }
                } else {
                    readPages(context, 1, requested) { decodeImage(descriptor) }
                }
            }
        }

    fun readFrame(activity: Activity, arguments: Any?, result: MethodChannel.Result) {
        val jpeg = (arguments as? Map<*, *>)?.get("jpeg") as? ByteArray
        if (jpeg == null) {
            replyFailure(activity, result, Problem.ARGUMENTS)
            return
        }
        if (jpeg.size !in 5..FRAME_BYTES ||
            jpeg[0] != 0xff.toByte() || jpeg[1] != 0xd8.toByte() || jpeg[2] != 0xff.toByte() ||
            jpeg[jpeg.lastIndex - 1] != 0xff.toByte() || jpeg.last() != 0xd9.toByte()
        ) {
            replyFailure(activity, result, Problem.FRAME)
            return
        }
        submit(activity, result, Problem.RECOGNITION) { context ->
            val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
            BitmapFactory.decodeByteArray(jpeg, 0, jpeg.size, bounds)
            if (bounds.outMimeType != "image/jpeg" ||
                bounds.outWidth !in 1..FRAME_EDGE || bounds.outHeight !in 1..FRAME_EDGE
            ) throw Failed(Problem.FRAME)
            readPages(context, 1, null, minimumConfidence = 60f) { decodeFrame(jpeg) }
        }
    }

    fun render(activity: Activity, arguments: Any?, result: MethodChannel.Result) =
        submit(activity, result, Problem.RENDER) { context ->
            val values = arguments as? Map<*, *> ?: throw Failed(Problem.ARGUMENTS)
            val original = parseOriginal(values)
            val number = pageNumber(values["page"])
            openOriginal(context.filesDir, original).use { descriptor ->
                withPdf(descriptor) { renderer ->
                    if (number > renderer.pageCount) throw Failed(Problem.PAGE)
                    renderer.openPage(number - 1).use { page ->
                        encodePreview(rasterize(page, PREVIEW_EDGE, PREVIEW_PIXELS))
                    }
                }
            }
        }

    private fun submit(
        activity: Activity,
        result: MethodChannel.Result,
        fallback: Problem,
        action: (Context) -> Any,
    ) {
        val application = activity.applicationContext
        worker.execute {
            val payload = try {
                action(application)
            } catch (error: Failed) {
                replyFailure(activity, result, error.problem)
                return@execute
            } catch (_: LinkageError) {
                replyFailure(activity, result, Problem.ENGINE)
                return@execute
            } catch (_: Exception) {
                replyFailure(activity, result, fallback)
                return@execute
            }
            activity.runOnUiThread { result.success(payload) }
        }
    }

    private fun replyFailure(activity: Activity, result: MethodChannel.Result, problem: Problem) {
        activity.runOnUiThread { result.error(problem.code, problem.message, null) }
    }

    private fun number(value: Any?): Long? = when (value) {
        is Int -> value.toLong()
        is Long -> value
        else -> null
    }

    private fun parseOriginal(values: Map<*, *>): Original {
        val digest = values["digest"] as? String ?: throw Failed(Problem.ARGUMENTS)
        val bytes = number(values["byteCount"]) ?: throw Failed(Problem.ARGUMENTS)
        if (!digestPattern.matches(digest) || bytes !in 1L..OxWorkspaceFileDocument.MAX_BYTES) {
            throw Failed(Problem.ARGUMENTS)
        }
        return Original(digest, bytes)
    }

    private fun pageNumber(value: Any?): Int {
        val page = number(value) ?: throw Failed(Problem.ARGUMENTS)
        if (page !in 1L..Int.MAX_VALUE.toLong()) throw Failed(Problem.ARGUMENTS)
        return page.toInt()
    }

    private fun parseRequestedPages(value: Any?): List<Int>? {
        if (value == null) return null
        if (value !is List<*> || value.size > 2048) throw Failed(Problem.ARGUMENTS)
        return value.map(::pageNumber).distinct().sorted()
    }

    private fun selectPages(pageCount: Int, requested: List<Int>?): PageSelection {
        if (pageCount <= 0) throw Failed(Problem.PDF)
        if (requested?.any { it > pageCount } == true) throw Failed(Problem.PAGE)
        val total = requested?.size ?: pageCount
        val numbers = requested?.take(BATCH_PAGES) ?: (1..minOf(BATCH_PAGES, total)).toList()
        return PageSelection(numbers, numbers.size < total)
    }

    private fun openOriginal(files: File, source: Original): ParcelFileDescriptor {
        try {
            val root = File(files.canonicalFile, "oxworkspace-documents")
            val file = File(root, source.digest)
            if (file.canonicalFile != file) throw Failed(Problem.SOURCE)
            var flags = OsConstants.O_RDONLY or OsConstants.O_NOFOLLOW or OsConstants.O_NONBLOCK
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) flags = flags or OsConstants.O_CLOEXEC
            val descriptor = Os.open(file.path, flags, 0)
            try {
                val stat = Os.fstat(descriptor)
                if (!OsConstants.S_ISREG(stat.st_mode) || stat.st_size != source.bytes ||
                    file.canonicalFile != file
                ) {
                    throw Failed(Problem.SOURCE)
                }
                return ParcelFileDescriptor.dup(descriptor)
            } finally {
                Os.close(descriptor)
            }
        } catch (_: ErrnoException) {
            throw Failed(Problem.SOURCE)
        } catch (_: IOException) {
            throw Failed(Problem.SOURCE)
        } catch (_: SecurityException) {
            throw Failed(Problem.SOURCE)
        }
    }

    private fun <T> withPdf(descriptor: ParcelFileDescriptor, action: (PdfRenderer) -> T): T {
        val renderer = try {
            PdfRenderer(descriptor)
        } catch (_: SecurityException) {
            throw Failed(Problem.ENCRYPTED)
        } catch (_: IOException) {
            throw Failed(Problem.PDF)
        } catch (_: IllegalArgumentException) {
            throw Failed(Problem.PDF)
        }
        return renderer.use(action)
    }

    private fun fitPage(width: Int, height: Int, edge: Int, pixels: Long): Size {
        if (width <= 0 || height <= 0) throw Failed(Problem.PDF)
        val scale = minOf(edge.toDouble() / maxOf(width, height), sqrt(pixels.toDouble() / width / height))
        return Size(maxOf(1, (width * scale).toInt()), maxOf(1, (height * scale).toInt()))
    }

    private fun rasterize(page: PdfRenderer.Page, edge: Int, pixels: Long): Bitmap {
        val target = fitPage(page.width, page.height, edge, pixels)
        val image = Bitmap.createBitmap(target.width, target.height, Bitmap.Config.ARGB_8888)
        try {
            image.eraseColor(Color.WHITE)
            val matrix = Matrix().apply {
                setScale(target.width.toFloat() / page.width, target.height.toFloat() / page.height)
            }
            page.render(image, null, matrix, PdfRenderer.Page.RENDER_MODE_FOR_DISPLAY)
            return image
        } catch (error: Exception) {
            image.recycle()
            throw error
        }
    }

    private fun encodePreview(bitmap: Bitmap): ByteArray {
        var current = bitmap
        try {
            repeat(4) {
                val output = ByteArrayOutputStream()
                if (!current.compress(Bitmap.CompressFormat.PNG, 100, output)) throw Failed(Problem.RENDER)
                if (output.size() <= PREVIEW_BYTES) return output.toByteArray()
                val smaller = Bitmap.createScaledBitmap(
                    current, maxOf(1, current.width * 3 / 4), maxOf(1, current.height * 3 / 4), true,
                )
                if (smaller !== current) current.recycle()
                current = smaller
            }
            throw Failed(Problem.RENDER)
        } finally {
            current.recycle()
        }
    }

    private fun decodeImage(descriptor: ParcelFileDescriptor): Bitmap {
        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeFileDescriptor(descriptor.fileDescriptor, null, bounds)
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) throw Failed(Problem.IMAGE)
        val options = BitmapFactory.Options().apply {
            inPreferredConfig = Bitmap.Config.ARGB_8888
            inSampleSize = imageSample(bounds.outWidth, bounds.outHeight)
        }
        val orientation = readOrientation { ExifInterface(descriptor.fileDescriptor) }
        Os.lseek(descriptor.fileDescriptor, 0L, OsConstants.SEEK_SET)
        val pixels = BitmapFactory.decodeFileDescriptor(descriptor.fileDescriptor, null, options)
            ?: throw Failed(Problem.IMAGE)
        return uprightImage(pixels, orientation)
    }

    private fun decodeFrame(jpeg: ByteArray): Bitmap {
        val orientation = readOrientation { ExifInterface(ByteArrayInputStream(jpeg)) }
        val options = BitmapFactory.Options().apply { inPreferredConfig = Bitmap.Config.ARGB_8888 }
        val pixels = BitmapFactory.decodeByteArray(jpeg, 0, jpeg.size, options)
            ?: throw Failed(Problem.FRAME)
        return uprightImage(pixels, orientation)
    }

    private fun readOrientation(open: () -> ExifInterface): Int = try {
        open().getAttributeInt(ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL)
    } catch (_: IOException) {
        ExifInterface.ORIENTATION_NORMAL
    }

    private fun imageSample(width: Int, height: Int): Int {
        var sample = 1
        while (true) {
            val w = (width.toLong() + sample - 1) / sample
            val h = (height.toLong() + sample - 1) / sample
            if (maxOf(w, h) <= OCR_EDGE && w * h <= OCR_PIXELS) return sample
            sample *= 2
        }
    }

    private fun uprightImage(bitmap: Bitmap, orientation: Int): Bitmap {
        val matrix = Matrix().apply {
            when (orientation) {
                ExifInterface.ORIENTATION_FLIP_HORIZONTAL -> setScale(-1f, 1f)
                ExifInterface.ORIENTATION_ROTATE_180 -> setRotate(180f)
                ExifInterface.ORIENTATION_FLIP_VERTICAL -> setScale(1f, -1f)
                ExifInterface.ORIENTATION_TRANSPOSE -> {
                    setRotate(90f)
                    postScale(-1f, 1f)
                }
                ExifInterface.ORIENTATION_ROTATE_90 -> setRotate(90f)
                ExifInterface.ORIENTATION_TRANSVERSE -> {
                    setRotate(-90f)
                    postScale(-1f, 1f)
                }
                ExifInterface.ORIENTATION_ROTATE_270 -> setRotate(-90f)
            }
        }
        if (matrix.isIdentity && !bitmap.hasAlpha()) return bitmap
        try {
            val bounds = RectF(0f, 0f, bitmap.width.toFloat(), bitmap.height.toFloat())
            matrix.mapRect(bounds)
            matrix.postTranslate(-bounds.left, -bounds.top)
            val image = Bitmap.createBitmap(bounds.width().roundToInt(), bounds.height().roundToInt(), Bitmap.Config.ARGB_8888)
            try {
                Canvas(image).apply {
                    drawColor(Color.WHITE)
                    drawBitmap(bitmap, matrix, Paint(Paint.FILTER_BITMAP_FLAG))
                }
                return image
            } catch (error: Exception) {
                image.recycle()
                throw error
            }
        } finally {
            bitmap.recycle()
        }
    }

    private fun readPages(
        context: Context,
        pageCount: Int,
        requested: List<Int>?,
        minimumConfidence: Float? = null,
        bitmap: (Int) -> Bitmap,
    ): Map<String, Any> {
        val selected = selectPages(pageCount, requested)
        val pages = mutableListOf<Map<String, Any>>()
        val budget = Budget()
        if (selected.numbers.isNotEmpty()) {
            val directory = try {
                prepareModels(context)
            } catch (_: IOException) {
                throw Failed(Problem.ENGINE)
            }
            val engine = TessBaseAPI()
            try {
                if (!engine.init(directory.path, "chi_sim+eng", TessBaseAPI.OEM_LSTM_ONLY)) {
                    throw Failed(Problem.ENGINE)
                }
                engine.pageSegMode = TessBaseAPI.PageSegMode.PSM_AUTO
                for (number in selected.numbers) {
                    if (budget.lines == 0 || budget.chars == 0) {
                        budget.truncated = true
                        break
                    }
                    val image = bitmap(number)
                    try {
                        pages.add(
                            mapOf("page" to number, "width" to image.width, "height" to image.height,
                                "lines" to recognizeLines(engine, image, budget, minimumConfidence)),
                        )
                    } finally {
                        image.recycle()
                    }
                }
            } finally {
                engine.recycle()
            }
        }
        return mapOf("pages" to pages, "pageCount" to pageCount, "partial" to (selected.partial || budget.truncated))
    }

    private fun recognizeLines(
        engine: TessBaseAPI, image: Bitmap, budget: Budget, minimumConfidence: Float?,
    ): List<Map<String, Any>> {
        val lines = mutableListOf<Map<String, Any>>()
        try {
            engine.setImage(image)
            if (engine.getUTF8Text().isNullOrBlank()) return lines
            val iterator = engine.resultIterator ?: return lines
            try {
                iterator.begin()
                val level = TessBaseAPI.PageIteratorLevel.RIL_TEXTLINE
                do {
                    if (minimumConfidence != null && iterator.confidence(level) < minimumConfidence) continue
                    val text = iterator.getUTF8Text(level)?.trim().orEmpty()
                    val box = iterator.getBoundingRect(level)
                    if (text.isEmpty() || box == null) continue
                    val coords = normalize(box, image.width, image.height) ?: continue
                    if (budget.lines == 0 || budget.chars == 0) {
                        budget.truncated = true
                        break
                    }
                    val count = minOf(text.length, budget.chars)
                    val end = if (count < text.length && text[count - 1].isHighSurrogate()) count - 1 else count
                    if (end > 0) {
                        lines.add(mapOf("text" to text.substring(0, end), "left" to coords[0],
                            "top" to coords[1], "right" to coords[2], "bottom" to coords[3]))
                        budget.lines--
                        budget.chars -= end
                    }
                    if (end < text.length) {
                        budget.truncated = true
                        break
                    }
                } while (iterator.next(level))
            } finally {
                iterator.delete()
            }
        } finally {
            engine.clear()
        }
        return lines
    }

    private fun normalize(box: Rect, width: Int, height: Int): List<Double>? {
        val left = box.left.coerceIn(0, width)
        val top = box.top.coerceIn(0, height)
        val right = box.right.coerceIn(0, width)
        val bottom = box.bottom.coerceIn(0, height)
        if (left >= right || top >= bottom) return null
        return listOf(left.toDouble() / width, top.toDouble() / height,
            right.toDouble() / width, bottom.toDouble() / height)
    }

    private fun prepareModels(context: Context): File {
        val base = context.noBackupFilesDir.canonicalFile
        val root = File(base, "oxocr-tessdata-fast-4.1.0")
        val data = File(root, "tessdata")
        if (data != data.canonicalFile || (!data.isDirectory && !data.mkdirs())) {
            throw Failed(Problem.ENGINE)
        }
        for (model in models) {
            val target = File(data, model.file)
            if (target != target.canonicalFile) throw Failed(Problem.ENGINE)
            if (target.isFile && target.length() == model.bytes &&
                target.inputStream().use { modelDigest(it, model.bytes) } == model.digest
            ) continue
            val pending = File.createTempFile("ocr-", ".tmp", data)
            try {
                context.assets.open("$MODEL_ASSETS/${model.file}").use { asset ->
                    pending.outputStream().use { output -> asset.copyTo(output) }
                }
                if (pending.inputStream().use { modelDigest(it, model.bytes) } != model.digest ||
                    !pending.renameTo(target)
                ) throw Failed(Problem.ENGINE)
            } finally {
                pending.delete()
            }
        }
        return root
    }

    private fun modelDigest(input: InputStream, bytes: Long): String? {
        val digest = MessageDigest.getInstance("SHA-256")
        val buffer = ByteArray(64 * 1024)
        var remaining = bytes
        while (true) {
            val count = input.read(buffer)
            if (count < 0) break
            remaining -= count
            if (remaining < 0) return null
            digest.update(buffer, 0, count)
        }
        if (remaining != 0L) return null
        return digest.digest().joinToString("") { (it.toInt() and 0xff).toString(16).padStart(2, '0') }
    }
}
