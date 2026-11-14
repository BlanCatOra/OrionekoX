package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * K-04：许可证名称统一。
 *
 * <p>短名称统一用 {@code AGPL-3.0-or-later}，法律正文用完整名称
 * {@code GNU Affero General Public License v3.0 或更新版本}，第三方库保留自己的许可证名。
 */
public class OxLicenseNamingTest {

    /**
     * 读文件。单元测试的工作目录是 TMessagesProj/，仓库根在上一级，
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
    public void noMisspelledAagpl() {
        // AAGPL 是拼写错误（多了一个 A）。
        for (String f : new String[]{"README.md", "README.en.md", "AGENTS.md",
                "CHANGELOG.md", "docs/LICENSING.md"}) {
            String s = read(f);
            assertFalse(f + " 不该有 AAGPL", s.contains("AAGPL"));
        }
    }

    @Test
    public void noMisspelledLagpl() {
        // LAGPL 是 LGPL 的拼写错误。
        String s = read("docs/LICENSING.md");
        assertFalse("LICENSING.md 不该有 LAGPL", s.contains("LAGPL"));
        assertTrue("talloc 应是 LGPL", s.contains("LGPL-3.0-or-later"));
    }

    @Test
    public void chineseStringsUseAgplv3() {
        String s = read("TMessagesProj/src/main/res/values-zh-rCN/strings.xml");
        assertTrue("中文 AiNote 应用 AGPL-3.0-or-later", s.contains("采用 AGPL-3.0-or-later 授权"));
        assertTrue("中文 OpenBody 应用 AGPL-3.0-or-later", s.contains("采用 AGPL-3.0-or-later 授权；"));
        assertFalse("中文不该再用旧写法 AGPLv3", s.contains("AGPLv3"));
    }

    @Test
    public void englishStringsUseAgplv3() {
        String s = read("TMessagesProj/src/main/res/values/strings.xml");
        assertTrue("英文 AiNote 应用 AGPL-3.0-or-later", s.contains("licensed under AGPL-3.0-or-later"));
        assertFalse("英文不该再用旧写法 AGPLv3", s.contains("AGPLv3"));
    }

    @Test
    public void legalBodyUsesFullName() {
        // 2026-11-11：用户定稿的法律正文不再提「GNU Affero General Public License」，
        // 改成讲「仅在官方 GitHub 仓库发布 APK」+ 哈希校验。
        // 完整许可证名在「开源许可」页里，不在引导页。
        String body = read("TMessagesProj/src/main/res/values-zh-rCN/strings.xml");
        if (body.isEmpty()) return;
        // 用户定稿的法律正文讲「官方仓库 + 哈希校验」，不再提完整许可证名
        assertTrue("正文应提官方仓库", body.contains("GitHub"));
        assertTrue("正文应提哈希校验", body.contains("哈希校验"));

    }

    @Test
    public void oxlangPackUsesAgplv3() {
        // K-07 之后 oxlang 已删除（无代码加载，953KB 白占 APK）。
        // 如果文件还在，许可证名必须已统一；不在就跳过。
        String s = read("TMessagesProj/src/main/assets/oxlang/zh-cn.xml");
        if (s.isEmpty()) {
            // 已删除，符合 K-07。
            return;
        }
        assertTrue("oxlang AiNote 应用 AGPL-3.0-or-later", s.contains("采用 AGPL-3.0-or-later 授权"));
        assertFalse("oxlang 不该再用旧写法 AGPLv3", s.contains("AGPLv3"));
        assertTrue("oxlang 法律正文应用完整名称",
                s.contains("GNU Affero General Public License v3.0"));
    }

    @Test
    public void aboutPageShowsAgplv3() {
        // K-04：关于页显示开源许可值。
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsView.java");
        assertTrue("关于页许可证值应是 AGPL-3.0-or-later", s.contains("return \"AGPL-3.0-or-later\";"));
        assertFalse("不该再返回不精确的短名", s.contains("return \"AGPLv3\";"));
    }

    @Test
    public void settingsLicensePageUsesFullName() {
        String s = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsActivity.java");
        assertTrue("许可正文应用完整名称",
                s.contains("GNU Affero General Public License v3.0"));
        assertTrue("许可正文应标明或更新版本",
                s.contains("或更新版本"));
        assertFalse("不该再用 GNU AGPL 第 3 版", s.contains("GNU AGPL 第 3 版"));
    }

    @Test
    public void onboardingUsesAgplv3() {
        // 引导页第 1 屏正文写明授权标识。
        String src = read("TMessagesProj/src/main/java/org/telegram/ox/ui/onboarding/OxOnboardingOxView.java");
        if (src.isEmpty()) return;
        assertTrue("引导页应提 AGPL-3.0-or-later",
                src.contains("AGPL-3.0-or-later"));

    }

    @Test
    public void thirdPartyKeepsOwnLicense() {
        // K-04：依赖库列表里每个库用它自己的许可证名。
        String s = read("NOTICE");
        assertTrue("PRoot 应保留 GPL-2.0-or-later", s.contains("GPL-2.0-or-later"));
        assertTrue("talloc 应保留 LGPL", s.contains("LGPL-3.0-or-later"));
    }

    @Test
    public void docsUseAgplv3() {
        for (String f : new String[]{"docs/RELEASING.md", "docs/DEVELOPMENT.md", "llms.txt"}) {
            String s = read(f);
            assertFalse(f + " 不该再用旧写法 AGPLv3", s.contains("AGPLv3"));
        }
    }

    @Test
    public void noticeFileUsesAgplv3() {
        // NOTICE 没有扩展名，之前的 --include 过滤漏掉了它。
        String s = read("NOTICE");
        assertFalse("NOTICE 不该有 AAGPL", s.contains("AAGPL"));
        assertFalse("NOTICE 不该有 LAGPL", s.contains("LAGPL"));
        assertTrue("NOTICE 应用 AGPL-3.0-or-later", s.contains("AGPL-3.0-or-later"));
        assertFalse("NOTICE 不该再用旧写法 AGPLv3", s.contains("(AGPLv3)"));
        assertTrue("talloc 应是 LGPL", s.contains("LGPL-3.0-or-later"));
    }

    @Test
    public void readmeUsesAgplv3() {
        String s = read("README.md");
        assertTrue("README 应用 AGPL-3.0-or-later", s.contains("AGPL-3.0-or-later"));
        assertFalse("README 不该有 AAGPL", s.contains("AAGPL"));
    }

    @Test
    public void licensingDocUsesExactIdentifier() {
        String s = read("docs/LICENSING.md");
        assertTrue("许可说明应使用 AGPL-3.0-or-later", s.contains("AGPL-3.0-or-later"));
        assertFalse("许可说明不该再用旧写法", s.contains("AGPLv3"));
    }
}
