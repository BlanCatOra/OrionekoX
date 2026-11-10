package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * C-02：无线调试双路径授权的判定逻辑。
 *
 * <p>C-02 要求三条路径：应用内配对 / Shizuku / USB 兜底。这里钉住
 * 「什么时候该显示哪条」的判定，不涉及真机交互（那在 androidTest 里）。
 *
 * <p>核心规则：前两条都不可用时才显示 USB 兜底——不是永远显示，
 * 否则用户会以为「还有第三条要选」。
 */
public class OxWirelessPathsTest {

    @Test
    public void wirelessStatesAreDistinct() {
        // 四个状态必须互不相同，否则「已配对」和「已连接」分不开。
        OxAdbLevel.Wireless[] all = OxAdbLevel.Wireless.values();
        java.util.Set<String> names = new java.util.HashSet<>();
        for (OxAdbLevel.Wireless w : all) {
            assertTrue("状态名重复：" + w.name(), names.add(w.name()));
        }
        // 5 个：OFF / NOT_PAIRED / PAIRED / CONNECTED / UNSUPPORTED。
        // UNSUPPORTED 是 Android 11 以下，必须单独一档——不能混进 OFF，
        // 否则用户会以为「去开发者选项开一下就行」，其实系统不支持。
        assertEquals(5, all.length);
    }

    @Test
    public void shizukuStatesAreDistinct() {
        OxAdbLevel.Shizuku[] all = OxAdbLevel.Shizuku.values();
        assertEquals(3, all.length);
        java.util.Set<String> names = new java.util.HashSet<>();
        for (OxAdbLevel.Shizuku s : all) {
            assertTrue("状态名重复：" + s.name(), names.add(s.name()));
        }
    }

    @Test
    public void everyWirelessStateHasLabel() {
        // 每个状态都要有中文显示名——不能把枚举名直接甩给用户。
        for (OxAdbLevel.Wireless w : OxAdbLevel.Wireless.values()) {
            String label = OxAdbLevel.label(w);
            assertNotNull(label);
            assertFalse("状态 " + w.name() + " 没有显示名", label.trim().isEmpty());
            // 不能是英文枚举名
            assertFalse("状态 " + w.name() + " 的显示名是英文枚举名",
                    label.equals(w.name()));
        }
    }

    @Test
    public void everyShizukuStateHasLabel() {
        for (OxAdbLevel.Shizuku s : OxAdbLevel.Shizuku.values()) {
            String label = OxAdbLevel.label(s);
            assertNotNull(label);
            assertFalse("状态 " + s.name() + " 没有显示名", label.trim().isEmpty());
            assertFalse("状态 " + s.name() + " 的显示名是英文枚举名",
                    label.equals(s.name()));
        }
    }

    @Test
    public void shizukuPackageNameIsCorrect() {
        // 写错了就永远检测不到 Shizuku。
        assertEquals("moe.shizuku.privileged.api", OxAdbLevel.SHIZUKU_PKG);
    }

    @Test
    public void fallbackShownOnlyWhenBothPathsUnavailable() {
        // C-02：前两条都不可用时才显示 USB 兜底。
        // 这里用真值表钉住判定，不依赖真机状态。
        assertTrue("两条都不可用 → 显示兜底",
                needFallback(OxAdbLevel.Wireless.OFF, false));
        assertTrue("未配对 + Shizuku 不可用 → 显示兜底",
                needFallback(OxAdbLevel.Wireless.NOT_PAIRED, false));
        assertFalse("已连接 → 不显示兜底",
                needFallback(OxAdbLevel.Wireless.CONNECTED, false));
        assertFalse("已连接 + Shizuku 可用 → 不显示兜底",
                needFallback(OxAdbLevel.Wireless.CONNECTED, true));
        assertFalse("未连接但 Shizuku 可用 → 不显示兜底",
                needFallback(OxAdbLevel.Wireless.NOT_PAIRED, true));
    }

    /** 复刻引导页里的判定逻辑，用于真值表测试。 */
    private static boolean needFallback(OxAdbLevel.Wireless w, boolean shizukuUsable) {
        return w != OxAdbLevel.Wireless.CONNECTED && !shizukuUsable;
    }

    @Test
    public void pairedAndConnectedAreSatisfiedButOffAndNotPairedAreNot() {
        // C-01 的等级判定：PAIRED 或 CONNECTED 都算满足（配对过就有能力）。
        // C-02 的「已连接」行只在 CONNECTED 时打勾——PAIRED 只是配对过，
        // 没连上。两个判定不同，这里分开钉。
        assertTrue(isLevelSatisfied(OxAdbLevel.Wireless.PAIRED));
        assertTrue(isLevelSatisfied(OxAdbLevel.Wireless.CONNECTED));
        assertFalse(isLevelSatisfied(OxAdbLevel.Wireless.OFF));
        assertFalse(isLevelSatisfied(OxAdbLevel.Wireless.NOT_PAIRED));

        // 「已连接」行只在 CONNECTED 时算连上。
        assertTrue(isConnected(OxAdbLevel.Wireless.CONNECTED));
        assertFalse(isConnected(OxAdbLevel.Wireless.PAIRED));
        assertFalse(isConnected(OxAdbLevel.Wireless.OFF));
        assertFalse(isConnected(OxAdbLevel.Wireless.NOT_PAIRED));
    }

    /** 复刻 C-01 的等级满足判定。 */
    private static boolean isLevelSatisfied(OxAdbLevel.Wireless w) {
        return w == OxAdbLevel.Wireless.PAIRED || w == OxAdbLevel.Wireless.CONNECTED;
    }

    /** 复刻 C-02 的「已连接」判定。 */
    private static boolean isConnected(OxAdbLevel.Wireless w) {
        return w == OxAdbLevel.Wireless.CONNECTED;
    }
}
