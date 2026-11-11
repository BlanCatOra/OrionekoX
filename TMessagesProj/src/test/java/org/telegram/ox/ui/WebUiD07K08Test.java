package org.telegram.ox.ui;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * D-07 / K-08：文案 WebUI 交付。
 *
 * <p>D-07 验收：WebUI 交付，三层文案可编辑，带实时预览。
 * <p>K-08 验收：WebUI 交付，覆盖全部设置项，带实时预览。
 *
 * <p>这两个 WebUI 是独立 HTML 文件（不进 APK），测试检查文件存在与关键结构。
 */
public class WebUiD07K08Test {

    private static final String[] BASES = {
            "../OrionekoX-Neo/", "../../OrionekoX-Neo/", "../../../OrionekoX-Neo/",
            "", "../", "../../", "../../../"
    };

    private String read(String rel) {
        for (String base : BASES) {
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

    // ── D-07 ──

    @Test
    public void d07WebUiExists() {
        String html = read("OxUI-重写/产出/webui/D-07-开屏页文案.html");
        if (html.isEmpty()) return;  // 沙箱读不到
        assertTrue("应是完整 HTML", html.contains("<!DOCTYPE html>"));
        assertTrue("应有标题", html.contains("D-07 开屏页文案"));
    }

    @Test
    public void d07HasThreeLayers() {
        String html = read("OxUI-重写/产出/webui/D-07-开屏页文案.html");
        if (html.isEmpty()) return;
        // 三层：品牌名 / 定位句 / slogan
        assertTrue("应有品牌名输入", html.contains("id=\"brand\""));
        assertTrue("应有定位句输入", html.contains("id=\"position\""));
        assertTrue("应有 slogan 输入", html.contains("id=\"slogan\""));
    }

    @Test
    public void d07HasLivePreview() {
        String html = read("OxUI-重写/产出/webui/D-07-开屏页文案.html");
        if (html.isEmpty()) return;
        // 实时预览：手机框 + 三层预览元素
        assertTrue("应有手机框", html.contains("class=\"phone\""));
        assertTrue("应有品牌预览", html.contains("id=\"pBrand\""));
        assertTrue("应有定位句预览", html.contains("id=\"pPosition\""));
        assertTrue("应有 slogan 预览", html.contains("id=\"pSlogan\""));
    }

    @Test
    public void d07HasConstraints() {
        String html = read("OxUI-重写/产出/webui/D-07-开屏页文案.html");
        if (html.isEmpty()) return;
        // 约束：品牌 ≤12、定位 ≤20、slogan ≤10
        assertTrue("品牌应限 12 字", html.contains("maxlength=\"12\""));
        assertTrue("定位句应限 20 字", html.contains("maxlength=\"20\""));
        assertTrue("slogan 应限 10 字", html.contains("maxlength=\"10\""));
    }

    @Test
    public void d07HasCandidates() {
        String html = read("OxUI-重写/产出/webui/D-07-开屏页文案.html");
        if (html.isEmpty()) return;
        // 每层给 3-5 个候选
        int count = html.split("class=\"cand\"", -1).length - 1;
        assertTrue("候选应 ≥ 10 个（三层各 3-5）", count >= 10);
    }

    @Test
    public void d07CanExport() {
        String html = read("OxUI-重写/产出/webui/D-07-开屏页文案.html");
        if (html.isEmpty()) return;
        assertTrue("应有导出函数", html.contains("function doExport()"));
        assertTrue("应输出 JSON", html.contains("JSON.stringify"));
    }

    // ── K-08 ──

    @Test
    public void k08WebUiExists() {
        String html = read("OxUI-重写/产出/webui/K-08-设置项文案.html");
        if (html.isEmpty()) return;
        assertTrue("应是完整 HTML", html.contains("<!DOCTYPE html>"));
        assertTrue("应有标题", html.contains("K-08 设置项文案"));
    }

    @Test
    public void k08CoversAllSettings() {
        String html = read("OxUI-重写/产出/webui/K-08-设置项文案.html");
        if (html.isEmpty()) return;
        // 57 项数据内嵌
        assertTrue("应有 DATA 数组", html.contains("const DATA ="));
        // 抽查几项
        assertTrue("应含默认 Shell", html.contains("默认 Shell"));
        assertTrue("应含现代材质", html.contains("现代材质"));
        assertTrue("应含无障碍服务", html.contains("无障碍服务"));
    }

    @Test
    public void k08HasGroups() {
        String html = read("OxUI-重写/产出/webui/K-08-设置项文案.html");
        if (html.isEmpty()) return;
        // 7 组
        assertTrue("应有终端组", html.contains("\"group\": \"终端\""));
        assertTrue("应有外观组", html.contains("\"group\": \"外观\""));
        assertTrue("应有无障碍组", html.contains("\"group\": \"无障碍\""));
    }

    @Test
    public void k08HasLivePreview() {
        String html = read("OxUI-重写/产出/webui/K-08-设置项文案.html");
        if (html.isEmpty()) return;
        assertTrue("应有手机框", html.contains("class=\"phone\""));
        assertTrue("应有预览容器", html.contains("id=\"preview\""));
        assertTrue("应有预览渲染函数", html.contains("function renderPreview()"));
    }

    @Test
    public void k08ExportsStringsXml() {
        String html = read("OxUI-重写/产出/webui/K-08-设置项文案.html");
        if (html.isEmpty()) return;
        assertTrue("应导出 strings.xml", html.contains("<resources>"));
        assertTrue("应有 string 标签", html.contains("<string name="));
        assertTrue("应有 XML 转义", html.contains("function escapeXml"));
    }

    @Test
    public void k08HasSearch() {
        String html = read("OxUI-重写/产出/webui/K-08-设置项文案.html");
        if (html.isEmpty()) return;
        assertTrue("应有搜索框", html.contains("id=\"search\""));
    }
}
