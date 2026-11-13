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
    @Override protected boolean handlesBackItself(){return true;}


    private static final String ASSET = "oxskin/all-skins.json";

    /** 从全流程预览页过来时，带当前页面 key。 */
    public static final String EXTRA_PAGE = "page";

    @Nullable private org.telegram.ox.ui.skineditor.OxElementInspectorView inspector;

    /** 当前选中的元素（弱引用，View 可能被回收）。 */
    @Nullable private org.telegram.ox.ui.skineditor.OxElementPicker.Picked picked;

    /**
     * 当前作用域（2026-11-12 新增，UI-14）。
     *
     * <p>null = 全局，{@code "dialog:<id>"} = 单个会话，
     * {@code "agent:<id>"} = 单个 agent。选了作用域后，微调的改动
     * 只写进对应的 {@code scopes.dialog} / {@code scopes.agent}，
     * 不污染全局。
     */
    @Nullable private String currentScope;
    /** U14 / S05：进入页面或最近一次成功保存时的皮肤快照，未点「保存」返回时回滚内存草稿。 */
    @Nullable private SkinDocument savedSnapshot;
    private boolean navigatingToPicker;

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        loadSkinIfNeeded();
        SkinDocument initial = SkinEngine.document();
        if (initial != null) savedSnapshot = initial.copy();

        if (android.os.Build.VERSION.SDK_INT >= 33) {
            getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
                    android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT,
                    this::cancelAndFinish);
        }

        OxTuneView view = new OxTuneView(this);
        view.setOnBack(this::cancelAndFinish);
        view.setOnSave(this::saveCurrentSkin);
        view.setOnPicker(() -> {
            navigatingToPicker = true;
            startActivity(new android.content.Intent(this, OxFlowPreviewActivity.class));
        });

        // 2026-11-12 新增（UI-14）：作用域切换。
        //
        // 七层合并链的第 5–7 层（会话 / agent / 单条消息）之前只有
        // 读取逻辑，没有 UI 入口。这里补上：点顶栏「作用域」按钮，
        // 弹出「全局 + 所有 agent」列表，选完微调只作用于选中的那一层。
        view.setOnScope(cur -> showScopePicker(view));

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

        // 2026-11-12：要件级属性编辑面板。装在 wrap 上层，选中元素后显示。
        installInspector(wrap, view);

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

    private void installInspector(@NonNull FrameLayout wrap, @NonNull OxTuneView tune) {
        inspector = new org.telegram.ox.ui.skineditor.OxElementInspectorView(this);
        inspector.setVisibility(android.view.View.GONE);
        inspector.setOnChange(this::applyPropsToView);

        FrameLayout.LayoutParams lp = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.gravity = android.view.Gravity.BOTTOM;
        wrap.addView(inspector, lp);

        String pickedKey = getIntent().getStringExtra(
                OxFlowPreviewActivity.EXTRA_PICKED_KEY);
        if (pickedKey != null && !pickedKey.isEmpty()) {
            String desc = getIntent().getStringExtra(
                    OxFlowPreviewActivity.EXTRA_PICKED_DESC);
            if (desc != null) {
                tune.setPicked(desc);
                // 2026-11-12：重建 Picked，让 Inspector 能编辑。
                String propsJson = getIntent().getStringExtra(
                        OxFlowPreviewActivity.EXTRA_PICKED_PROPS);
                if (propsJson != null && !propsJson.isEmpty()) {
                    try {
                        org.telegram.ox.ui.skineditor.OxElementPicker.Picked.Props pr =
                                org.telegram.ox.ui.skineditor.OxElementPicker.Picked.Props
                                        .fromJson(new org.json.JSONObject(propsJson));
                        int pw2 = getIntent().getIntExtra(
                                OxFlowPreviewActivity.EXTRA_PICKED_W, 0);
                        int ph2 = getIntent().getIntExtra(
                                OxFlowPreviewActivity.EXTRA_PICKED_H, 0);
                        picked = org.telegram.ox.ui.skineditor.OxElementPicker.Picked
                                .fromStored(pickedKey, pr, pw2, ph2, desc);
                        inspector.bind(picked);
                    } catch (Throwable ignored) { }
                }
                inspector.setVisibility(android.view.View.VISIBLE);
                org.telegram.ox.ui.component.OxDialog.toastAt(this,
                        "\u5df2\u9009\u4e2d\uff1a" + desc, 120f);
            }
        }
    }

    /**
     * 把属性改动应用到原 View。
     */
    private void applyPropsToView(
            @NonNull org.telegram.ox.ui.skineditor.OxElementPicker.Picked.Props props,
            @NonNull String field) {
        if (picked == null) return;
        try {
            android.view.View v = picked.view();
            if (v != null) {
                switch (field) {
                    case "text":
                        if (v instanceof android.widget.TextView) {
                            ((android.widget.TextView) v).setText(props.text);
                        }
                        break;
                    case "textSizeSp":
                        if (v instanceof android.widget.TextView) {
                            ((android.widget.TextView) v).setTextSize(
                                    android.util.TypedValue.COMPLEX_UNIT_SP, props.textSizeSp);
                        }
                        break;
                    case "textColor":
                        if (v instanceof android.widget.TextView) {
                            ((android.widget.TextView) v).setTextColor(props.textColor);
                        }
                        break;
                    case "backgroundColor":
                        v.setBackgroundColor(props.backgroundColor);
                        break;
                    case "cornerRadius": {
                        android.graphics.drawable.GradientDrawable g =
                                new android.graphics.drawable.GradientDrawable();
                        g.setShape(android.graphics.drawable.GradientDrawable.RECTANGLE);
                        g.setCornerRadius(props.cornerRadius);
                        g.setColor(props.backgroundColor);
                        v.setBackground(g);
                        break;
                    }
                    case "bold":
                        if (v instanceof android.widget.TextView) {
                            android.graphics.Typeface cur =
                                    ((android.widget.TextView) v).getTypeface();
                            ((android.widget.TextView) v).setTypeface(cur,
                                    props.bold ? android.graphics.Typeface.BOLD
                                            : android.graphics.Typeface.NORMAL);
                        }
                        break;
                    case "visible":
                        v.setVisibility(props.visible ? android.view.View.VISIBLE
                                : android.view.View.GONE);
                        break;
                    case "homeLayout":
                        applyHomeLayoutToPreview(v);
                        break;
                    default:
                        break;
                }
            }
            saveElementOverrides(picked.key(), props);
        } catch (Throwable ignored) { }
    }

    /**
     * 让预览里的首页重新读布局模式（2026-11-12）。
     *
     * <p>选中的可能是 {@code OxHomeView} 本身，也可能是里面的
     * {@code OxCardGrid}。两种都往上找一次。
     */
    private void applyHomeLayoutToPreview(@NonNull android.view.View v) {
        try {
            if (v instanceof org.telegram.ox.ui.home.OxHomeView) {
                ((org.telegram.ox.ui.home.OxHomeView) v).applyHomeLayout();
                return;
            }
            android.view.ViewParent p = v.getParent();
            while (p instanceof android.view.View) {
                if (p instanceof org.telegram.ox.ui.home.OxHomeView) {
                    ((org.telegram.ox.ui.home.OxHomeView) p).applyHomeLayout();
                    return;
                }
                p = ((android.view.View) p).getParent();
            }
        } catch (Throwable ignored) { }
    }


    /**
     * 把元素覆盖写盘（{@code oxskin/element-overrides.json}）。
     */
    /**
     * 弹出作用域选择器（2026-11-12，UI-14）。
     *
     * <p>列表：全局 + 所有已存在的 agent。选了之后 currentScope 记下来，
     * 保存时按作用域写进 scopes.agent，不污染全局。
     *
     * <p>为什么先只做 agent 层：会话层需要 dialogId，而 OxTuneActivity
     * 是从设置页进来的，没有会话上下文。agent 层是「用户能明确指认的
     * 对象」，先做这一层。
     */
    private void showScopePicker(@NonNull org.telegram.ox.ui.skineditor.OxTuneView view) {
        java.util.List<org.telegram.ox.OxAgent> agents;
        try {
            agents = org.telegram.ox.OxAgentStore.listAgents();
        } catch (Throwable t) {
            agents = java.util.Collections.emptyList();
        }

        final java.util.List<org.telegram.ox.OxAgent> list = agents;

        // 2026-11-12（UI-14 第二轮）：加会话层。
        //
        // 之前只列 agent。但七层合并链有 5/6/7 三层：会话 / agent / 消息。
        // 会话层的 id 就是 agent id（OxAgentStore 一个 agent 一个 chat.json），
        // 所以这里两类都列出来，用户能明确选「改这个会话」还是「改这个 agent」。
        //
        // 区别：会话层只影响这个会话的页面；agent 层影响这个 agent 出现的
        // 所有地方（包括群聊里它发的消息）。
        boolean hasReset = currentScope != null;
        String[] labels = new String[list.size() * 2 + 1 + (hasReset ? 1 : 0)];
        labels[0] = "\u5168\u5c40\uff08\u6240\u6709\u4f1a\u8bdd\uff09";
        for (int i = 0; i < list.size(); i++) {
            String n = list.get(i).name;
            String shown = (n == null || n.isEmpty()) ? list.get(i).id : n;
            labels[1 + i] = "\u4f1a\u8bdd\uff1a" + shown;
            labels[1 + list.size() + i] = "Agent\uff1a" + shown;
        }
        if (hasReset) {
            labels[labels.length - 1] = "\u6062\u590d\u5f53\u524d\u4f5c\u7528\u57df\u7ee7\u627f\uff08\u6e05\u9664\u8986\u76d6\uff09";
        }

        org.telegram.ox.ui.component.OxDialog.list(this, labels, idx -> {
            if (hasReset && idx == labels.length - 1) {
                SkinDocument doc = SkinEngine.document();
                if (doc != null && currentScope != null) {
                    if (currentScope.startsWith("dialog:")) {
                        doc.putDialogScope(currentScope.substring("dialog:".length()), null);
                    } else if (currentScope.startsWith("agent:")) {
                        doc.putAgentScope(currentScope.substring("agent:".length()), null);
                    }
                    SkinEngine.invalidateCache();
                    view.syncFromDocument();
                    view.onSkinChanged();
                }
                return;
            }
            if (idx == 0) {
                currentScope = null;
                view.setScope(null, null);
                return;
            }
            int n = list.size();
            if (idx <= n) {
                org.telegram.ox.OxAgent a = list.get(idx - 1);
                currentScope = "dialog:" + a.id;
                String name = a.name == null || a.name.isEmpty() ? a.id : a.name;
                view.setScope(currentScope, "\u4f1a\u8bdd\u00b7" + name);
            } else {
                org.telegram.ox.OxAgent a = list.get(idx - 1 - n);
                currentScope = "agent:" + a.id;
                String name = a.name == null || a.name.isEmpty() ? a.id : a.name;
                view.setScope(currentScope, name);
            }
        });
    }

    /**
     * 把元素覆盖写进 agent 作用域（2026-11-12，UI-14）。
     *
     * <p>写的是 SkinDocument.scopes.agent.<agentId>，走
     * putAgentScope。七层合并链的第 6 层，只对这个 agent 生效。
     */
    /**
     * 把元素覆盖写进会话作用域（2026-11-12，UI-14 第二轮）。
     *
     * <p>写的是 SkinDocument.scopes.dialog.<dialogId>，走 putDialogScope。
     * 七层合并链的第 5 层，只对这个会话生效。
     */
    private void saveDialogScopeOverride(@NonNull String dialogId,
            @NonNull String key,
            @NonNull org.telegram.ox.ui.skineditor.OxElementPicker.Picked.Props props) {
        try {
            org.telegram.ox.ui.skin.SkinDocument doc =
                    org.telegram.ox.ui.skin.SkinEngine.document();
            if (doc == null) return;

            org.json.JSONObject existing = doc.dialogScope(dialogId);
            org.json.JSONObject merged = existing == null
                    ? new org.json.JSONObject()
                    : new org.json.JSONObject(existing.toString());
            merged.put(key, props.toJson());
            doc.putDialogScope(dialogId, merged);

            org.telegram.ox.ui.skin.SkinStore store =
                    new org.telegram.ox.ui.skin.SkinStore(getFilesDir());
            boolean ok = store.saveCurrent(doc);
            if (ok) {
                // 重设文档清缓存，否则 resolve 命中旧值
                org.telegram.ox.ui.skin.SkinEngine.setDocument(
                        doc, doc.tokens, doc.isDark());
            }
            org.telegram.ox.ui.component.OxDialog.toast(this,
                    ok ? "\u5df2\u4fdd\u5b58\u5230\u4f1a\u8bdd\u4f5c\u7528\u57df"
                       : "\u4fdd\u5b58\u5931\u8d25");
        } catch (Throwable t) {
            org.telegram.ox.ui.component.OxDialog.toast(this,
                    "\u4fdd\u5b58\u5931\u8d25\uff1a" + t.getMessage());
        }
    }

    private void saveAgentScopeOverride(@NonNull String agentId,
            @NonNull String key,
            @NonNull org.telegram.ox.ui.skineditor.OxElementPicker.Picked.Props props) {
        try {
            org.telegram.ox.ui.skin.SkinDocument doc =
                    org.telegram.ox.ui.skin.SkinEngine.document();
            if (doc == null) return;

            // 取出该 agent 已有的覆盖，合并这一条，再写回
            org.json.JSONObject existing = doc.agentScope(agentId);
            org.json.JSONObject merged = existing == null
                    ? new org.json.JSONObject()
                    : new org.json.JSONObject(existing.toString());
            merged.put(key, props.toJson());
            doc.putAgentScope(agentId, merged);

            org.telegram.ox.ui.skin.SkinStore store =
                    new org.telegram.ox.ui.skin.SkinStore(getFilesDir());
            boolean ok = store.saveCurrent(doc);
            if (ok) {
                // 重设文档清缓存，否则 resolve 命中旧值
                org.telegram.ox.ui.skin.SkinEngine.setDocument(
                        doc, doc.tokens, doc.isDark());
            }
            org.telegram.ox.ui.component.OxDialog.toast(this,
                    ok ? "\u5df2\u4fdd\u5b58\u5230 Agent\u4f5c\u7528\u57df"
                       : "\u4fdd\u5b58\u5931\u8d25");
        } catch (Throwable t) {
            org.telegram.ox.ui.component.OxDialog.toast(this,
                    "\u4fdd\u5b58\u5931\u8d25\uff1a" + t.getMessage());
        }
    }

    private void saveElementOverrides(@NonNull String key,
            @NonNull org.telegram.ox.ui.skineditor.OxElementPicker.Picked.Props props) {
        // 2026-11-12（UI-14）：选了作用域就走作用域路径，不写全局。
        //
        // 之前所有改动都写进 element-overrides.json 的同一个扁平表，
        // 等于「全局覆盖」。现在如果用户选了某个 agent，改动只写进
        // SkinDocument 的 scopes.agent.<id>，别的 agent 和全局都不受影响。
        if (currentScope != null && currentScope.startsWith("agent:")) {
            saveAgentScopeOverride(currentScope.substring("agent:".length()), key, props);
            return;
        }
        if (currentScope != null && currentScope.startsWith("dialog:")) {
            saveDialogScopeOverride(currentScope.substring("dialog:".length()), key, props);
            return;
        }
        try {
            java.io.File dir = new java.io.File(getFilesDir(), "oxskin");
            if (!dir.isDirectory() && !dir.mkdirs()) return;
            java.io.File f = new java.io.File(dir, "element-overrides.json");
            // 2026-11-12：不用 java.nio.file.Files / File.toPath()——
            // 那两个要 API 26，本项目 minSdk 是 23。用流读写。
            org.json.JSONObject root;
            if (f.isFile()) {
                String raw = readText(f);
                root = new org.json.JSONObject(raw);
            } else {
                root = new org.json.JSONObject();
            }
            root.put(key, props.toJson());
            writeText(f, root.toString(2));
        } catch (Throwable ignored) { }
    }


    /** 读文本文件（API 23 兼容）。 */
    @NonNull
    private static String readText(@NonNull java.io.File f) throws java.io.IOException {
        java.io.InputStream in = new java.io.FileInputStream(f);
        try {
            java.io.ByteArrayOutputStream bos = new java.io.ByteArrayOutputStream();
            byte[] buf = new byte[8192];
            int n;
            while ((n = in.read(buf)) > 0) bos.write(buf, 0, n);
            return new String(bos.toByteArray(), java.nio.charset.StandardCharsets.UTF_8);
        } finally {
            try { in.close(); } catch (Throwable ignored) { }
        }
    }

    /** 写文本文件（API 23 兼容）。 */
    private static void writeText(@NonNull java.io.File f, @NonNull String text)
            throws java.io.IOException {
        java.io.OutputStream out = new java.io.FileOutputStream(f);
        try {
            out.write(text.getBytes(java.nio.charset.StandardCharsets.UTF_8));
        } finally {
            try { out.close(); } catch (Throwable ignored) { }
        }
    }

    @Override
    protected void onResume() {
        super.onResume();
        navigatingToPicker = false;
    }

    /** U14 / S05：未保存退出时回滚内存草稿到最近一次已保存快照。 */
    private void cancelAndFinish() {
        if (!navigatingToPicker && savedSnapshot != null) {
            SkinEngine.setDocument(savedSnapshot.copy(),
                    savedSnapshot.tokens, savedSnapshot.isDark());
        }
        finish();
    }

    @Override
    public void onBackPressed() {
        if (android.os.Build.VERSION.SDK_INT >= 33) {
            super.onBackPressed();
            return;
        }
        cancelAndFinish();
    }

    /**
     * 把当前皮肤写盘（持久化成功屏障：写盘成功后才更新已保存快照并反馈成功）。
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
            if (ok) {
                SkinEngine.setDocument(doc, doc.tokens, doc.isDark());
                savedSnapshot = doc.copy();
            }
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
