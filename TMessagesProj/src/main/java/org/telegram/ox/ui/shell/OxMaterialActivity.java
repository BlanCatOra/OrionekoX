package org.telegram.ox.ui.shell;

import android.app.Activity;
import android.os.Bundle;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import org.telegram.ox.ui.skin.SkinEngine;

/** Shared native page host. It does not replace page controllers, content or insets. */
public abstract class OxMaterialActivity extends Activity {
    private static final java.util.concurrent.CopyOnWriteArrayList<java.lang.ref.WeakReference<OxMaterialActivity>>
            LIVE_ACTIVITIES = new java.util.concurrent.CopyOnWriteArrayList<>();
    private OxMaterialScene materialScene;
    private OxMaterialStyler styler;

    /**
     * M2.13 / Q4 / M7.1：在材质开关或性能档位变化时就地刷新所有存活页面的光学与样式，
     * 绝不调用 recreate() 清空用户正在编辑的输入框草稿或列表滚动位置。
     */
    public static void refreshAllLiveScenes(boolean autoDowngradeNotice,
                                            @androidx.annotation.Nullable String newTier,
                                            @androidx.annotation.Nullable String reason) {
        org.telegram.ox.OxRuntime.runOnUi(() -> {
            boolean notified = false;
            for (java.lang.ref.WeakReference<OxMaterialActivity> ref : LIVE_ACTIVITIES) {
                OxMaterialActivity act = ref.get();
                if (act == null || act.isFinishing() || act.isDestroyed()) continue;
                act.refreshMaterialInPlace();
                if (autoDowngradeNotice && !notified
                        && act == org.telegram.ox.OxEmailApprovalGate.currentForegroundActivity()) {
                    notified = true;
                    String label = OxOpticsPolicy.tierLabel(newTier);
                    String why = (reason == null || reason.isEmpty()) ? "系统资源紧张" : reason;
                    org.telegram.ox.ui.component.OxDialog.toast(act,
                            "已自动切至「" + label + "」（" + why + "），可在现代材质页锁定档位");
                }
            }
            // 同 OxIdentityEvents：COW + desugaring 下不能用 removeIf（会崩）。
            org.telegram.ox.OxSafeRemove.removeIf(LIVE_ACTIVITIES, r -> {
                OxMaterialActivity a = r.get();
                return a == null || a.isDestroyed();
            });
        });
    }

    public void refreshMaterialInPlace() {
        if (materialScene == null) return;
        if (OxMaterial.enabled()) {
            if (styler != null) styler.refresh();
            OxMaterialScene.styleSystemBars(this, SkinEngine.isDark());
        } else if (styler != null) {
            styler.restore();
        }
        materialScene.invalidateBackdrop();
        materialScene.refreshBackdrop();
    }

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        LIVE_ACTIVITIES.add(new java.lang.ref.WeakReference<>(this));
        org.telegram.ox.ui.settings.OxSettingsActivity.loadSkinIfNeeded(this);
        // E-12：跟随系统深浅色（用户手动切过就不覆盖）。
        org.telegram.ox.ui.skin.SkinSwitcher.followSystem(this);
    }

    /**
     * J-06：返回转场统一。
     *
     * <p>所有 OxUI 页面都继承这个类，重写 finish() 后每个页面的返回
     * 都走反向 shared axis（当前页右滑走、上一页左滑回，250ms）。
     *
     * <p>首页（OxHomeActivity）没有「上一页」，返回就是退出应用，
     * 用 isTaskRoot() 判断，避免退出时播一个没有目标的转场。
     */
    @Override public void startActivity(android.content.Intent intent) {
        stampBackSource(intent);
        super.startActivity(intent);
        org.telegram.ox.ui.motion.OxMotion.applyPageTransition(this);
    }

    @Override public void startActivity(android.content.Intent intent, Bundle options) {
        stampBackSource(intent);
        super.startActivity(intent, options);
        org.telegram.ox.ui.motion.OxMotion.applyPageTransition(this);
    }

    private void stampBackSource(android.content.Intent intent) {
        if (intent == null) return;
        try {
            if (!intent.hasExtra(OxBackNav.EXTRA_SOURCE_LABEL)) {
                intent.putExtra(OxBackNav.EXTRA_SOURCE_LABEL, OxBackNav.pageLabelOf(this));
            }
        } catch (Throwable ignored) { }
    }

    @Override public void finish() {
        super.finish();
        if (!isTaskRoot()) {
            org.telegram.ox.ui.motion.OxMotion.applyPageTransitionBack(this);
        }
    }

    @Override public void setContentView(View view) {
        setContentView(view, new ViewGroup.LayoutParams(-1, -1));
    }

    @Override public void setContentView(View view, ViewGroup.LayoutParams params) {
        if (view instanceof OxMaterialScene) {
            materialScene = (OxMaterialScene) view;
            OxBackNav.upgradeLegacyBackButtons(this, view);
            super.setContentView(view, params);
            materialScene.getViewTreeObserver().addOnGlobalLayoutListener(()->OxTypography.fitTree(materialScene));
            return;
        }
        OxBackNav.upgradeLegacyBackButtons(this, view);
        materialScene = new OxMaterialScene(this, OxMaterialPages.of(this));
        materialScene.addView(view, new FrameLayout.LayoutParams(params.width, params.height));
        styler = new OxMaterialStyler(view);
        super.setContentView(materialScene, new ViewGroup.LayoutParams(-1, -1));
        // Also covers content added after setContentView and Agent list/profile replacements.
        materialScene.getViewTreeObserver().addOnGlobalLayoutListener(() -> {
            OxBackNav.upgradeLegacyBackButtons(this, view);
            if (OxMaterial.enabled()) styler.apply();
        });
        // Q3=A / R11：不执行全屏中心圆形扩散（CircularReveal），统一走平滑共享轴过渡与系统预测性返回。
    }

    @Override protected void onResume() {
        super.onResume();
        org.telegram.ox.OxEmailApprovalGate.trackForegroundActivity(this);
        if (materialScene != null) materialScene.post(() -> {
            if (isFinishing()) return;
            if (OxMaterial.enabled()) {
                if (styler != null) styler.refresh();
                OxMaterialScene.styleSystemBars(this, SkinEngine.isDark());
            } else if (styler != null) {
                styler.restore();
            }
            materialScene.refreshBackdrop();
        });
    }

    @Override protected void onPause() {
        if (org.telegram.ox.OxEmailApprovalGate.currentForegroundActivity() == this) {
            org.telegram.ox.OxEmailApprovalGate.trackForegroundActivity(null);
        }
        super.onPause();
    }
}
