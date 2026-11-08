package org.telegram.ox.ui.common;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.os.Bundle;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinDocument;
import org.telegram.ox.ui.skin.SkinEngine;

import java.io.InputStream;

/**
 * 开发中提示页。
 *
 * <p>主页上有些卡片对应的页面还没做。点这些卡片进到这里，页面上写清
 * 是哪一项、还在开发。这样点下去有反应，用户知道点对了。
 */
public class OxWipActivity extends org.telegram.ox.ui.shell.OxMaterialActivity {

    /** 传进来的功能名。 */
    public static final String EXTRA_TITLE = "title";

    private static final String ASSET = "oxskin/all-skins.json";

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        loadSkinIfNeeded();

        String title = getIntent().getStringExtra(EXTRA_TITLE);
        if (title == null || title.isEmpty()) title = "\u8fd9\u4e2a\u529f\u80fd";

        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int bg = page.color("background", 0xFFF6F2E9);
        int fg = page.color("text", 0xFF0A251F);
        int muted = page.color("muted", 0xFF666D60);

        // 顶栏：返回按钮在左，点它回上一页。
        // 这个页面是从主页卡片点进来的，没有返回按钮就出不去。
        LinearLayout topBar = new LinearLayout(this);
        topBar.setOrientation(LinearLayout.HORIZONTAL);
        topBar.setGravity(Gravity.CENTER_VERTICAL);
        topBar.setPadding(dp(8), 0, dp(8), 0);

        FrameLayout back = new FrameLayout(this);
        back.setClickable(true);
        back.setContentDescription("返回");
        back.setFocusable(true);
        back.setTag("back");
        ImageView backIcon = new ImageView(this);
        backIcon.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        backIcon.setImageDrawable(new org.telegram.ox.ui.icon.OxIconDrawable(
                org.telegram.ox.ui.icon.OxIcons.get("back")));
        backIcon.setTag("backIcon");
        back.addView(backIcon, new FrameLayout.LayoutParams(
                dp(20), dp(20), Gravity.CENTER));
        topBar.addView(back, new LinearLayout.LayoutParams(dp(48), dp(48)));

        back.setOnClickListener(v -> finish());
        org.telegram.ox.ui.motion.OxMotion.press(back);

        LinearLayout col = new LinearLayout(this);
        col.setOrientation(LinearLayout.VERTICAL);
        col.setGravity(Gravity.CENTER);
        col.setPadding(dp(32), 0, dp(32), 0);

        TextView t = new TextView(this);
        t.setText(title);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, 24);
        t.setTypeface(OxFonts.medium(this));
        t.setGravity(Gravity.CENTER);
        t.setTextColor(fg);
        col.addView(t, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        TextView sub = new TextView(this);
        sub.setText("\u8fd9\u4e2a\u529f\u80fd\u6b63\u5728\u5f00\u53d1\u4e2d");
        sub.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        sub.setGravity(Gravity.CENTER);
        sub.setTextColor(muted);
        LinearLayout.LayoutParams subLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        subLp.topMargin = dp(12);
        col.addView(sub, subLp);

        // 竖排：顶栏在上，内容居中占满剩余
        LinearLayout pageCol = new LinearLayout(this);
        pageCol.setOrientation(LinearLayout.VERTICAL);
        pageCol.addView(topBar, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(56)));
        pageCol.addView(col, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

        FrameLayout wrap = new FrameLayout(this);
        wrap.addView(pageCol, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        wrap.setBackgroundColor(bg);
        wrap.setFitsSystemWindows(true);
        setContentView(wrap);
        // 状态栏留白。用系统给的真实高度，不写死 48dp。
        org.telegram.ox.ui.shell.OxInsets.edgeToEdge(this);
        org.telegram.ox.ui.shell.OxInsets.applyTop(wrap);

        backIcon.setColorFilter(fg);

        getWindow().setStatusBarColor(bg);
        getWindow().setNavigationBarColor(bg);
        if (android.os.Build.VERSION.SDK_INT >= 30) {
            try {
                android.view.WindowInsetsController c = getWindow().getInsetsController();
                if (c != null) {
                    int mask = android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                            | android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                    c.setSystemBarsAppearance(mask, mask);
                }
            } catch (Throwable oxErr) {
            org.telegram.ox.OxLog.ignorable("OxWipActivity", "低版本系统不支持该 API", oxErr);
            }
        }
    }

    /** 从主页跳过来。 */
    @NonNull
    public static Intent intentFor(@NonNull Context ctx, @NonNull String title) {
        Intent i = new Intent(ctx, OxWipActivity.class);
        i.putExtra(EXTRA_TITLE, title);
        return i;
    }

    private int dp(float v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }

    private void loadSkinIfNeeded() {
        // 1. 用户存过的当前皮肤
        try {
            org.telegram.ox.ui.skin.SkinStore store =
                    new org.telegram.ox.ui.skin.SkinStore(getFilesDir());
            SkinDocument saved = store.loadCurrent(SkinDocument.TARGET_OXUI);
            if (saved != null) {
                SkinEngine.setDocument(saved, saved.tokens, saved.isDark());
                return;
            }
        } catch (Throwable t) {
        org.telegram.ox.OxLog.w("OxWipActivity", "操作失败", t);
        }

        if (SkinEngine.document() != null) return;
        try {
            InputStream in = getAssets().open(ASSET);
            byte[] buf = new byte[in.available()];
            int read = in.read(buf);
            in.close();
            JSONObject all = new JSONObject(new String(buf, 0, read, "UTF-8"));
            JSONObject first = all.optJSONObject("qingmo-light");
            if (first != null) {
                SkinDocument doc = SkinDocument.fromJson(first);
                SkinEngine.setDocument(doc, doc.tokens, doc.isDark());
            }
        } catch (Exception t) {
        org.telegram.ox.OxLog.e("OxWipActivity", "解析 JSON 失败", t);
        }
    }
}
