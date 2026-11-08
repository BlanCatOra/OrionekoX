package org.telegram.ox.ui.message;

import android.app.Activity;
import android.os.Bundle;
import android.view.Gravity;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.ui.skin.SkinDocument;
import org.telegram.ox.ui.skin.SkinEngine;

import java.io.InputStream;

/**
 * 折叠卡片验收页。设计稿 D1 定稿 3-1（思考）和 3-2（工具调用）。
 *
 * <pre>
 * adb shell am start -n <pkg>/org.telegram.ox.ui.message.OxCardActivity
 * </pre>
 */
public class OxCardActivity extends org.telegram.ox.ui.shell.OxMaterialActivity {

    private static final String ASSET = "oxskin/all-skins.json";

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        loadSkinIfNeeded();

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);

        // 顶栏 52dp（设计稿 3-1 有）
        LinearLayout header = new LinearLayout(this);
        header.setOrientation(LinearLayout.HORIZONTAL);
        header.setGravity(Gravity.CENTER_VERTICAL);
        header.setPadding(dp(8), 0, dp(8), 0);

        android.widget.ImageView back = new android.widget.ImageView(this);
        back.setScaleType(android.widget.ImageView.ScaleType.CENTER_INSIDE);
        back.setImageDrawable(new org.telegram.ox.ui.icon.OxIconDrawable(
                org.telegram.ox.ui.icon.OxIcons.get("back")));
        header.addView(back, new LinearLayout.LayoutParams(dp(40), dp(40)));

        android.widget.TextView title = new android.widget.TextView(this);
        title.setText("Puppy");
        title.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 16);
        title.setTypeface(org.telegram.ox.ui.font.OxFonts.medium(this));
        title.setIncludeFontPadding(false);
        header.addView(title, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        android.widget.ImageView more = new android.widget.ImageView(this);
        more.setScaleType(android.widget.ImageView.ScaleType.CENTER_INSIDE);
        more.setImageDrawable(new org.telegram.ox.ui.icon.OxIconDrawable(
                org.telegram.ox.ui.icon.OxIcons.get("more")));
        header.addView(more, new LinearLayout.LayoutParams(dp(40), dp(40)));

        root.addView(header, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(52)));

        // 第一条消息：头像 + 名字 + 正文 + 时间（设计稿 3-1 有）
        LinearLayout msg = new LinearLayout(this);
        msg.setOrientation(LinearLayout.HORIZONTAL);
        msg.setPadding(dp(16), dp(16), dp(16), 0);

        android.widget.TextView avatar = new android.widget.TextView(this);
        avatar.setText("P");
        avatar.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 12);
        avatar.setGravity(Gravity.CENTER);
        avatar.setIncludeFontPadding(false);
        LinearLayout.LayoutParams avLp = new LinearLayout.LayoutParams(dp(30), dp(30));
        avLp.rightMargin = dp(10);
        msg.addView(avatar, avLp);

        LinearLayout msgCol = new LinearLayout(this);
        msgCol.setOrientation(LinearLayout.VERTICAL);

        android.widget.TextView name = new android.widget.TextView(this);
        name.setText("Puppy");
        name.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 12);
        name.setTypeface(org.telegram.ox.ui.font.OxFonts.medium(this));
        name.setIncludeFontPadding(false);
        msgCol.addView(name, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(18)));

        android.widget.TextView body = new android.widget.TextView(this);
        body.setText("\u5e2e\u6211\u770b\u4e0b\u8fd9\u4e2a\u6784\u5efa"
                + "\u4e3a\u4ec0\u4e48\u5931\u8d25\u3002");
        body.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 16);
        body.setIncludeFontPadding(false);
        msgCol.addView(body, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(27)));

        android.widget.TextView time = new android.widget.TextView(this);
        time.setText("09:38");
        time.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 11);
        time.setTypeface(org.telegram.ox.ui.font.OxFonts.mono());
        time.setIncludeFontPadding(false);
        msgCol.addView(time, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(14)));

        msg.addView(msgCol, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        root.addView(msg, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 卡片区：左右 20dp 内边距
        LinearLayout cards = new LinearLayout(this);
        cards.setOrientation(LinearLayout.VERTICAL);
        cards.setPadding(dp(20), dp(16), dp(20), dp(16));

        // 3-1 思考卡片：展开
        OxCollapseCard thinking = new OxCollapseCard(this);
        thinking.setKind(OxCollapseCard.Kind.THINKING);
        thinking.setContent("\u601d\u8003", "Puppy \u00b7 2.4s");
        thinking.setBody("\u6784\u5efa\u5931\u8d25\u5728 :TMessagesProj:compileAfatDebug\u3002"
                + "\u5148\u770b\u662f\u4e0d\u662f\u4f9d\u8d56\u6ca1\u89e3\u6790\uff0c"
                + "\u8fd8\u662f\u6e90\u7801\u6709\u8bed\u6cd5\u9519\u3002\n"
                + "google-services.json \u7f3a\u5931\u3002");
        thinking.setExpanded(true);
        cards.addView(thinking, cardLp(0));

        // 3-2 工具成功：展开
        OxCollapseCard ok = new OxCollapseCard(this);
        ok.setKind(OxCollapseCard.Kind.TOOL_OK);
        ok.setContent("\u5df2\u8bfb\u53d6\u6784\u5efa\u65e5\u5fd7",
                "Puppy \u00b7 1.2s \u00b7 4.8 KB");
        ok.setBody("> Task :TMessagesProj:compileAfatDebug FAILED\n"
                + "> Caused by: File google-services.json is missing");
        ok.setExpanded(true);
        cards.addView(ok, cardLp(8));

        // 3-2 工具失败：收起
        OxCollapseCard fail = new OxCollapseCard(this);
        fail.setKind(OxCollapseCard.Kind.TOOL_FAIL);
        fail.setContent("gradle test \u8fd0\u884c\u5931\u8d25",
                "Puppy \u00b7 38.4s \u00b7 \u9000\u51fa\u7801 1");
        fail.setBody("> Task :TMessagesProj:testDebugUnitTest FAILED");
        fail.setExpanded(false);
        cards.addView(fail, cardLp(8));

        root.addView(cards, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        scroll.addView(root, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        FrameLayout wrap = new FrameLayout(this);
        wrap.addView(scroll, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        wrap.setFitsSystemWindows(true);
        setContentView(wrap);
        // 状态栏留白。用系统给的真实高度，不写死 48dp。
        org.telegram.ox.ui.shell.OxInsets.edgeToEdge(this);
        org.telegram.ox.ui.shell.OxInsets.applyTop(wrap);

        applySystemBars();
        // 统一页面切换动画（M3 forward/backward）
        org.telegram.ox.ui.motion.OxMotion.applyPageTransition(this);
    }

    @NonNull
    private LinearLayout.LayoutParams cardLp(float topGap) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.topMargin = dp(topGap);
        return lp;
    }

    private void applySystemBars() {
        int bg = 0xFFF6F2E9;
        if (SkinEngine.document() != null) {
            org.telegram.ox.ui.skin.ResolvedStyle page =
                    SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
            bg = page.color("background", 0xFFF6F2E9);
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
            c.setSystemBarsAppearance(mask, mask);
        } catch (Throwable t) {
        org.telegram.ox.OxLog.ignorable("OxCardActivity", "低版本系统不支持该 API", t);
        }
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
        org.telegram.ox.OxLog.w("OxCardActivity", "操作失败", t);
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
        org.telegram.ox.OxLog.e("OxCardActivity", "解析 JSON 失败", t);
        }
    }

    private int dp(float v) {
        return Math.round(android.util.TypedValue.applyDimension(
                android.util.TypedValue.COMPLEX_UNIT_DIP, v,
                getResources().getDisplayMetrics()));
    }
}
