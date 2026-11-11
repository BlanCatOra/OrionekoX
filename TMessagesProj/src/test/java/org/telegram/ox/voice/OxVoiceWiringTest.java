package org.telegram.ox.voice;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.util.ArrayList;
import java.util.List;

/**
 * P6 接线：vocal events 剥离真的接进消息渲染了。
 *
 * <p><b>为什么需要这个测试</b>：v4 P6 写了 {@code OxVoiceMessageSender} 的
 * {@code stripVocalEvents} / {@code extractVocalEvents} / {@code KNOWN_VOCALS}（10 种），
 * 但一处都没被调用。模型输出里的 {@code [笑]} 会原样显示给用户——
 * 那是给 TTS 的标记，不是给人看的文字。
 */
public class OxVoiceWiringTest {

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个
            }
        }
        return "";
    }

    @Test
    public void richTextViewStripsVocals() {
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/chat/RichTextView.java");
        if (src.isEmpty()) return;
        assertTrue("应调 stripVocalEvents",
                src.contains("OxVoiceMessageSender\n                    .stripVocalEvents"));
        assertTrue("应检查 vocals 非空",
                src.contains("!vocals.isEmpty()"));
        assertTrue("应 catch 异常",
                src.contains("catch (Throwable ignored)"));
    }

    @Test
    public void stripRemovesKnownVocals() {
        // 运行期：已知 vocal event 应被剥离
        List<String> vocals = new ArrayList<>();
        String out = OxVoiceMessageSender.stripVocalEvents("好开心[笑]真的", vocals);
        assertEquals("应剥离标记", "好开心真的", out);
        assertEquals("应识别 1 个", 1, vocals.size());
        assertEquals("应是「笑」", "笑", vocals.get(0));
    }

    @Test
    public void stripKeepsUnknownBrackets() {
        // 运行期：不认识的方括号内容原样保留
        List<String> vocals = new ArrayList<>();
        String out = OxVoiceMessageSender.stripVocalEvents("见[附录A]", vocals);
        assertEquals("应保留未知括号", "见[附录A]", out);
        assertTrue("不该识别为 vocal", vocals.isEmpty());
    }

    @Test
    public void stripHandlesAllKnownVocals() {
        // 运行期：10 种已知 vocal 都能剥
        for (String v : OxVoiceMessageSender.knownVocals()) {
            List<String> out = new ArrayList<>();
            String stripped = OxVoiceMessageSender.stripVocalEvents(
                    "前[" + v + "]后", out);
            assertEquals("「" + v + "」应被剥离", "前后", stripped);
            assertFalse("「" + v + "」应被识别", out.isEmpty());
        }
    }

    @Test
    public void knownVocalsHasTen() {
        assertEquals("应有 10 种", 10, OxVoiceMessageSender.knownVocals().size());
        assertTrue("应含笑", OxVoiceMessageSender.knownVocals().contains("笑"));
        assertTrue("应含叹气", OxVoiceMessageSender.knownVocals().contains("叹气"));
        assertTrue("应含停顿", OxVoiceMessageSender.knownVocals().contains("停顿"));
    }

    @Test
    public void stripHandlesNullAndEmpty() {
        List<String> out = new ArrayList<>();
        assertEquals("null 应返回空串", "",
                OxVoiceMessageSender.stripVocalEvents(null, out));
        assertEquals("空串应返回空串", "",
                OxVoiceMessageSender.stripVocalEvents("", out));
    }
}
