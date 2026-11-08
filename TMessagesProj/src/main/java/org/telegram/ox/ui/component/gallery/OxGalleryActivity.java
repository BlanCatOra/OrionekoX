package org.telegram.ox.ui.component.gallery;

import android.app.Activity;
import android.os.Bundle;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.ScrollView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.ui.skin.SkinDocument;
import org.telegram.ox.ui.skin.SkinEngine;

import java.io.InputStream;

/**
 * 组件画廊入口。debug 构建用，从 adb 直接拉起：
 * <pre>
 * adb shell am start -n io.github.blancatora.orionekox.debug/org.telegram.ox.ui.component.gallery.OxGalleryActivity
 * </pre>
 *
 * <p>启动时从 {@code assets/oxskin/all-skins.json} 读 18 套预设，
 * 默认加载第一套，顶部有切换条。
 */
public class OxGalleryActivity extends org.telegram.ox.ui.shell.OxMaterialActivity {

    private static final String ASSET = "oxskin/all-skins.json";

    @Nullable private JSONObject allSkins;
    @NonNull private LinearLayout root = null;

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        allSkins = loadAsset();

        // 默认加载第一套
        if (allSkins != null && SkinEngine.document() == null) {
            JSONObject first = allSkins.optJSONObject(PaletteSwitcher.PALETTES[0]);
            if (first != null) {
                SkinDocument doc = SkinDocument.fromJson(first);
                SkinEngine.setDocument(doc, doc.tokens, doc.isDark());
            }
        }

        rebuild();
    }

    private void rebuild() {
        ScrollView scroll = new ScrollView(this);
        LinearLayout col = new LinearLayout(this);
        col.setOrientation(LinearLayout.VERTICAL);

        // 背景跟随皮肤的 bg 令牌
        scroll.setBackgroundColor(resolveBg());

        // 切换条
        if (allSkins != null) {
            col.addView(PaletteSwitcher.build(this, allSkins, this::rebuild));
        }

        // 画廊本体
        col.addView(ComponentGallery.build(this),
                new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        scroll.addView(col);
        setContentView(scroll);
        applyBarColors();
        root = col;
    }

    /** 从当前皮肤读页面背景色。 */
    private int resolveBg() {
        try {
            org.telegram.ox.ui.skin.ResolvedStyle s =
                    SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
            return s.color("background", 0xFFFFFFFF);
        } catch (Throwable t) {
            return 0xFFFFFFFF;
        }
    }

    @Nullable
    private JSONObject loadAsset() {
        try {
            InputStream in = getAssets().open(ASSET);
            byte[] buf = new byte[in.available()];
            int read = in.read(buf);
            in.close();
            return new JSONObject(new String(buf, 0, read, "UTF-8"));
        } catch (Exception e) {
            return null;
        }
    }

    /**
     * 状态栏和导航栏配色。
     *
     * <p>三样都要设：状态栏色、导航栏色、DecorView 底色。
     * 只设前两个的话，edge-to-edge 下 DecorView 的默认黑底会从
     * 状态栏那条缝透出来，浅色皮肤下就是一条黑带。
     */
    private void applyBarColors() {
        int bg = 0xFFFFFFFF;
        boolean dark = false;
        try {
            org.telegram.ox.ui.skin.ResolvedStyle page =
                    org.telegram.ox.ui.skin.SkinEngine.resolve(
                            "page", null,
                            org.telegram.ox.ui.skin.SkinEngine.STATE_DEFAULT, null);
            bg = page.color("background", 0xFFFFFFFF);
            dark = org.telegram.ox.ui.skin.SkinEngine.isDark();
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxGallery", "读皮肤失败，用默认色", t);
        }
        getWindow().setStatusBarColor(bg);
        getWindow().setNavigationBarColor(bg);
        getWindow().getDecorView().setBackgroundColor(bg);
        if (android.os.Build.VERSION.SDK_INT < 30) return;
        try {
            android.view.WindowInsetsController c = getWindow().getInsetsController();
            if (c == null) return;
            int mask = android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                    | android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
            c.setSystemBarsAppearance(dark ? 0 : mask, mask);
        } catch (Throwable t) {
            org.telegram.ox.OxLog.ignorable("OxGallery", "低版本系统不支持该 API", t);
        }
    }

}
