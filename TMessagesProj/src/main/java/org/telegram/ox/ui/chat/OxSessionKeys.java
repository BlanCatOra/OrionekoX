package org.telegram.ox.ui.chat;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * 会话 key 的纯函数（F06.3）。
 *
 * <p>「独立于 Activity 的每 Agent 会话」靠 key 落地：同一个 Agent 不管从
 * 哪个 Activity 打开都拿到同一个会话实例，不同 Agent 互不干扰。
 *
 * <p>单独放一个类是因为 {@link OxChatSession} 的静态初始化里有
 * {@code new Handler(Looper.getMainLooper())}——纯 JVM 测试环境没有 Looper，
 * 类加载就抛 ExceptionInInitializerError。key 逻辑本身不依赖 Android，
 * 抽出来才能测。
 */
public final class OxSessionKeys {
    private OxSessionKeys() { }

    /** Agent 会话 key。null 当空串，不崩。 */
    @NonNull
    public static String agent(@Nullable String agentId) {
        return "agent:" + (agentId == null ? "" : agentId);
    }

    /** 群聊会话 key。和 Agent 用不同前缀，id 撞了也不串。 */
    @NonNull
    public static String group(long groupId) {
        return "group:" + groupId;
    }
}
