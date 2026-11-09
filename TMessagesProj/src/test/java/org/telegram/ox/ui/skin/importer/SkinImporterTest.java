package org.telegram.ox.ui.skin.importer;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * 皮肤导入器的真实支持范围（P01）。
 *
 * <p>P01 要求「核查已有各来源映射的真实支持范围」。这些测试把「支持什么、
 * 不支持什么」写成可执行的断言，而不是只写在文档里——将来有人改了映射表，
 * 测试会立刻告诉他范围变了。
 */
public class SkinImporterTest {

    /** 我们自己的格式：全部精确映射。 */
    @Test
    public void ownFormatIsFullyExact() throws Exception {
        String own = "{\"schema\":\"oxskin/1\",\"target\":\"app\",\"meta\":{},"
                + "\"tokens\":{\"color\":{\"bg\":\"#ffffff\"}},\"components\":{}}";
        SkinImporter.Result r = SkinImporter.importJson(own);
        assertNotNull(r);
        assertEquals("自有格式不该有未映射项", 0, r.unmappedCount());
        assertTrue("自有格式该有精确映射", r.exactCount() > 0);
    }

    /**
     * 扁平 JSON 的已知键名：精确映射。
     *
     * <p>这是导入器真正支持的竞品格式——只有扁平的、键名在已知表里的
     * 颜色字段。嵌套结构不支持。
     */
    @Test
    public void flatKnownKeysAreMapped() throws Exception {
        String flat = "{\"background\":\"#1a1a2e\",\"surface\":\"#16213e\","
                + "\"text_color\":\"#eaeaea\",\"accent\":\"#e94560\","
                + "\"bubble_user\":\"#0f3460\",\"bubble_ai\":\"#533483\"}";
        SkinImporter.Result r = SkinImporter.importJson(flat);
        assertEquals("六个已知键都该精确映射", 6, r.exactCount());
        assertEquals("没有未映射项", 0, r.unmappedCount());
    }

    /**
     * 未知键名：未映射，但保留在扩展区。
     *
     * <p>不丢弃用户的数据，只是不参与渲染——这是「未映射说明」的基础。
     */
    @Test
    public void unknownKeysAreUnmappedButKept() throws Exception {
        String withUnknown = "{\"background\":\"#1a1a2e\","
                + "\"unknown_field_1\":\"whatever\",\"unknown_field_2\":42}";
        SkinImporter.Result r = SkinImporter.importJson(withUnknown);
        assertEquals("一个已知键", 1, r.exactCount());
        assertEquals("两个未知键", 2, r.unmappedCount());
        // 未映射的进了 extensions，没丢。
        assertNotNull(r.patch.extensions);
        assertTrue("未知键该保留在扩展区",
                r.patch.extensions.has("unknown_field_1"));
    }

    /**
     * 嵌套结构：不支持。
     *
     * <p>导入器只看顶层键名。`{"theme":{"background":"#fff"}}` 这种嵌套
     * 结构里的颜色读不到——这是真实限制，测试把它固定下来。
     */
    @Test
    public void nestedStructureIsNotSupported() throws Exception {
        String nested = "{\"theme\":{\"background\":\"#1a1a2e\","
                + "\"surface\":\"#16213e\"}}";
        SkinImporter.Result r = SkinImporter.importJson(nested);
        assertEquals("嵌套里的颜色读不到", 0, r.exactCount());
        assertEquals("整个 theme 键算未映射", 1, r.unmappedCount());
    }

    /**
     * 点号键名：支持。
     *
     * <p>`theme.background` 这种把路径写成键名的扁平结构是支持的——
     * 映射表里有这几条。
     */
    @Test
    public void dottedKeysAreMapped() throws Exception {
        String dotted = "{\"theme.background\":\"#1a1a2e\","
                + "\"theme.surface\":\"#16213e\",\"theme.primary\":\"#e94560\"}";
        SkinImporter.Result r = SkinImporter.importJson(dotted);
        assertEquals("三个点号键都该映射", 3, r.exactCount());
    }

    /**
     * 损坏的 JSON：抛异常，不留半份状态（P04）。
     *
     * <p>导入流程是「先解析、再确认、最后写入」三段式。解析阶段抛异常时
     * 什么都没写——调用方拿到异常就只弹提示，不碰已保存的皮肤。
     * 这个测试固定「解析失败必须抛」这个契约。
     */
    @Test(expected = org.json.JSONException.class)
    public void brokenJsonThrows() throws Exception {
        SkinImporter.importJson("{ this is not valid json");
    }

    /**
     * 空对象：零映射，不抛。
     *
     * <p>跟损坏 JSON 区分：空对象是合法 JSON，只是没有可识别字段。
     * 这种情况导入会成功但皮肤不变——界面要明确告诉用户（P02）。
     */
    @Test
    public void emptyObjectHasZeroMappings() throws Exception {
        SkinImporter.Result r = SkinImporter.importJson("{}");
        assertEquals(0, r.exactCount());
        assertEquals(0, r.approxCount());
        assertEquals(0, r.unmappedCount());
    }

    /**
     * 完全无法识别的文件：零映射。
     *
     * <p>导入后皮肤不会有变化——界面要明确告诉用户这一点（P02 的
     * 「未映射说明」），不能让他以为导入成功了。
     */
    @Test
    public void unrecognizedFileHasZeroMappings() throws Exception {
        String junk = "{\"foo\":\"bar\",\"baz\":123}";
        SkinImporter.Result r = SkinImporter.importJson(junk);
        assertEquals(0, r.exactCount());
        assertEquals(0, r.approxCount());
        assertEquals("两个键都未映射", 2, r.unmappedCount());
    }
}
