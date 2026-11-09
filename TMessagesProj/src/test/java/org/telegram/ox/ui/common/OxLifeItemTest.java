package org.telegram.ox.ui.common;

import org.json.JSONObject;
import org.junit.Test;

import static org.junit.Assert.*;

/**
 * L01–L06：生活模块的数据结构。
 *
 * <p>OxListCardActivity.Item 是私有内部类，这里用反射验证它的序列化契约：
 * 字段能原样往返、稳定 ID 不随改名变化、缺字段时给安全默认值。
 */
public class OxLifeItemTest {

    private static Object newItem() throws Exception {
        Class<?> cls = Class.forName("org.telegram.ox.ui.common.OxListCardActivity$Item");
        java.lang.reflect.Constructor<?> c = cls.getDeclaredConstructor();
        c.setAccessible(true);
        return c.newInstance();
    }

    private static void set(Object item, String field, Object value) throws Exception {
        java.lang.reflect.Field f = item.getClass().getDeclaredField(field);
        f.setAccessible(true);
        f.set(item, value);
    }

    private static Object get(Object item, String field) throws Exception {
        java.lang.reflect.Field f = item.getClass().getDeclaredField(field);
        f.setAccessible(true);
        return f.get(item);
    }

    private static JSONObject toJson(Object item) throws Exception {
        java.lang.reflect.Method m = item.getClass().getDeclaredMethod("toJson");
        m.setAccessible(true);
        return (JSONObject) m.invoke(item);
    }

    private static Object fromJson(JSONObject o) throws Exception {
        Class<?> cls = Class.forName("org.telegram.ox.ui.common.OxListCardActivity$Item");
        java.lang.reflect.Method m = cls.getDeclaredMethod("fromJson", JSONObject.class);
        m.setAccessible(true);
        return m.invoke(null, o);
    }

    @Test public void noteFieldsRoundTrip() throws Exception {
        Object item = newItem();
        set(item, "title", "买菜");
        set(item, "sub", "牛奶、鸡蛋");
        set(item, "color", 2);
        set(item, "pinned", true);
        set(item, "archived", false);
        set(item, "created", 1700000000000L);
        set(item, "edited", 1700000001000L);

        Object back = fromJson(toJson(item));
        assertEquals("买菜", get(back, "title"));
        assertEquals("牛奶、鸡蛋", get(back, "sub"));
        assertEquals(2, get(back, "color"));
        assertEquals(true, get(back, "pinned"));
        assertEquals(false, get(back, "archived"));
        assertEquals(1700000000000L, get(back, "created"));
        assertEquals(1700000001000L, get(back, "edited"));
    }

    @Test public void anniversaryFieldsRoundTrip() throws Exception {
        Object item = newItem();
        set(item, "title", "在一起");
        set(item, "at", 1700000000000L);
        set(item, "repeat", "yearly");
        Object back = fromJson(toJson(item));
        assertEquals("在一起", get(back, "title"));
        assertEquals(1700000000000L, get(back, "at"));
        assertEquals("yearly", get(back, "repeat"));
    }

    @Test public void letterStatusRoundTrip() throws Exception {
        Object item = newItem();
        set(item, "title", "给未来的信");
        set(item, "status", "queued");
        set(item, "at", 1800000000000L);
        Object back = fromJson(toJson(item));
        assertEquals("queued", get(back, "status"));
        assertEquals(1800000000000L, get(back, "at"));
    }

    @Test public void recordTagsRoundTrip() throws Exception {
        Object item = newItem();
        set(item, "title", "今天去了海边");
        set(item, "tags", "生活,旅行");
        set(item, "at", 1700000000000L);
        Object back = fromJson(toJson(item));
        assertEquals("生活,旅行", get(back, "tags"));
    }

    @Test public void missingFieldsGetSafeDefaults() throws Exception {
        Object back = fromJson(new JSONObject());
        assertEquals("", get(back, "title"));
        assertEquals("", get(back, "sub"));
        assertEquals(false, get(back, "done"));
        assertEquals(0L, get(back, "at"));
        assertEquals("none", get(back, "repeat"));
        assertEquals("", get(back, "status"));
    }

    @Test public void stableIdDoesNotChangeOnRename() throws Exception {
        Object item = newItem();
        set(item, "title", "原标题");
        set(item, "created", 1700000000000L);
        java.lang.reflect.Method m = item.getClass().getDeclaredMethod("stableId");
        m.setAccessible(true);
        String first = (String) m.invoke(item);
        // 改名后再取，ID 必须一样。
        set(item, "title", "改过的标题");
        String second = (String) m.invoke(item);
        assertEquals("改名不能改变稳定 ID", first, second);
    }

    @Test public void stableIdIsNotEmpty() throws Exception {
        Object item = newItem();
        java.lang.reflect.Method m = item.getClass().getDeclaredMethod("stableId");
        m.setAccessible(true);
        String id = (String) m.invoke(item);
        assertNotNull(id);
        assertFalse(id.isEmpty());
    }

    @Test public void emptyOptionalFieldsAreOmitted() throws Exception {
        Object item = newItem();
        set(item, "title", "只有标题");
        JSONObject o = toJson(item);
        // 空的 tags/status/repeat 不写进 JSON，保持文件干净。
        assertFalse(o.has("tg"));
        assertFalse(o.has("st"));
        assertFalse(o.has("rp"));
        assertTrue(o.has("t"));
    }
}
