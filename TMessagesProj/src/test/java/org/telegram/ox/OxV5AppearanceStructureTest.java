package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

/**
 * M5.16：外观整理。
 *
 * <p>验收：材质/可读性/光学归现代材质子页；皮肤与微调保持已定导航；不是另造结构；
 * 关闭现代材质要能恢复传统外观（阴影与底色）。
 */
public class OxV5AppearanceStructureTest {

    private static String src(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    @Test
    public void materialOpticsLiveInTheirOwnPage() throws Exception {
        String settings = src("src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        int material = settings.indexOf("private void buildMaterial(");
        assertTrue(material > 0);
        String page = settings.substring(material, Math.min(settings.length(), material + 6000));
        assertTrue("现代材质开关", page.contains("现代材质"));
        assertTrue("可读性与光学分组", page.contains("可读性与光学"));
        assertTrue("减少透明", page.contains("减少透明"));
        assertTrue("增强对比", page.contains("增强对比"));
        assertTrue("减少动态", page.contains("减少动态"));
        // 外观主页只留入口，不重复第二份
        int look = settings.indexOf("private void buildLook(");
        String lookPage = settings.substring(look, Math.min(settings.length(), look + 2000));
        assertTrue("外观主页有材质入口", lookPage.contains("现代材质与光学"));
        assertFalse("外观主页不再重复整组材质行", lookPage.contains("背景折射"));
    }

    @Test
    public void skinAndTuneKeepTheirNavigation() throws Exception {
        String settings = src("src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        int look = settings.indexOf("private void buildLook(");
        String page = settings.substring(look, Math.min(settings.length(), look + 4000));
        assertTrue("皮肤编辑入口保留", page.contains("皮肤"));
        assertTrue("微调入口保留", page.contains("微调") || page.contains("tune"));
    }

    @Test
    public void turningMaterialOffRestoresLegacyLook() throws Exception {
        String chat = src("src/main/java/org/telegram/ox/ui/chat/OxChatView.java");
        int legacy = chat.indexOf("private void applyStyle()");
        assertTrue(legacy > 0);
        int modern = chat.indexOf("private void applyModernStyle()", legacy);
        String legacyBody = chat.substring(legacy, modern);
        // 传统分支必须重新应用输入区形态（底色 + 阴影），否则关掉材质后输入区还是扁平的
        assertTrue("传统分支要调 applyComposerForm", legacyBody.contains("applyComposerForm();"));
        assertTrue("顶栏传统阴影仍在", legacyBody.contains("HEADER_SHADOW_DY"));
        // 现代分支要清零 elevation
        int modernAt = chat.indexOf("private void applyModernStyle()");
        String modernBody = chat.substring(modernAt, Math.min(chat.length(), modernAt + 4000));
        assertTrue("现代分支清零阴影", modernBody.contains("setElevation(0)"));
    }

    @Test
    public void opticsSettingsAreActuallyConsumed() throws Exception {
        String optics = src("src/main/java/org/telegram/ox/ui/shell/OxOpticsPolicy.java");
        assertTrue("高质量光学被策略消费", optics.contains("isHighQualityOptics()"));
        String scene = src("src/main/java/org/telegram/ox/ui/shell/OxMaterialScene.java");
        assertTrue("壁纸强度被场景消费", scene.contains("getWallpaperStrength"));
        String chat = src("src/main/java/org/telegram/ox/ui/chat/OxChatView.java");
        assertTrue("减少动态被聊天页消费", chat.contains("isReducedMotion()"));
        assertTrue("玻璃调校被消费", chat.contains("getMaterialStudy()"));
    }
}
