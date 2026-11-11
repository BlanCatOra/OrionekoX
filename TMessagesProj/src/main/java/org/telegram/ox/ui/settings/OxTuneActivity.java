package org.telegram.ox.ui.settings;

import android.app.Activity;
import android.os.Bundle;
import android.view.ViewGroup;
import android.widget.FrameLayout;

import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.ui.skin.SkinDocument;
import org.telegram.ox.ui.skin.SkinEngine;
import org.telegram.ox.ui.skineditor.OxTuneView;

import java.io.InputStream;

/**
 * 皮肤微调页。设计稿 D1 定稿 5-2。
 *
 * <pre>
 * adb shell am start -n <pkg>/org.telegram.ox.ui.settings.OxTuneActivity
 * </pre>
 */
public class OxTuneActivity extends org.telegram.ox.ui.shell.OxMaterialActivity {

    private static final String ASSET = "oxskin/all-skins.json";

    /** 从全流程预览页过来时，带当前页面 key。 */
    public static final String EXTRA_PAGE = "page";

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        loadSkinIfNeeded();

        OxTuneView view = new OxTuneView(this);
        view.setOnBack(this::finish);
        view.setOnSave(this::saveCurrentSkin);
        view.setOnPicker(() -> {
            // 点「选择器」进全流程预览页，能翻遍所有页面 + 选元素
            startActivity(new android.content.Intent(this, OxFlowPreviewActivity.class));
        });

        // 2026-11-11：接收选择器回传的选中元素，按它的尺寸调预览框。
        //
        // 自动根据选中的元素的大小调整大小」。
        String pickedDesc = getIntent().getStringExtra(
                OxFlowPreviewActivity.EXTRA_PICKED_DESC);
        if (pickedDesc != null && !pickedDesc.isEmpty()) {
            int pw = getIntent().getIntExtra(OxFlowPreviewActivity.EXTRA_PICKED_W, 0);
            int ph = getIntent().getIntExtra(OxFlowPreviewActivity.EXTRA_PICKED_H, 0);
            view.setPickedSize(pw, ph, pickedDesc);
        }
        // 应用颜色：令牌已经实时改了，这里落盘
        view.setOnApplyColor(c -> saveCurrentSkin());

        FrameLayout wrap = new FrameLayout(this);
        wrap.addView(view, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        wrap.setFitsSystemWindows(true);
        setContentView(wrap);
        // 状态栏留白：页面顶栏原来被状态栏盖住。
        // 用系统给的真实高度，不写死 48dp。
        org.telegram.ox.ui.shell.OxInsets.edgeToEdge(this);
        org.telegram.ox.ui.shell.OxInsets.applyTop(wrap);
        // 页面进场：淡入 + 从右侧 16dp 滑入。
        org.telegram.ox.ui.motion.OxMotion.fadeSlideInX(wrap, org.telegram.ox.ui.motion.OxMotion.PAGE_ENTER_DX);

        applySystemBars();
        // 统一页面切换动画（M3 forward/backward）
        org.telegram.ox.ui.motion.OxMotion.applyPageTransition(this);
    }

    /**
     * 把当前皮肤写盘。
     *
     * <p>微调页的令牌修改是实时的（setToken 直接改 document），
     * 但只存在内存里。不落盘的话退出就丢。
     */
    private void saveCurrentSkin() {
        try {
            org.telegram.ox.ui.skin.SkinDocument doc =
                    org.telegram.ox.ui.skin.SkinEngine.document();
            if (doc == null) {
                org.telegram.ox.ui.component.OxDialog.toast(this,
                        "\u6ca1\u6709\u53ef\u4fdd\u5b58\u7684\u76ae\u80a4");
                return;
            }
            org.telegram.ox.ui.skin.SkinStore store =
                    new org.telegram.ox.ui.skin.SkinStore(getFilesDir());
            boolean ok = store.saveCurrent(doc);
            org.telegram.ox.ui.component.OxDialog.toast(this,
                    ok ? "\u5df2\u4fdd\u5b58" : "\u4fdd\u5b58\u5931\u8d25");
        } catch (Throwable t) {
            org.telegram.ox.ui.component.OxDialog.toast(this,
                    "\u4fdd\u5b58\u5931\u8d25\uff1a" + t.getMessage());
        }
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
        org.telegram.ox.OxLog.ignorable("OxTuneActivity", "低版本系统不支持该 API", t);
        }
    }

    /**
     * 加载皮肤。
     *
     * <p>顺序：用户存的当前皮肤 → 引擎里已有的 → 默认预设。
     * 微调页要改的是用户正在用的皮肤，不能拿默认配置覆盖。
     */
    private void loadSkinIfNeeded() {
        try {
            org.telegram.ox.ui.skin.SkinStore store =
                    new org.telegram.ox.ui.skin.SkinStore(getFilesDir());
            SkinDocument saved = store.loadCurrent(SkinDocument.TARGET_OXUI);
            if (saved != null) {
                SkinEngine.setDocument(saved, saved.tokens, saved.isDark());
                return;
            }
        } catch (Throwable t) {
        org.telegram.ox.OxLog.w("OxTuneActivity", "操作失败", t);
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
        org.telegram.ox.OxLog.e("OxTuneActivity", "解析 JSON 失败", t);
        }
    }
}
