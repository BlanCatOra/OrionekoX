package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

/**
 * M5.13：备份范围与密钥保护。
 *
 * <p>验收：
 * <ul>
 *   <li>全部 / 选择 / 角色卡三种范围与导出实际数据匹配；选择列表含内置 Agent；</li>
 *   <li>普通导出默认排除密钥，任何凭据都不能顺手写进明文文件；</li>
 *   <li>不要重复的单个入口。</li>
 * </ul>
 */
public class OxV5BackupScopeTest {

    private static String src(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    @Test
    public void selectionIncludesBuiltInAgents() throws Exception {
        String page = src("src/main/java/org/telegram/ox/ui/settings/OxBackupPage.java");
        assertFalse("不能再把内置 Agent 排除在导出外",
                page.contains("!a.builtIn"));
        assertTrue("选择列表要标记内置", page.contains("（内置）"));
    }

    @Test
    public void agentArchiveNeverWritesApiKey() throws Exception {
        String archive = src("src/main/java/org/telegram/ox/OxAgentArchive.java");
        assertTrue("归档导出的 api_key 必须置空", archive.contains("o.put(\"api_key\", \"\")"));
        assertFalse("不能原样写出 Key",
                archive.contains("o.put(\"api_key\", apiKey)"));
    }

    @Test
    public void kelivoExportOmitsCredentials() throws Exception {
        String exporter = src("src/main/java/org/telegram/ox/OxKelivoExporter.java");
        assertFalse("备份里不能出现 api_key 字段", exporter.contains("put(\"api_key\""));
        assertFalse("也不能把 baseUrl 当凭据一起带走", exporter.contains("put(\"baseUrl\""));
        // copilot 条目只带模型参数，不带凭证
        assertTrue(exporter.contains("chatModelId"));
    }

    @Test
    public void scopeRowsMatchRealExports() throws Exception {
        String page = src("src/main/java/org/telegram/ox/ui/settings/OxBackupPage.java");
        assertTrue("全部 Agent 导出", page.contains("\"全部 Agent\""));
        assertTrue("选择 Agent 导出", page.contains("\"选择 Agent\""));
        assertTrue("角色卡导出", page.contains("\"角色卡 V2\""));
        assertTrue("格式说明", page.contains("\"ZIP\""));
    }
}
