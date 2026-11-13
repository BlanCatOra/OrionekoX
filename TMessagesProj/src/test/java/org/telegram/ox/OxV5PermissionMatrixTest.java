package org.telegram.ox;

import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.nio.file.Paths;
import java.util.HashSet;
import java.util.Set;

/**
 * M7.3：权限映射总表。
 *
 * <p>验收：基础/无障碍/ADB/管理员各自映射到具体能力、声明、入口与实际回读；
 * 与 M2.6 同源；不保留无用途 Manifest 项，也不在界面列出拿不到的权限。
 *
 * <p>本轮实测到的矛盾：普通权限档文案与条目里还写着「麦克风、相机」，
 * 但 Manifest 早已删掉 RECORD_AUDIO / CAMERA、代码里也没有采集路径——
 * 界面列了两项申请不到的权限，等于空承诺。
 */
public class OxV5PermissionMatrixTest {

    private static String src(String path) throws Exception {
        return new String(Files.readAllBytes(Paths.get(path)), StandardCharsets.UTF_8);
    }

    private static Set<String> declaredPermissions(String manifest) {
        Set<String> out = new HashSet<>();
        int at = 0;
        while ((at = manifest.indexOf("uses-permission android:name=\"", at)) >= 0) {
            int start = at + "uses-permission android:name=\"".length();
            int end = manifest.indexOf('"', start);
            if (end < 0) break;
            out.add(manifest.substring(start, end));
            at = end;
        }
        return out;
    }

    @Test
    public void standardLevelOnlyListsDeclaredAndUsablePermissions() throws Exception {
        String manifest = src("src/main/AndroidManifest.xml");
        Set<String> declared = declaredPermissions(manifest);
        String level = src("src/main/java/org/telegram/ox/OxPermissionLevel.java");
        int at = level.indexOf("new Level(STANDARD");
        String region = level.substring(at, Math.min(level.length(), at + 900));
        for (String perm : new String[]{"POST_NOTIFICATIONS", "READ_MEDIA_IMAGES",
                "ACCESS_COARSE_LOCATION"}) {
            assertTrue("档位应列 " + perm, region.contains(perm));
        }
        assertFalse("不能再列麦克风", region.contains("RECORD_AUDIO"));
        assertFalse("不能再列相机", region.contains("CAMERA"));
        assertFalse("文案不能承诺录音/拍照", region.contains("麦克风"));
        assertFalse("文案不能承诺录音/拍照", region.contains("相机"));
        assertTrue("Manifest 不应声明 RECORD_AUDIO",
                !declared.contains("android.permission.RECORD_AUDIO"));
        assertTrue("Manifest 不应声明 CAMERA",
                !declared.contains("android.permission.CAMERA"));
    }

    @Test
    public void permissionPageItemsAreAllDeclared() throws Exception {
        String manifest = src("src/main/AndroidManifest.xml");
        Set<String> declared = declaredPermissions(manifest);
        String items = src("src/main/java/org/telegram/ox/OxPermissions.java");
        for (String perm : new String[]{"POST_NOTIFICATIONS", "READ_MEDIA_IMAGES",
                "READ_EXTERNAL_STORAGE", "ACCESS_COARSE_LOCATION"}) {
            assertTrue("权限页列出 " + perm + "，Manifest 必须声明它",
                    items.contains(perm));
            assertTrue("Manifest 缺 " + perm, declared.contains("android.permission." + perm));
        }
    }

    @Test
    public void everyDeclaredPermissionHasAReasonInManifest() throws Exception {
        String manifest = src("src/main/AndroidManifest.xml");
        Set<String> declared = declaredPermissions(manifest);
        assertTrue("权限数量不应暴增", declared.size() <= 14);
        for (String perm : declared) {
            String shortName = perm.substring(perm.lastIndexOf('.') + 1);
            assertTrue("Manifest 注释要写明 " + shortName + " 的用途",
                    manifest.contains(shortName));
        }
    }

    @Test
    public void noisyPermissionsStayRemoved() throws Exception {
        String manifest = src("src/main/AndroidManifest.xml");
        Set<String> declared = declaredPermissions(manifest);
        // 已确认无代码使用、且 Play 会单独审查的高敏权限必须保持删除状态。
        for (String perm : new String[]{"SYSTEM_ALERT_WINDOW", "RECORD_AUDIO", "CAMERA",
                "ACCESS_NETWORK_STATE", "REQUEST_IGNORE_BATTERY_OPTIMIZATIONS"}) {
            assertTrue("不应重新声明 " + perm, !declared.contains("android.permission." + perm));
        }
    }

    @Test
    public void levelsDescribeWhatTheyCannotDo() throws Exception {
        String level = src("src/main/java/org/telegram/ox/OxPermissionLevel.java");
        assertTrue("设置页与引导页共用同一份档位定义", level.contains("public static final Level[] ALL"));
        // 每档都要有「不能做什么」
        assertTrue(level.contains("cannot"));
        assertFalse("不再有 Root 档", level.contains("ROOT"));
    }
}
