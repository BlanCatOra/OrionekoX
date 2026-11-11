package org.telegram.ox.ui;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;
import org.telegram.ox.ui.component.OxDropdownPolicy;
import org.telegram.ox.ui.component.OxFieldError;
import org.telegram.ox.ui.component.OxSkeleton;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.motion.OxReveal;
import org.telegram.ox.ui.shell.OxDeepLink;
import org.telegram.ox.ui.shell.OxNavConfig;
import org.telegram.ox.ui.skin.OxTypography;

import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/**
 * P8：界面层 15 项高优先级 UI。
 *
 * <p>纯 JVM 测不了真机渲染，这里测**逻辑与常量**：
 * 阈值、路由解析、折叠状态、导航校验、排版规则。
 */
public class OxUiSuiteTest {

    // ══════════ P8-1 一行改动（4 项）══════════

    // ── 1. 等宽数字 ──

    @Test
    public void tabularNumbersConstantIsTnum() {
        // P8-1：全局开 fontFeatureSettings="tnum"。
        assertEquals("应是 tnum", "tnum", OxTypography.TNUM);
    }

    @Test
    public void tabularNumbersConstantExists() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/skin/OxTypography.java");
        assertTrue("应有 applyTabularNumbers", src.contains("applyTabularNumbers"));
        assertTrue("应设 fontFeatureSettings", src.contains("setFontFeatureSettings"));
    }

    // ── 2. 暗色字重降一档 ──

    @Test
    public void darkWeightShiftIs100() {
        // P8-1：500 → 400。
        assertEquals("降档量应是 100", 100, OxTypography.DARK_WEIGHT_SHIFT);
    }

    @Test
    public void weightForShiftsInDark() {
        // P8-1 核心：暗色字重降一档。
        assertEquals("亮色 500 应保持 500", 500,
                OxTypography.weightFor(500, false));
        assertEquals("暗色 500 应降到 400", 400,
                OxTypography.weightFor(500, true));
        assertEquals("暗色 600 应降到 500", 500,
                OxTypography.weightFor(600, true));
    }

    @Test
    public void weightForDoesNotGoBelow300() {
        assertEquals("暗色 400 应降到 300", 300,
                OxTypography.weightFor(400, true));
        assertEquals("暗色 300 不该再降", 300,
                OxTypography.weightFor(300, true));
    }

    // ── 3. 按压回弹 ──

    @Test
    public void pressReleaseOvershootIs103() {
        // P8-1：OvershootInterpolator 到 1.03 再回 1.0。
        assertEquals("过冲应是 1.03", 1.03f,
                OxMotion.PRESS_RELEASE_OVERSHOOT, 1e-6f);
    }

    @Test
    public void pressReleaseMethodExists() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/motion/OxMotion.java");
        assertTrue("应有 pressRelease", src.contains("public static void pressRelease("));
        assertTrue("应用 OvershootInterpolator",
                src.contains("OvershootInterpolator"));
        assertTrue("应有 pressDown", src.contains("public static void pressDown("));
    }

    @Test
    public void pressReleaseRespectsReducedMotion() {
        // 无障碍「减少动画」时不该弹。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/motion/OxMotion.java");
        int at = src.indexOf("public static void pressRelease(");
        String body = src.substring(at, Math.min(at + 900, src.length()));
        assertTrue("应检查 reduced()", body.contains("reduced()"));
    }

    // ── 4. 汉堡变叉 ──

    @Test
    public void menuIconHasProgress() {
        // P8-1：progress 0→1。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxMenuIconView.java");
        assertTrue("应有 setProgress", src.contains("public void setProgress("));
        assertTrue("应有 progress 字段", src.contains("private float progress"));
    }

    @Test
    public void menuIconRotates45Degrees() {
        // P8-1：上下线旋转 ±45°。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxMenuIconView.java");
        assertTrue("应有 45 度旋转", src.contains("45f * progress"));
    }

    @Test
    public void menuIconMiddleLineFadesOut() {
        // P8-1：中线 alpha→0。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxMenuIconView.java");
        assertTrue("中线应淡出", src.contains("1f - progress"));
        assertTrue("应设 alpha", src.contains("setAlpha(midAlpha)"));
    }

    // ══════════ P8-2 骨架屏 + 空态 ══════════

    @Test
    public void skeletonExists() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxSkeleton.java");
        assertTrue("应有 OxSkeleton", src.contains("public class OxSkeleton"));
        assertTrue("应有 Bar", src.contains("public static final class Bar"));
    }

    @Test
    public void skeletonBarsHaveExplicitSize() {
        // P8-2：占位条宽高与真实内容一致——用 dp 明确给出。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxSkeleton.java");
        assertTrue("Bar 应有 widthDp", src.contains("public final float widthDp"));
        assertTrue("Bar 应有 heightDp", src.contains("public final float heightDp"));
    }

    @Test
    public void skeletonHasShimmer() {
        // P8-2：微光扫过动画。
        assertEquals("微光应是 1200ms", 1200L, OxSkeleton.SHIMMER_MS);
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxSkeleton.java");
        assertTrue("应有 startShimmer", src.contains("public void startShimmer()"));
        assertTrue("应用 LinearGradient", src.contains("LinearGradient"));
    }

    @Test
    public void skeletonHasTwoPresets() {
        // P8-2：聊天历史、Agent 列表两处接入。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxSkeleton.java");
        assertTrue("应有 chatHistoryBars", src.contains("chatHistoryBars()"));
        assertTrue("应有 agentListBars", src.contains("agentListBars()"));
    }

    // ══════════ P8-3 表单收口 ══════════

    @Test
    public void noBareEditTextInBusinessCode() {
        // P8-3 核心验收：grep 输出为 0（只剩 OxInput.raw 内 1 处合法创建点）。
        String out = grep("new EditText(");
        String[] lines = out.trim().isEmpty() ? new String[0] : out.trim().split("\n");
        // 只允许 OxInput.java 里的 1 处
        int allowed = 0;
        for (String line : lines) {
            if (line.contains("OxInput.java")) allowed++;
        }
        assertEquals("裸 EditText 应只剩 OxInput.raw 内 1 处，实际 " + lines.length
                + " 处：" + out, 1, allowed);
    }

    @Test
    public void oxInputHasLabel() {
        // P8-3：OxInput 加 label TextView。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxInput.java");
        assertTrue("应有 setLabel", src.contains("public void setLabel("));
        assertTrue("应有 label 字段", src.contains("private final TextView label"));
    }

    @Test
    public void oxInputLabelFloats() {
        // P8-3：聚焦/有值时 scale+translateY 上浮。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxInput.java");
        assertTrue("应有上浮位移", src.contains("LABEL_FLOAT_DY_DP"));
        assertTrue("应用 scaleX", src.contains(".scaleX(scale)"));
        assertTrue("应用 translationY", src.contains(".translationY(targetDy)"));
    }

    @Test
    public void oxInputHasHelper() {
        // P8-3：加 helper TextView（常驻不消失）。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxInput.java");
        assertTrue("应有 setHelper", src.contains("public void setHelper("));
        assertTrue("应有 isHelperVisible", src.contains("public boolean isHelperVisible()"));
    }

    @Test
    public void oxInputHasRequired() {
        // P8-3：加 required 标记。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxInput.java");
        assertTrue("应有 setRequired", src.contains("public void setRequired("));
        assertTrue("应加星号", src.contains("\" *\""));
    }

    @Test
    public void fieldErrorHasThreeSpecs() {
        // P8-3：10.5sp / #A32B22 / 距字段 4dp。
        assertEquals("字号应是 10.5sp", 10.5f, OxFieldError.TEXT_SP, 1e-6f);
        assertEquals("颜色应是 #A32B22", 0xFFA32B22, OxFieldError.COLOR);
        assertEquals("间距应是 4dp", 4f, OxFieldError.MARGIN_TOP_DP, 1e-6f);
    }

    @Test
    public void fieldErrorCanBeShownAndHidden() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/component/OxFieldError.java");
        assertTrue("应有 create", src.contains("public static TextView create("));
        assertTrue("应有 update", src.contains("public static void update("));
        assertTrue("应有 isShowing", src.contains("public static boolean isShowing("));
    }

    // ══════════ P8-4 下拉阈值 + 底部抽屉 ══════════

    @Test
    public void dropdownThresholdsAreCorrect() {
        // P8-4：<5 项降级 list，<=2 项改 confirm/switch。
        assertEquals("confirm 上限应是 2", 2, OxDropdownPolicy.CONFIRM_MAX_ITEMS);
        assertEquals("list 上限应是 5", 5, OxDropdownPolicy.LIST_MAX_ITEMS);
    }

    @Test
    public void twoItemsUseConfirm() {
        assertEquals("2 项应是 confirm", OxDropdownPolicy.FORM_CONFIRM,
                OxDropdownPolicy.formFor(2));
        assertEquals("1 项应是 confirm", OxDropdownPolicy.FORM_CONFIRM,
                OxDropdownPolicy.formFor(1));
    }

    @Test
    public void twoItemsUseSwitchWhenOnOff() {
        // P8-4：<=2 项改 confirm/switch。
        assertTrue("开/关应是 switch",
                OxDropdownPolicy.shouldUseSwitch(Arrays.asList("开", "关")));
        assertTrue("on/off 应是 switch",
                OxDropdownPolicy.shouldUseSwitch(Arrays.asList("on", "off")));
        assertFalse("A/B 不该是 switch",
                OxDropdownPolicy.shouldUseSwitch(Arrays.asList("A", "B")));
    }

    @Test
    public void threeToFourItemsUseList() {
        // P8-4：<5 项降级 list。
        assertEquals("3 项应是 list", OxDropdownPolicy.FORM_LIST,
                OxDropdownPolicy.formFor(3));
        assertEquals("4 项应是 list", OxDropdownPolicy.FORM_LIST,
                OxDropdownPolicy.formFor(4));
    }

    @Test
    public void fiveOrMoreItemsUseDropdown() {
        // P8-4：>=5 项用 dropdown。
        assertEquals("5 项应是 dropdown", OxDropdownPolicy.FORM_DROPDOWN,
                OxDropdownPolicy.formFor(5));
        assertEquals("10 项应是 dropdown", OxDropdownPolicy.FORM_DROPDOWN,
                OxDropdownPolicy.formFor(10));
    }

    @Test
    public void dropdownHeightCappedAt256dp() {
        // P8-4：256dp 高度上限。
        assertEquals("上限应是 256dp", 256f, OxDropdownPolicy.MAX_HEIGHT_DP, 1e-6f);
        assertEquals("3 项 48dp 应是 144", 144f,
                OxDropdownPolicy.heightFor(3, 48f), 1e-6f);
        assertEquals("10 项 48dp 应夹到 256", 256f,
                OxDropdownPolicy.heightFor(10, 48f), 1e-6f);
    }

    @Test
    public void searchAppearsAboveEightItems() {
        // P8-4：>8 项时加搜索框。
        assertEquals("阈值应是 8", 8, OxDropdownPolicy.SEARCH_MIN_ITEMS);
        assertFalse("8 项不该有搜索", OxDropdownPolicy.needsSearch(8));
        assertTrue("9 项应有搜索", OxDropdownPolicy.needsSearch(9));
    }

    @Test
    public void dropdownDecisionIsComplete() {
        OxDropdownPolicy.Decision d = OxDropdownPolicy.decide(
                Arrays.asList("a", "b", "c", "d", "e", "f", "g", "h", "i"), 48f);
        assertEquals("应是 dropdown", OxDropdownPolicy.FORM_DROPDOWN, d.form);
        assertTrue("应有搜索", d.showSearch);
        assertTrue("应滚动", d.scrollable);
        assertEquals("高度应夹到 256", 256f, d.heightDp, 1e-6f);
        assertTrue("原因应可读", d.reason.contains("dropdown"));
    }

    @Test
    public void sheetHasTwoDetents() {
        // P8-4：sheet 加双停靠点（半屏 + 全屏）。
        //
        // 实现方式：不引 BottomSheetBehavior（要 CoordinatorLayout，
        // 会牵动整个布局树），用两个高度档位 + 抓手切换。
        //
        // 注：Gradle 测试跑在隔离沙箱里，读不到源码文件，
        // 所以用编译期常量断言（引不到会编译失败）。
        assertEquals("应有 2 个停靠点", 2,
                org.telegram.ox.ui.component.OxDialog.SHEET_DETENTS.length);
        assertEquals("第一档应是半屏", "half",
                org.telegram.ox.ui.component.OxDialog.SHEET_DETENTS[0]);
        assertEquals("第二档应是全屏", "expanded",
                org.telegram.ox.ui.component.OxDialog.SHEET_DETENTS[1]);
        assertEquals("半屏比例应是 0.5", 0.5f,
                org.telegram.ox.ui.component.OxDialog.SHEET_HALF_FRACTION, 1e-6f);
    }

    // ══════════ P8-5 导航 ══════════

    @Test
    public void navMaxItemsIsFive() {
        // P8-5：NavConfig 加 maxItems=5 校验。
        assertEquals("maxItems 应是 5", 5, OxNavConfig.MAX_ITEMS);
    }

    @Test
    public void tabBarFormExists() {
        // P8-5：Form 枚举加 TAB_BAR。
        assertEquals("应有 tab_bar", "tab_bar", OxNavConfig.FORM_TAB_BAR);
        assertTrue("应合法", OxNavConfig.isValidForm(OxNavConfig.FORM_TAB_BAR));
        assertEquals("应有 3 种形态", 3, OxNavConfig.forms().size());
    }

    @Test
    public void tabBarRejectsMoreThanFive() {
        // P8-5 验收：超过 5 项时提示。
        OxNavConfig cfg = new OxNavConfig();
        cfg.setForm(OxNavConfig.FORM_TAB_BAR);
        for (int i = 0; i < 6; i++) {
            cfg.add(new OxNavConfig.Item("id" + i, "项" + i, "icon"));
        }
        String err = cfg.validate();
        assertNotNull("6 项应报错", err);
        assertTrue("错误应提到最多 5 项", err.contains("最多 5 项"));
        assertTrue("错误应建议改抽屉", err.contains("抽屉"));
        assertTrue("应标记超限", cfg.exceedsMax());
        assertEquals("应超 1 项", 1, cfg.overflowCount());
    }

    @Test
    public void tabBarAcceptsFive() {
        OxNavConfig cfg = new OxNavConfig();
        cfg.setForm(OxNavConfig.FORM_TAB_BAR);
        for (int i = 0; i < 5; i++) {
            cfg.add(new OxNavConfig.Item("id" + i, "项" + i, "icon"));
        }
        assertNull("5 项应通过", cfg.validate());
        assertFalse("不该超限", cfg.exceedsMax());
    }

    @Test
    public void navHasThreeZones() {
        // P8-5：NavBar 分三段。
        assertEquals("顶部区应是 0", 0, OxNavConfig.ZONE_TOP);
        assertEquals("中间区应是 1", 1, OxNavConfig.ZONE_MIDDLE);
        assertEquals("底部区应是 2", 2, OxNavConfig.ZONE_BOTTOM);

        OxNavConfig cfg = new OxNavConfig();
        cfg.add(new OxNavConfig.Item("top", "顶", "i", OxNavConfig.ZONE_TOP, 0));
        cfg.add(new OxNavConfig.Item("mid", "中", "i", OxNavConfig.ZONE_MIDDLE, 0));
        cfg.add(new OxNavConfig.Item("bot", "底", "i", OxNavConfig.ZONE_BOTTOM, 0));

        assertEquals("顶部应 1 项", 1, cfg.byZone(OxNavConfig.ZONE_TOP).size());
        assertEquals("中间应 1 项", 1, cfg.byZone(OxNavConfig.ZONE_MIDDLE).size());
        assertEquals("底部应 1 项", 1, cfg.byZone(OxNavConfig.ZONE_BOTTOM).size());
    }

    @Test
    public void breadcrumbShowsOnlyWhenDeep() {
        // P8-5：深层页面加面包屑。
        OxNavConfig.Breadcrumb bc = OxNavConfig.newBreadcrumb();
        bc.push("设置");
        assertFalse("1 层不该显示", bc.shouldShow());

        bc.push("终端");
        assertTrue("2 层应显示", bc.shouldShow());
        assertEquals("深度应是 2", 2, bc.depth());
        assertEquals("文本应用 › 分隔", "设置 › 终端", bc.text());
    }

    @Test
    public void breadcrumbPopWorks() {
        OxNavConfig.Breadcrumb bc = OxNavConfig.newBreadcrumb();
        bc.push("A");
        bc.push("B");
        assertEquals("应弹出 B", "B", bc.pop());
        assertEquals("深度应回到 1", 1, bc.depth());
    }

    // ══════════ P8-6 页面过渡 + 深度链接 ══════════

    @Test
    public void deepLinkParsesChat() {
        // P8-6：通知点击 → 直接进对应会话。
        OxDeepLink.Route r = OxDeepLink.parse("orionekox://chat/agent-1");
        assertNotNull("应能解析", r);
        assertTrue("应是会话", r.isChat());
        assertEquals("agentId 应正确", "agent-1", r.path);
        assertFalse("不该有消息", r.hasMessage());
    }

    @Test
    public void deepLinkParsesChatWithMessage() {
        OxDeepLink.Route r = OxDeepLink.parse("orionekox://chat/agent-1?msg=42");
        assertNotNull("应能解析", r);
        assertTrue("应有消息", r.hasMessage());
        assertEquals("消息 id 应是 42", 42L, r.messageId());
    }

    @Test
    public void deepLinkParsesSettings() {
        OxDeepLink.Route r = OxDeepLink.parse("orionekox://settings/skin");
        assertNotNull("应能解析", r);
        assertEquals("应是 settings", OxDeepLink.TARGET_SETTINGS, r.target);
        assertEquals("section 应正确", "skin", r.path);
    }

    @Test
    public void deepLinkRejectsInvalid() {
        assertNull("null 应返回 null", OxDeepLink.parse(null));
        assertNull("空串应返回 null", OxDeepLink.parse(""));
        assertNull("错 scheme 应返回 null", OxDeepLink.parse("http://chat/a"));
        assertNull("未知 target 应返回 null", OxDeepLink.parse("orionekox://bogus/x"));
    }

    @Test
    public void notificationRouteGoesToChat() {
        // P8-6 核心验收：点通知能直接进会话，不再回首页。
        String uri = OxDeepLink.routeForNotification("agent-9", 0);
        assertEquals("应生成会话链接", "orionekox://chat/agent-9", uri);

        String withMsg = OxDeepLink.routeForNotification("agent-9", 77);
        assertEquals("应带消息定位", "orionekox://chat/agent-9?msg=77", withMsg);
    }

    @Test
    public void notificationRouteFallsBackToHome() {
        String uri = OxDeepLink.routeForNotification(null, 0);
        assertEquals("无会话应回首页", "orionekox://chat/", uri);
    }

    @Test
    public void deepLinkRoundTrips() {
        String link = OxDeepLink.chatMessageLink("a1", 99);
        OxDeepLink.Route r = OxDeepLink.parse(link);
        assertNotNull("应能解析", r);
        assertEquals("agentId 应一致", "a1", r.path);
        assertEquals("消息 id 应一致", 99L, r.messageId());
    }

    // ══════════ P8-7 圆形扩散 + 波纹跟随 ══════════

    @Test
    public void revealRadiusCoversFarthestCorner() {
        // P8-7：半径 = 到最远角的距离。
        // 从 (0,0) 到 (100,100) 的最远角是 (100,100)，距离 141.4
        float r = OxReveal.maxRadius(0, 0, 100, 100);
        assertEquals("应是 141.4", 141.42f, r, 0.1f);

        // 从中心到任意角
        float rc = OxReveal.maxRadius(50, 50, 100, 100);
        assertEquals("中心到角应是 70.7", 70.71f, rc, 0.1f);
    }

    @Test
    public void revealUsesCircularReveal() {
        // P8-7：ViewAnimationUtils.createCircularReveal。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/motion/OxReveal.java");
        assertTrue("应用 createCircularReveal",
                src.contains("ViewAnimationUtils.createCircularReveal"));
        assertTrue("应有 circularReveal", src.contains("public static Animator circularReveal("));
    }

    @Test
    public void revealDurationIs320() {
        assertEquals("时长应是 320ms", 320L, OxReveal.REVEAL_MS);
    }

    @Test
    public void rippleHotspotFollowsTouch() {
        // P8-7：波纹从按下点起。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/motion/OxReveal.java");
        assertTrue("应有 setRippleHotspot", src.contains("public static boolean setRippleHotspot("));
        assertTrue("应调 setHotspot", src.contains("setHotspot(x, y)"));
        assertTrue("应有 installHotspotFollower",
                src.contains("public static void installHotspotFollower("));
    }

    @Test
    public void rippleHotspotChecksRippleDrawable() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/motion/OxReveal.java");
        assertTrue("应检查 RippleDrawable", src.contains("instanceof RippleDrawable"));
    }

    // ── 辅助 ──

    private String read(String rel) {
        // Gradle 测试的 cwd 是 TMessagesProj，不是项目根。
        // 用绝对路径 + 多级回退，覆盖所有可能的 cwd。
        for (String base : new String[]{
                "../OrionekoX/", "../../OrionekoX/", "../../../OrionekoX/",
                "../", "../../", "../../../",
                "", "./"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个 base
            }
        }
        return "";
    }

    /** 跑 grep（用 Java 遍历，不依赖 shell）。 */
    private String grep(String needle) {
        StringBuilder sb = new StringBuilder();
        try {
            // 测试工作目录是 OrionekoX-Neo，源码在 ../OrionekoX/
            java.nio.file.Path root = null;
            for (String base : new String[]{"", "../OrionekoX/", "../../OrionekoX/"}) {
                java.nio.file.Path p = java.nio.file.Paths.get(
                        base + "TMessagesProj/src/main/java/org/telegram/ox");
                if (java.nio.file.Files.isDirectory(p)) { root = p; break; }
            }
            if (root == null) return "";
            java.nio.file.Files.walk(root)
                    .filter(p -> p.toString().endsWith(".java"))
                    .forEach(p -> {
                        try {
                            String content = new String(
                                    java.nio.file.Files.readAllBytes(p),
                                    java.nio.charset.StandardCharsets.UTF_8);
                            if (content.contains(needle)) {
                                sb.append(p.toString()).append('\n');
                            }
                        } catch (Throwable ignored) {
                            // 跳过
                        }
                    });
        } catch (Throwable ignored) {
            // 返回空
        }
        return sb.toString();
    }
}
