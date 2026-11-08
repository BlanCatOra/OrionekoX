package org.telegram.ox.ui.shell;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.OxMode;
import org.telegram.ox.ui.agents.OxAgentsActivity;
import org.telegram.ox.ui.chat.OxChatActivity;
import org.telegram.ox.ui.home.OxHomeActivity;
import org.telegram.ox.ui.memory.OxMemoryActivity;
import org.telegram.ox.ui.settings.OxSettingsActivity;
import org.telegram.ox.ui.skin.SkinDocument;
import org.telegram.ox.ui.skin.SkinEngine;
import org.telegram.ox.ui.terminal.OxTerminalActivity;

/**
 * OxUI 主界面。
 *
 * <p>这是 OxUI 的入口：底部悬浮导航四项（会话 / 联系人 / 设置 / 我的），
 * 点哪项换哪个页面。每个页面是独立的 Activity，这里负责跳转。
 *
 * <p>为什么用 Activity 跳转而不是 Fragment：各个页面已经写成独立 Activity
 * （验收时可以直接 am start 打开），改成 Fragment 要重写一遍生命周期，
 * 收益不大。跳转时用 overridePendingTransition 关掉动画，读起来像同页切换。
 */
public class OxShellActivity extends org.telegram.ox.ui.shell.OxMaterialActivity {

    private static final String ASSET = "oxskin/all-skins.json";

    /** 底栏四项：id、图标、文字、目标 Activity。 */
    @NonNull
    private static final Object[][] NAV = {
            {"chats", "agents", "\u4f1a\u8bdd", OxChatActivity.class},
            {"contacts", "contact", "\u8054\u7cfb\u4eba", OxAgentsActivity.class},
            {"settings", "settings", "\u8bbe\u7f6e", OxSettingsActivity.class},
            {"profile", "contact", "\u6211\u7684", OxMemoryActivity.class},
    };

    @Nullable private JSONObject allSkins;
    @NonNull private OxShell shell = null;
    @NonNull private String selected = "chats";

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        allSkins = loadAsset();
        loadSkinIfNeeded();

        shell = new OxShell(this);
        shell.nav().setOnItemSelected(this::onNavSelected);
        shell.nav().setSelected(selected);
        shell.content().addView(placeholder());

        FrameLayout wrap = new FrameLayout(this);
        wrap.addView(shell, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        wrap.setFitsSystemWindows(true);
        setContentView(wrap);
        // 状态栏留白。用系统给的真实高度，不写死 48dp。
        org.telegram.ox.ui.shell.OxInsets.edgeToEdge(this);
        org.telegram.ox.ui.shell.OxInsets.applyTop(wrap);

        applySystemBars();
    }

    /** 底栏点击：跳到对应页面。 */
    private void onNavSelected(@NonNull String id) {
        selected = id;
        for (Object[] item : NAV) {
            if (!id.equals(item[0])) continue;
            Class<?> target = (Class<?>) item[3];
            Intent intent = new Intent(this, target);
            // 会话页是主页面，其余页面返回时回到这里
            startActivity(intent);
            overridePendingTransition(
                    org.telegram.ox.ui.motion.OxMotion.pageEnterAnim(this),
                    org.telegram.ox.ui.motion.OxMotion.pageExitAnim(this));
            return;
        }
    }

    @NonNull
    private View placeholder() {
        android.widget.TextView tv = new android.widget.TextView(this);
        tv.setText("\u9009\u4e00\u9879\u5f00\u59cb");
        tv.setGravity(Gravity.CENTER);
        tv.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 15);
        int muted = 0xFF666D60;
        if (SkinEngine.document() != null) {
            org.telegram.ox.ui.skin.ResolvedStyle page =
                    SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
            muted = page.color("muted", 0xFF666D60);
        }
        tv.setTextColor(muted);
        return tv;
    }

    /** 状态栏和导航栏跟皮肤走。 */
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
        org.telegram.ox.OxLog.ignorable("OxShellActivity", "低版本系统不支持该 API", t);
        }
    }

    @Nullable
    private JSONObject loadAsset() {
        try {
            java.io.InputStream in = getAssets().open(ASSET);
            byte[] buf = new byte[in.available()];
            int read = in.read(buf);
            in.close();
            return new JSONObject(new String(buf, 0, read, "UTF-8"));
        } catch (Exception e) {
            return null;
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
        org.telegram.ox.OxLog.w("OxShellActivity", "操作失败", t);
        }

        if (SkinEngine.document() != null) return;
        if (allSkins == null) return;
        JSONObject first = allSkins.optJSONObject("qingmo-light");
        if (first != null) {
            SkinDocument doc = SkinDocument.fromJson(first);
            SkinEngine.setDocument(doc, doc.tokens, doc.isDark());
        }
    }
}
