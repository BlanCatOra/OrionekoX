package org.telegram.ox.memory;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * P1-3：L0 只追加约束的运行时守卫。
 *
 * <p><b>为什么需要守卫</b>：L0（{@code ox_turns}）是「原始事件流」，
 * 追加后不可改。如果某段代码误写 {@code UPDATE ox_turns} 或
 * {@code DELETE FROM ox_turns}，历史就被篡改了，而且很难发现。
 *
 * <p><b>守卫做什么</b>：
 * <ul>
 *   <li>非删除路径调 {@code DELETE FROM ox_turns} → 直接抛异常</li>
 *   <li>任何 {@code UPDATE ox_turns} → 直接抛异常（L0 不许改）</li>
 *   <li>用户主动删除（{@link #allowUserDelete}）→ 放行</li>
 * </ul>
 *
 * <p><b>怎么用</b>：
 * <pre>
 * // 用户点「清空记忆」时
 * OxL0Guard.allowUserDelete(() -> OxMemoryStore.clear(agentId));
 *
 * // 其他任何地方想 DELETE ox_turns
 * OxL0Guard.checkDelete("ox_turns");  // 抛异常
 * </pre>
 */
public final class OxL0Guard {

    private OxL0Guard() {}

    /** L0 表名。 */
    public static final String L0_TABLE = "ox_turns";

    /** 当前是否在「用户主动删除」的授权窗口里。 */
    private static final ThreadLocal<Boolean> USER_DELETE_ALLOWED =
            ThreadLocal.withInitial(() -> Boolean.FALSE);

    /**
     * 在「用户主动删除」授权下执行。
     *
     * <p>只有这个窗口里的 DELETE 才放行。窗口是线程本地的，
     * 不跨线程泄漏。
     *
     * @param action 要执行的删除动作
     */
    public static void allowUserDelete(@NonNull Runnable action) {
        boolean prev = USER_DELETE_ALLOWED.get();
        USER_DELETE_ALLOWED.set(Boolean.TRUE);
        try {
            action.run();
        } finally {
            USER_DELETE_ALLOWED.set(prev);
        }
    }

    /** 当前是否允许删除 L0。 */
    public static boolean isUserDeleteAllowed() {
        return Boolean.TRUE.equals(USER_DELETE_ALLOWED.get());
    }

    /**
     * 检查一次 DELETE 是否合法。
     *
     * @param table 目标表
     * @throws IllegalStateException 非删除路径删 L0
     */
    public static void checkDelete(@Nullable String table) {
        if (table == null) return;
        if (!L0_TABLE.equals(table)) return;  // 其他表不管
        if (isUserDeleteAllowed()) return;    // 用户主动删除，放行
        throw new IllegalStateException(
                "L0 只追加：" + L0_TABLE + " 不允许 DELETE。"
                        + "用户主动删除请走 OxL0Guard.allowUserDelete(...)");
    }

    /**
     * 检查一次 UPDATE 是否合法。
     *
     * <p>L0 任何情况下都不许 UPDATE——连用户主动删除也不行。
     * 唯一例外是 {@code sealed} 字段（标记已进 L1），
     * 走 {@link #checkSealUpdate}。
     *
     * @param table 目标表
     * @throws IllegalStateException 任何时候改 L0
     */
    public static void checkUpdate(@Nullable String table) {
        if (table == null) return;
        if (!L0_TABLE.equals(table)) return;
        throw new IllegalStateException(
                "L0 只追加：" + L0_TABLE + " 不允许 UPDATE。"
                        + "封存请走 OxL0Guard.checkSealUpdate(...)");
    }

    /**
     * 检查一次「封存」更新是否合法。
     *
     * <p>封存是唯一允许的 L0 更新：把 {@code sealed} 从 0 改成 1。
     * 这是 L0 → L1 的标记，不改内容。
     *
     * @param table  目标表
     * @param column 要改的列
     * @throws IllegalStateException 改的不是 sealed
     */
    public static void checkSealUpdate(@Nullable String table, @Nullable String column) {
        if (table == null) return;
        if (!L0_TABLE.equals(table)) return;
        if ("sealed".equals(column)) return;  // 封存，放行
        throw new IllegalStateException(
                "L0 只追加：" + L0_TABLE + " 只允许改 sealed 列，不允许改 " + column);
    }

    /**
     * 检查一次 INSERT 是否合法。
     *
     * <p>L0 的 INSERT 永远合法——这就是「只追加」的意思。
     * 这个方法存在只是为了让调用点语义对称。
     */
    public static void checkInsert(@Nullable String table) {
        // 永远放行
    }
}
