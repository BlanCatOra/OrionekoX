package io.github.blancatora.orionekox.runtime.display

import android.annotation.TargetApi
import android.app.Activity
import android.app.PendingIntent
import android.app.PictureInPictureParams
import android.app.PictureInPictureUiState
import android.app.RemoteAction
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.Rect
import android.graphics.drawable.Icon
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.util.Rational
import android.widget.ImageView
import io.github.blancatora.orionekox.R
import java.util.UUID

/** 在系统画中画中显示当前副屏。关闭窗口时释放预览，副屏会话由原应用持有。 */
@TargetApi(Build.VERSION_CODES.O)
internal class OxSecondaryDisplayMonitorActivity : Activity() {
    data class Picture(
        val width: Int,
        val height: Int,
        val control: OxSecondaryDisplayControl,
        val jpeg: ByteArray? = null,
        val foregroundEpoch: Long = 0,
    )

    interface Source {
        val sessionId: String
        fun capture(deliver: (Picture?) -> Unit)
        fun takeOver(epoch: Long): Boolean
    }

    private class Launch(
        val token: String,
        val source: Source,
        val picture: Picture,
        private var onOpen: ((Boolean) -> Unit)?,
    ) {
        val opening: Boolean get() = onOpen != null

        fun complete(opened: Boolean) {
            val callback = onOpen
            onOpen = null
            callback?.invoke(opened)
        }
    }

    private val handler = Handler(Looper.getMainLooper())
    private lateinit var preview: ImageView
    private var launch: Launch? = null
    private var picture: Picture? = null
    private var entered = false
    private var started = false
    private var readPending = false
    private var stashed = false
    private val poll = Runnable { capture() }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        preview = ImageView(this).apply {
            setBackgroundColor(Color.BLACK)
            scaleType = ImageView.ScaleType.FIT_CENTER
            contentDescription = getString(R.string.ox_display_title)
        }
        setContentView(preview)
        if (!bindLaunch(intent)) finishAndRemoveTask()
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == SHOW) {
            if (bindLaunch(intent) && started) scheduleCapture()
            return
        }
        val current = launch ?: return
        if (intent.getStringExtra(TICKET) != current.token) return
        when (intent.action) {
            RETURN -> reveal(current)
            TAKE_OVER -> {
                if (current.source.takeOver(intent.getLongExtra(EPOCH, -1))) reveal(current)
            }
        }
    }

    private fun bindLaunch(intent: Intent): Boolean {
        val next = pending?.takeIf { it.token == intent.getStringExtra(TICKET) } ?: return false
        pending = null
        launch?.complete(false)
        launch = next
        entered = false
        show(next.picture)
        return true
    }

    override fun onStart() {
        super.onStart()
        started = true
        scheduleCapture()
    }

    override fun onPostResume() {
        super.onPostResume()
        val current = launch ?: return
        if (entered) {
            // 从系统菜单展开后回到可操作的副屏页面。
            if (!isInPictureInPictureMode) reveal(current)
            return
        }
        preview.post {
            if (isFinishing || launch !== current || entered) return@post
            if (!current.opening) {
                finishAndRemoveTask()
                return@post
            }
            val opened = runCatching {
                enterPictureInPictureMode(params(current, picture ?: current.picture))
            }.getOrDefault(false)
            entered = opened
            current.complete(opened)
            if (!opened) finishAndRemoveTask()
        }
    }

    override fun onStop() {
        started = false
        handler.removeCallbacks(poll)
        preview.setImageDrawable(null)
        picture = null
        super.onStop()
    }

    @TargetApi(Build.VERSION_CODES.S)
    override fun onPictureInPictureUiStateChanged(state: PictureInPictureUiState) {
        super.onPictureInPictureUiStateChanged(state)
        if (stashed == state.isStashed) return
        stashed = state.isStashed
        scheduleCapture(if (stashed) 1500 else 0)
    }

    override fun onDestroy() {
        handler.removeCallbacks(poll)
        launch?.complete(false)
        launch = null
        super.onDestroy()
    }

    private fun reveal(current: Launch) {
        if (isFinishing) return
        startActivity(OxSecondaryDisplayNotice.previewIntent(this, current.source.sessionId))
        finishAndRemoveTask()
    }

    private fun scheduleCapture(delayMs: Long = 0) {
        handler.removeCallbacks(poll)
        if (started && !readPending && !isFinishing) handler.postDelayed(poll, delayMs)
    }

    private fun capture() {
        val current = launch ?: return
        if (!started || isFinishing) return
        readPending = true
        current.source.capture deliver@{ next ->
            readPending = false
            if (isFinishing || !started) return@deliver
            if (launch !== current) {
                scheduleCapture()
            } else if (next == null) {
                finishAndRemoveTask()
            } else {
                show(next)
                scheduleCapture(if (stashed) 1500 else 500)
            }
        }
    }

    private fun show(next: Picture) {
        val previous = picture
        picture = next
        next.jpeg?.takeUnless { it === previous?.jpeg }?.let { data ->
            val bitmap = BitmapFactory.decodeByteArray(
                data, 0, data.size, BitmapFactory.Options().apply {
                    inSampleSize = 2
                },
            )
            if (bitmap != null) preview.setImageBitmap(bitmap)
        }
        val current = launch ?: return
        if (entered && isInPictureInPictureMode &&
            (previous == null || previous.control != next.control ||
                previous.width != next.width || previous.height != next.height)
        ) {
            setPictureInPictureParams(params(current, next))
        }
    }

    private fun params(current: Launch, frame: Picture): PictureInPictureParams {
        val ratio = Rational(frame.width, frame.height)
        val actions = buildList {
            if (frame.control.agentId != null) {
                add(action(current, TAKE_OVER, R.string.ox_display_take_over, android.R.drawable.ic_menu_revert,
                    1, frame.control.ownerEpoch))
            }
            add(action(current, RETURN, R.string.ox_display_open_preview, android.R.drawable.ic_menu_view, 2))
        }
        val builder = PictureInPictureParams.Builder().setAspectRatio(ratio).setActions(actions)
        if (!isInPictureInPictureMode && preview.width > 0 && preview.height > 0) {
            val width = minOf(preview.width, (preview.height * ratio.toDouble()).toInt())
            val height = minOf(preview.height, (preview.width / ratio.toDouble()).toInt())
            val position = IntArray(2).also(preview::getLocationInWindow)
            val left = position[0] + (preview.width - width) / 2
            val top = position[1] + (preview.height - height) / 2
            builder.setSourceRectHint(Rect(left, top, left + width, top + height))
        }
        return builder.build()
    }

    private fun action(current: Launch, action: String, label: Int, icon: Int, request: Int, epoch: Long = -1): RemoteAction {
        val intent = Intent(this, OxSecondaryDisplayMonitorActivity::class.java).setAction(action)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .setData(Uri.parse("orionekox://secondary-monitor/${current.token}/$epoch/$request"))
            .putExtra(TICKET, current.token).putExtra(EPOCH, epoch)
        val pending = PendingIntent.getActivity(this, request, intent, PendingIntent.FLAG_IMMUTABLE)
        return RemoteAction(Icon.createWithResource(this, icon), getString(label), getString(label), pending)
    }

    companion object {
        private const val SHOW = "secondary_monitor.show"
        private const val RETURN = "secondary_monitor.return"
        private const val TAKE_OVER = "secondary_monitor.take_over"
        private const val TICKET = "secondary_monitor.ticket"
        private const val EPOCH = "secondary_monitor.epoch"
        private var pending: Launch? = null

        fun supported(context: Context): Boolean =
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                context.packageManager.hasSystemFeature(PackageManager.FEATURE_PICTURE_IN_PICTURE)

        fun open(context: Context, source: Source, picture: Picture, onOpen: (Boolean) -> Unit) {
            if (!supported(context) || pending != null) return onOpen(false)
            val request = Launch(UUID.randomUUID().toString(), source, picture, onOpen)
            pending = request
            val intent = Intent(context, OxSecondaryDisplayMonitorActivity::class.java).setAction(SHOW)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK).putExtra(TICKET, request.token)
            if (runCatching { context.startActivity(intent) }.isFailure) {
                pending = null
                request.complete(false)
            } else {
                Handler(Looper.getMainLooper()).postDelayed({
                    if (pending === request) pending = null
                    request.complete(false)
                }, 5000)
            }
        }
    }
}
