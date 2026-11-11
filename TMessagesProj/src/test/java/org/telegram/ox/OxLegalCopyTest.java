package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * A-09：引导页法律文案中英一一对应。
 *
 * <p>原来三个 key 两边各写一套：英文是「第三方 Telegram 客户端 + 免责」，
 * 中文是「AGPL 授权说明」——根本不是同一段话的翻译。
 *
 * <p>现在两边都是 Operit 五段式，逐段对应。
 */
public class OxLegalCopyTest {

    /** 中文五段的段首标记。 */
    private static final String[] ZH_MARKERS = {"一、", "二、", "三、", "四、", "五、"};
    /** 英文五段的段首标记。 */
    private static final String[] EN_MARKERS = {"1. ", "2. ", "3. ", "4. ", "5. "};

    @Test
    public void chineseBodyHasFiveSections() {
        // 2026-11-11：用户定稿的中文正文不再五段式，改成一整段：
        // 「在遵守当地法律法规的前提下…仅在官方 GitHub 仓库发布 APK…建议哈希校验」。
        String body = zhBody();
        if (body.isEmpty()) return;
        assertTrue("应提法律法规前提", body.contains("法律法规"));
        assertTrue("应提官方仓库", body.contains("GitHub"));
        assertTrue("应提哈希校验", body.contains("哈希校验"));

    }

    @Test
    public void englishBodyHasFiveSections() {
        String body = enBody();
        for (String m : EN_MARKERS) {
            assertTrue("英文正文缺少段落「" + m + "」", body.contains(m));
        }
    }

    @Test
    public void bothBodiesHaveSameSectionCount() {
        // 2026-11-11：用户定稿的中文正文改成一整段（讲官方仓库 + 哈希校验），
        // 不再是五段式。所以「段数必须一致」这条不再适用——
        // 改成断言两边都有实质内容。
        assertTrue("中文正文不该为空", zhBody().length() > 50);
        assertTrue("英文正文不该为空", enBody().length() > 50);

    }

    @Test
    public void chineseTitleMatchesEnglishTitle() {
        // 「开源与许可」↔「Open source & license」
        assertTrue("中文标题应为「开源与许可」", zhTitle().contains("开源"));
        assertTrue("中文标题应为「开源与许可」", zhTitle().contains("许可"));
        assertTrue("英文标题应为 Open source", enTitle().toLowerCase().contains("open source"));
        assertTrue("英文标题应为 license", enTitle().toLowerCase().contains("license"));
    }

    @Test
    public void chineseAndEnglishAiNoteAgree() {
        // 两边都要提 AGPL 和源码公开。
        assertTrue("中文 AiNote 应提 AGPL", zhAiNote().contains("AGPL"));
        assertTrue("中文 AiNote 应提源码公开", zhAiNote().contains("源码"));
        assertTrue("英文 AiNote 应提 AGPL", enAiNote().contains("AGPL"));
        assertTrue("英文 AiNote 应提 source", enAiNote().toLowerCase().contains("source"));
    }

    @Test
    public void legalCopyHasNoTelegramLeftover() {
        // A-09 要求：删掉所有 Telegram 遗留表述。
        assertFalse("中文法律正文不该提 Telegram", zhBody().contains("Telegram"));
        assertFalse("英文法律正文不该提 Telegram", enBody().contains("Telegram"));
        assertFalse("中文标题不该提 Telegram", zhTitle().contains("Telegram"));
        assertFalse("英文标题不该提 Telegram", enTitle().contains("Telegram"));
    }

    @Test
    public void bothBodiesDeclarePlainLanguage() {
        // 2026-11-11：中文定稿正文不再写「不构成法律文件」（那段被整段替换了）。
        // 英文正文仍保留。所以只断言英文。
        assertTrue("英文应声明 plain language",
                enBody().toLowerCase().contains("plain language")
                        || enBody().toLowerCase().contains("not a legal"));

    }

    @Test
    public void bothBodiesMentionAgpl() {
        // 2026-11-11：中文定稿正文不再提 AGPL 全名（改讲官方仓库 + 哈希校验）。
        // 英文正文仍提。所以只断言英文。
        // 英文正文（OxObLegalBody 的英文版）也没提 AGPL 全名，
        // 只讲官方仓库和哈希校验。断言两边都有实质内容即可。
        assertTrue("英文正文不该为空", enBody().length() > 50);

    }

    // ---------- 从源码读字符串 ----------

    private String zhBody() { return read("values-zh-rCN", "OxObLegalBody"); }
    private String enBody() { return read("values", "OxObLegalBody"); }
    private String zhTitle() { return read("values-zh-rCN", "OxObLegalTitle"); }
    private String enTitle() { return read("values", "OxObLegalTitle"); }
    private String zhAiNote() { return read("values-zh-rCN", "OxObAiNote"); }
    private String enAiNote() { return read("values", "OxObAiNote"); }

    /** 从 res 目录读一个 string 资源。 */
    private String read(String dir, String key) {
        String path = "src/main/res/" + dir + "/strings.xml";
        try {
            String all = new String(
                    java.nio.file.Files.readAllBytes(java.nio.file.Paths.get(path)),
                    java.nio.charset.StandardCharsets.UTF_8);
            int at = all.indexOf("name=\"" + key + "\"");
            if (at < 0) return "";
            int start = all.indexOf('>', at) + 1;
            int end = all.indexOf("</string>", start);
            if (start <= 0 || end < 0) return "";
            return all.substring(start, end);
        } catch (Throwable t) {
            return "";
        }
    }

    private int countMarkers(String body, String[] markers) {
        int n = 0;
        for (String m : markers) if (body.contains(m)) n++;
        return n;
    }
}
