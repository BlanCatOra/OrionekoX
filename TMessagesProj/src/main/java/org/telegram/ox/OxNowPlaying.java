package org.telegram.ox;

import android.content.ComponentName;
import android.content.Context;
import android.media.MediaMetadata;
import android.media.session.MediaController;
import android.media.session.MediaSessionManager;
import android.media.session.PlaybackState;
import android.text.TextUtils;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.List;

/**
 * 读取系统正在播放的媒体信息。
 *
 * <p>数据来源是 {@link MediaSessionManager#getActiveSessions}——系统当前
 * 活跃的媒体会话。需要通知使用权（{@code MEDIA_CONTENT_CONTROL} 或通知
 * 监听权限），没权限时直接返回 {@link State#NO_PERMISSION}，不编假数据。
 *
 * <p>三种状态分开：没权限、没在播、有在播。用户看到的应该是「为什么没有」，
 * 而不是一个空列表。
 */
public final class OxNowPlaying {

    /** 读取结果。 */
    public enum State {
        /** 没有通知使用权，读不到。 */
        NO_PERMISSION,
        /** 有权限，但当前没有应用在播。 */
        IDLE,
        /** 有在播的内容。 */
        PLAYING,
        /**
         * 有权限但读失败（服务未绑定、系统拒绝查询等）。
         *
         * <p>跟 {@link #IDLE} 分开：IDLE 是「查到了，确实没在播」，
         * UNAVAILABLE 是「没查到」。混在一起会让用户以为没在播，
         * 实际是读不到（N04 要求三种状态分开）。
         */
        UNAVAILABLE
    }

    /** 一首正在播放的内容。 */
    public static final class Track {
        @NonNull public final String title;
        @NonNull public final String artist;
        @NonNull public final String app;
        public final boolean playing;

        Track(@NonNull String title, @NonNull String artist, @NonNull String app,
              boolean playing) {
            this.title = title;
            this.artist = artist;
            this.app = app;
            this.playing = playing;
        }
    }

    /** 读取结果：状态 + 曲目（只有 PLAYING 时非空）。 */
    public static final class Result {
        @NonNull public final State state;
        @Nullable public final Track track;

        Result(@NonNull State state, @Nullable Track track) {
            this.state = state;
            this.track = track;
        }
    }

    private OxNowPlaying() {
    }

    @NonNull
    public static Result read(@NonNull Context ctx) {
        if (!OxMusicAccess.granted(ctx)) {
            return new Result(State.NO_PERMISSION, null);
        }
        try {
            MediaSessionManager mgr =
                    (MediaSessionManager) ctx.getSystemService(Context.MEDIA_SESSION_SERVICE);
            if (mgr == null) return new Result(State.IDLE, null);
            ComponentName listener = new ComponentName(ctx, OxNotificationListener.class);
            List<MediaController> sessions = mgr.getActiveSessions(listener);
            if (sessions == null || sessions.isEmpty()) {
                return new Result(State.IDLE, null);
            }
            for (MediaController c : sessions) {
                Track t = toTrack(ctx, c);
                if (t != null) return new Result(State.PLAYING, t);
            }
            return new Result(State.IDLE, null);
        } catch (SecurityException e) {
            // 权限被撤销但设置里还留着记录的情况。
            OxLog.ignorable("OxNowPlaying", "读媒体会话无权限", e);
            return new Result(State.NO_PERMISSION, null);
        } catch (Throwable t) {
            // 读失败 ≠ 没在播（N04）。原来这里返回 IDLE，界面就显示
            // 「现在没有在播的内容」——把「读不到」说成了「没在播」。
            OxLog.w("OxNowPlaying", "读媒体会话失败", t);
            return new Result(State.UNAVAILABLE, null);
        }
    }

    /** 把一个媒体会话转成曲目；没有元数据就返回 null。 */
    @Nullable
    private static Track toTrack(@NonNull Context ctx, @NonNull MediaController c) {
        try {
            MediaMetadata md = c.getMetadata();
            if (md == null) return null;
            String title = md.getString(MediaMetadata.METADATA_KEY_TITLE);
            String artist = md.getString(MediaMetadata.METADATA_KEY_ARTIST);
            PlaybackState ps = c.getPlaybackState();
            boolean playing = ps != null
                    && ps.getState() == PlaybackState.STATE_PLAYING;
            String app = appLabel(ctx, c.getPackageName());
            return buildTrack(title, artist, app, playing);
        } catch (Throwable t) {
            OxLog.ignorable("OxNowPlaying", "解析媒体元数据失败", t);
            return null;
        }
    }

    /**
     * 从元数据字段构造曲目（N04）。
     *
     * <p>抽成纯函数是为了能单测——模拟器上造不出「有在播」的媒体会话
     * （YouTube Music 要登录、PodcastPlayer 没有元数据、系统没有独立
     * 播放器），真机验不了这条路径。
     *
     * <p>判定规则：标题为空就返回 null（没有标题的会话不算「在播」，
     * 那多半是播放器的空壳会话）；艺人缺失用空串，不编造。
     */
    @Nullable
    static Track buildTrack(@Nullable String title, @Nullable String artist,
                            @NonNull String app, boolean playing) {
        if (title == null || title.trim().isEmpty()) return null;
        return new Track(title, artist == null ? "" : artist, app, playing);
    }

    /** 包名转应用显示名；转不到就用包名。 */
    @NonNull
    private static String appLabel(@NonNull Context ctx, @NonNull String pkg) {
        try {
            android.content.pm.PackageManager pm = ctx.getPackageManager();
            return pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString();
        } catch (Throwable t) {
            return pkg;
        }
    }
}
