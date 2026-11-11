package org.telegram.ox.ui.settings;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.Test;
import org.telegram.ox.OxPersonaModule;

import java.util.List;

/**
 * M-08：人设设置页——四块结构 + 顶部预览 + 模块开关。
 */
public class OxPersonaSettingsPageTest {

    // ── 四块 ──

    @Test
    public void fourBlocksAreDefined() {
        assertEquals("应有 4 块", 4, OxPersonaSettingsPage.BLOCKS.size());
        assertEquals("第 1 块是行为", OxPersonaSettingsPage.BLOCK_BEHAVIOR,
                OxPersonaSettingsPage.BLOCKS.get(0));
        assertEquals("第 2 块是记忆", OxPersonaSettingsPage.BLOCK_MEMORY,
                OxPersonaSettingsPage.BLOCKS.get(1));
        assertEquals("第 3 块是人设", OxPersonaSettingsPage.BLOCK_PERSONA,
                OxPersonaSettingsPage.BLOCKS.get(2));
        assertEquals("第 4 块是记忆列表", OxPersonaSettingsPage.BLOCK_MEMORY_LIST,
                OxPersonaSettingsPage.BLOCKS.get(3));
    }

    @Test
    public void blocksHaveTitlesAndDescriptions() {
        List<OxPersonaSettingsPage.Block> blocks = OxPersonaSettingsPage.defaultBlocks();
        assertEquals("应有 4 块", 4, blocks.size());
        for (OxPersonaSettingsPage.Block b : blocks) {
            assertFalse("块「" + b.id + "」应有标题", b.title.isEmpty());
            assertFalse("块「" + b.id + "」应有说明", b.description.isEmpty());
        }
        assertEquals("行为块标题", "行为", blocks.get(0).title);
        assertEquals("记忆块标题", "记忆", blocks.get(1).title);
        assertEquals("人设块标题", "人设", blocks.get(2).title);
        assertEquals("记忆列表块标题", "记忆列表", blocks.get(3).title);
    }

    @Test
    public void behaviorBlockHasSwitch() {
        List<OxPersonaSettingsPage.Block> blocks = OxPersonaSettingsPage.blocks(
                null, true, true, 100, 0);
        OxPersonaSettingsPage.Block behavior = blocks.get(0);
        assertTrue("行为块应有开关", behavior.hasSwitch);
        assertTrue("开关应开着", behavior.switchOn);
        assertEquals("右对齐值应是「开启」", "开启", behavior.switchValue);
    }

    @Test
    public void memoryBlockHasSwitchAndLimit() {
        List<OxPersonaSettingsPage.Block> blocks = OxPersonaSettingsPage.blocks(
                null, false, false, 50, 0);
        OxPersonaSettingsPage.Block memory = blocks.get(1);
        assertTrue("记忆块应有开关", memory.hasSwitch);
        assertFalse("开关应关着", memory.switchOn);
        assertEquals("右对齐值应是「关闭」", "关闭", memory.switchValue);
        assertTrue("说明应含上限 50", memory.description.contains("50"));
    }

    @Test
    public void personaBlockHasFiveModuleOptions() {
        List<OxPersonaSettingsPage.Block> blocks = OxPersonaSettingsPage.defaultBlocks();
        OxPersonaSettingsPage.Block persona = blocks.get(2);
        assertFalse("人设块不该有开关", persona.hasSwitch);
        assertTrue("应有选项", persona.options.size() > 0);
        // 5 类模块的槽位总数
        int expected = 0;
        for (String id : OxPersonaModule.ORDER) {
            OxPersonaModule.Module m = OxPersonaModule.MODULES.get(id);
            if (m != null) expected += m.slots.size();
        }
        assertEquals("选项数应等于所有模块槽位数", expected, persona.options.size());
    }

    @Test
    public void memoryListBlockShowsCounter() {
        List<OxPersonaSettingsPage.Block> blocks = OxPersonaSettingsPage.blocks(
                null, false, true, 100, 42);
        OxPersonaSettingsPage.Block list = blocks.get(3);
        assertEquals("说明应是 42/100 条", "42/100 条", list.description);
    }

    // ── 顶部预览 ──

    @Test
    public void previewShowsEnabledModules() {
        // M-08：已启用：MBTI-INTJ、安全型、简洁风格
        JSONObject p = new JSONObject();
        p = OxPersonaSettingsPage.toggleSlot(p, OxPersonaModule.MBTI, "INTJ", true);
        p = OxPersonaSettingsPage.toggleSlot(p, OxPersonaModule.ATTACHMENT, "secure", true);

        String preview = OxPersonaSettingsPage.previewText(p);
        assertTrue("应以「已启用：」开头", preview.startsWith("已启用："));
        assertTrue("应含 MBTI-INTJ", preview.contains("MBTI-INTJ"));
        assertTrue("应含依恋", preview.contains("依恋"));
    }

    @Test
    public void previewShowsNoneWhenAllOff() {
        assertEquals("全关应提示未启用", "未启用人设模块",
                OxPersonaSettingsPage.previewText(null));
        assertEquals("空 JSON 也应提示", "未启用人设模块",
                OxPersonaSettingsPage.previewText(new JSONObject()));
    }

    @Test
    public void previewUsesChineseSeparator() {
        JSONObject p = new JSONObject();
        p = OxPersonaSettingsPage.toggleSlot(p, OxPersonaModule.MBTI, "INTJ", true);
        p = OxPersonaSettingsPage.toggleSlot(p, OxPersonaModule.STYLE, "terse", true);
        String preview = OxPersonaSettingsPage.previewText(p);
        assertTrue("应用「、」分隔", preview.contains("、"));
    }

    @Test
    public void shortTitleIsReadable() {
        assertEquals("MBTI", OxPersonaSettingsPage.shortTitle(OxPersonaModule.MBTI));
        assertEquals("大五", OxPersonaSettingsPage.shortTitle(OxPersonaModule.BIGFIVE));
        assertEquals("价值观", OxPersonaSettingsPage.shortTitle(OxPersonaModule.VALUES));
        assertEquals("依恋", OxPersonaSettingsPage.shortTitle(OxPersonaModule.ATTACHMENT));
        assertEquals("风格", OxPersonaSettingsPage.shortTitle(OxPersonaModule.STYLE));
    }

    @Test
    public void countEnabledModulesWorks() {
        assertEquals("null 应 0 类", 0,
                OxPersonaSettingsPage.countEnabledModules(null));

        JSONObject p = new JSONObject();
        p = OxPersonaSettingsPage.toggleSlot(p, OxPersonaModule.MBTI, "INTJ", true);
        assertEquals("1 类", 1, OxPersonaSettingsPage.countEnabledModules(p));

        p = OxPersonaSettingsPage.toggleSlot(p, OxPersonaModule.STYLE, "terse", true);
        assertEquals("2 类", 2, OxPersonaSettingsPage.countEnabledModules(p));
    }

    // ── 开关切换 ──

    @Test
    public void toggleSlotTurnsOn() {
        JSONObject p = OxPersonaSettingsPage.toggleSlot(
                null, OxPersonaModule.MBTI, "INTJ", true);
        List<String> enabled = OxPersonaModule.enabledOf(p, OxPersonaModule.MBTI);
        assertTrue("应含 INTJ", enabled.contains("INTJ"));
    }

    @Test
    public void toggleSlotTurnsOff() {
        JSONObject p = OxPersonaSettingsPage.toggleSlot(
                null, OxPersonaModule.MBTI, "INTJ", true);
        p = OxPersonaSettingsPage.toggleSlot(p, OxPersonaModule.MBTI, "INTJ", false);
        List<String> enabled = OxPersonaModule.enabledOf(p, OxPersonaModule.MBTI);
        assertFalse("不该含 INTJ", enabled.contains("INTJ"));
    }

    @Test
    public void toggleSlotIsIdempotent() {
        JSONObject p = OxPersonaSettingsPage.toggleSlot(
                null, OxPersonaModule.MBTI, "INTJ", true);
        p = OxPersonaSettingsPage.toggleSlot(p, OxPersonaModule.MBTI, "INTJ", true);
        List<String> enabled = OxPersonaModule.enabledOf(p, OxPersonaModule.MBTI);
        assertEquals("重复开应只 1 个", 1, enabled.size());
    }

    @Test
    public void clearAllResetsToEmpty() {
        JSONObject p = OxPersonaSettingsPage.toggleSlot(
                null, OxPersonaModule.MBTI, "INTJ", true);
        p = OxPersonaSettingsPage.clearAll(p);
        assertTrue("应全关", OxPersonaModule.allOff(p));
    }

    // ── 记忆上限 ──

    @Test
    public void memoryLimitIsClamped() {
        assertEquals("下限 1", 1, OxPersonaSettingsPage.clampMemoryLimit(0));
        assertEquals("上限 500", 500, OxPersonaSettingsPage.clampMemoryLimit(9999));
        assertEquals("100 保持", 100, OxPersonaSettingsPage.clampMemoryLimit(100));
    }

    @Test
    public void memoryLimitOptionsAreSensible() {
        List<Integer> opts = OxPersonaSettingsPage.MEMORY_LIMIT_OPTIONS;
        assertTrue("应有 5 档", opts.size() == 5);
        assertTrue("应含 100", opts.contains(100));
        for (int v : opts) {
            assertTrue("档位应在 1-500", v >= 1 && v <= 500);
        }
    }

    @Test
    public void memoryCounterFormats() {
        assertEquals("0/100", OxPersonaSettingsPage.memoryCounter(0, 100));
        assertEquals("42/50", OxPersonaSettingsPage.memoryCounter(42, 50));
        assertEquals("负数应归零", "0/100", OxPersonaSettingsPage.memoryCounter(-5, 100));
    }

    // ── 不加确认弹窗 ──

    @Test
    public void noConfirmationDialog() {
        // M-08：不加任何确认弹窗或警告。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxPersonaSettingsPage.java");
        if (src.isEmpty()) return;
        assertFalse("不该有确认弹窗", src.contains("OxDialog.confirm"));
        assertFalse("不该有警告", src.contains("警告"));
    }

    // ── 待确认项 ──

    @Test
    public void pendingDecisionsAreListed() {
        List<String> pending = OxPersonaSettingsPage.pendingDecisions();
        assertNotNull("应有待确认项", pending);
        assertTrue("应至少列 1 项", pending.size() >= 1);
        // 已知两项
        boolean hasLimit = false, hasWaiting = false;
        for (String s : pending) {
            if (s.contains("步进控件上限") || s.contains("记忆条数上限")) hasLimit = true;
            if (s.contains("waiting.enabled")) hasWaiting = true;
        }
        assertTrue("应含步进控件上限", hasLimit);
        assertTrue("应含 waiting.enabled", hasWaiting);
    }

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
}
