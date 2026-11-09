package org.telegram.ox.ui.memory;

import org.telegram.ox.OxRuntime;

import android.app.Activity;
import android.os.Bundle;
import android.view.ViewGroup;
import android.widget.FrameLayout;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.ui.skin.SkinDocument;
import org.telegram.ox.ui.skin.SkinEngine;

import java.io.InputStream;

/**
 * 记忆页。设计稿 D1 定稿 8-1。
 *
 * <pre>
 * adb shell am start -n <pkg>/org.telegram.ox.ui.memory.OxMemoryActivity
 * </pre>
 */
public class OxMemoryActivity extends org.telegram.ox.ui.shell.OxMaterialActivity {

    /**
     * 板块空态文案。
     *
     * <p>列表和展开面板必须用同一句。原来列表写「还没有主摘要。记忆会在
     * 对话中逐步积累。」、面板写「这个板块还没有内容。…」，同一个数据源
     * 两个说法，用户会以为是两回事（M01 实测）。
     */
    private static final String EMPTY_SECTION =
            "\u8fd9\u4e2a\u677f\u5757\u8fd8\u6ca1\u6709\u5185\u5bb9\u3002\n\n"
                    + "\u8bb0\u5fc6\u4f1a\u5728\u5bf9\u8bdd\u4e2d\u81ea\u52a8\u79ef\u7d2f\uff0c"
                    + "\u4e5f\u53ef\u4ee5\u5728\u8bbe\u7f6e\u2192\u8bb0\u5fc6\u91cc\u624b\u52a8\u6dfb\u52a0\u3002";

    /**
     * 卡片里的空态。
     *
     * <p>卡片正文只有两行、固定 52dp，塞不下带空行的长句——实测第二行
     * 只剩一个省略号。卡片里用短句，完整说明留给展开面板。
     */
    private static final String EMPTY_CARD = "\u8fd8\u6ca1\u6709\u5185\u5bb9\u3002";

    private static final String ASSET = "oxskin/all-skins.json";

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        loadSkinIfNeeded();

        OxMemoryView view = new OxMemoryView(this);
        view.setOnBack(this::finish);
        OxRuntime.io().execute(() -> {
            String summary = "";
            try {
                java.util.List<org.telegram.ox.OxAgent> agents = org.telegram.ox.OxAgentStore.listAgents();
                if (agents != null && !agents.isEmpty())
                    summary = org.telegram.ox.OxMemoryStore.latestSummary(agents.get(0).id);
            } catch (Exception e) { org.telegram.ox.OxLog.w("OxMemoryActivity", "摘要读取失败", e); }
            String body = summary;
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()) return;
                view.setSummary("主摘要", "", body == null || body.trim().isEmpty()
                        ? EMPTY_CARD : body, "", "查看完整 ›");
            });
        });
        view.setOnSection(this::showSection);
        // 更多 → 设置·记忆子页
        view.setOnMore(() -> {
            android.content.Intent i = new android.content.Intent(this,
                    org.telegram.ox.ui.settings.OxSettingsSubActivity.class);
            i.putExtra(org.telegram.ox.ui.settings.OxSettingsSubActivity.EXTRA_PAGE,
                    org.telegram.ox.ui.settings.OxSettingsSubActivity.PAGE_MEMORY);
            startActivity(i);
        });

        FrameLayout wrap = new FrameLayout(this);
        wrap.addView(view, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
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
     * 显示板块全文。
     *
     * <p>从 OxMemoryStore 读真实内容；读不到就明确说没有，不编。
     */
    private void showSection(@NonNull String id) {
        String agentId = null;
        try {
            java.util.List<org.telegram.ox.OxAgent> all =
                    org.telegram.ox.OxAgentStore.listAgents();
            if (all != null && !all.isEmpty()) agentId = all.get(0).id;
        } catch (Throwable t) {
        org.telegram.ox.OxLog.w("OxMemoryActivity", "操作失败", t);
        }

        String title;
        String body;
        switch (id) {
            case "activity":
                title = "\u6700\u65b0\u6d3b\u52a8";
                body = safeDigest(agentId, 4000);
                break;
            case "diary":
                title = "\u751f\u6d3b\u65e5\u8bb0";
                body = safeDigest(agentId, 4000);
                break;
            case "surface":
                title = "\u8bb0\u5fc6\u6d6e\u73b0";
                body = safeRecall(agentId);
                break;
            default:
                title = "\u4e3b\u6458\u8981";
                body = safeSummary(agentId);
                break;
        }
        if (body == null || body.trim().isEmpty()) {
            body = EMPTY_SECTION;
        }
        org.telegram.ox.ui.component.OxDialog.alert(this, title, body);
    }

    @NonNull
    private String safeSummary(@Nullable String agentId) {
        if (agentId == null) return "";
        try {
            String s = org.telegram.ox.OxMemoryStore.latestSummary(agentId);
            return s == null ? "" : s;
        } catch (Throwable t) {
            return "";
        }
    }

    @NonNull
    private String safeDigest(@Nullable String agentId, int max) {
        if (agentId == null) return "";
        try {
            String s = org.telegram.ox.OxMemoryStore.digest(agentId, max);
            return s == null ? "" : s;
        } catch (Throwable t) {
            return "";
        }
    }

    @NonNull
    private String safeRecall(@Nullable String agentId) {
        if (agentId == null) return "";
        try {
            // 向量辅助记忆库打开时走语义检索，否则关键词
            String mode = org.telegram.ox.OxMode.isVectorMemoryEnabled()
                    ? org.telegram.ox.OxMemoryStore.MODE_SEMANTIC
                    : org.telegram.ox.OxMemoryStore.MODE_NORMAL;
            String s = org.telegram.ox.OxMemoryStore.recall(agentId, "", 20, mode);
            return s == null ? "" : s;
        } catch (Throwable t) {
            return "";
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
        org.telegram.ox.OxLog.ignorable("OxMemoryActivity", "低版本系统不支持该 API", t);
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
        org.telegram.ox.OxLog.w("OxMemoryActivity", "操作失败", t);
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
        org.telegram.ox.OxLog.e("OxMemoryActivity", "解析 JSON 失败", t);
        }
    }
}
