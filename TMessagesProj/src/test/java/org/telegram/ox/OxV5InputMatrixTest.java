package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

/**
 * M2.12：输入类型与安全键盘矩阵。
 *
 * <p>字段清单与规则（Q2=A）：
 * <ul>
 *   <li>终端普通命令输入：非密码、无联想、禁自动填充；只有点「密码模式」才附加密码变体；</li>
 *   <li>API Key / Token / 容器密码：单行掩码 + 显隐切换 + 禁自动填充；</li>
 *   <li>隐私开关只影响「是否请求系统安全键盘」，不冒充能关闭系统保护。</li>
 * </ul>
 */
public class OxV5InputMatrixTest {

    private static String src(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    @Test
    public void terminalCommandInputIsNotPasswordVariation() throws Exception {
        String view = src("src/main/java/org/telegram/ox/ui/terminal/OxTerminalView.java");
        int at = view.indexOf("inputField.setInputType(");
        assertTrue("终端命令框应有输入类型设置", at > 0);
        String region = view.substring(at, Math.min(view.length(), at + 200));
        assertFalse("常规命令输入不能带 VISIBLE_PASSWORD",
                region.contains("TYPE_TEXT_VARIATION_VISIBLE_PASSWORD"));
        assertTrue("常规命令输入应无联想", region.contains("TYPE_TEXT_FLAG_NO_SUGGESTIONS"));
        assertTrue("命令框要禁自动填充",
                view.contains("IMPORTANT_FOR_AUTOFILL_NO"));
    }

    @Test
    public void terminalPasswordModeGatesSecureKeyboardRequest() throws Exception {
        String view = src("src/main/java/org/telegram/ox/ui/terminal/OxTerminalView.java");
        int at = view.indexOf("public void togglePasswordMode()");
        assertTrue(at > 0);
        String region = view.substring(at, Math.min(view.length(), at + 900));
        assertTrue("密码模式一定上掩码", region.contains("PasswordTransformationMethod"));
        assertTrue("只有开启隐私开关才请求系统安全键盘",
                region.contains("isSecureKeyboardEnabled()"));
        String screen = src("src/main/java/org/telegram/ox/ui/terminal/OxTerminalScreen.java");
        int screenAt = screen.indexOf("onCreateInputConnection");
        String screenRegion = screen.substring(screenAt, Math.min(screen.length(), screenAt + 700));
        assertTrue("IME 输入类型同样要受密码模式与开关约束",
                screenRegion.contains("passwordMode")
                        && screenRegion.contains("isSecureKeyboardEnabled()"));
    }

    @Test
    public void secretFieldsShareOneImplementation() throws Exception {
        String secret = src("src/main/java/org/telegram/ox/ui/component/OxSecretInput.java");
        assertTrue("掩码", secret.contains("PasswordTransformationMethod"));
        assertTrue("无联想", secret.contains("TYPE_TEXT_FLAG_NO_SUGGESTIONS"));
        assertTrue("禁自动填充", secret.contains("IMPORTANT_FOR_AUTOFILL_NO"));
        assertTrue("系统安全键盘只在开启时请求",
                secret.contains("isSecureKeyboardEnabled()"));
        // 接入表单与终端密码都应复用该实现
        String config = src("src/main/java/org/telegram/ox/ui/chat/OxAgentConfig.java");
        assertTrue(config.contains("OxSecretInput.harden"));
        String onboarding = src("src/main/java/org/telegram/ox/ui/onboarding/OxOnboardingOxView.java");
        assertTrue(onboarding.contains("OxSecretInput.harden"));
        String settings = src("src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        assertTrue(settings.contains("OxSecretInput.harden"));
    }

    @Test
    public void privacyToggleDoesNotClaimToDisableSystemProtection() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        // 开关文案必须是「请求系统安全键盘」，不能写成「关闭安全键盘」
        assertTrue(s.contains("敏感字段请求系统安全键盘"));
        assertFalse("不能宣称 App 能关掉系统安全键盘", s.contains("关闭系统安全键盘"));
    }

    @Test
    public void keyFieldHasRevealToggleInEveryEntry() throws Exception {
        String config = src("src/main/java/org/telegram/ox/ui/chat/OxAgentConfig.java");
        assertTrue("配置页 Key 有显隐", config.contains("OxSecretInput.bindReveal")
                || config.contains("rowWithReveal"));
        String onboarding = src("src/main/java/org/telegram/ox/ui/onboarding/OxOnboardingOxView.java");
        assertTrue("引导页 Key 与局域网 Token 都有显隐",
                onboarding.contains("OxSecretInput.bindReveal")
                        || onboarding.contains("rowWithReveal"));
        String settings = src("src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        assertTrue("终端密码框也有显隐", settings.contains("OxSecretInput.bindReveal"));
    }
}
