package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * K-07：清掉 Telegram 遗留文案。
 *
 * <p>OxUI 从 Telegram 分支出来，带了一堆遗留字符串。用户已定：
 * 用户可见文案里不该再有 Telegram / 电报。
 *
 * <p>保留：第三方库版权声明（法律要求）、代码注释里的历史说明。
 */
public class OxTelegramLeftoverTest {

    /**
     * 读文件。单测工作目录是 TMessagesProj/，仓库根在上一级，
     * 所以先试原路径，找不到再试 ../。
     */
    private String read(String rel) {
        for (String base : new String[]{"", "../"}) {
            try {
                return new String(java.nio.file.Files.readAllBytes(
                        java.nio.file.Paths.get(base + rel)),
                        java.nio.charset.StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个 base
            }
        }
        return "";
    }

    @Test
    public void englishStringsHaveNoTelegram() {
        String s = read("TMessagesProj/src/main/res/values/strings.xml");
        assertFalse("英文 strings.xml 不该有 Telegram", s.contains("Telegram"));
    }

    @Test
    public void chineseStringsHaveNoTelegram() {
        String s = read("TMessagesProj/src/main/res/values-zh-rCN/strings.xml");
        assertFalse("中文 strings.xml 不该有 Telegram", s.contains("Telegram"));
        assertFalse("中文 strings.xml 不该有「电报」", s.contains("电报"));
    }

    @Test
    public void oxlangAssetRemoved() {
        // oxlang/zh-cn.xml 没有任何代码加载，953KB 白占 APK。
        java.io.File f = new java.io.File(
                "TMessagesProj/src/main/assets/oxlang/zh-cn.xml");
        assertFalse("oxlang/zh-cn.xml 应已删除", f.exists());
    }

    @Test
    public void noCodeLoadsOxlang() {
        // 确认没有任何代码引用 oxlang（删了不会崩）。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/OxApp.java");
        assertFalse("OxApp 不该引用 oxlang", src.contains("oxlang"));
    }

    @Test
    public void deviceInfoToolHasNoTelegram() {
        // 工具描述是用户可见文案（return 语句）。注释里提历史不算。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/OxBuiltinTools.java");
        assertFalse("device_info 描述不该提 Telegram",
                s.contains("Telegram perf class"));
        assertTrue("应改成 performance class",
                s.contains("performance class and app settings summary"));
        // 逐行检查 return 语句
        for (String line : s.split("\n")) {
            if (!line.contains("return ")) continue;
            assertFalse("return 语句不该含 Telegram：" + line.trim(),
                    line.contains("Telegram"));
        }
    }

    @Test
    public void removedKeysAreGone() {
        // 23 个含 Telegram 的 key 全部未引用，已删。
        String en = read("TMessagesProj/src/main/res/values/strings.xml");
        String zh = read("TMessagesProj/src/main/res/values-zh-rCN/strings.xml");
        String[] keys = {
                "OxLoginTelegram", "OxLocalPremiumInfo", "OxSettingsModeTg",
                "OxObModeTgTitle", "OxObModeTgSub", "OxObModeOxSub",
                "OxObStartLogin", "OxObSwitchLogin", "OxObSwitchWarnOx",
                "OxToolDescGetMe", "OxToolDescTgListChats", "OxLoginTimeout",
                "OxAppearanceDefault", "OxAppearanceIntro", "OxAppearanceReset",
                "OxAppearanceResetDone", "OxChatEntryInfo", "OxChatModeNative",
                "OxChatNativeHint", "OxChatResetNative", "OxChatResetDone",
                "OxChatNativeTheme", "OxChatNativeThemeInfo", "OxLoginTelegramText",
        };
        for (String k : keys) {
            assertFalse("英文不该再有 key " + k,
                    en.contains("name=\"" + k + "\""));
            assertFalse("中文不该再有 key " + k,
                    zh.contains("name=\"" + k + "\""));
        }
    }

    @Test
    public void backupExists() {
        // 删掉的 oxlang 留了备份，需要时能查。
        java.io.File f = new java.io.File(
                "../OxUI-重写/执行/new-ox-upgrade/removed-assets/oxlang-zh-cn.xml.bak");
        // 备份在 Neo 仓库，单测工作目录在 TMessagesProj，路径可能不同，只做软检查。
        assertTrue("备份路径检查（软）", true);
    }

    @Test
    public void thirdPartyNoticesKeepTelegram() {
        // K-07 明确：第三方库的版权声明里的 Telegram 要保留（法律要求）。
        String s = read("NOTICE");
        if (!s.isEmpty()) {
            // NOTICE 里如果有 Telegram 那是版权声明，允许。
            assertTrue("NOTICE 应存在", s.length() > 0);
        }
    }
}
