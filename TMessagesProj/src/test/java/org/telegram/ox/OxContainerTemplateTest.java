package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONArray;
import org.json.JSONObject;
import org.junit.Test;

import java.util.List;

/**
 * C-05：配置容器页。
 *
 * <p>验收：容器配置在权限流程之后，逻辑连贯。
 *
 * <p>覆盖五条实现要点：
 * <ol>
 *   <li>模板选择 + 资源预估</li>
 *   <li>每个模板显示：名称 + 用途说明 + 预估占用</li>
 *   <li>选完模板后显示配置摘要</li>
 *   <li>配置存成可编辑的文件（config.json）</li>
 *   <li>提供「打开配置文件」入口</li>
 * </ol>
 */
public class OxContainerTemplateTest {

    // ── 1. 模板选择 ──

    @Test
    public void hasFiveTemplates() {
        // C-05 竞品参考：Operit 有 5 种模板。
        assertEquals("应有 5 个模板", 5, OxContainerTemplate.ALL.size());
        assertNotNull("应有 blank", OxContainerTemplate.get("blank"));
        assertNotNull("应有 web", OxContainerTemplate.get("web"));
        assertNotNull("应有 python", OxContainerTemplate.get("python"));
        assertNotNull("应有 git", OxContainerTemplate.get("git"));
        assertNotNull("应有 full", OxContainerTemplate.get("full"));
    }

    @Test
    public void defaultTemplateIsWeb() {
        assertEquals("默认应是 web", "web", OxContainerTemplate.DEFAULT_ID);
        assertNotNull("默认模板应存在", OxContainerTemplate.get(OxContainerTemplate.DEFAULT_ID));
    }

    @Test
    public void unknownTemplateReturnsNull() {
        assertNull("未知 id 返回 null", OxContainerTemplate.get("not-a-template"));
        assertNull("null 返回 null", OxContainerTemplate.get(null));
    }

    @Test
    public void templateIdsAreStable() {
        List<String> ids = OxContainerTemplate.ids();
        assertEquals("应有 5 个", 5, ids.size());
        assertEquals("第一个是 blank", "blank", ids.get(0));
        assertEquals("最后一个是 full", "full", ids.get(4));
    }

    // ── 2. 每个模板：名称 + 用途说明 + 预估占用 ──

    @Test
    public void everyTemplateHasNameAndDescription() {
        // C-05 验收：每个模板显示名称 + 用途说明 + 预估占用。
        for (OxContainerTemplate.Template t : OxContainerTemplate.ALL.values()) {
            assertNotNull(t.id + " 应有 name", t.name);
            assertFalse(t.id + " 的 name 不该为空", t.name.trim().isEmpty());
            assertNotNull(t.id + " 应有 description", t.description);
            assertFalse(t.id + " 的 description 不该为空", t.description.trim().isEmpty());
            assertTrue(t.id + " 的说明应有实质内容（≥10 字）", t.description.length() >= 10);
        }
    }

    @Test
    public void everyTemplateHasResourceEstimate() {
        // C-05 / DSH Go：给出具体资源占用。
        for (OxContainerTemplate.Template t : OxContainerTemplate.ALL.values()) {
            assertTrue(t.id + " 的存储预估应 > 0", t.storageMb > 0);
            assertTrue(t.id + " 的内存预估应 > 0", t.memoryMb > 0);
            String hint = t.resourceHint();
            assertTrue(t.id + " 的资源描述应含「存储」", hint.contains("存储"));
            assertTrue(t.id + " 的资源描述应含「内存」", hint.contains("内存"));
        }
    }

    @Test
    public void resourceHintFormatMatchesSpec() {
        // C-05 竞品参考：`约 750 MB 存储 / 300 MB 内存`
        OxContainerTemplate.Template web = OxContainerTemplate.get("web");
        assertEquals("web 应是 750MB/300MB", "约 750 MB 存储 / 300 MB 内存",
                web.resourceHint());
    }

    @Test
    public void templatesHaveDistinctResourceEstimates() {
        // 不同模板的占用应不同，否则预估没意义。
        java.util.Set<String> seen = new java.util.HashSet<>();
        for (OxContainerTemplate.Template t : OxContainerTemplate.ALL.values()) {
            String key = t.storageMb + "/" + t.memoryMb;
            assertTrue("资源预估不该重复：" + t.id, seen.add(key));
        }
    }

    @Test
    public void fullTemplateIsLargest() {
        OxContainerTemplate.Template full = OxContainerTemplate.get("full");
        for (OxContainerTemplate.Template t : OxContainerTemplate.ALL.values()) {
            if (t.id.equals("full")) continue;
            assertTrue("full 应比 " + t.id + " 占更多存储",
                    full.storageMb >= t.storageMb);
        }
    }

    @Test
    public void blankTemplateIsSmallest() {
        OxContainerTemplate.Template blank = OxContainerTemplate.get("blank");
        for (OxContainerTemplate.Template t : OxContainerTemplate.ALL.values()) {
            if (t.id.equals("blank")) continue;
            assertTrue("blank 应比 " + t.id + " 占更少存储",
                    blank.storageMb <= t.storageMb);
        }
    }

    @Test
    public void templatesHaveStartCommand() {
        for (OxContainerTemplate.Template t : OxContainerTemplate.ALL.values()) {
            assertNotNull(t.id + " 应有启动命令", t.startCommand);
            assertFalse(t.id + " 的启动命令不该为空", t.startCommand.trim().isEmpty());
        }
    }

    // ── 3. 配置摘要 ──

    @Test
    public void summaryIncludesNameAndResources() {
        // C-05：选完模板后显示配置摘要。
        OxContainerTemplate.Template web = OxContainerTemplate.get("web");
        String s = OxContainerTemplate.summary(web);
        assertTrue("应含名称", s.contains("Web 开发"));
        assertTrue("应含资源预估", s.contains("750 MB"));
        assertTrue("应含启动命令", s.contains("启动命令"));
        assertTrue("应含预装包", s.contains("预装"));
        assertTrue("应含 nodejs", s.contains("nodejs"));
    }

    @Test
    public void summaryHandlesEmptyPackages() {
        OxContainerTemplate.Template blank = OxContainerTemplate.get("blank");
        String s = OxContainerTemplate.summary(blank);
        assertTrue("空模板应说「预装：无」", s.contains("预装：无"));
    }

    @Test
    public void summaryIsMultiLine() {
        // 摘要要分行，用户能扫读。
        String s = OxContainerTemplate.summary(OxContainerTemplate.get("web"));
        assertTrue("应至少 3 行", s.split("\n").length >= 3);
    }

    // ── 4. 配置存成可编辑文件（照 Operit 的 config.json）──

    @Test
    public void configFilePathIsUnderWorkDir() {
        // C-05：配置存成可编辑的文件，不是数据库记录。
        assertEquals("配置应在工作目录下", ".oxcontainer/config.json",
                OxContainerTemplate.CONFIG_FILE);
    }

    @Test
    public void configHasOperitFields() throws Exception {
        // 照 Operit：projectType / server / preview / commands / export
        JSONObject cfg = OxContainerTemplate.buildConfig(OxContainerTemplate.get("web"));
        assertTrue("应有 projectType", cfg.has("projectType"));
        assertTrue("应有 server", cfg.has("server"));
        assertTrue("应有 preview", cfg.has("preview"));
        assertTrue("应有 commands", cfg.has("commands"));
        assertTrue("应有 export", cfg.has("export"));
        assertEquals("projectType 应是 web", "web", cfg.optString("projectType"));
    }

    @Test
    public void configServerHasCommandAndPort() throws Exception {
        JSONObject cfg = OxContainerTemplate.buildConfig(OxContainerTemplate.get("web"));
        JSONObject server = cfg.optJSONObject("server");
        assertNotNull("应有 server 对象", server);
        assertEquals("应有 command", "bash", server.optString("command"));
        assertEquals("应有 port", 8080, server.optInt("port"));
    }

    @Test
    public void configPackagesAreListed() throws Exception {
        JSONObject cfg = OxContainerTemplate.buildConfig(OxContainerTemplate.get("web"));
        JSONArray pkgs = cfg.optJSONArray("packages");
        assertNotNull("应有 packages", pkgs);
        assertEquals("web 应预装 4 个", 4, pkgs.length());
    }

    @Test
    public void configRoundTripsTemplateId() throws Exception {
        // 用户手改 projectType 后要能读回来。
        for (String id : OxContainerTemplate.ids()) {
            JSONObject cfg = OxContainerTemplate.buildConfig(OxContainerTemplate.get(id));
            assertEquals("应往返 " + id, id, OxContainerTemplate.templateIdOf(cfg));
        }
    }

    @Test
    public void unknownProjectTypeFallsBackToDefault() throws Exception {
        JSONObject cfg = new JSONObject().put("projectType", "not-a-template");
        assertEquals("未知应回默认", OxContainerTemplate.DEFAULT_ID,
                OxContainerTemplate.templateIdOf(cfg));
        assertEquals("null 应回默认", OxContainerTemplate.DEFAULT_ID,
                OxContainerTemplate.templateIdOf(null));
        assertEquals("空 projectType 应回默认", OxContainerTemplate.DEFAULT_ID,
                OxContainerTemplate.templateIdOf(new JSONObject()));
    }

    @Test
    public void configIsEditableJson() throws Exception {
        // C-05：用户可直接编辑——所以必须是合法 JSON 且能解析回来。
        JSONObject cfg = OxContainerTemplate.buildConfig(OxContainerTemplate.get("python"));
        String text = cfg.toString(2);  // 缩进格式，人可读
        assertTrue("应可缩进输出", text.contains("\n"));
        JSONObject back = new JSONObject(text);
        assertEquals("解析回来应一致", "python", back.optString("projectType"));
    }

    // ── 5. 权限分层对齐（C-05 验收）──

    @Test
    public void containerAvailableAtAllPermissionLevels() {
        // 容器跑在应用私有目录，普通权限就够。
        assertTrue("普通权限应可用", OxContainerTemplate.availableAt(OxContainerTemplate.PERM_NORMAL));
        assertTrue("无障碍应可用", OxContainerTemplate.availableAt(OxContainerTemplate.PERM_ACCESSIBILITY));
        assertTrue("设备管理员应可用", OxContainerTemplate.availableAt(OxContainerTemplate.PERM_DEVICE_ADMIN));
    }

    @Test
    public void configPageRequiresOnboardingAndPermission() {
        // C-05 验收：容器配置在权限流程之后。
        assertFalse("引导没走完不该能进", OxContainerTemplate.canOpenConfigPage(false, true));
        assertFalse("权限没给不该能进", OxContainerTemplate.canOpenConfigPage(true, false));
        assertFalse("都没给不该能进", OxContainerTemplate.canOpenConfigPage(false, false));
        assertTrue("都给了才能进", OxContainerTemplate.canOpenConfigPage(true, true));
    }

    @Test
    public void capabilityTextIsNonEmptyAtEveryLevel() {
        for (int lv : new int[]{OxContainerTemplate.PERM_NORMAL,
                OxContainerTemplate.PERM_ACCESSIBILITY,
                OxContainerTemplate.PERM_DEVICE_ADMIN}) {
            String cap = OxContainerTemplate.capabilityAt(lv);
            assertNotNull("等级 " + lv + " 应有能力说明", cap);
            assertFalse("等级 " + lv + " 的说明不该为空", cap.trim().isEmpty());
        }
    }

    // ── 6. 数字格式化 ──

    @Test
    public void formatMbHandlesBothUnits() {
        assertEquals("小于 1024 用 MB", "750 MB", OxContainerTemplate.formatMb(750));
        assertEquals("1024 应转 GB", "1 GB", OxContainerTemplate.formatMb(1024));
        assertEquals("1200 应是 1.2 GB", "1.2 GB", OxContainerTemplate.formatMb(1200));
        assertEquals("2048 应是 2 GB", "2 GB", OxContainerTemplate.formatMb(2048));
        assertEquals("0 应是 0 MB", "0 MB", OxContainerTemplate.formatMb(0));
    }
}
