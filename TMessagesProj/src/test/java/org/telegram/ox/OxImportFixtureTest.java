package org.telegram.ox;

import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.io.File;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.util.zip.ZipEntry;
import java.util.zip.ZipFile;

public class OxImportFixtureTest {

    private static final String FIXTURES = "tools/import-fixtures/";
    private static final String SRC = "TMessagesProj/src/main/java/org/telegram/ox/";

    private File find(String rel) {
        for (String base : new String[]{"", "../", "../../", "../../../", "../../../../"}) {
            File f = new File(base + rel);
            if (f.exists()) return f;
        }
        return null;
    }

    private String readSrc(String name) {
        File f = find(SRC + name);
        if (f == null) return "";
        try {
            return new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8);
        } catch (Throwable t) {
            return "";
        }
    }

    // ── 一、fixture 文件存在 ──

    @Test
    public void kelivoFixtureExists() {
        assertTrue("应有 Kelivo fixture：tools/import-fixtures/kelivo-backup.zip",
                find(FIXTURES + "kelivo-backup.zip") != null);
    }

    @Test
    public void rikkaFixtureExists() {
        assertTrue("应有 RikkaHub fixture：tools/import-fixtures/rikka-backup.zip",
                find(FIXTURES + "rikka-backup.zip") != null);
    }

    @Test
    public void fixturesHaveReadme() {
        File f = find(FIXTURES + "README.md");
        assertTrue("fixture 应有 README 说明格式", f != null);
        try {
            String s = new String(Files.readAllBytes(f.toPath()), StandardCharsets.UTF_8);
            assertTrue("README 应说明 Rikka 的文件名要求",
                    s.contains("rikka_hub.db"));
            assertTrue("README 应说明 message_node 的 JSON 结构",
                    s.contains("select_index"));
        } catch (Throwable t) {
            assertTrue("README 读取失败: " + t, false);
        }
    }

    // ── 二、fixture 内容与源码期望一致 ──

    @Test
    public void kelivoFixtureHasExpectedEntries() {
        File f = find(FIXTURES + "kelivo-backup.zip");
        if (f == null) return;
        boolean hasAssistants = false, hasSettings = false, hasSession = false;
        try (ZipFile z = new ZipFile(f)) {
            java.util.Enumeration<? extends ZipEntry> e = z.entries();
            while (e.hasMoreElements()) {
                String n = e.nextElement().getName();
                if ("assistants.json".equals(n)) hasAssistants = true;
                if ("settings.json".equals(n)) hasSettings = true;
                if (n.startsWith("sessions/") && n.endsWith(".json")) hasSession = true;
            }
        } catch (Throwable t) {
            assertTrue("读 Kelivo fixture 失败: " + t, false);
        }
        assertTrue("Kelivo fixture 应有 assistants.json（源码 574 行读它）", hasAssistants);
        assertTrue("Kelivo fixture 应有 settings.json（源码 572 行读它）", hasSettings);
        assertTrue("Kelivo fixture 应有 sessions/*.json（源码 579 行读它）", hasSession);
    }

    @Test
    public void rikkaFixtureHasExpectedEntries() {
        File f = find(FIXTURES + "rikka-backup.zip");
        if (f == null) return;
        boolean hasSettings = false, hasDb = false;
        try (ZipFile z = new ZipFile(f)) {
            java.util.Enumeration<? extends ZipEntry> e = z.entries();
            while (e.hasMoreElements()) {
                String n = e.nextElement().getName();
                if ("settings.json".equals(n)) hasSettings = true;
                // 2026-11-12 坑 1：必须叫 rikka_hub.db
                if ("rikka_hub.db".equals(n)) hasDb = true;
            }
        } catch (Throwable t) {
            assertTrue("读 Rikka fixture 失败: " + t, false);
        }
        assertTrue("Rikka fixture 应有 settings.json（源码 349 行读它）", hasSettings);
        assertTrue("Rikka fixture 应有 rikka_hub.db（源码 358 行只认这个名）", hasDb);
    }

    @Test
    public void rikkaSourceOnlyAcceptsRikkaHubDbName() {
        // 锁住源码行为：只认 rikka_hub.db，不认 database
        String src = readSrc("OxRikkaImporter.java");
        if (src.isEmpty()) return;
        assertTrue("源码应认 rikka_hub.db",
                src.contains("\"rikka_hub.db\""));
        assertTrue("源码不该认裸 database（会被误判）",
                !src.contains("&& \"database\".equals(n)"));
    }

    // ── 三、Rikka 的 SQL 与 fixture schema 一致 ──

    @Test
    public void rikkaSqlUsesJsonMessagesColumn() {
        // 2026-11-12 坑 2：message_node.messages 是 JSON 字符串
        String src = readSrc("OxRikkaImporter.java");
        if (src.isEmpty()) return;
        assertTrue("Rikka SQL 应查 message_node 的 messages 列",
                src.contains("SELECT messages, select_index FROM message_node"));
        assertTrue("Rikka SQL 应按 conversation_id 过滤",
                src.contains("WHERE conversation_id=?"));
        assertTrue("Rikka SQL 应按 node_index 排序",
                src.contains("ORDER BY node_index ASC"));
        // 解析 messages 用 JSONArray
        assertTrue("messages 列应按 JSON 数组解析",
                src.contains("new JSONArray(nodes.getString(0))"));
    }

    @Test
    public void rikkaSqlUsesSnakeCaseColumns() {
        // conversationentity 用 assistant_id / create_at（snake_case），
        // 不是 assistantId / createAt
        String src = readSrc("OxRikkaImporter.java");
        if (src.isEmpty()) return;
        assertTrue("conversationentity 应查 assistant_id",
                src.contains("assistant_id"));
        assertTrue("conversationentity 应查 create_at",
                src.contains("create_at"));
    }

    @Test
    public void kelivoSourceReadsExpectedFiles() {
        String src = readSrc("OxKelivoImporter.java");
        if (src.isEmpty()) return;
        for (String need : new String[]{
                "\"assistants.json\"", "\"settings.json\"",
                "\"manifest.json\"", "\"sessions/\""}) {
            assertTrue("Kelivo 源码应读 " + need, src.contains(need));
        }
    }

    // ── 四、两个导入器都有 preview + importFrom ──

    @Test
    public void bothImportersHavePreviewAndImport() {
        for (String name : new String[]{
                "OxKelivoImporter.java", "OxRikkaImporter.java"}) {
            String src = readSrc(name);
            if (src.isEmpty()) continue;
            assertTrue(name + " 应有 preview(Context, Uri)",
                    src.contains("public static Preview preview("));
            assertTrue(name + " 应有 importFrom(Context, Uri)",
                    src.contains("public static Result importFrom("));
        }
    }
}
