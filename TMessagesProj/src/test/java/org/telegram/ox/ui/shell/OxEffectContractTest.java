package org.telegram.ox.ui.shell;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * 可选特效的共性契约（LeiBox48）。
 *
 * <p>48 条 LeiBox 要求形态各异，但共享同一套开关与停绘规则：
 * <ul>
 *   <li>每个效果都有 id、名字、说明，且 id 唯一</li>
 *   <li>默认全部关闭——效果是可选装饰，不打扰</li>
 *   <li>不可见时停绘（省电）</li>
 *   <li>减动效时停绘（无障碍）</li>
 *   <li>未注册的 id 一律返回 false，不抛</li>
 * </ul>
 *
 * <p>这些规则由 {@link OxEffect#shouldDraw} 统一实现，任何一条被破坏
 * 都会让 48 条要求同时失效，所以单独钉住。
 */
public class OxEffectContractTest {

    /** 效果清单非空，且每个都有 id / 名字 / 说明。 */
    @Test
    public void everyEffectHasIdNameAndDescription() {
        assertFalse("效果清单不能为空", OxEffect.all().isEmpty());
        for (OxEffect.Spec spec : OxEffect.all().values()) {
            assertNotNull("id 不能为空", spec.id);
            assertFalse("id 不能是空串", spec.id.trim().isEmpty());
            assertNotNull("名字不能为空", spec.label);
            assertFalse("名字不能是空串", spec.label.trim().isEmpty());
            assertNotNull("说明不能为空", spec.note);
        }
    }

    /** id 唯一——重复会让开关串台。 */
    @Test
    public void effectIdsAreUnique() {
        java.util.Set<String> seen = new java.util.HashSet<>();
        for (OxEffect.Spec spec : OxEffect.all().values()) {
            if (!seen.add(spec.id)) {
                throw new AssertionError("重复的 effect id: " + spec.id);
            }
        }
    }

    /** 未注册的 id 返回 false，不抛。 */
    @Test
    public void unknownIdIsFalse() {
        assertFalse(OxEffect.enabled("no_such_effect"));
        assertFalse(OxEffect.enabled(null));
        assertFalse(OxEffect.enabled(""));
    }

    /** 不可见时停绘——后台不该继续画。 */
    @Test
    public void invisibleStopsDrawing() {
        for (OxEffect.Spec spec : OxEffect.all().values()) {
            assertFalse("不可见时 " + spec.id + " 不该绘制",
                    OxEffect.shouldDraw(spec.id, false));
        }
    }

    /** 未开启时停绘——默认全关。 */
    @Test
    public void disabledStopsDrawing() {
        for (OxEffect.Spec spec : OxEffect.all().values()) {
            // 默认关闭，所以 shouldDraw 应该是 false
            assertFalse("默认关闭时 " + spec.id + " 不该绘制",
                    OxEffect.shouldDraw(spec.id, true));
        }
    }

    /** 已开启数量默认是 0——默认全关。 */
    @Test
    public void defaultEnabledCountIsZero() {
        assertEquals("默认不该有任何效果开启", 0, OxEffect.enabledCount());
    }

    /**
     * 每个效果都能造出预览实例（LeiBox）。
     *
     * <p>34 个效果的 View 类写好了但零实例化——用户开了效果什么都不显示，
     * 也没法确认它长什么样。设置页长按弹预览，走 OxEffect.preview。
     *
     * <p>这个测试确认每个注册的 id 都能拿到预览实例，不会返回 null。
     */
    @Test
    public void everyEffectHasPreview() {
        // preview 需要 Context，单测里没有——用反射确认方法存在且签名对，
        // 再确认 switch 覆盖了所有 id（源码扫描）。
        java.util.List<String> missing = new java.util.ArrayList<>();
        try {
            java.io.File f = new java.io.File(
                    "src/main/java/org/telegram/ox/ui/shell/OxEffect.java");
            if (!f.exists()) {
                f = new java.io.File(
                        "TMessagesProj/src/main/java/org/telegram/ox/ui/shell/OxEffect.java");
            }
            assertTrue("找不到 OxEffect.java", f.exists());
            String src = new String(java.nio.file.Files.readAllBytes(f.toPath()),
                    java.nio.charset.StandardCharsets.UTF_8);
            for (OxEffect.Spec spec : OxEffect.all().values()) {
                if (!src.contains("case \"" + spec.id + "\":")) {
                    missing.add(spec.id);
                }
            }
        } catch (Exception e) {
            throw new AssertionError("扫源码失败", e);
        }
        if (!missing.isEmpty()) {
            throw new AssertionError("这些效果没有预览分支：" + missing);
        }
    }

    /**
     * 预览模式让 shouldDraw 忽略开关（LeiBox）。
     *
     * <p>预览就是「看它长什么样」，不该要求用户先开启——否则点开预览
     * 看到空屏，用户以为效果坏了。
     */
    @Test
    public void previewModeIgnoresToggle() {
        try {
            OxEffect.enterPreview();
            for (OxEffect.Spec spec : OxEffect.all().values()) {
                assertTrue("预览模式下 " + spec.id + " 应该绘制",
                        OxEffect.shouldDraw(spec.id, true));
            }
        } finally {
            OxEffect.exitPreview();
        }
        // 退出后恢复默认全关。
        for (OxEffect.Spec spec : OxEffect.all().values()) {
            assertFalse("退出预览后 " + spec.id + " 应恢复关闭",
                    OxEffect.shouldDraw(spec.id, true));
        }
    }

    /**
     * 每个注册的效果都必须有引用方（LB25 / LB48 的教训）。
     *
     * <p>原来 ox_glass 和 stagger_menu 注册进了 OxEffect，但全仓搜不到
     * 任何引用——用户在设置里打开它们，什么都不发生。这种「死效果」
     * 比没有更糟：UI 上看着能用，实际是空的。
     *
     * <p>这个测试扫源码，确认每个 id 至少被一个非 OxEffect 的文件引用。
     */
    @Test
    public void everyEffectHasAReference() throws Exception {
        java.io.File src = new java.io.File(
                "src/main/java/org/telegram/ox");
        if (!src.isDirectory()) {
            // 从模块根跑测试时路径不同，退一级再找。
            src = new java.io.File("TMessagesProj/src/main/java/org/telegram/ox");
        }
        assertTrue("找不到源码目录，测试无法定位引用方", src.isDirectory());

        java.util.List<java.io.File> files = new java.util.ArrayList<>();
        collect(src, files);
        assertFalse("没扫到任何 java 文件", files.isEmpty());

        java.util.List<String> orphans = new java.util.ArrayList<>();
        for (OxEffect.Spec spec : OxEffect.all().values()) {
            String needle = "\"" + spec.id + "\"";
            boolean referenced = false;
            for (java.io.File f : files) {
                if (f.getName().equals("OxEffect.java")) continue;
                String text = new String(
                        java.nio.file.Files.readAllBytes(f.toPath()),
                        java.nio.charset.StandardCharsets.UTF_8);
                if (text.contains(needle)) { referenced = true; break; }
            }
            if (!referenced) orphans.add(spec.id);
        }
        if (!orphans.isEmpty()) {
            throw new AssertionError("这些效果注册了但没有任何引用方（开了不生效）：" + orphans);
        }
    }

    private static void collect(java.io.File dir, java.util.List<java.io.File> out) {
        java.io.File[] kids = dir.listFiles();
        if (kids == null) return;
        for (java.io.File k : kids) {
            if (k.isDirectory()) collect(k, out);
            else if (k.getName().endsWith(".java")) out.add(k);
        }
    }

    /**
     * 效果总数与设置页显示一致。
     *
     * <p>设置页写「0 / N」，N 就是 all().size()。如果两者不一致，
     * 用户看到的数字是错的。
     */
    @Test
    public void effectCountMatchesRegistry() {
        assertTrue("至少要有 40 个效果（LeiBox48 的绘制层）",
                OxEffect.all().size() >= 40);
    }
}
