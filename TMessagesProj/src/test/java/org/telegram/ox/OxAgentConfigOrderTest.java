package org.telegram.ox;

import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * B-06：Provider 预设的位置。
 *
 * <p>验收：页面顺序为 接入方式 → Provider 预设 → Base URL → API Key → 模型。
 *
 * <p>原来顺序是 接入方式 → Base URL → Provider 预设 → ...，用户先看到
 * Base URL 再看到预设，选预设又把 URL 改掉，来回跳。
 */
public class OxAgentConfigOrderTest {

    private String src() {
        try {
            return new String(java.nio.file.Files.readAllBytes(
                    java.nio.file.Paths.get(
                            "src/main/java/org/telegram/ox/ui/chat/OxAgentConfig.java")),
                    java.nio.charset.StandardCharsets.UTF_8);
        } catch (Throwable t) {
            return "";
        }
    }

    /** 某个标签在源码里的行号（区块标题与字段标签都算）。 */
    private int lineOf(String label) {
        String s = src();
        int at = s.indexOf("label(activity, \"" + label);
        int group = s.indexOf("groupTitle(activity, \"" + label);
        if (at < 0) at = group;
        else if (group >= 0 && group < at) at = group;
        if (at < 0) return -1;
        int line = 1;
        for (int i = 0; i < at; i++) if (s.charAt(i) == '\n') line++;
        return line;
    }

    @Test
    public void providerPresetBeforeBaseUrl() {
        int provider = lineOf("Provider 预设");
        int base = lineOf("Base URL");
        assertTrue("Provider 预设应存在", provider > 0);
        assertTrue("Base URL 应存在", base > 0);
        assertTrue("Provider 预设（第 " + provider + " 行）应在 Base URL（第 "
                        + base + " 行）之前",
                provider < base);
    }

    @Test
    public void providerPresetAfterAccessMode() {
        int mode = lineOf("接入方式");
        int provider = lineOf("Provider 预设");
        assertTrue("接入方式应存在", mode > 0);
        assertTrue("Provider 预设应在接入方式之后", mode < provider);
    }

    @Test
    public void baseUrlBeforeApiKey() {
        int base = lineOf("Base URL");
        int key = lineOf("API Key");
        assertTrue("Base URL 应在 API Key 之前", base < key);
    }

    @Test
    public void apiKeyBeforeModel() {
        int key = lineOf("API Key");
        int model = lineOf("模型名");
        assertTrue("API Key 应在模型名之前", key < model);
    }

    @Test
    public void fullOrderMatchesSpec() {
        // B-06 验收的完整顺序。
        int mode = lineOf("接入方式");
        int provider = lineOf("Provider 预设");
        int base = lineOf("Base URL");
        int key = lineOf("API Key");
        int model = lineOf("模型名");
        assertTrue("接入方式 → Provider 预设", mode < provider);
        assertTrue("Provider 预设 → Base URL", provider < base);
        assertTrue("Base URL → API Key", base < key);
        assertTrue("API Key → 模型名", key < model);
    }

    @Test
    public void baseUrlDeclaredBeforeProviderBlock() {
        // baseUrl 控件必须先建出来，Provider 预设的 lambda 才能往里填值。
        String s = src();
        int decl = s.indexOf("EditText baseUrl = field(");
        int providerBlock = s.indexOf("// ── Provider 预设 ──");
        assertTrue("baseUrl 应有声明", decl > 0);
        assertTrue("Provider 预设块应存在", providerBlock > 0);
        assertTrue("baseUrl 声明应在 Provider 预设块之前", decl < providerBlock);
    }

    @Test
    public void baseUrlAddedOnce() {
        // 只能 addView 一次，否则页面上出现两个 Base URL 输入框。
        // M3.8 之后它挂在按接入方式显隐的容器里（原来直接加在 col 上），
        // 因此这里只断言「恰好一次」，不再绑定具体容器名。
        String s = src();
        int count = 0;
        int at = 0;
        while ((at = s.indexOf(".addView(baseUrl,", at)) >= 0) {
            count++;
            at++;
        }
        assertTrue("baseUrl 应只 addView 一次，实际 " + count + " 次", count == 1);
    }
}
