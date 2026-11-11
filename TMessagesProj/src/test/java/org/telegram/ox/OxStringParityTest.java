package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.HashSet;
import java.util.Set;
import java.util.regex.Matcher;
import java.util.regex.Pattern;

/**
 * K-06：中文字符串补齐。
 *
 * <p>验收：这些模块中文界面完整。
 *
 * <p>原状：en 630 个 key，zh 只有 393 个——237 个 key 只有英文，
 * 中文界面显示英文（Harness、聊天外观、Kelimo/Rikka 导入、Skills、MCP）。
 */
public class OxStringParityTest {

    private static final Pattern KEY =
            Pattern.compile("<string name=\"([A-Za-z0-9_]+)\"");

    private String read(String rel) {
        for (String base : new String[]{"", "../", "../../"}) {
            try {
                return new String(Files.readAllBytes(Paths.get(base + rel)),
                        StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个 base
            }
        }
        return "";
    }

    private Set<String> keys(String rel) {
        Set<String> out = new HashSet<>();
        Matcher m = KEY.matcher(read(rel));
        while (m.find()) out.add(m.group(1));
        return out;
    }

    private Set<String> en() {
        return keys("TMessagesProj/src/main/res/values/strings.xml");
    }

    private Set<String> zh() {
        return keys("TMessagesProj/src/main/res/values-zh-rCN/strings.xml");
    }

    @Test
    public void keyCountsMatch() {
        assertEquals("中英 key 数应一致", en().size(), zh().size());
    }

    @Test
    public void noKeyOnlyInEnglish() {
        Set<String> missing = new HashSet<>(en());
        missing.removeAll(zh());
        assertTrue("不该有只在英文的 key，实际 " + missing.size()
                + " 个：" + first(missing), missing.isEmpty());
    }

    @Test
    public void noKeyOnlyInChinese() {
        Set<String> extra = new HashSet<>(zh());
        extra.removeAll(en());
        assertTrue("不该有只在中文的 key，实际 " + extra.size()
                + " 个：" + first(extra), extra.isEmpty());
    }

    @Test
    public void harnessKeysHaveChinese() {
        // K-06 点名：Harness 缺中文。
        Set<String> zh = zh();
        String[] keys = {
                "OxAgentHarness", "OxAgentHarnessEndpoint", "OxAgentHarnessToken",
                "OxAgentHarnessCwd", "OxAgentHarnessModel", "OxAgentHarnessAgent",
                "OxAgentHarnessContext", "OxAgentHarnessTest", "OxAgentHarnessTestOk",
                "OxAgentHarnessTestFail", "OxAgentHarnessMirror",
        };
        for (String k : keys) {
            assertTrue("Harness 应有中文 " + k, zh.contains(k));
        }
    }

    @Test
    public void chatAppearanceKeysHaveChinese() {
        // K-06 点名：聊天外观缺中文。
        Set<String> zh = zh();
        String[] keys = {
                "OxChatAppearance", "OxChatBackground", "OxChatBubbleStyle",
                "OxChatFontFamily", "OxChatPresets", "OxChatImport",
                "OxChatReadability", "OxChatAutoPalette", "OxChatExport",
        };
        for (String k : keys) {
            assertTrue("聊天外观应有中文 " + k, zh.contains(k));
        }
    }

    @Test
    public void importKeysHaveChinese() {
        // K-06 点名：导入缺中文。
        Set<String> zh = zh();
        String[] keys = {
                "OxRikkaImport", "OxRikkaPreview", "OxRikkaDone", "OxRikkaFailed",
                "OxKelivoImport", "OxKelivoPreview", "OxKelivoDone", "OxKelivoFailed",
                "OxKelivoExport", "OxKelivoExportDone",
        };
        for (String k : keys) {
            assertTrue("导入应有中文 " + k, zh.contains(k));
        }
    }

    @Test
    public void skillsAndMcpHaveChinese() {
        Set<String> zh = zh();
        String[] keys = {
                "OxSkillsImport", "OxSkillsImported", "OxSkillsExport",
                "OxSkillDeleteMsg", "OxSkillDeleted",
                "OxMcpImport", "OxMcpExport", "OxMcpImportDone", "OxMcpExported",
        };
        for (String k : keys) {
            assertTrue("Skills/MCP 应有中文 " + k, zh.contains(k));
        }
    }

    @Test
    public void chineseValuesAreActuallyChinese() {
        // 不能只是复制英文。
        String zhSrc = read("TMessagesProj/src/main/res/values-zh-rCN/strings.xml");
        // 抽样几个 K-06 补的 key，值里应有中文
        String[] sample = {
                "OxAgentHarnessEndpoint", "OxChatBackground", "OxRikkaImport",
                "OxSkillsImport", "OxMcpImport",
        };
        for (String k : sample) {
            Matcher m = Pattern.compile(
                    "<string name=\"" + k + "\">([^<]*)</string>").matcher(zhSrc);
            assertTrue("应有 " + k, m.find());
            String v = m.group(1);
            assertTrue(k + " 的值应是中文，实际：" + v,
                    v.codePoints().anyMatch(cp -> cp >= 0x4e00 && cp <= 0x9fa5));
        }
    }

    @Test
    public void formatPlaceholdersPreserved() {
        // 带 %1$d 的 key，中文版也要有同样的占位符。
        String enSrc = read("TMessagesProj/src/main/res/values/strings.xml");
        String zhSrc = read("TMessagesProj/src/main/res/values-zh-rCN/strings.xml");
        String[] keys = {"OxRikkaPreview", "OxKelivoConversations", "OxChatBundlePreview"};
        for (String k : keys) {
            Matcher me = Pattern.compile(
                    "<string name=\"" + k + "\">([^<]*)</string>").matcher(enSrc);
            Matcher mz = Pattern.compile(
                    "<string name=\"" + k + "\">([^<]*)</string>").matcher(zhSrc);
            if (!me.find() || !mz.find()) continue;
            String en = me.group(1), zh = mz.group(1);
            // 数 %N$ 的个数
            long enN = Pattern.compile("%\\d+\\$").matcher(en).results().count();
            long zhN = Pattern.compile("%\\d+\\$").matcher(zh).results().count();
            assertEquals(k + " 的占位符个数应一致", enN, zhN);
        }
    }

    @Test
    public void noEmptyChineseValues() {
        // 空值等于没翻译。
        String zhSrc = read("TMessagesProj/src/main/res/values-zh-rCN/strings.xml");
        Matcher m = Pattern.compile("<string name=\"([A-Za-z0-9_]+)\">\\s*</string>")
                .matcher(zhSrc);
        assertFalse("不该有空的中文字符串", m.find());
    }

    private String first(Set<String> s) {
        return s.isEmpty() ? "" : s.iterator().next();
    }
}
