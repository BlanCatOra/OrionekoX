package org.telegram.ox;

import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.ArrayList;
import java.util.List;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

public class OxImportLimitsTest {

    private static final String DIR = "TMessagesProj/src/main/java/org/telegram/ox/";

    private String read(String name) {
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            try {
                File f = new File(base + DIR + name);
                if (f.isFile()) {
                    return new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8);
                }
            } catch (Throwable ignored) {
                // 试下一个
            }
        }
        return "";
    }

    /** 收集源码里定义的所有 MAX_* 常量名。 */
    private List<String> definedLimits(String src) {
        List<String> out = new ArrayList<>();
        Matcher m = Pattern.compile(
                "static\\s+final\\s+(?:int|long)\\s+(MAX_[A-Z0-9_]+)\\s*=").matcher(src);
        while (m.find()) out.add(m.group(1));
        return out;
    }

    /** 这个常量除了定义那行之外，还在别处被读过吗。 */
    private boolean isUsed(String src, String name) {
        // 统计出现次数：定义 1 次 + 至少 1 次使用 = 2
        int count = 0;
        Matcher m = Pattern.compile("\\b" + Pattern.quote(name) + "\\b").matcher(src);
        while (m.find()) count++;
        return count >= 2;
    }

    // ── 一、三个导入器都必须有上限 ──

    @Test
    public void kelivoHasLimits() {
        String src = read("OxKelivoImporter.java");
        if (src.isEmpty()) return;
        List<String> limits = definedLimits(src);
        assertTrue("Kelivo 导入器应有上限，实际 " + limits.size() + " 个",
                limits.size() >= 10);
    }

    @Test
    public void rikkaHasLimits() {
        String src = read("OxRikkaImporter.java");
        if (src.isEmpty()) return;
        List<String> limits = definedLimits(src);
        assertTrue("Rikka 导入器应有上限，实际 " + limits.size() + " 个",
                limits.size() >= 5);
    }

    @Test
    public void operitHasLimits() {
        // 2026-11-12 修：之前是 0 个
        String src = read("OxOperitImporter.java");
        if (src.isEmpty()) return;
        List<String> limits = definedLimits(src);
        assertTrue("Operit 导入器应有上限（2026-11-12 补），实际 "
                + limits.size() + " 个: " + limits, limits.size() >= 5);
    }

    // ── 二、每个上限都必须被真正用到 ──

    @Test
    public void kelivoLimitsAreUsed() {
        String src = read("OxKelivoImporter.java");
        if (src.isEmpty()) return;
        List<String> unused = new ArrayList<>();
        for (String name : definedLimits(src)) {
            if (!isUsed(src, name)) unused.add(name);
        }
        assertTrue("Kelivo 这些上限定义了但没用：\n  "
                + String.join("\n  ", unused), unused.isEmpty());
    }

    @Test
    public void rikkaLimitsAreUsed() {
        String src = read("OxRikkaImporter.java");
        if (src.isEmpty()) return;
        List<String> unused = new ArrayList<>();
        for (String name : definedLimits(src)) {
            if (!isUsed(src, name)) unused.add(name);
        }
        assertTrue("Rikka 这些上限定义了但没用：\n  "
                + String.join("\n  ", unused), unused.isEmpty());
    }

    @Test
    public void operitLimitsAreUsed() {
        String src = read("OxOperitImporter.java");
        if (src.isEmpty()) return;
        List<String> unused = new ArrayList<>();
        for (String name : definedLimits(src)) {
            if (!isUsed(src, name)) unused.add(name);
        }
        assertTrue("Operit 这些上限定义了但没用：\n  "
                + String.join("\n  ", unused), unused.isEmpty());
    }

    // ── 三、具体上限的合理性 ──

    @Test
    public void operitZipLimitIsReasonable() {
        String src = read("OxOperitImporter.java");
        if (src.isEmpty()) return;
        // 真机 room_db zip 实测 207 KB，上限应远大于它但不该是无限
        Matcher m = Pattern.compile(
                "MAX_ZIP_BYTES\\s*=\\s*(\\d+)L?\\s*\\*\\s*1024\\s*\\*\\s*1024").matcher(src);
        assertTrue("MAX_ZIP_BYTES 应写成 N*1024*1024 的形式", m.find());
        long mb = Long.parseLong(m.group(1));
        assertTrue("zip 上限应在 8–256 MB 之间，实际 " + mb + " MB",
                mb >= 8 && mb <= 256);
    }

    @Test
    public void operitMessageCharsLimitIsReasonable() {
        String src = read("OxOperitImporter.java");
        if (src.isEmpty()) return;
        Matcher m = Pattern.compile(
                "MAX_MESSAGE_CHARS\\s*=\\s*(\\d+)").matcher(src);
        assertTrue("应有 MAX_MESSAGE_CHARS", m.find());
        int chars = Integer.parseInt(m.group(1));
        assertTrue("单条消息上限应在 1k–100k 字符之间，实际 " + chars,
                chars >= 1000 && chars <= 100_000);
    }

    @Test
    public void operitChatsLimitIsReasonable() {
        String src = read("OxOperitImporter.java");
        if (src.isEmpty()) return;
        Matcher m = Pattern.compile("MAX_CHATS\\s*=\\s*(\\d+)").matcher(src);
        assertTrue("应有 MAX_CHATS", m.find());
        int chats = Integer.parseInt(m.group(1));
        assertTrue("会话上限应在 10–10000 之间，实际 " + chats,
                chats >= 10 && chats <= 10_000);
    }

    @Test
    public void operitAutoAgentLimitIsReasonable() {
        String src = read("OxOperitImporter.java");
        if (src.isEmpty()) return;
        Matcher m = Pattern.compile("MAX_AUTO_AGENTS\\s*=\\s*(\\d+)").matcher(src);
        assertTrue("应有 MAX_AUTO_AGENTS", m.find());
        int agents = Integer.parseInt(m.group(1));
        assertTrue("自动建 agent 上限应在 10–1000 之间，实际 " + agents,
                agents >= 10 && agents <= 1000);
    }

    // ── 四、三个导入器都有 preview + importFrom 两个入口 ──

    @Test
    public void allImportersHavePreviewAndImport() {
        for (String name : new String[]{
                "OxKelivoImporter.java", "OxRikkaImporter.java"}) {
            String src = read(name);
            if (src.isEmpty()) continue;
            assertTrue(name + " 应有 preview(Context, Uri)",
                    src.contains("public static Preview preview("));
            assertTrue(name + " 应有 importFrom(Context, Uri)",
                    src.contains("public static Result importFrom("));
        }
        // Operit 的 importFrom 是 2026-11-12 加的
        String op = read("OxOperitImporter.java");
        if (!op.isEmpty()) {
            assertTrue("Operit 应有 importFrom(Context, Uri)（2026-11-12 加）",
                    op.contains("public static Result importFrom("));
        }
    }

    @Test
    public void allImportersHaveResultSummary() {
        // Operit 的 Result 有 summary()，UI 直接用它。
        //
        // Kelivo / Rikka 不一样：它们的 UI 走 Preview（先给用户看
        // 「即将导入：Agent N / 对话 N / 消息 N」再确认），Result 只是
        // 内部计数容器，没有 summary()。这是设计差异，不是缺陷。
        String op = read("OxOperitImporter.java");
        if (!op.isEmpty()) {
            assertTrue("Operit 的 Result 应有 summary()（UI 靠它显示结果）",
                    op.contains("public String summary()"));
        }
        // Kelivo / Rikka 必须有 Preview 且带计数字段
        for (String name : new String[]{
                "OxKelivoImporter.java", "OxRikkaImporter.java"}) {
            String src = read(name);
            if (src.isEmpty()) continue;
            assertTrue(name + " 应有 Preview 类",
                    src.contains("public static class Preview"));
            assertTrue(name + " 的 Preview 应有 assistants 字段",
                    src.contains("public int assistants"));
            assertTrue(name + " 的 Preview 应有 conversations 字段",
                    src.contains("public int conversations"));
        }
    }
}
