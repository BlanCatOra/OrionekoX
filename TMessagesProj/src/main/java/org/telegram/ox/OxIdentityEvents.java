package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.lang.ref.WeakReference;
import java.util.List;
import java.util.concurrent.CopyOnWriteArrayList;

/**
 * M3.5：身份（昵称 / 头像）变更事件。
 *
 * <p>为什么要单独一个事件源：
 * <ul>
 *   <li>同一个名字/头像会在四处出现——首页胶囊、Agent 资料页、编辑器列表、聊天顶栏；</li>
 *   <li>以前每个入口改完只刷新自己那一页，其它页要等 onResume 甚至冷启才跟上；</li>
 *   <li>缓存也需要一个明确失效点，否则同名的旧头像会一直命中。</li>
 * </ul>
 *
 * <p>约定：{@code agentId == null} 表示本机资料（用户昵称/头像），
 * 非空表示某个 Agent。侦听者按 id 过滤，不相关的变化直接忽略。
 *
 * <p>分发是同步的，且不碰 Android 线程模型——界面订阅方自己 post 到主线程，
 * 这样事件源本身可以在 JVM 单测里直接验证。
 */
public final class OxIdentityEvents {

    private OxIdentityEvents() {
    }

    /** 一次身份变更。 */
    public static final class Change {
        /** 变更对象：null = 本机资料，否则为 Agent id。 */
        @Nullable public final String agentId;
        @NonNull public final String name;
        @NonNull public final String avatarPath;
        /** 头像文件修改时间，供缓存判断新旧；没有头像时为 0。 */
        public final long avatarStamp;

        public Change(@Nullable String agentId, @NonNull String name,
                      @NonNull String avatarPath, long avatarStamp) {
            this.agentId = agentId;
            this.name = name;
            this.avatarPath = avatarPath;
            this.avatarStamp = avatarStamp;
        }
    }

    public interface Listener {
        void onIdentityChanged(@NonNull Change change);
    }

    private static final List<WeakReference<Listener>> LISTENERS =
            new CopyOnWriteArrayList<>();

    public static void addListener(@NonNull Listener listener) {
        for (WeakReference<Listener> ref : LISTENERS) {
            if (ref.get() == listener) return;
        }
        LISTENERS.add(new WeakReference<>(listener));
    }

    public static void removeListener(@NonNull Listener listener) {
        // 不用 removeIf：COW 列表 + core library desugaring 会走接口默认实现并抛
        // UnsupportedOperationException（详见 OxSafeRemove 的说明）。
        OxSafeRemove.removeIf(LISTENERS, ref -> ref.get() == null || ref.get() == listener);
    }

    /** 发布一次变更。 */
    public static void publish(@NonNull Change change) {
        for (WeakReference<Listener> ref : LISTENERS) {
            Listener listener = ref.get();
            if (listener == null) {
                LISTENERS.remove(ref);
                continue;
            }
            try {
                listener.onIdentityChanged(change);
            } catch (Throwable t) {
                // 日志本身依赖 Android 的 Log；纯 JVM 单测里不可用，不能因此中断分发。
                try {
                    OxLog.w("OxIdentityEvents", "身份变更回调失败", t);
                } catch (Throwable ignored) {
                }
            }
        }
    }

    /** 某个 Agent 的名称/头像变了。 */
    public static void publishAgent(@NonNull OxAgent agent) {
        String path = agent.avatarPath == null ? "" : agent.avatarPath;
        publish(new Change(agent.id, agent.name == null ? "" : agent.name, path, stampOf(path)));
    }

    /** 本机资料（用户昵称/头像）变了。 */
    public static void publishUser() {
        String path;
        String name;
        try {
            path = OxMode.getAvatarPath();
            name = OxMode.getNickname();
        } catch (Throwable t) {
            path = "";
            name = "";
        }
        publish(new Change(null, name, path, stampOf(path)));
    }

    /** 头像文件的修改时间；没有文件返回 0。 */
    public static long stampOf(@Nullable String path) {
        if (path == null || path.isEmpty()) return 0;
        try {
            java.io.File f = new java.io.File(path);
            return f.isFile() ? f.lastModified() : 0;
        } catch (Throwable t) {
            return 0;
        }
    }

    /** 测试用：断开所有订阅。 */
    static void clearForTest() {
        LISTENERS.clear();
    }
}
