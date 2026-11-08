package org.telegram.ox.ui.icon;

import android.app.Activity;
import android.os.Bundle;
import android.view.Gravity;
import android.view.ViewGroup;
import android.widget.GridLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.ArrayList;
import java.util.List;

/**
 * 图标画廊：38 个语义图标全部画出来，带名字。
 *
 * <pre>
 * adb shell am start -n io.github.blancatora.orionekox.debug/org.telegram.ox.ui.icon.OxIconGalleryActivity
 * </pre>
 */
public class OxIconGalleryActivity extends org.telegram.ox.ui.shell.OxMaterialActivity {

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);

        ScrollView scroll = new ScrollView(this);
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.setPadding(dp(16), dp(16), dp(16), dp(32));

        TextView title = new TextView(this);
        title.setText("OxUI 图标 · " + OxIcons.size() + " 个");
        title.setTextSize(22);
        title.setPadding(0, 0, 0, dp(4));
        root.addView(title);

        TextView sub = new TextView(this);
        sub.setText("24×24 视口 · 1.75 线宽 · 语义名唯一");
        sub.setTextSize(12);
        sub.setTextColor(0xFF888888);
        sub.setPadding(0, 0, 0, dp(16));
        root.addView(sub);

        // 网格：每行 4 个
        GridLayout grid = new GridLayout(this);
        grid.setColumnCount(4);

        List<String> names = new ArrayList<>();
        for (String n : OxIcons.names()) names.add(n);

        for (String name : names) {
            LinearLayout cell = new LinearLayout(this);
            cell.setOrientation(LinearLayout.VERTICAL);
            cell.setGravity(Gravity.CENTER);
            cell.setPadding(dp(8), dp(12), dp(8), dp(12));

            OxIconDrawable icon = new OxIconDrawable(OxIcons.get(name));
            icon.tint(0xFF0E2A24);
            icon.setBounds(0, 0, dp(32), dp(32));

            android.widget.ImageView iv = new android.widget.ImageView(this);
            iv.setImageDrawable(icon);
            iv.setLayoutParams(new LinearLayout.LayoutParams(dp(32), dp(32)));
            cell.addView(iv);

            TextView label = new TextView(this);
            label.setText(name);
            label.setTextSize(9);
            label.setTextColor(0xFF666666);
            label.setPadding(0, dp(6), 0, 0);
            label.setSingleLine(true);
            cell.addView(label);

            GridLayout.LayoutParams lp = new GridLayout.LayoutParams();
            lp.width = 0;
            lp.height = ViewGroup.LayoutParams.WRAP_CONTENT;
            lp.columnSpec = GridLayout.spec(GridLayout.UNDEFINED, 1f);
            grid.addView(cell, lp);
        }

        root.addView(grid);
        scroll.addView(root);
        setContentView(scroll);
        applyBarColors();
        // 状态栏留白。用系统给的真实高度，不写死 48dp。
        org.telegram.ox.ui.shell.OxInsets.edgeToEdge(this);
        org.telegram.ox.ui.shell.OxInsets.applyTop(scroll);
    }

    private int dp(float v) {
        return Math.round(android.util.TypedValue.applyDimension(
                android.util.TypedValue.COMPLEX_UNIT_DIP, v,
                getResources().getDisplayMetrics()));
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
