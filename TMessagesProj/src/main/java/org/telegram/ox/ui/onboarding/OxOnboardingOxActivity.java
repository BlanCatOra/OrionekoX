package org.telegram.ox.ui.onboarding;

import android.app.Activity;
import android.os.Bundle;
import android.view.ViewGroup;
import android.widget.FrameLayout;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinDocument;
import org.telegram.ox.ui.skin.SkinEngine;
import org.telegram.ox.ui.skin.SkinStore;

import java.io.InputStream;

/**
 * OxUI 版引导页。
 *
 * <p>这是默认引导。用户在「选择界面」那一步选了 Telegram UI 之后，
 * 才切到 TeleUI 版引导（{@code org.telegram.ui.OxOnboardingActivity}）。
 *
 * <p>控件全部用 OxUI 规范：米黄底、卡片圆角 16、胶囊按钮、
 * DM Sans 字体、间距只用 4/8/12/16/24/32。
 *
 * <pre>
 * adb shell am start -n <pkg>/org.telegram.ox.ui.onboarding.OxOnboardingOxActivity
 * </pre>
 */
public class OxOnboardingOxActivity extends org.telegram.ox.ui.shell.OxMaterialActivity {

    private static final String ASSET = "oxskin/all-skins.json";

    @Nullable private OxOnboardingOxView view;

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        loadSkinIfNeeded();

        view = new OxOnboardingOxView(this);
        view.setOnFinish(this::finishOnboarding);

        FrameLayout wrap = new FrameLayout(this);
        wrap.addView(view, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        setContentView(wrap);

        org.telegram.ox.ui.shell.OxInsets.edgeToEdge(this);
        // 只调 applyTop。
        //
        // applyTop 和 applyBottom 都是 setOnApplyWindowInsetsListener，
        // 同一个 View 上调两次，后一个会覆盖前一个，顶部留白就丢了，
        // 进度点会被状态栏盖住。底部手势条由 View 自己的底部内边距处理。
        org.telegram.ox.ui.shell.OxInsets.applyTop(wrap);
        applySystemBars();
        // 统一页面切换动画（M3 forward/backward）
        org.telegram.ox.ui.motion.OxMotion.applyPageTransition(this);
    }

    /** 引导走完：按用户选的方式和界面分流。 */
    private void finishOnboarding() {
        if (view == null) {
            finish();
            return;
        }
        org.telegram.ox.OxMode.setOnboardingDone(true);
        org.telegram.ox.OxMode.setOnboardingMode(view.selectedMode());
        org.telegram.ox.OxMode.setUiStyle(view.selectedUi());

        // L3 之后只有 Ox Mode：没有 Telegram 账号可登录，也没有 Telegram UI 可切。
        // 引导里的「登录 Telegram」和「Telegram UI」两个选项已删（见 OxOnboardingOxView）。
        org.telegram.ox.OxMode.setAgentOnly(true);

        android.content.Intent i = new android.content.Intent(
                this, org.telegram.ox.ui.shell.OxSplashActivity.class);
        i.setFlags(android.content.Intent.FLAG_ACTIVITY_NEW_TASK
                | android.content.Intent.FLAG_ACTIVITY_CLEAR_TASK);
        startActivity(i);
        finish();
    }


    private void applySystemBars() {
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int bg = page.color("background", 0xFFF6F2E9);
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
        org.telegram.ox.OxLog.ignorable("OxOnboardingOxActivity", "低版本系统不支持该 API", t);
        }
    }

    /** 加载皮肤。顺序：用户存的当前皮肤 → 引擎里已有的 → 默认预设。 */
    private void loadSkinIfNeeded() {
        try {
            SkinStore store = new SkinStore(getFilesDir());
            SkinDocument saved = store.loadCurrent(SkinDocument.TARGET_OXUI);
            if (saved != null) {
                SkinEngine.setDocument(saved, saved.tokens, saved.isDark());
                return;
            }
        } catch (Throwable t) {
        org.telegram.ox.OxLog.w("OxOnboardingOxActivity", "操作失败", t);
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
        org.telegram.ox.OxLog.e("OxOnboardingOxActivity", "解析 JSON 失败", t);
        }
    }
}
