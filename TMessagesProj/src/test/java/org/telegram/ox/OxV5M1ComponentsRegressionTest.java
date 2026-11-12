package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotEquals;
import static org.junit.Assert.assertTrue;

import org.junit.Test;
import org.telegram.ox.ui.icon.OxProviderIcons;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

/**
 * v5 M1 共用组件、返回标签、Provider 图标与聊天三胶囊回归测试（Q3=A / Q5=A / D01=A / D02 / M1.2 / M1.8 / M4.4 / M4.5）。
 */
public class OxV5M1ComponentsRegressionTest {

    private static String readSrc(String rel) throws Exception {
        for (String prefix : new String[]{"", "../", "../../"}) {
            java.nio.file.Path p = Paths.get(prefix + rel);
            if (Files.isRegularFile(p)) {
                return new String(Files.readAllBytes(p), StandardCharsets.UTF_8);
            }
        }
        throw new IllegalStateException("missing source file: " + rel);
    }

    @Test
    public void providerIconsMapKnownModelsAndGuardLookalikeNames() {
        for (OxProviderPreset p : OxProviderPreset.ALL) {
            assertNotEquals(p.id + " 必须绑定有效矢量图标资源", 0, p.iconRes);
        }

        assertEquals("deepseek", OxProviderIcons.presetForModel("deepseek-v4.1-flash", null).id);
        assertEquals("anthropic", OxProviderIcons.presetForModel("claude-sonnet-5", null).id);
        assertEquals("anthropic", OxProviderIcons.presetForModel("anthropic/claude-sonnet-5", "openrouter").id);
        assertEquals("openai", OxProviderIcons.presetForModel("gpt-5.5", null).id);
        assertEquals("gemini", OxProviderIcons.presetForModel("gemini-3.8-flash", null).id);
        assertEquals("qwen", OxProviderIcons.presetForModel("qwen3-max", null).id);
        assertEquals("moonshot", OxProviderIcons.presetForModel("kimi-k3", null).id);
        assertEquals("zhipu", OxProviderIcons.presetForModel("glm-5", null).id);
        assertEquals("xai", OxProviderIcons.presetForModel("grok-3", null).id);

        // 故意注入近似但非官方前缀或空值，不得误判为某家品牌商标
        assertEquals("custom", OxProviderIcons.presetForModel("claudette-local-7b", null).id);
        assertEquals("custom", OxProviderIcons.presetForModel("unknown-private-model", null).id);
        assertEquals("custom", OxProviderIcons.presetForModel("", null).id);
        assertEquals("custom", OxProviderIcons.presetForModel(null, null).id);

        // 近黑单色矢量在深色表面必须标记提亮
        assertTrue(OxProviderIcons.needsLightTintOnDark("moonshot"));
        assertTrue(OxProviderIcons.needsLightTintOnDark("xai"));
        assertTrue(OxProviderIcons.needsLightTintOnDark("ollama"));
        assertTrue(OxProviderIcons.needsLightTintOnDark("opencode"));
        assertFalse(OxProviderIcons.needsLightTintOnDark("deepseek"));
        assertFalse(OxProviderIcons.needsLightTintOnDark("openai"));
    }

    @Test
    public void switchUnificationAndSingleClickHostGuard() throws Exception {
        String rowsSrc = readSrc("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxRows.java");
        assertTrue("OxRows.Switch 必须复用唯一 OxSwitch.TrackView 动画内核",
                rowsSrc.contains("OxSwitch.TrackView"));
        assertFalse("OxRows.Switch 不得残留旧 Gravity.END 瞬跳滑块实现",
                rowsSrc.contains("Gravity.END : Gravity.START"));
        assertTrue("switchRow 必须禁用内部子开关独立点击，防止整行与局部双重触发",
                rowsSrc.contains("sw.setClickable(false)"));
    }

    @Test
    public void backNavigationHasNoCircleAndChatUsesSingleTopPillAndThreeBottomCapsules() throws Exception {
        String stylerSrc = readSrc("TMessagesProj/src/main/java/org/telegram/ox/ui/shell/OxMaterialStyler.java");
        assertTrue("OxMaterialStyler 必须保持 back 按钮无圆圈背景",
                stylerSrc.contains("view.setBackground(null)"));
        assertFalse("OxMaterialStyler 不得再把 back 归入圆形按钮集合",
                stylerSrc.contains("boolean button = back ||"));

        String chatSrc = readSrc("TMessagesProj/src/main/java/org/telegram/ox/ui/chat/OxChatView.java");
        assertTrue("聊天页现代材质必须将玻璃胶囊应用到整体 headerPill",
                chatSrc.contains("OxMaterial.apply(headerPill, headerSpec"));
        assertTrue("聊天底部必须将 input 与 emojiBtn 收拢进同一 inputPill 维持三胶囊",
                chatSrc.contains("inputPill.addView(input")
                        && chatSrc.contains("inputPill.addView(emojiBtn")
                        && chatSrc.contains("composer.addView(inputPill"));
    }
}
