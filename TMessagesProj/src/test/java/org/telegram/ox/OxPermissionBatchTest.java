package org.telegram.ox;

import static org.junit.Assert.assertTrue;

import org.junit.Test;

/**
 * C-03：权限清单逐项授权 + 批量授权。
 *
 * <p>验收：逐项点击都有反馈，状态实时更新；勾选多行能一次性请求。
 */
public class OxPermissionBatchTest {

    private String src() {
        try {
            return new String(java.nio.file.Files.readAllBytes(
                    java.nio.file.Paths.get(
                            "src/main/java/org/telegram/ox/ui/onboarding/OxOnboardingOxView.java")),
                    java.nio.charset.StandardCharsets.UTF_8);
        } catch (Throwable t) {
            return "";
        }
    }

    @Test
    public void hasBatchSelectionSet() {
        String s = src();
        assertTrue("应有 permChecked 集合", s.contains("permChecked"));
        assertTrue("应是 LinkedHashSet（保持勾选顺序）",
                s.contains("LinkedHashSet<String> permChecked"));
    }

    @Test
    public void hasBatchButton() {
        String s = src();
        assertTrue("应有 permBatchBtn 字段", s.contains("permBatchBtn"));
        assertTrue("按钮文案应含「授权选中项」",
                s.contains("\\u6388\\u6743\\u9009\\u4e2d\\u9879"));
    }

    @Test
    public void batchButtonHiddenWhenEmpty() {
        String s = src();
        assertTrue("勾选为空时应 GONE", s.contains("permBatchBtn.setVisibility(View.GONE)"));
        assertTrue("勾选非空时应 VISIBLE", s.contains("permBatchBtn.setVisibility(View.VISIBLE)"));
    }

    @Test
    public void hasBatchRequestMethod() {
        String s = src();
        assertTrue("应有 requestBatchPermissions", s.contains("private void requestBatchPermissions"));
        assertTrue("应调 requestPermissions 传数组",
                s.contains("act.requestPermissions(pending.toArray(new String[0]), REQ_PERMISSION)"));
    }

    @Test
    public void batchSkipsGrantedAndNotApplicable() {
        String s = src();
        assertTrue("批量应跳过已授权", s.contains("if (st == org.telegram.ox.OxPermissions.State.GRANTED) continue;"));
        assertTrue("批量应跳过不适用", s.contains("if (st == org.telegram.ox.OxPermissions.State.NOT_APPLICABLE) continue;"));
    }

    @Test
    public void batchMarksAskedBeforeRequest() {
        // 记一笔「申请过」，下次才能区分「拒绝」与「永久拒绝」。
        String s = src();
        assertTrue("批量请求前应 markAsked", s.contains("org.telegram.ox.OxPermissions.markAsked(act, perm)"));
    }

    @Test
    public void permRowHasCheckbox() {
        String s = src();
        assertTrue("应有 permRow 方法", s.contains("private LinearLayout permRow("));
        assertTrue("应用 OxCheckView", s.contains("OxCheckView box = new OxCheckView("));
    }

    @Test
    public void grantedRowsHaveNoCheckbox() {
        // 已授权的行不给勾选框，留占位保持对齐。
        String s = src();
        assertTrue("已授权应走 else 分支留占位", s.contains("// 已授权：留占位保持对齐。"));
    }

    @Test
    public void badgeTriggersSingleGrant() {
        // 整行点击用于切换选中，单项授权挪到状态徽章上。
        String s = src();
        assertTrue("徽章应挂单项授权", s.contains("badge.setOnClickListener(v -> onPermissionTapped(perm))"));
    }

    @Test
    public void singleGrantStillWorks() {
        // C-03 原有能力不能丢。
        String s = src();
        assertTrue("应有 onPermissionTapped", s.contains("private void onPermissionTapped("));
        assertTrue("应调 requestPermissions 单项",
                s.contains("act.requestPermissions(new String[]{permission}, REQ_PERMISSION)"));
    }

    @Test
    public void permanentlyDeniedOffersSettings() {
        // 授权失败（永久拒绝）→ 显示「去设置里手动开启」。
        String s = src();
        assertTrue("应处理 PERMANENTLY_DENIED", s.contains("case PERMANENTLY_DENIED:"));
        assertTrue("应提供去设置入口", s.contains("org.telegram.ox.OxPermissions.openAppSettings(act)"));
    }

    @Test
    public void specialPermissionsGoToSystemSettings() {
        // 无障碍 / 设备管理员走系统设置，不能直接弹框。
        String s = src();
        assertTrue("无障碍应走 openSettings", s.contains("org.telegram.ox.OxAccessibility.openSettings("));
        assertTrue("设备管理员应走 onDeviceAdminTapped", s.contains("onDeviceAdminTapped()"));
    }

    @Test
    public void resultRebuildsList() {
        // 授权回来要重建列表，状态实时更新。
        String s = src();
        assertTrue("应有 onPermissionResult", s.contains("void onPermissionResult()"));
        assertTrue("结果回来应 rebuildPermissions", s.contains("rebuildPermissions()"));
    }
}
