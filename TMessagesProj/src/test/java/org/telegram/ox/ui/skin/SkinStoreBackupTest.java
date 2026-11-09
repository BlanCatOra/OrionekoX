package org.telegram.ox.ui.skin;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.json.JSONObject;
import org.junit.After;
import org.junit.Before;
import org.junit.Test;

import java.io.File;
import java.util.List;

/**
 * 备份与还原的往返（P03 / P04）。
 *
 * <p>P03 要求「原皮肤可保留和恢复」，P04 要求「写入失败均可恢复，
 * 不能留半份导入状态」。这两条都靠 {@link SkinStore#backup} +
 * {@link SkinStore#readBackup} 这一对方法。
 *
 * <p>之前踩过的坑：备份调成了 savePreset（写 presets/，backups/ 一直空），
 * 还原调成了 loadCurrent（重新加载当前皮肤，等于没做）。这两个测试固定
 * 「备份写 backups/、还原读 backups/」这个契约，将来再调错会立刻失败。
 */
public class SkinStoreBackupTest {

    private File dir;
    private SkinStore store;

    @Before
    public void setUp() throws Exception {
        dir = File.createTempFile("oxskin-test", "");
        assertTrue(dir.delete());
        assertTrue(dir.mkdirs());
        store = new SkinStore(dir);
    }

    @After
    public void tearDown() {
        deleteTree(dir);
    }

    /** 备份写进 backups/，不是 presets/。 */
    @Test
    public void backupGoesToBackupsDir() {
        SkinDocument doc = doc("test-skin", 20);
        File f = store.backup(doc, 1000L);
        assertNotNull("备份应该成功", f);
        assertTrue("备份文件要在 backups/ 下", f.getParentFile().getName().equals("backups"));
        assertTrue("备份文件要存在", f.exists());
    }

    /** 备份能被 listBackups 列出来。 */
    @Test
    public void backupIsListed() {
        store.backup(doc("a", 10), 1000L);
        store.backup(doc("b", 20), 2000L);
        List<File> list = store.listBackups();
        assertEquals("两次备份应该都列出来", 2, list.size());
    }

    /** 读回来的值跟备份时一致——这是「还原」的核心。 */
    @Test
    public void readBackupRoundTrips() {
        SkinDocument original = doc("roundtrip", 20);
        File f = store.backup(original, 1000L);
        assertNotNull(f);
        SkinDocument back = store.readBackup(f);
        assertNotNull("备份应该读得回来", back);
        assertEquals("id 要一致", "roundtrip", back.id());
        assertEquals("radius.lg 要一致", 20,
                back.tokens.optJSONObject("radius").optJSONObject("lg").optInt("value"));
    }

    /** 备份文件不存在时返回 null，不抛。 */
    @Test
    public void readMissingBackupReturnsNull() {
        assertNull(store.readBackup(new File(dir, "backups/nope.json")));
    }

    /** 没有备份时 listBackups 返回空表，不是 null。 */
    @Test
    public void emptyBackupsReturnsEmptyList() {
        List<File> list = store.listBackups();
        assertNotNull(list);
        assertTrue(list.isEmpty());
    }

    /** 备份不污染 presets/——这是之前那个坑的回归测试。 */
    @Test
    public void backupDoesNotWritePresets() {
        store.backup(doc("only-backup", 20), 1000L);
        assertTrue("presets/ 不该有文件", store.listPresets().isEmpty());
    }

    /** 造一份最小可用的皮肤文档。 */
    private static SkinDocument doc(String id, int radiusLg) {
        try {
            JSONObject root = new JSONObject();
            JSONObject meta = new JSONObject();
            meta.put("id", id);
            meta.put("name", id);
            root.put("meta", meta);
            JSONObject tokens = new JSONObject();
            JSONObject radius = new JSONObject();
            JSONObject lg = new JSONObject();
            lg.put("value", radiusLg);
            lg.put("unit", "dp");
            radius.put("lg", lg);
            tokens.put("radius", radius);
            root.put("tokens", tokens);
            SkinDocument d = SkinDocument.fromJson(root);
            assertNotNull("测试文档要能解析", d);
            return d;
        } catch (Exception e) {
            throw new AssertionError("造测试文档失败", e);
        }
    }

    private static void deleteTree(File f) {
        if (f == null || !f.exists()) return;
        File[] kids = f.listFiles();
        if (kids != null) for (File k : kids) deleteTree(k);
        f.delete();
    }
}
