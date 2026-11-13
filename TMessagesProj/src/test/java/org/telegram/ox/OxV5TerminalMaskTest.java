package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

/**
 * M2.12：终端输入语境的实测结论。
 *
 * <p>调查过程中试过「密码模式把回显换成圆点」，实测不成立：live 终端的字符是直接写进
 * PTY、由 shell 自己回显到输出区的，App 改不了那段回显；只要 shell 开着 echo，
 * 任何 App 侧掩码都只是把另一行字伪装起来，真实字符仍出现在终端正文里。
 *
 * <p>因此不做这个假开关，改为按真实行为约束：常规输入不带密码变体（避免系统安全键盘），
 * 密码提示时由 shell 自己关闭回显（sudo/su 默认行为），此时本来就没有明文。
 */
public class OxV5TerminalMaskTest {

    private static String src(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    @Test
    public void terminalRegularInputIsNotPasswordVariation() throws Exception {
        String view = src("src/main/java/org/telegram/ox/ui/terminal/OxTerminalView.java");
        int at = view.indexOf("inputField.setInputType(");
        String region = view.substring(at, Math.min(view.length(), at + 220));
        assertFalse("常规输入不能带 VISIBLE_PASSWORD", region.contains("VISIBLE_PASSWORD"));
        assertTrue("常规输入无联想", region.contains("TYPE_TEXT_FLAG_NO_SUGGESTIONS"));
    }

    @Test
    public void noFakeMaskSwitchIsShipped() throws Exception {
        String settings = src("src/main/java/org/telegram/ox/ui/settings/OxSettingsSubActivity.java");
        assertFalse("不做看起来能遮、实际遮不住的开关", settings.contains("密码输入掩码"));
        String mode = src("src/main/java/org/telegram/ox/OxMode.java");
        assertFalse("不留无效偏好", mode.contains("term_mask_input"));
    }

    @Test
    public void passwordHintInsertionStillRequiresEchoOff() throws Exception {
        String activity = src("src/main/java/org/telegram/ox/ui/terminal/OxTerminalActivity.java");
        assertTrue("短按密码键仍是插入已配置密码", activity.contains("OnAction.PASSWORD"));
        assertTrue("只在 shell 关闭回显时允许", activity.contains("echoEnabled()"));
    }
}
