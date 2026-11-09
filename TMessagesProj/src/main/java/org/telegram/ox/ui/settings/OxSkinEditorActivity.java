package org.telegram.ox.ui.settings;

import android.app.Activity;
import android.os.Bundle;
import android.view.ViewGroup;
import android.widget.FrameLayout;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.ui.skin.SkinDocument;
import org.telegram.ox.ui.skin.SkinEngine;
import org.telegram.ox.ui.skineditor.OxSkinEditorView;

import java.io.InputStream;

/**
 * 皮肤编辑器。设计稿 D1 定稿 5-1 / 5-2。
 *
 * <pre>
 * adb shell am start -n <pkg>/org.telegram.ox.ui.settings.OxSkinEditorActivity
 * </pre>
 *
 * <p>从设置页拆出来的独立页面，不再和设置页共用 tab。
 */
public class OxSkinEditorActivity extends org.telegram.ox.ui.shell.OxMaterialActivity {

    private static final String ASSET = "oxskin/all-skins.json";

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        loadSkinIfNeeded();

        OxSkinEditorView view = new OxSkinEditorView(this);
        view.setOnBack(this::finish);

        // 保存：写进用户皮肤文件
        view.setOnSave(() -> {
            try {
                org.telegram.ox.ui.skin.SkinDocument doc =
                        org.telegram.ox.ui.skin.SkinEngine.document();
                if (doc == null) return;
                org.telegram.ox.ui.skin.SkinStore store =
                        new org.telegram.ox.ui.skin.SkinStore(getFilesDir());
                boolean ok = store.saveCurrent(doc);
                org.telegram.ox.ui.component.OxDialog.toast(this, ok ? "\u5df2\u4fdd\u5b58" : "\u4fdd\u5b58\u5931\u8d25");
            } catch (Throwable e) {
                org.telegram.ox.ui.component.OxDialog.toast(this, "\u4fdd\u5b58\u5931\u8d25\uff1a" + e.getMessage());
            }
        });

        // 预设：真换皮肤
        view.setOnPreset(name -> {
            String key = presetKey(name);
            if (key == null) {
                org.telegram.ox.ui.component.OxDialog.toast(this, "\u9884\u8bbe\u672a\u5b8c\u6210");
                return;
            }
            org.telegram.ox.ui.skin.SkinDocument doc = loadPreset(key);
            if (doc == null) return;
            org.telegram.ox.ui.skin.SkinEngine.setDocument(doc, doc.tokens, doc.isDark());
            // 必须落盘。
            //
            // 原来只调 setDocument（内存）+ onSkinChanged（编辑器重绘），
            // 没写盘——切完皮肤退出编辑器，首页/设置页读到的还是旧皮肤。
            // 实测九套皮肤截出来的图在相同坐标上颜色完全一致（O05）。
            try {
                org.telegram.ox.ui.skin.SkinStore store =
                        new org.telegram.ox.ui.skin.SkinStore(getFilesDir());
                if (!store.saveCurrent(doc)) {
                    org.telegram.ox.ui.component.OxDialog.toast(this,
                            "皮肤已切换，但写入失败——重启后会恢复");
                }
            } catch (Throwable t) {
                org.telegram.ox.OxLog.w("OxSkinEditor", "保存预设失败", t);
                org.telegram.ox.ui.component.OxDialog.toast(this,
                        "皮肤已切换，但写入失败：" + t.getMessage());
            }
            view.onSkinChanged();
            applySystemBars();
        // 统一页面切换动画（M3 forward/backward）
        org.telegram.ox.ui.motion.OxMotion.applyPageTransition(this);
        });


        // 备份：导出当前皮肤到 backups 目录
        view.setOnBackup(() -> {
            try {
                org.telegram.ox.ui.skin.SkinDocument doc =
                        org.telegram.ox.ui.skin.SkinEngine.document();
                if (doc == null) return;
                org.telegram.ox.ui.skin.SkinStore store =
                        new org.telegram.ox.ui.skin.SkinStore(getFilesDir());
                // 备份要写 backups/，不是 presets/（P03）。
                //
                // 原来调的是 store.savePreset(doc)——那是把当前皮肤存成
                // 「命名预设」，写进 presets/。backups/ 一直是空的，
                // 用户点「备份」后没有任何东西可还原。
                java.io.File f = store.backup(doc, System.currentTimeMillis());
                boolean ok = f != null;
                org.telegram.ox.ui.component.OxDialog.toast(this, ok
                        ? "\u5df2\u5907\u4efd\uff1a" + f.getName()
                        : "\u5907\u4efd\u5931\u8d25");
            } catch (Throwable e) {
                org.telegram.ox.ui.component.OxDialog.toast(this, "\u5907\u4efd\u5931\u8d25\uff1a" + e.getMessage());
            }
        });

        // 还原：读回用户存的皮肤
        view.setOnRestore(() -> {
            try {
                org.telegram.ox.ui.skin.SkinStore store =
                        new org.telegram.ox.ui.skin.SkinStore(getFilesDir());
                // 还原要读 backups/ 里最新的那份，不是当前皮肤（P03）。
                //
                // 原来调的是 store.loadCurrent(...)——那是把「当前皮肤」
                // 重新加载一遍，等于什么都没做。用户点「还原」看不出变化。
                java.util.List<java.io.File> backups = store.listBackups();
                if (backups.isEmpty()) {
                    org.telegram.ox.ui.component.OxDialog.toast(this, "\u8fd8\u6ca1\u6709\u5907\u4efd");
                    return;
                }
                org.telegram.ox.ui.skin.SkinDocument doc =
                        store.readBackup(backups.get(0));
                if (doc == null) {
                    org.telegram.ox.ui.component.OxDialog.toast(this, "\u5907\u4efd\u8bfb\u4e0d\u51fa\u6765");
                    return;
                }
                org.telegram.ox.ui.skin.SkinEngine.setDocument(doc, doc.tokens, doc.isDark());
                // 还原也要落盘（P03）。
                //
                // 原来只调 setDocument（内存）+ onSkinChanged（编辑器重绘），
                // 没写盘——退出编辑器后其他页面读到的还是还原前那份。
                // 跟预设切换那次是同一个坑。
                if (!store.saveCurrent(doc)) {
                    org.telegram.ox.ui.component.OxDialog.toast(this,
                            "\u5df2\u8fd8\u539f\uff0c\u4f46\u5199\u5165\u5931\u8d25\u2014\u2014\u91cd\u542f\u540e\u4f1a\u6062\u590d");
                    return;
                }
                view.onSkinChanged();
                applySystemBars();
                org.telegram.ox.ui.component.OxDialog.toast(this, "\u5df2\u8fd8\u539f");
            } catch (Throwable e) {
                org.telegram.ox.ui.component.OxDialog.toast(this, "\u8fd8\u539f\u5931\u8d25\uff1a" + e.getMessage());
            }
        });

        // 点预览进微调（P03）。
        //
        // O04 移除了编辑器里那个 70dp 的「微调」大卡——那是对的，编辑器
        // 本职是选预设。但移除后编辑器里没有任何路径进微调。预览卡本来
        // 就是「看效果」的地方，点它进微调最自然。
        view.setOnTune(() -> startActivity(new android.content.Intent(this,
                org.telegram.ox.ui.settings.OxTuneActivity.class)));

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
    }

    /**
     * 预设中文名 → 皮肤 key。
     *
     * <p>编辑器里显示的是中文名，assets 里存的是拼音 key。
     */
    @Nullable
    private String presetKey(@NonNull String name) {
        switch (name) {
            // 9 套浅色
            case "\u9752\u58a8":         return "qingmo-light";
            case "\u6696\u7eb8":         return "nuanzhi-light";
            case "\u9f20\u5c3e\u8349":   return "shuwei-light";
            case "\u591c\u8272":         return "yesek-light";
            case "\u5de5\u4f5c\u53f0":   return "gongzuotai-light";
            case "\u5976\u6cb9":         return "naiyou-light";
            case "\u65b9\u683c\u7eb8":   return "fangge-light";
            case "\u9605\u8bfb":         return "yuedu-light";
            case "\u58a8\u84dd":         return "molan-light";
            // 9 套深色
            case "\u9752\u58a8\u6df1":         return "qingmo-dark";
            case "\u6696\u7eb8\u6df1":         return "nuanzhi-dark";
            case "\u9f20\u5c3e\u8349\u6df1":   return "shuwei-dark";
            case "\u591c\u8272\u6df1":         return "yesek-dark";
            case "\u5de5\u4f5c\u53f0\u6df1":   return "gongzuotai-dark";
            case "\u5976\u6cb9\u6df1":         return "naiyou-dark";
            case "\u65b9\u683c\u7eb8\u6df1":   return "fangge-dark";
            case "\u9605\u8bfb\u6df1":         return "yuedu-dark";
            case "\u58a8\u84dd\u6df1":         return "molan-dark";
            default: return null;
        }
    }

    /** 从 assets 读一套预设。 */
    @Nullable
    private org.telegram.ox.ui.skin.SkinDocument loadPreset(@NonNull String key) {
        try {
            java.io.InputStream in = getAssets().open(ASSET);
            byte[] buf = new byte[in.available()];
            int read = in.read(buf);
            in.close();
            org.json.JSONObject all = new org.json.JSONObject(
                    new String(buf, 0, read, "UTF-8"));
            org.json.JSONObject o = all.optJSONObject(key);
            return o == null ? null : org.telegram.ox.ui.skin.SkinDocument.fromJson(o);
        } catch (Throwable e) {
            return null;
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
        org.telegram.ox.OxLog.ignorable("OxSkinEditorActivity", "低版本系统不支持该 API", t);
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

    private void loadSkinIfNeeded() {
        if (SkinEngine.document() != null) return;
        JSONObject all = loadAsset();
        if (all == null) return;
        JSONObject first = all.optJSONObject("qingmo-light");
        if (first != null) {
            SkinDocument doc = SkinDocument.fromJson(first);
            SkinEngine.setDocument(doc, doc.tokens, doc.isDark());
        }
    }
}
