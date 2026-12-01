package io.github.blancatora.orionekox.runtime.music

import android.app.Activity
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Intent
import android.graphics.Bitmap
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.service.notification.NotificationListenerService
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.common.StandardMethodCodec
import java.io.ByteArrayOutputStream
import kotlin.math.roundToInt
import kotlin.math.roundToLong

/** Android 12 的通知类型过滤设为空，组件用于获取 MediaSession 授权。 */
class OxMusicAccessService : NotificationListenerService()

internal class OxMusicPlaybackChannel(activity: Activity, messenger: BinaryMessenger) {
    private val context = activity.applicationContext
    private val component = ComponentName(context, OxMusicAccessService::class.java)
    private val main = Handler(Looper.getMainLooper())
    private val channel = MethodChannel(
        messenger, "orionekox/music_playback", StandardMethodCodec.INSTANCE,
        messenger.makeBackgroundTaskQueue(),
    )
    @Volatile private var closed = false

    init {
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "snapshot" -> {
                    val offset = call.argument<Int>("queueOffset")
                    val artworkKey = call.argument<String>("artworkKey")
                    result.success(snapshot(offset?.takeIf { it >= 0 }, artworkKey))
                }
                "openSettings" -> {
                    if (!main.post { result.success(openSettings(activity)) }) result.success(false)
                }
                else -> result.notImplemented()
            }
        }
    }

    fun close() {
        closed = true
        channel.setMethodCallHandler(null)
    }

    private fun access(): String {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return "unsupported"
        if (closed) return "unavailable"
        val manager = context.getSystemService(NotificationManager::class.java) ?: return "unavailable"
        return if (manager.isNotificationListenerAccessGranted(component)) "ready" else "permission_required"
    }

    private fun snapshot(offset: Int?, artworkKey: String?): Map<String, Any> = try {
        val status = access()
        if (status != "ready") {
            mapOf("status" to status)
        } else {
            val data = readPlayback(offset, artworkKey)
            val afterRead = access()
            if (afterRead == "ready") data else mapOf("status" to afterRead)
        }
    } catch (_: RuntimeException) {
        mapOf("status" to "unavailable")
    }

    private fun readPlayback(offset: Int?, artworkKey: String?): Map<String, Any> {
        val manager = context.getSystemService(MediaSessionManager::class.java)
            ?: return mapOf("status" to "unavailable")
        val candidates = manager.getActiveSessions(component).mapNotNull { controller ->
            if (controller.packageName != NETEASE) return@mapNotNull null
            val state = controller.playbackState ?: return@mapNotNull null
            val playback = when (state.state) {
                PlaybackState.STATE_PLAYING -> "playing"
                PlaybackState.STATE_PAUSED -> "paused"
                PlaybackState.STATE_BUFFERING, PlaybackState.STATE_CONNECTING -> "buffering"
                PlaybackState.STATE_FAST_FORWARDING, PlaybackState.STATE_REWINDING,
                PlaybackState.STATE_SKIPPING_TO_PREVIOUS, PlaybackState.STATE_SKIPPING_TO_NEXT,
                PlaybackState.STATE_SKIPPING_TO_QUEUE_ITEM -> "seeking"
                else -> return@mapNotNull null
            }
            val metadata = controller.metadata ?: return@mapNotNull null
            val title = metadata.text(MediaMetadata.METADATA_KEY_TITLE)
                ?: metadata.text(MediaMetadata.METADATA_KEY_DISPLAY_TITLE) ?: return@mapNotNull null
            Track(controller, state, playback, metadata, title)
        }
        val track = candidates.firstOrNull { it.playback == "playing" }
            ?: candidates.firstOrNull() ?: return mapOf("status" to "no_track")
        val metadata = track.metadata
        val artist = metadata.text(MediaMetadata.METADATA_KEY_ARTIST)
            ?: metadata.text(MediaMetadata.METADATA_KEY_ALBUM_ARTIST)
        val album = metadata.text(MediaMetadata.METADATA_KEY_ALBUM)
        val mediaId = metadata.text(MediaMetadata.METADATA_KEY_MEDIA_ID)
        val activeItem = track.state.activeQueueItemId.takeUnless { it == -1L }
        val duration = metadata.getLong(MediaMetadata.METADATA_KEY_DURATION).takeIf { it > 0 }
        val trackKey = listOf(mediaId, track.title, artist, album, duration, activeItem)
            .joinToString(separator = "\u0000") { it?.toString().orEmpty() }
        val position = playbackPosition(track.state, duration, SystemClock.elapsedRealtime())
        return buildMap {
            put("status", "ready")
            put("track_key", trackKey)
            put("title", track.title)
            put("playback", track.playback)
            artist?.let { put("artist", it) }
            album?.let { put("album", it) }
            mediaId?.takeIf(SONG_ID::matches)?.let { put("song_id", it) }
            position?.let { put("position_ms", it) }
            duration?.let { put("duration_ms", it) }
            if (artworkKey != null && artworkKey != trackKey) {
                artwork(metadata)?.let { put("artwork", it) }
            }
            if (offset != null) {
                val queue = track.controller.queue
                if (queue != null) {
                    val start = offset.coerceAtMost(queue.size)
                    val end = start + minOf(queue.size - start, PAGE_SIZE)
                    track.controller.queueTitle?.bounded()?.let { put("queue_name", it) }
                    put("queue_total", queue.size)
                    put("queue", queue.subList(start, end).mapNotNull { item ->
                        val title = item.description.title?.bounded() ?: return@mapNotNull null
                        buildMap<String, Any> {
                            put("title", title)
                            item.description.subtitle?.bounded()?.let { put("artist", it) }
                            if (item.queueId == activeItem) put("current", true)
                        }
                    })
                    if (end < queue.size) put("next_offset", end)
                }
            }
        }
    }

    private fun artwork(metadata: MediaMetadata): ByteArray? {
        val bitmap = metadata.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART)
            ?: metadata.getBitmap(MediaMetadata.METADATA_KEY_ART)
            ?: metadata.getBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON)
            ?: return null
        val scale = minOf(1.0, 128.0 / maxOf(bitmap.width, bitmap.height))
        val thumbnail = Bitmap.createScaledBitmap(
            bitmap, (bitmap.width * scale).roundToInt().coerceAtLeast(1),
            (bitmap.height * scale).roundToInt().coerceAtLeast(1), true,
        )
        return try {
            val bytes = ByteArrayOutputStream()
            if (thumbnail.compress(Bitmap.CompressFormat.WEBP_LOSSY, 82, bytes)) {
                bytes.toByteArray()
            } else {
                null
            }
        } finally {
            if (thumbnail !== bitmap) thumbnail.recycle()
        }
    }

    private fun openSettings(activity: Activity): Boolean {
        if (closed || activity.isFinishing || activity.isDestroyed ||
            Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return false
        val detail = Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS)
            .putExtra(Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME, component.flattenToString())
        for (intent in listOf(detail, Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))) {
            try {
                activity.startActivity(intent)
                return true
            } catch (_: RuntimeException) {
                // 部分系统只提供权限列表。
            }
        }
        return false
    }

    private fun MediaMetadata.text(key: String): String? = getText(key)?.bounded()

    private fun CharSequence.bounded(): String? = toString().trim().take(256).takeIf(String::isNotEmpty)

    private data class Track(
        val controller: MediaController,
        val state: PlaybackState,
        val playback: String,
        val metadata: MediaMetadata,
        val title: String,
    )

    private companion object {
        const val NETEASE = "com.netease.cloudmusic"
        const val PAGE_SIZE = 20
        val SONG_ID = Regex("[1-9][0-9]{0,19}")
    }
}

internal fun playbackPosition(state: PlaybackState, duration: Long?, now: Long): Long? {
    val base = state.position.takeIf { it >= 0 } ?: return null
    val moving = state.state == PlaybackState.STATE_PLAYING ||
        state.state == PlaybackState.STATE_FAST_FORWARDING || state.state == PlaybackState.STATE_REWINDING
    val update = state.lastPositionUpdateTime
    val speed = state.playbackSpeed
    val current = if (moving && update in 1..now && speed.isFinite()) {
        base + (now - update) * speed.toDouble()
    } else {
        base.toDouble()
    }
    return current.roundToLong().coerceIn(0L, duration ?: Long.MAX_VALUE)
}
