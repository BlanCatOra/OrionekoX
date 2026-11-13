package org.telegram.ox.ui.settings;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;
import android.view.ViewGroup;
import android.widget.FrameLayout;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.ui.skin.SkinDocument;
import org.telegram.ox.ui.skin.SkinEngine;
import org.telegram.ox.ui.skineditor.OxFlowPreviewView;

import java.io.InputStream;

/**
 * 全流程预览页。设计稿 D1 定稿 TODO-D1-04。
 *
 * <pre>
 * adb shell am start -n <pkg>/org.telegram.ox.ui.settings.OxFlowPreviewActivity
 * </pre>
 */
public class OxFlowPreviewActivity extends org.telegram.ox.ui.shell.OxMaterialActivity {
    @Override protected boolean handlesBackItself(){return true;}


    private static final String ASSET = "oxskin/all-skins.json";

    /** 预览视图，返回键要问它还能不能弹栈（LB16.3）。 */
    @Nullable private OxFlowPreviewView previewView;

    @Nullable private org.telegram.ox.ui.skineditor.OxElementPicker.Controller picker;

    /** 选中结果回传给微调页的 extra key。 */
    public static final String EXTRA_PICKED_KEY = "picked_key";
    public static final String EXTRA_PICKED_DESC = "picked_desc";
    public static final String EXTRA_PICKED_W = "picked_w";
    public static final String EXTRA_PICKED_H = "picked_h";
    /** 2026-11-12：完整属性快照 JSON（要件级编辑要用）。 */
    public static final String EXTRA_PICKED_PROPS = "picked_props";

    /** 右下角两个按钮。 */
    @Nullable private android.widget.TextView boundsBtn;
    @Nullable private android.widget.TextView pickBtn;

    /**
     * 系统返回键：先弹栈，栈底才退出（LB16.3）。
     *
     * <p>targetSdk 36 + Manifest 里 enableOnBackInvokedCallback="true"，
     * 系统走 OnBackInvokedDispatcher，<b>覆写 onBackPressed() 不生效</b>
     * （实测：覆写了照样一按就退出）。必须注册 OnBackInvokedCallback。
     *
     * <p>低版本（API < 33）没有这个 API，退回覆写 onBackPressed()。
     */
    private void installBackHandler() {
        if (android.os.Build.VERSION.SDK_INT >= 33) {
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
                    android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT,
                    () -> {
                        if (previewView != null && previewView.back()) return;
                        finish();
                    });
        }
    }

    /** API < 33 的返回键。API >= 33 走 installBackHandler 注册的回调。 */
    @Override public void onBackPressed() {
        if (android.os.Build.VERSION.SDK_INT >= 33) {
            super.onBackPressed();
            return;
        }
        if (previewView != null && previewView.back()) return;
        super.onBackPressed();
    }

    /** 从哪一页开始。不传就从主页开始。 */
    public static final String EXTRA_PAGE = "page";

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        loadSkinIfNeeded();

        OxFlowPreviewView view = new OxFlowPreviewView(this);
        previewView = view;
        installBackHandler();
        view.setOnBack(this::finish);
        // 系统返回键先弹栈，栈底才退出（LB16.3）。见下方 onBackPressed。
        view.setOnEdit(pageKey -> {
            // 点 edit 进微调页，把当前页面带过去
            Intent i = new Intent(this, OxTuneActivity.class);
            i.putExtra(OxTuneActivity.EXTRA_PAGE, pageKey);
            startActivity(i);
        });

        String start = getIntent().getStringExtra(EXTRA_PAGE);
        if (start != null && !start.isEmpty()) view.goTo(start);

        FrameLayout wrap = new FrameLayout(this);
        wrap.addView(view, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        wrap.setFitsSystemWindows(true);
        setContentView(wrap);

        // 2026-11-11：右下角两个按钮 + 元素选择器。
        installPicker(wrap);
        // 状态栏与手势条安全区：防止底部主按钮与手势区挤压重叠（LIVE03）。
        org.telegram.ox.ui.shell.OxInsets.edgeToEdge(this);
        org.telegram.ox.ui.shell.OxInsets.applyBoth(wrap);
        org.telegram.ox.ui.motion.OxMotion.fadeSlideInX(wrap,
                org.telegram.ox.ui.motion.OxMotion.PAGE_ENTER_DX);

        applySystemBars();
        // 统一页面切换动画（M3 forward/backward）
        org.telegram.ox.ui.motion.OxMotion.applyPageTransition(this);
    }

    private void installPicker(@NonNull FrameLayout wrap) {
        picker = org.telegram.ox.ui.skineditor.OxElementPicker.install(
                this, wrap, picked -> {
                    Intent i = new Intent(this, OxTuneActivity.class);
                    i.putExtra(EXTRA_PICKED_KEY, picked.key());
                    i.putExtra(EXTRA_PICKED_DESC, picked.describe());
                    i.putExtra(EXTRA_PICKED_W, picked.width);
                    i.putExtra(EXTRA_PICKED_H, picked.height);
                    i.putExtra(EXTRA_PICKED_PROPS, picked.props.toJson().toString());
                    setResult(RESULT_OK, i);
                    startActivity(i);
                    finish();
                });

        float dp = getResources().getDisplayMetrics().density;
        int size = (int) (44 * dp);
        int margin = (int) (16 * dp);
        int gap = (int) (10 * dp);
        // LIVE03：将「边界」「选中」抬到 110dp 高度并与右侧 48dp 微调按钮水平错开，彻底消除与底部「进入主页」「设置」的重叠
        int bottomClearance = (int) (110 * dp);
        int editFabOffset = (int) ((48 + 10) * dp);

        boundsBtn = makeRoundButton("\u8fb9\u754c");
        FrameLayout.LayoutParams lp1 = new FrameLayout.LayoutParams(size, size);
        lp1.gravity = android.view.Gravity.BOTTOM | android.view.Gravity.END;
        lp1.bottomMargin = bottomClearance;
        lp1.rightMargin = margin + editFabOffset + size + gap;
        wrap.addView(boundsBtn, lp1);
        boundsBtn.setOnClickListener(v -> {
            if (picker == null) return;
            boolean next = !picker.isShowingBounds();
            picker.setShowBounds(next);
            boundsBtn.setAlpha(next ? 1f : 0.78f);
        });

        pickBtn = makeRoundButton("\u9009\u4e2d");
        FrameLayout.LayoutParams lp2 = new FrameLayout.LayoutParams(size, size);
        lp2.gravity = android.view.Gravity.BOTTOM | android.view.Gravity.END;
        lp2.bottomMargin = bottomClearance;
        lp2.rightMargin = margin + editFabOffset;
        wrap.addView(pickBtn, lp2);
        pickBtn.setOnClickListener(v -> {
            if (picker == null) return;
            picker.startPick();
            pickBtn.setAlpha(1f);
            org.telegram.ox.ui.component.OxDialog.toastAt(this,
                    "\u70b9\u4efb\u610f\u5143\u7d20\u9009\u4e2d", 80f);
        });
    }

    /** 右下角圆按钮。 */
    @NonNull
    private android.widget.TextView makeRoundButton(@NonNull String label) {
        android.widget.TextView tv = new android.widget.TextView(this);
        tv.setText(label);
        tv.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 11f);
        tv.setTextColor(0xFF0B1A10);
        tv.setGravity(android.view.Gravity.CENTER);
        tv.setIncludeFontPadding(false);
        android.graphics.drawable.GradientDrawable bg =
                new android.graphics.drawable.GradientDrawable();
        bg.setShape(android.graphics.drawable.GradientDrawable.OVAL);
        bg.setColor(0xFF7BD88F);
        tv.setBackground(bg);
        tv.setAlpha(0.55f);
        tv.setClickable(true);
        tv.setFocusable(true);
        return tv;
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
        org.telegram.ox.OxLog.ignorable("OxFlowPreviewActivity", "低版本系统不支持该 API", t);
        }
    }

    /**
     * 加载皮肤。
     *
     * <p>顺序：用户存的当前皮肤 → 默认预设。
     * 全流程预览要跟用户平时看到的一样，不能拿默认配置糊弄。
     */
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
        org.telegram.ox.OxLog.w("OxFlowPreviewActivity", "操作失败", t);
        }

        // 2. 引擎里已经有就直接用
        if (SkinEngine.document() != null) return;

        // 3. 兜底：默认预设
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
        org.telegram.ox.OxLog.e("OxFlowPreviewActivity", "解析 JSON 失败", t);
        }
    }
}
