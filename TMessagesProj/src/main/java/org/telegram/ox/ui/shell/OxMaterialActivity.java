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
