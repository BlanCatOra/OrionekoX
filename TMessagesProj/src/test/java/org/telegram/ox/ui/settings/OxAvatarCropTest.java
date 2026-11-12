package org.telegram.ox.ui.settings;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;

import static org.junit.Assert.*;

/** M3.3 / M3.4：头像菜单范围与裁剪入参约束。 */
public class OxAvatarCropTest {

    private static String read(String rel) {
        for (String base : new String[]{"", "../", "../../"}) {
            try {
                return new String(Files.readAllBytes(Paths.get(base + rel)),
                        StandardCharsets.UTF_8);
            } catch (Throwable ignored) {
                // 试下一个 base
            }
        }
        return "";
    }

    private static String settings() {
        return read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsActivity.java");
    }

    private static String crop() {
        return read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxAvatarCropActivity.java");
    }

    // ---------- M3.3：弹层只留两项 ----------

    @Test public void avatarMenuOnlyHasPickAndReset() {
        String s = settings();
        assertFalse("读不到 OxSettingsActivity", s.isEmpty());
        assertTrue(s.contains("String[] labels = {\"从相册选择\", \"恢复默认\"};"));
        assertFalse("昵称不该出现在头像弹层里", s.contains("\"改昵称\", \"从相册选择\""));
        assertFalse("Emoji 头像入口应移除", s.contains("pickEmojiAvatar"));
        assertFalse("URL 头像入口应移除", s.contains("inputAvatarUrl"));
    }

    @Test public void nicknameKeepsItsOwnEntry() {
        String s = settings();
        assertTrue("昵称有自己的行入口",
                s.contains("case \"nickname\":") && s.contains("editNickname(view);"));
    }

    @Test public void resetClearsPathAndDeletesFiles() {
        String s = settings();
        assertTrue(s.contains("OxMode.setAvatarPath(\"\");"));
        assertTrue("恢复默认要删掉已落盘的头像文件",
                s.contains("f.delete();"));
    }

    @Test public void cancelDoesNotTouchStoredAvatar() {
        String s = crop();
        assertFalse("读不到裁剪页", s.isEmpty());
        // 取消分支只结束页面，不写文件、不改路径。
        int start = s.indexOf("private void cancel()");
        int end = s.indexOf("onBackPressed", start);
        String body = s.substring(start, end > 0 ? end : s.length());
        assertFalse(body.contains("setAvatarPath"));
        assertFalse(body.contains("compress("));
    }

    // ---------- M3.4：裁剪入参 ----------

    @Test public void outputIsCappedAt1024() {
        assertEquals(1024, OxAvatarCropActivity.MAX_OUTPUT);
        assertTrue(crop().contains("crop.render(MAX_OUTPUT)"));
    }

    @Test public void sampleSizeNeverExceedsMax() {
        // 解码最长边必须 <= max，不能到 2×max。
        assertEquals(1, OxAvatarCropActivity.sampleSize(1024, 768, 2048));
        assertEquals(1, OxAvatarCropActivity.sampleSize(2048, 1000, 2048));
        assertEquals(2, OxAvatarCropActivity.sampleSize(2049, 1000, 2048));
        assertEquals(2, OxAvatarCropActivity.sampleSize(4000, 3000, 2048));
        assertEquals(4, OxAvatarCropActivity.sampleSize(8000, 1000, 2048));
        assertEquals(16, OxAvatarCropActivity.sampleSize(20000, 1000, 2048));
        assertEquals(1, OxAvatarCropActivity.sampleSize(10, 10, 2048));
    }

    @Test public void cropUsesUriAndExifNotImplicitCrop() {
        String s = crop();
        assertTrue("输入走 ContentResolver", s.contains("getContentResolver().openInputStream"));
        assertTrue("按 EXIF 摆正方向", s.contains("ExifInterface"));
        assertTrue(s.contains("ORIENTATION_ROTATE_90"));
        assertFalse("不调用相机 CROP 隐式协议", s.contains("com.android.camera.action.CROP"));
    }

    @Test public void circularMaskStaysInDisplayLayer() {
        String view = read("TMessagesProj/src/main/java/org/telegram/ox/ui/settings/OxSettingsView.java");
        assertTrue("圆形只在显示层裁切", view.contains("setOutlineProvider"));
        assertTrue("落盘文件保持正方形：输出按 size×size 生成",
                crop().contains("Bitmap.createBitmap(size, size"));
    }

    @Test public void completingCropRefreshesAvatarWithoutRecreate() {
        String s = settings();
        assertTrue("完成裁剪后刷新值即可", s.contains("currentView.refreshValues();"));
        int start = s.indexOf("if (req == REQ_CROP");
        String tail = s.substring(start, Math.min(s.length(), start + 600));
        assertFalse("不该整页 recreate 清掉用户当前位置", tail.contains("recreate()"));
    }
}
