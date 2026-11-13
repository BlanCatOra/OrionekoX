package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

/**
 * M5.12：导入 / 导出行。
 *
 * <p>验收：
 * <ul>
 *   <li>去无意义副标题；</li>
 *   <li>按 M1.5 区分「跳页导航」与「本页直接导出」——导出是动作行，不带 ›；</li>
 *   <li>格式兼容性按实际支持说明，不写「导入」这种什么都没说的值。</li>
 * </ul>
 */
public class OxV5ImportExportRowsTest {

    private static String src(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    @Test
    public void importRowsStateTheRealFormat() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/settings/OxBackupPage.java");
        assertTrue("Kelivo 备份是 zip", s.contains("\"Kelivo 备份\", \"ZIP\""));
        assertTrue("Operit 压缩包是 zip", s.contains("\"Operit 压缩包\", \"ZIP\""));
        assertTrue("Operit 目录选目录", s.contains("\"Operit 目录\", \"目录\""));
        assertTrue("单 Agent 导出格式写明", s.contains("\"单个 Agent\", \".oxagent\""));
        assertTrue("角色卡写明格式", s.contains("\"RikkaHub 备份\", \"JSON · PNG\""));
    }

    @Test
    public void importAndExportRowsAreActionsNotNavigation() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/settings/OxBackupPage.java");
        assertFalse("导入行不该用带 › 的导航行", s.contains("OxRows.row(this, \"Kelivo"));
        assertTrue("导入走动作行", s.contains("OxRows.actionRow(this, \"Kelivo 备份\""));
        assertTrue("导出走动作行", s.contains("OxRows.actionRow(this, \"全部 Agent\""));
        assertTrue("选择导出也走动作行", s.contains("OxRows.actionRow(this, \"选择 Agent\""));
    }

    @Test
    public void rowsDoNotRepeatMeaninglessCaption() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/settings/OxBackupPage.java");
        // 每行值重复写「导入 / 导出」等于没说；只保留一次（分组标题已经写了）
        int duplicated = 0;
        int at = 0;
        while ((at = s.indexOf(", \"导入\",", at)) >= 0) { duplicated++; at += 5; }
        assertTrue("导入行不应重复写「导入」", duplicated == 0);
        int expDup = 0;
        at = 0;
        while ((at = s.indexOf(", \"导出\",", at)) >= 0) { expDup++; at += 5; }
        assertTrue("导出行不应重复写「导出」", expDup == 0);
    }

    @Test
    public void scopeNoteStillExplainsWhatIsIncluded() throws Exception {
        String s = src("src/main/java/org/telegram/ox/ui/settings/OxBackupPage.java");
        assertTrue("导出范围与密钥排除要有说明（这是真实约束）",
                s.contains("默认排除 API Key"));
        assertTrue("说明要显示 Agent 数量", s.contains("agents + \" 个 Agent"));
    }
}
