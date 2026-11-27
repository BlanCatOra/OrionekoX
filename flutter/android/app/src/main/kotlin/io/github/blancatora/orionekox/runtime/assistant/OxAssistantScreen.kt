package io.github.blancatora.orionekox.runtime.assistant

import android.content.Context
import android.graphics.Bitmap
import io.github.blancatora.orionekox.runtime.OxPickedAttachment
import org.json.JSONObject
import java.security.DigestOutputStream
import java.security.MessageDigest
import kotlin.math.roundToInt

internal object OxAssistantScreen {
    const val REQUEST_ID = "ox_assistant_screen_request_id"

    fun stage(context: Context, id: String, screenshot: Bitmap): JSONObject {
        require(screenshot.width > 0 && screenshot.height > 0)
        val factor = minOf(1.0, 1920.0 / maxOf(screenshot.width, screenshot.height))
        val image = if (factor == 1.0) {
            screenshot
        } else {
            Bitmap.createScaledBitmap(
                screenshot,
                (screenshot.width * factor).roundToInt().coerceAtLeast(1),
                (screenshot.height * factor).roundToInt().coerceAtLeast(1),
                true,
            )
        }
        val digest = MessageDigest.getInstance("SHA-256")
        val file = try {
            OxPickedAttachment.selection(context, "screen.png") { target ->
                target.outputStream().use { output ->
                    val encoded = DigestOutputStream(output, digest)
                    check(image.compress(Bitmap.CompressFormat.PNG, 100, encoded))
                }
                if (target.length() !in 1L..16L * 1024 * 1024) throw OxPickedAttachment.TooLarge()
            }
        } finally {
            if (image !== screenshot) image.recycle()
        }
        return JSONObject().put("id", id).put("source", "assistantScreen")
            .put("path", file.path).put("name", file.name).put("bytes", file.length())
            .put("mime", "image/png").put("sha256", digest.digest().joinToString("") { "%02x".format(it) })
    }
}
