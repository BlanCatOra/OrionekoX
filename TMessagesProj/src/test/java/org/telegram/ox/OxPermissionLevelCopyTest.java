package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * C-04：每个权限等级都要有「能做什么 + 需要什么前提」。
 *
 * <p>照 Operit 的「动词 + 能做什么」和 DSH Go 的「连下载体积都写」，
 * 每一档都要说清怎么才能开起来。
 */
public class OxPermissionLevelCopyTest {

    @Test
    public void fourLevelsExist() {
        // M2.6：移除无实现支撑的 Root 档后共 4 档。
        assertTrue("应有 4 档", OxPermissionLevel.ALL.length == 4);
    }

    @Test
    public void everyLevelHasCan() {
        for (OxPermissionLevel.Level lv : OxPermissionLevel.ALL) {
            assertNotNull("等级 " + lv.id + " 缺少 can", lv.can);
            assertFalse("等级 " + lv.id + " 的 can 为空", lv.can.trim().isEmpty());
        }
    }

    @Test
    public void everyLevelHasCannot() {
        for (OxPermissionLevel.Level lv : OxPermissionLevel.ALL) {
            assertNotNull("等级 " + lv.id + " 缺少 cannot", lv.cannot);
            assertFalse("等级 " + lv.id + " 的 cannot 为空", lv.cannot.trim().isEmpty());
        }
    }

    @Test
    public void everyLevelHasRequires() {
        // C-04 核心要求：每档都要说「需要什么前提」。
        for (OxPermissionLevel.Level lv : OxPermissionLevel.ALL) {
            assertNotNull("等级 " + lv.id + " 缺少 requires", lv.requires);
            assertFalse("等级 " + lv.id + " 的 requires 为空", lv.requires.trim().isEmpty());
        }
    }

    @Test
    public void requiresUnder40Chars() {
        // C-04：说明文字不超过 40 字，超了说明这档该拆。
        for (OxPermissionLevel.Level lv : OxPermissionLevel.ALL) {
            assertTrue("等级 " + lv.id + " 的 requires 超过 40 字：" + lv.requires,
                    lv.requires.length() <= 40);
        }
    }

    @Test
    public void canUnder40Chars() {
        for (OxPermissionLevel.Level lv : OxPermissionLevel.ALL) {
            assertTrue("等级 " + lv.id + " 的 can 超过 40 字：" + lv.can,
                    lv.can.length() <= 40);
        }
    }

    @Test
    public void accessibilityMentionsSystemSettings() {
        // 无障碍要去系统设置里开，说明里要写。
        OxPermissionLevel.Level lv = find(OxPermissionLevel.ACCESSIBILITY);
        assertNotNull(lv);
        assertTrue("无障碍的 requires 应提系统设置：" + lv.requires,
                lv.requires.contains("系统设置") || lv.requires.contains("无障碍"));
    }

    @Test
    public void wirelessMentionsPairing() {
        // 无线调试要配对。
        OxPermissionLevel.Level lv = find(OxPermissionLevel.WIRELESS);
        assertNotNull(lv);
        assertTrue("无线调试的 requires 应提配对：" + lv.requires,
                lv.requires.contains("配对") || lv.requires.contains("无线调试"));
    }

    @Test
    public void rootLevelIsGone() {
        // M2.6：应用没有 root 执行通道，这一档已移除，文案里也不该再出现 root 承诺。
        for (OxPermissionLevel.Level lv : OxPermissionLevel.ALL) {
            assertFalse("不该再有 root 档", "root".equals(lv.id));
            assertFalse("不该承诺 root 能力", lv.can.contains("任意系统操作"));
        }
    }

    @Test
    public void deviceAdminMentionsActivation() {
        OxPermissionLevel.Level lv = find(OxPermissionLevel.DEVICE_ADMIN);
        assertNotNull(lv);
        assertTrue("设备管理员的 requires 应提激活：" + lv.requires,
                lv.requires.contains("激活") || lv.requires.contains("设备管理员"));
    }

    @Test
    public void standardMentionsNoExtraSteps() {
        // 普通权限不需要额外准备。
        OxPermissionLevel.Level lv = find(OxPermissionLevel.STANDARD);
        assertNotNull(lv);
        assertTrue("普通权限的 requires 应说明无需额外准备：" + lv.requires,
                lv.requires.contains("装完") || lv.requires.contains("首次"));
    }

    @Test
    public void onboardingRendersRequires() {
        // 权限页要把 requires 渲染出来，不能只显示 can。
        String src = read("ui/onboarding/OxOnboardingOxView.java");
        assertTrue("权限页应拼 can + requires", src.contains("lv.can + \"\\n\" + lv.requires"));
    }

    private OxPermissionLevel.Level find(String id) {
        for (OxPermissionLevel.Level lv : OxPermissionLevel.ALL) {
            if (lv.id.equals(id)) return lv;
        }
        return null;
    }

    private String read(String rel) {
        try {
            return new String(java.nio.file.Files.readAllBytes(
                    java.nio.file.Paths.get("src/main/java/org/telegram/ox/" + rel)),
                    java.nio.charset.StandardCharsets.UTF_8);
        } catch (Throwable t) {
            return "";
        }
    }
}
