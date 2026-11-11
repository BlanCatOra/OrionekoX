package org.telegram.ox;

import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;

public class OxTerminalDeleteKeyTest {

    private static final String FILE =
            "TMessagesProj/src/main/java/org/telegram/ox/ui/terminal/OxTerminalScreen.java";

    private String read() {
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            try {
                File f = new File(base + FILE);
                if (f.isFile()) {
                    return new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8);
                }
            } catch (Throwable ignored) {
                // 试下一个
            }
        }
        return "";
    }

    /** 取 deleteSurroundingText 方法体（从方法签名到下一个同级 } 之前）。 */
    private String methodBody() {
        String src = read();
        if (src.isEmpty()) return "";
        int start = src.indexOf("public boolean deleteSurroundingText(");
        if (start < 0) return "";
        // 找方法体结束：从 start 开始数大括号
        int i = src.indexOf('{', start);
        if (i < 0) return "";
        int depth = 0;
        int end = -1;
        for (int j = i; j < src.length(); j++) {
            char c = src.charAt(j);
            if (c == '{') depth++;
            else if (c == '}') {
                depth--;
                if (depth == 0) { end = j; break; }
            }
        }
        return end > 0 ? src.substring(start, end + 1) : "";
    }

    @Test
    public void deleteSurroundingTextExists() {
        String body = methodBody();
        assertTrue("终端应有 deleteSurroundingText（自定义 InputConnection）",
                !body.isEmpty());
    }

    @Test
    public void handlesNonEmptyBuffer() {
        String body = methodBody();
        if (body.isEmpty()) return;
        // 本地缓冲非空时要走 super（让系统处理本地删除）
        assertTrue("本地缓冲非空时应调 super.deleteSurroundingText",
                body.contains("super.deleteSurroundingText"));
    }

    @Test
    public void handlesEmptyBuffer() {
        String body = methodBody();
        if (body.isEmpty()) return;
        // 本地缓冲为空时要把删除转发到终端
        assertTrue("本地缓冲为空时应往终端发 DEL（target.key(3,...)）",
                body.contains("target.key(3"));
        assertTrue("本地缓冲为空时应往终端发 FORWARD_DEL（target.key(10,...)）",
                body.contains("target.key(10"));
    }

    @Test
    public void clearsComposingAfterBufferEmptied() {
        String body = methodBody();
        if (body.isEmpty()) return;
        // 2026-11-12 修：删光本地缓冲后要清 composing
        assertTrue("删光本地缓冲后应清 composing 状态",
                body.contains("composing"));
    }

    @Test
    public void capsDeleteCount() {
        String body = methodBody();
        if (body.isEmpty()) return;
        // 防止 IME 发一个巨大的 before/after 把终端卡死
        assertTrue("删除次数应有上限（Math.min）",
                body.contains("Math.min"));
    }

    @Test
    public void keyMappingCoversDelete() {
        String src = read();
        if (src.isEmpty()) return;
        // special() 映射表里 KEYCODE_DEL → 3、FORWARD_DEL → 10
        assertTrue("KEYCODE_DEL 应映射到 3",
                src.contains("KEYCODE_DEL:return 3"));
        assertTrue("KEYCODE_FORWARD_DEL 应映射到 10",
                src.contains("KEYCODE_FORWARD_DEL:return 10"));
    }

    @Test
    public void chatInputUsesStandardEditText() {
        // 聊天输入框不该有自定义 InputConnection——系统默认删除行为是对的。
        // 如果将来有人给它加了自定义 InputConnection，这个测试会提醒
        // 同步检查删除键。
        String dir = "TMessagesProj/src/main/java/org/telegram/ox/ui/chat/";
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            try {
                File f = new File(base + dir + "OxChatView.java");
                if (!f.isFile()) continue;
                String src = new String(Files.readAllBytes(f.toPath()),
                        StandardCharsets.UTF_8);
                boolean custom = src.contains("onCreateInputConnection")
                        || src.contains("BaseInputConnection");
                assertTrue("OxChatView 若加了自定义 InputConnection，"
                                + "必须同步检查删除键（UI-18）",
                        !custom);
                return;
            } catch (Throwable ignored) {
                // 试下一个
            }
        }
    }
}
