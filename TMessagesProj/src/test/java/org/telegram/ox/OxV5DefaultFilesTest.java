package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

/**
 * M4.18：默认设定文件与模板。
 *
 * <p>已核对的职责划分：
 * <ul>
 *   <li>{@code AGENTS.md}：系统提示词与规则，运行时消费 {@code agentsMd} 字段；文件是它的镜像；</li>
 *   <li>{@code memory.md}：记忆事实源，由程序以 ⟦oxmem⟧ 块维护，**不预置模板**；</li>
 *   <li>{@code core.md}：由 memory.md 的 L3 派生写回，程序维护；</li>
 *   <li>{@code waifu.md}：回复/切句风格，用户可编辑；</li>
 *   <li>历史材料里的 {@code soul.md} 在本仓库没有实现，不为凑清单凭空造文件。</li>
 * </ul>
 */
public class OxV5DefaultFilesTest {

    private static String src(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    @Test
    public void templateIsNeutralAndHasNoPrivateContent() {
        String agents = OxFileTemplates.agentsMd("写作助手");
        assertTrue("模板带 Agent 名", agents.contains("写作助手"));
        assertTrue("有身份小节", agents.contains("身份"));
        assertTrue("有边界小节", agents.contains("边界"));
        assertFalse("不含私人信息", agents.contains("@qq.com"));
        assertFalse("不含示例私人设定", agents.contains("Cheng"));
        String waifu = OxFileTemplates.waifuMd();
        assertTrue("waifu 模板说明字段用途", waifu.contains("字段留空"));
    }

    @Test
    public void existingFileIsNeverOverwritten() throws Exception {
        String store = src("src/main/java/org/telegram/ox/OxAgentStore.java");
        int at = store.indexOf("OxFileTemplates.shouldSeed");
        assertTrue("保存时只在文件不存在时才铺模板", at > 0);
        String helper = src("src/main/java/org/telegram/ox/OxFileTemplates.java");
        assertTrue("shouldSeed 只认文件不存在", helper.contains("!file.exists()"));
        assertFalse("不能按内容空判断覆盖用户手写", helper.contains("length() == 0"));
    }

    @Test
    public void templateIsAlsoWrittenIntoConsumedField() throws Exception {
        String store = src("src/main/java/org/telegram/ox/OxAgentStore.java");
        int at = store.indexOf("OxFileTemplates.shouldSeed");
        String region = store.substring(at, Math.min(store.length(), at + 700));
        assertTrue("模板要同步到 agentsMd，否则运行时消费不到", region.contains("a.agentsMd = OxFileTemplates.agentsMd"));
        // 顺序也重要：必须先定好 agentsMd 再写 agent.json，否则模板只进文件不进字段。
        int seed = store.indexOf("if (OxFileTemplates.shouldSeed(agentsFile)");
        int jsonWrite = store.indexOf("writeFile(new File(dir, \"agent.json\"), a.toJson().toString())", seed);
        assertTrue("铺模板要在写 agent.json 之前", seed > 0 && jsonWrite > seed);
    }

    @Test
    public void memoryFilesAreNotTemplateed() throws Exception {
        // memory.md / core.md 由程序维护，预置模板会在重写时被丢弃并误导用户。
        String onto = src("src/main/java/org/telegram/ox/OxMemoryOntology.java");
        assertFalse("memory.md 不能被铺模板", onto.contains("OxFileTemplates"));
        String templates = src("src/main/java/org/telegram/ox/OxFileTemplates.java");
        assertTrue("模板类要写清 memory.md 不预置的原因", templates.contains("不预置模板"));
    }

    @Test
    public void agentsMdFileAndFieldStayInSync() throws Exception {
        String activity = src("src/main/java/org/telegram/ox/ui/files/OxFilesActivity.java");
        assertTrue("编辑 AGENTS.md 要回写字段并保存",
                activity.contains("owner.agentsMd=newContent")
                        && activity.contains("saveAgent(owner)"));
        String store = src("src/main/java/org/telegram/ox/OxAgentStore.java");
        assertTrue("落盘写 AGENTS.md 文件", store.contains("writeFile(agentsFile"));
    }

    @Test
    public void externalFileEditsWinOverStaleField() throws Exception {
        // 文件和字段是两个副本；文件较新说明用户在应用外改过，loadAgent 要以文件为准，
        // 否则下一次保存会把用户手写内容覆盖回旧字段。
        String store = src("src/main/java/org/telegram/ox/OxAgentStore.java");
        int at = store.indexOf("public static OxAgent loadAgent");
        assertTrue(at > 0);
        String region = store.substring(at, Math.min(store.length(), at + 1200));
        assertTrue("要比对两个文件的修改时间", region.contains("lastModified()"));
        assertTrue("文件更新时采用文件内容", region.contains("a.agentsMd = text"));
        assertFalse("空文件不能把字段清空", region.contains("a.agentsMd = \"\""));
    }
}
