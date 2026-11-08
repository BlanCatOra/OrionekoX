package org.telegram.ox.ui.skin;

import androidx.annotation.Nullable;

/**
 * 作用域键：一次样式解析发生在哪个上下文里。
 *
 * <p>三层作用域按合并顺序从低到高排列（架构决策 D5）：
 * <ol>
 *   <li>{@code dialogId} — 会话作用域，对应 {@code scopes.dialog}</li>
 *   <li>{@code agentId} — 发送者作用域，对应 {@code scopes.agent}，优先级高于会话</li>
 *   <li>{@code messageId} — 实例作用域，对应 {@code instances.message}，最高</li>
 * </ol>
 *
 * <p>三项都可空。全空表示「全局作用域」，只吃内置默认 + 预设 + 用户全局编辑。
 *
 * <p><b>messageId 的派生规则</b>：M1 给 {@code OxChatEntry} 加稳定 id 之前，
 * 用 {@link #deriveMessageId} 从消息内容派生。M1 落地后用同一规则补 id，
 * 保证已有的实例级覆盖不失效。
 */
public final class ScopeKey {

    @Nullable public final String dialogId;
    @Nullable public final String agentId;
    @Nullable public final String messageId;

    private ScopeKey(@Nullable String dialogId, @Nullable String agentId, @Nullable String messageId) {
        this.dialogId = dialogId;
        this.agentId = agentId;
        this.messageId = messageId;
    }

    /** 全局作用域：不吃任何 scopes / instances 覆盖。 */
    public static final ScopeKey GLOBAL = new ScopeKey(null, null, null);

    public static ScopeKey ofDialog(@Nullable String dialogId) {
        return new ScopeKey(dialogId, null, null);
    }

    public static ScopeKey ofAgent(@Nullable String dialogId, @Nullable String agentId) {
        return new ScopeKey(dialogId, agentId, null);
    }

    public static ScopeKey ofMessage(@Nullable String dialogId, @Nullable String agentId,
                                     @Nullable String messageId) {
        return new ScopeKey(dialogId, agentId, messageId);
    }

    /**
     * 从消息内容派生稳定 id。M1 落地前的临时方案，规则固定，M1 沿用。
     *
     * <p>取 {@code role + "|" + ts + "|" + content 前 64 字} 的 SHA-1 前 16 个十六进制字符。
     * 同样的消息永远得到同样的 id，消息被编辑后 id 变化（编辑算新内容）。
     */
    public static String deriveMessageId(String role, long ts, @Nullable String content) {
        String head = content == null ? "" : content.substring(0, Math.min(64, content.length()));
        String raw = role + "|" + ts + "|" + head;
        return sha1Hex16(raw);
    }

    private static String sha1Hex16(String s) {
        try {
            java.security.MessageDigest md = java.security.MessageDigest.getInstance("SHA-1");
            byte[] digest = md.digest(s.getBytes("UTF-8"));
            StringBuilder sb = new StringBuilder(16);
            for (int i = 0; i < 8 && i < digest.length; i++) {
                sb.append(String.format("%02x", digest[i]));
            }
            return sb.toString();
        } catch (Exception e) {
            return Integer.toHexString(s.hashCode());
        }
    }

    /** 缓存键用：把三层作用域压成一个字符串。 */
    public String cacheKey() {
        return (dialogId == null ? "-" : dialogId) + '\u0001'
                + (agentId == null ? "-" : agentId) + '\u0001'
                + (messageId == null ? "-" : messageId);
    }

    @Override
    public boolean equals(Object o) {
        if (this == o) return true;
        if (!(o instanceof ScopeKey)) return false;
        ScopeKey k = (ScopeKey) o;
        return eq(dialogId, k.dialogId) && eq(agentId, k.agentId) && eq(messageId, k.messageId);
    }

    private static boolean eq(@Nullable String a, @Nullable String b) {
        return a == null ? b == null : a.equals(b);
    }

    @Override
    public int hashCode() {
        int h = dialogId == null ? 0 : dialogId.hashCode();
        h = 31 * h + (agentId == null ? 0 : agentId.hashCode());
        h = 31 * h + (messageId == null ? 0 : messageId.hashCode());
        return h;
    }

    @Override
    public String toString() {
        return "ScopeKey{dialog=" + dialogId + ", agent=" + agentId + ", message=" + messageId + '}';
    }
}
