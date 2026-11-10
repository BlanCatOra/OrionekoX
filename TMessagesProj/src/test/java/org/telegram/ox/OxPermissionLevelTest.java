package org.telegram.ox;

import static org.junit.Assert.assertEquals;
import static org.junit.Assert.assertFalse;
import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertNull;
import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * C-01：权限等级的定义与查找。
 *
 * <p>纯数据部分能在 JVM 上测：档数、id 唯一、说明不为空、按 id 查得到。
 * 真机部分（等级切换后清单跟着变）在 androidTest 里。
 */
public class OxPermissionLevelTest {

    @Test
    public void hasFiveLevels() {
        // C-01 列了 5 档：普通 / 无障碍 / 无线调试 / 设备管理员 / Root。
        assertEquals(5, OxPermissionLevel.ALL.length);
    }

    @Test
    public void idsAreUnique() {
        java.util.Set<String> seen = new java.util.HashSet<>();
        for (OxPermissionLevel.Level l : OxPermissionLevel.ALL) {
            assertTrue("等级 id 重复：" + l.id, seen.add(l.id));
        }
    }

    @Test
    public void everyLevelExplainsCanAndCannot() {
        // C-01 要求「等级说明必须回答这个等级能做什么、不能做什么」。
        // 两句话都不能空，且不能是占位符。
        for (OxPermissionLevel.Level l : OxPermissionLevel.ALL) {
            assertNotNull(l.label);
            assertFalse("等级 " + l.id + " 没有 label", l.label.isEmpty());
            assertNotNull("等级 " + l.id + " 没有 can", l.can);
            assertFalse("等级 " + l.id + " 的 can 是空的", l.can.trim().isEmpty());
            assertNotNull("等级 " + l.id + " 没有 cannot", l.cannot);
            assertFalse("等级 " + l.id + " 的 cannot 是空的", l.cannot.trim().isEmpty());
        }
    }

    @Test
    public void standardIsFirst() {
        // 最低档排最前——用户从上往下读，越往下越重。
        assertEquals(OxPermissionLevel.STANDARD, OxPermissionLevel.ALL[0].id);
    }

    @Test
    public void rootIsLast() {
        // 最危险的一档排最后，符合「越往下越重」的阅读顺序。
        assertEquals(OxPermissionLevel.ROOT,
                OxPermissionLevel.ALL[OxPermissionLevel.ALL.length - 1].id);
    }

    @Test
    public void byIdFindsEveryLevel() {
        for (OxPermissionLevel.Level l : OxPermissionLevel.ALL) {
            assertNotNull("byId 找不到 " + l.id, OxPermissionLevel.byId(l.id));
            assertEquals(l.id, OxPermissionLevel.byId(l.id).id);
        }
    }

    @Test
    public void byIdReturnsNullForUnknown() {
        assertNull(OxPermissionLevel.byId(null));
        assertNull(OxPermissionLevel.byId(""));
        assertNull(OxPermissionLevel.byId("not-a-level"));
    }

    @Test
    public void standardLevelListsRuntimePermissions() {
        // 普通权限档必须包含通知——那是最基础的一项。
        OxPermissionLevel.Level std = OxPermissionLevel.byId(OxPermissionLevel.STANDARD);
        assertNotNull(std);
        boolean hasNotification = false;
        for (String p : std.permissions) {
            if (p.contains("POST_NOTIFICATIONS")) { hasNotification = true; break; }
        }
        assertTrue("普通权限档应该包含通知权限", hasNotification);
    }

    @Test
    public void specialLevelsUseMarkers() {
        // 无障碍 / 无线调试 / 设备管理员 / Root 不在 OxPermissions.items() 里，
        // 用 @ 开头的标记。
        for (String id : new String[]{
                OxPermissionLevel.ACCESSIBILITY, OxPermissionLevel.WIRELESS,
                OxPermissionLevel.DEVICE_ADMIN, OxPermissionLevel.ROOT}) {
            OxPermissionLevel.Level l = OxPermissionLevel.byId(id);
            assertNotNull(l);
            assertTrue("等级 " + id + " 应该用 @ 标记", l.permissions.length > 0);
            assertTrue("等级 " + id + " 的标记应该以 @ 开头",
                    l.permissions[0].startsWith("@"));
        }
    }

    @Test
    public void standardLevelDoesNotContainSpecialMarkers() {
        // 普通权限档只有运行时权限，不该混进 @ 标记。
        OxPermissionLevel.Level std = OxPermissionLevel.byId(OxPermissionLevel.STANDARD);
        assertNotNull(std);
        for (String p : std.permissions) {
            assertFalse("普通权限档不该有特殊标记：" + p, p.startsWith("@"));
        }
    }
}
