package org.telegram.ox.ui.shell;

import android.app.Activity;
import android.os.Bundle;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import org.telegram.ox.ui.skin.SkinEngine;

/** Shared native page host. It does not replace page controllers, content or insets. */
public abstract class OxMaterialActivity extends Activity {
    private OxMaterialScene materialScene;
    private OxMaterialStyler styler;

    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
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
            super.setContentView(view, params);
            materialScene.getViewTreeObserver().addOnGlobalLayoutListener(()->OxTypography.fitTree(materialScene));
            return;
        }
        materialScene = new OxMaterialScene(this, OxMaterialPages.of(this));
        materialScene.addView(view, new FrameLayout.LayoutParams(params.width, params.height));
        styler = new OxMaterialStyler(view);
        super.setContentView(materialScene, new ViewGroup.LayoutParams(-1, -1));
        // Also covers content added after setContentView and Agent list/profile replacements.
        materialScene.getViewTreeObserver().addOnGlobalLayoutListener(() -> {
            if (OxMaterial.enabled()) styler.apply();
        });
        // P8 接线：入场圆形扩散。
        //
        // 为什么需要这一步：v4 P8 写了 OxReveal（circularReveal /
        // maxRadius / setRippleHotspot / installHotspotFollower），
        // 但一处都没被调用。页面切换是硬切——没有过渡，观感生硬。
        //
        // 这里在 setContentView 之后给 materialScene 做一次从中心扩散的
        // 入场动画。所有 OxUI 页面都继承这个类，一处接线全部生效。
        //
        // 无障碍「减少动画」开启时跳过（OxMotion.reduced()）。
        // 失败不影响页面显示——扩散只是装饰。
        revealIn();
    }

    /**
     * P8：入场圆形扩散。
     *
     * <p>从内容区中心扩散，半径取到最远角的距离（保证盖满）。
     *
     * <p>跳过条件：无障碍减少动画 / View 还没尺寸 / API 低于 21。
     */
    private void revealIn() {
        try {
            if (org.telegram.ox.ui.motion.OxMotion.reduced()) return;
            if (materialScene == null) return;
            materialScene.post(() -> {
                try {
                    int w = materialScene.getWidth();
                    int h = materialScene.getHeight();
                    if (w <= 0 || h <= 0) return;
                    org.telegram.ox.ui.motion.OxReveal.revealAt(
                            materialScene, w / 2f, h / 2f, true);
                } catch (Throwable ignored) {
                    // 扩散失败不影响页面
                }
            });
        } catch (Throwable ignored) {
            // 同上
        }
    }

    @Override protected void onResume() {
        super.onResume();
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
}
