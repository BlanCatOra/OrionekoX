package org.telegram.ox.ui.home;

import android.app.Activity;
import android.os.Bundle;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;
import org.telegram.ox.ui.skin.SkinDocument;
import org.telegram.ox.ui.skin.SkinEngine;

import java.io.InputStream;

/**
 * 主页卡片瀑布流。设计稿 D1 定稿 2-1。
 *
 * <pre>
 * adb shell am start -n <pkg>/org.telegram.ox.ui.home.OxHomeActivity
 * </pre>
 */
public class OxHomeActivity extends org.telegram.ox.ui.shell.OxMaterialActivity {
    @Override protected boolean handlesBackItself(){return true;}


    private static final String ASSET = "oxskin/all-skins.json";

    /** 主页视图。onResume 里要重刷皮肤，所以存成字段。 */
    private OxHomeView view;

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        loadSkinIfNeeded();

        view = new OxHomeView(this);
        if(android.os.Build.VERSION.SDK_INT>=33)getOnBackInvokedDispatcher().registerOnBackInvokedCallback(
                android.window.OnBackInvokedDispatcher.PRIORITY_DEFAULT,()->{
                    if(view.isEditing())view.requestLeaveEditing();else finish();
                });
        // 卡片是入口：底栏 tab 已取消，所有页面从这里进。
        view.setOnCard(this::openCard);

        view.restoreEditState(savedInstanceState);
        // 编辑按钮进编辑态：卡片上出现显隐开关和尺寸手柄。
        view.setOnEdit(() -> view.setEditing(true));

        // 右上角更多：弹菜单。四项统一：日夜模式、设置、排布切换、实验性功能。
        view.setOnMore(() -> showMoreMenu(view));
        // Q6=B：点标题「家」旁的当前 Agent 胶囊切换 Agent 或进入 Agent 管理列表。
        view.setOnSwitchAgent(() -> showAgentSwitcher(view));

        FrameLayout wrap = new org.telegram.ox.ui.shell.OxMaterialScene(this, "home");
        wrap.addView(view, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        setContentView(wrap);
        // 状态栏留白：页面顶栏原来被状态栏盖住。
        // 用系统给的真实高度，不写死 48dp。
        org.telegram.ox.ui.shell.OxInsets.edgeToEdge(this);
        org.telegram.ox.ui.shell.OxInsets.applyTop(wrap);

        // 壁纸铺到 wrap。构造函数里 parent 还没挂，只能之后再补一次，
        // 否则状态栏和手势条区域露出窗口底色。
        view.applyWallpaperToOuter();
        // 页面进场：淡入 + 从右侧 16dp 滑入。
        org.telegram.ox.ui.motion.OxMotion.fadeSlideInX(wrap, org.telegram.ox.ui.motion.OxMotion.PAGE_ENTER_DX);

        applySystemBars();
    }

    /**
     * E-05：debug 专用拖拽性能测试入口。
     *
     * <p>为什么需要：{@code adb shell input} 注入的手势无法触发 400ms
     * 长按定时器（注入的是瞬时事件序列），{@code sendevent} 在模拟器上
     * 读不到 virtio 输入设备。所以用广播从外部触发 app 内的自动拖拽。
     *
     * <p>只在 debug 构建注册。触发方式：
     * <pre>adb shell am broadcast -a org.telegram.ox.DRAG_PERF \
     *     -n io.github.blancatora.orionekox.debug/org.telegram.ox.ui.home.OxHomeActivity</pre>
     */
    private android.content.BroadcastReceiver dragPerfReceiver;

    private void registerDragPerfReceiver() {
        if (!org.telegram.ox.BuildConfig.DEBUG_VERSION) return;
        dragPerfReceiver = new android.content.BroadcastReceiver() {
            @Override public void onReceive(android.content.Context c, android.content.Intent i) {
                android.util.Log.i("OxDragPerf", "broadcast received, view=" + (view != null));
                if (view == null) return;
                if ("org.telegram.ox.DRAG_SWAP".equals(i.getAction())) {
                    view.runDragSwapForTest(i.getStringExtra("from"));
                } else {
                    view.runDragPerfBenchmark();
                }
            }
        };
        // E-05：RECEIVER_EXPORTED 是 API 33 才有的常量。minSdk 23，
        // 低版本走两参数版本（那时默认就是 exported）。
        android.content.IntentFilter filter =
                new android.content.IntentFilter("org.telegram.ox.DRAG_PERF");
        filter.addAction("org.telegram.ox.DRAG_SWAP");
        try {
            // N-01 lint 要求显式声明 flag。这里是 debug 专用 receiver，
            // 必须 EXPORTED 才能被 adb 的 `am broadcast` 触发——这是它
            // 唯一的存在理由。低版本（<33）没有 flag 参数，两参数版本
            // 默认就是 exported，行为一致。
            //
            // 安全边界：只在 DEBUG_VERSION 构建注册，release 包里这段
            // 代码不会执行（registerDragPerfReceiver 开头就 return）。
            if (android.os.Build.VERSION.SDK_INT >= 33) {
                registerReceiver(dragPerfReceiver, filter,
                        android.content.Context.RECEIVER_EXPORTED);
            } else {
                //noinspection UnspecifiedRegisterReceiverFlag
                registerReceiver(dragPerfReceiver, filter);
            }
            android.util.Log.i("OxDragPerf", "receiver registered");
        } catch (Throwable t) {
            android.util.Log.i("OxDragPerf", "register failed: " + t);
        }
    }

    @Override
    protected void onResume() {
        super.onResume();
        if (dragPerfReceiver == null) registerDragPerfReceiver();
        // 从设置页切了深色风格再返回，这里要重载皮肤。
        // 不重载的话主页还停在旧风格（实测：设置页切暖夜，主页还是纯黑）。
        loadSkinIfNeeded();
        if (view != null) {
            view.refreshActiveAgentData();
            view.onSkinChanged();
            view.applyHomeLayout();
        }
        applySystemBars();
    }

    @Override protected void onSaveInstanceState(Bundle state){
        if(view!=null)view.saveEditState(state);super.onSaveInstanceState(state);
    }

    @Override public void onBackPressed(){
        if(view!=null&&view.isEditing()){view.requestLeaveEditing();return;}
        super.onBackPressed();
    }

    /**
     * 卡片点击。
     *
     * <p>有页面的直接进。没页面的进开发中提示页，页面上写清是哪一项。
     * 这样每张卡片点下去都有明确结果。
     */
    private void openCard(@NonNull String id) {
        Class<?> target = null;
        String title = null;

        switch (id) {
            case "messages":
                target = org.telegram.ox.ui.chat.OxChatActivity.class;
                break;
            case "memory":
                target = org.telegram.ox.ui.memory.OxMemoryActivity.class;
                break;
            case "files":
                target = org.telegram.ox.ui.files.OxFilesActivity.class;
                break;
            case "terminal":
                target = org.telegram.ox.ui.terminal.OxTerminalActivity.class;
                break;
            case "todo":
                title = "\u5f85\u529e";
                break;
            case "notes":
                title = "\u4fbf\u7b7e";
                break;
            case "diary":
                title = "\u65e5\u8bb0";
                break;
            case "together":
                title = "\u5728\u4e00\u8d77";
                break;
            case "now":
                title = "\u73b0\u5728";
                break;
            case "weather":
                title = "\u5929\u6c14";
                break;
            case "music":
                title = "\u6700\u8fd1\u5728\u542c";
                break;
            case "photo":
                title = "\u62cd\u7acb\u5f97";
                break;
            case "letter":
                title = "\u4fe1\u4ef6";
                break;
            case "week":
                title = "\u8fd9\u5468";
                break;
            case "anniversary":
                title = "\u7eaa\u5ff5\u65e5";
                break;
            default:
                break;
        }

        // 列表型卡片：待办 / 便签 / 日记 / 纪念日 / 这周，走通用列表页
        String listKind = null;
        switch (id) {
            case "todo": listKind = org.telegram.ox.ui.common.OxListCardActivity.KIND_TODO; break;
            case "notes": listKind = org.telegram.ox.ui.common.OxListCardActivity.KIND_NOTES; break;
            case "diary": listKind = org.telegram.ox.ui.common.OxListCardActivity.KIND_DIARY; break;
            case "anniversary":
                listKind = org.telegram.ox.ui.common.OxListCardActivity.KIND_ANNIVERSARY;
                break;
            case "week": listKind = org.telegram.ox.ui.common.OxListCardActivity.KIND_WEEK; break;
            case "letter":
                listKind = org.telegram.ox.ui.common.OxListCardActivity.KIND_LETTER;
                break;
            default: break;
        }
        if (listKind != null) {
            startActivity(org.telegram.ox.ui.common.OxListCardActivity.intentFor(this, listKind));
            overridePendingTransition(
                    org.telegram.ox.ui.motion.OxMotion.pageEnterAnim(this),
                    org.telegram.ox.ui.motion.OxMotion.pageExitAnim(this));
            return;
        }

        // 在一起 / 现在
        if ("together".equals(id) || "now".equals(id)) {
            startActivity(org.telegram.ox.ui.common.OxTogetherActivity.intentFor(this, id));
            overridePendingTransition(
                    org.telegram.ox.ui.motion.OxMotion.pageEnterAnim(this),
                    org.telegram.ox.ui.motion.OxMotion.pageExitAnim(this));
            return;
        }
        // 天气
        if ("weather".equals(id)) {
            startActivity(new android.content.Intent(this,
                    org.telegram.ox.ui.common.OxWeatherActivity.class));
            overridePendingTransition(
                    org.telegram.ox.ui.motion.OxMotion.pageEnterAnim(this),
                    org.telegram.ox.ui.motion.OxMotion.pageExitAnim(this));
            return;
        }
        // 最近在听
        if ("music".equals(id)) {
            startActivity(new android.content.Intent(this,
                    org.telegram.ox.ui.common.OxMusicActivity.class));
            overridePendingTransition(
                    org.telegram.ox.ui.motion.OxMotion.pageEnterAnim(this),
                    org.telegram.ox.ui.motion.OxMotion.pageExitAnim(this));
            return;
        }
        // 拍立得
        if ("photo".equals(id)) {
            startActivity(new android.content.Intent(this,
                    org.telegram.ox.ui.common.OxPhotoActivity.class));
            overridePendingTransition(
                    org.telegram.ox.ui.motion.OxMotion.pageEnterAnim(this),
                    org.telegram.ox.ui.motion.OxMotion.pageExitAnim(this));
            return;
        }

        if (target != null) {
            android.content.Intent intent = new android.content.Intent(this, target);
            org.telegram.ox.OxAgent active = org.telegram.ox.OxAgentStore.resolveActiveAgent();
            if (active != null && ("messages".equals(id) || "memory".equals(id) || "files".equals(id))) {
                intent.putExtra("agent_id", active.id);
            }
            startActivity(intent);
            // 页面进场：淡入 + 从右侧 16dp 滑入。
            overridePendingTransition(
                    org.telegram.ox.ui.motion.OxMotion.pageEnterAnim(this),
                    org.telegram.ox.ui.motion.OxMotion.pageExitAnim(this));
            return;
        }
        if (title != null) {
            startActivity(org.telegram.ox.ui.common.OxWipActivity.intentFor(this, title));
            overridePendingTransition(
                    org.telegram.ox.ui.motion.OxMotion.pageEnterAnim(this),
                    org.telegram.ox.ui.motion.OxMotion.pageExitAnim(this));
        }
    }

    /**
     * 右上角更多菜单。
     *
     * <p>三项：日夜模式快速切换、设置入口、实验性功能入口。
     * 日夜模式点了直接切，菜单不关，能立刻看到效果。
     */
    /**
     * 右上角更多菜单。
     *
     * <p>用 OxChatMenu 画，跟聊天页长按菜单同一套样式。
     * 不用 AlertDialog：那是系统原生样式，跟 OxUI 不搭。
     */
    private void showMoreMenu(@NonNull org.telegram.ox.ui.home.OxHomeView view) {
        boolean dark = org.telegram.ox.ui.skin.SkinEngine.isDark();

        // LB24：柔光快捷菜单优先。效果没开就回退到下面的普通网格。
        //
        // 锚点是「更多」按钮中心——单手可达，菜单自己按锚点位置决定
        // 往左还是往右展开（靠右往左，靠底往上）。
        android.view.View moreAnchor = view.findViewWithTag("more");
        if (moreAnchor != null) {
            int[] loc = new int[2];
            moreAnchor.getLocationInWindow(loc);
            float ax = loc[0] + moreAnchor.getWidth() / 2f;
            float ay = loc[1] + moreAnchor.getHeight() / 2f;
            String[] softLabels = {
                    dark ? "\u6d45\u8272\u6a21\u5f0f" : "\u6df1\u8272\u6a21\u5f0f",
                    "\u8bbe\u7f6e",
                    view.isAgentView() ? "\u5207\u56de\u5bb6\u6392\u5e03" : "\u5207\u6362 Agent \u6392\u5e03",
                    "\u5168\u90e8 Agent",
                    "\u5b9e\u9a8c\u6027\u529f\u80fd"};
            boolean shown = view.showSoftMenu(softLabels, ax, ay, index -> {
                if (index == 0) {
                    org.telegram.ox.ui.skin.SkinSwitcher.markUserChose(this);
                    org.telegram.ox.ui.skin.SkinSwitcher.setDark(this, !dark);
                    view.onSkinChanged();
                    applySystemBars();
                } else if (index == 1) {
                    startActivity(new android.content.Intent(this,
                            org.telegram.ox.ui.settings.OxSettingsActivity.class));
                } else if (index == 2) {
                    view.setAgentView(!view.isAgentView());
                } else if (index == 3) {
                    // M3.6：胶囊弹层里的「管理全部 Agent」需要滚动才能看到，
                    // 主菜单固定放一个入口，保证任何 Agent 数量下都可发现。
                    startActivity(new android.content.Intent(this,
                            org.telegram.ox.ui.agents.OxAgentsActivity.class));
                } else if (index == 4) {
                    showExperimental(moreAnchor);
                }
            });
            if (shown) return;
        }

        java.util.List<org.telegram.ox.ui.chat.OxChatMenu.Item> items =
                new java.util.ArrayList<>();
        items.add(new org.telegram.ox.ui.chat.OxChatMenu.Item(
                "theme", "theme",
                dark ? "\u6d45\u8272\u6a21\u5f0f" : "\u6df1\u8272\u6a21\u5f0f"));
        items.add(new org.telegram.ox.ui.chat.OxChatMenu.Item(
                "settings", "settings", "\u8bbe\u7f6e"));
        items.add(new org.telegram.ox.ui.chat.OxChatMenu.Item(
                "layout", "grid",
                view.isAgentView() ? "\u5207\u56de\u5bb6\u6392\u5e03" : "\u5207\u6362 Agent \u6392\u5e03"));
        // M3.6：软菜单不可用时的兜底列表也要有「全部 Agent」，
        // 否则 Agent 多到需要滚动时，管理入口在主菜单里就消失了。
        items.add(new org.telegram.ox.ui.chat.OxChatMenu.Item(
                "agents", "users", "\u5168\u90e8 Agent"));
        items.add(new org.telegram.ox.ui.chat.OxChatMenu.Item(
                "lab", "palette", "\u5b9e\u9a8c\u6027\u529f\u80fd"));

        View found = view.findViewWithTag("more");
        final View anchor = found == null ? view : found;

        org.telegram.ox.ui.chat.OxChatMenu menu =
                new org.telegram.ox.ui.chat.OxChatMenu(this);
        menu.show(anchor, items, id -> {
            if ("theme".equals(id)) {
                org.telegram.ox.ui.skin.SkinSwitcher.markUserChose(this);
                org.telegram.ox.ui.skin.SkinSwitcher.setDark(this, !dark);
                view.onSkinChanged();
                applySystemBars();
            } else if ("settings".equals(id)) {
                startActivity(new android.content.Intent(this,
                        org.telegram.ox.ui.settings.OxSettingsActivity.class));
            } else if ("layout".equals(id)) {
                view.setAgentView(!view.isAgentView());
            } else if ("agents".equals(id)) {
                startActivity(new android.content.Intent(this,
                        org.telegram.ox.ui.agents.OxAgentsActivity.class));
            } else {
                showExperimental(anchor);
            }
        });
    }

    /** Q6=B：首页当前 Agent 胶囊点击弹层（切换当前对话 Agent、新建 Agent、进入全部 Agent 管理）。 */
    private void showAgentSwitcher(@NonNull org.telegram.ox.ui.home.OxHomeView view) {
        java.util.List<org.telegram.ox.OxAgent> all =
                new java.util.ArrayList<>();
        for (org.telegram.ox.OxAgent a : org.telegram.ox.OxAgentStore.listAgents()) {
            if (a != null && !a.archived) all.add(a);
        }
        org.telegram.ox.OxAgent active = org.telegram.ox.OxAgentStore.resolveActiveAgent();
        String activeId = active == null ? "" : active.id;

        org.telegram.ox.ui.component.OxDialog.Item[] items =
                new org.telegram.ox.ui.component.OxDialog.Item[all.size() + 2];
        for (int i = 0; i < all.size(); i++) {
            org.telegram.ox.OxAgent a = all.get(i);
            String emoji = (a.emoji != null && !a.emoji.trim().isEmpty()) ? a.emoji.trim() + " " : "";
            String name = (a.name != null && !a.name.trim().isEmpty()) ? a.name.trim() : a.id;
            String model = a.effectiveModel();
            String sub = a.isEchoMode() ? "\u79bb\u7ebf\u56de\u663e"
                    : (model.isEmpty() ? "\u5df2\u914d\u7f6e\u63a5\u5165" : model);
            items[i] = new org.telegram.ox.ui.component.OxDialog.Item(
                    emoji + name + "  \u00b7  " + sub, false, a.id.equals(activeId));
        }
        items[all.size()] = new org.telegram.ox.ui.component.OxDialog.Item(
                "\uff0b \u65b0\u5efa Agent", false, false);
        items[all.size() + 1] = new org.telegram.ox.ui.component.OxDialog.Item(
                "\u7ba1\u7406\u5168\u90e8 Agent", false, false);

        org.telegram.ox.ui.component.OxDialog.sheet(this, "\u5207\u6362 Agent", items, idx -> {
            if (idx >= 0 && idx < all.size()) {
                org.telegram.ox.OxAgent picked = all.get(idx);
                org.telegram.ox.OxMode.setActiveAgentId(picked.id);
                view.refreshActiveAgentData();
            } else if (idx == all.size()) {
                // M3.7：与 Agent 列表共用同一个「新建 Agent」底部面板。
                org.telegram.ox.ui.agents.OxAgentCreateSheet.show(this, created -> {
                    org.telegram.ox.OxMode.setActiveAgentId(created.id);
                    view.refreshActiveAgentData();
                    org.telegram.ox.ui.chat.OxAgentConfig.show(this, created,
                            () -> view.refreshActiveAgentData());
                });
            } else if (idx == all.size() + 1) {
                startActivity(new android.content.Intent(this,
                        org.telegram.ox.ui.agents.OxAgentsActivity.class));
            }
        });
    }

    /**
     * 实验性功能。
     *
     * <p>两项，各带一个开关：向量辅助记忆库、现代材质。
     * 开关状态存本地，下次打开还记得。
     */
    /**
     * 实验性功能菜单。
     *
     * <p>用 OxChatMenu 画，跟主页更多菜单同一套样式。
     * 不用 AlertDialog：那是系统原生样式，跟 OxUI 不搭。
     * 开着的那项前面打勾。
     */
    private void showExperimental(@NonNull View anchor) {
        boolean vec = org.telegram.ox.OxMode.isVectorMemoryEnabled();
        boolean mat = org.telegram.ox.OxMode.isModernMaterialEnabled();

        java.util.List<org.telegram.ox.ui.chat.OxChatMenu.Item> items =
                new java.util.ArrayList<>();
        items.add(new org.telegram.ox.ui.chat.OxChatMenu.Item(
                "vector", "search",
                (vec ? "\u2713 " : "") + "\u5411\u91cf\u8f85\u52a9\u8bb0\u5fc6\u5e93"));
        items.add(new org.telegram.ox.ui.chat.OxChatMenu.Item(
                "material", "palette",
                (mat ? "\u2713 " : "") + "\u73b0\u4ee3\u6750\u8d28"));

        // lambda 里要用，先存成 final
        final View target = anchor;

        org.telegram.ox.ui.chat.OxChatMenu menu =
                new org.telegram.ox.ui.chat.OxChatMenu(this);
        menu.show(target, items, id -> {
            if ("vector".equals(id)) {
                org.telegram.ox.OxMode.setVectorMemoryEnabled(!vec);
            } else {
                org.telegram.ox.OxMode.setModernMaterialEnabled(!mat);
            }
            // 重新弹一次，勾选状态跟着变。
            // Activity 没有 postDelayed，用主线程 Handler。
            new android.os.Handler(android.os.Looper.getMainLooper())
                    .postDelayed(() -> showExperimental(target), 220);
        });
    }

    private void applySystemBars() {
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            org.telegram.ox.ui.shell.OxMaterialScene.styleSystemBars(this, org.telegram.ox.ui.skin.SkinEngine.isDark());
            return;
        }
        int bg = 0xFFF6F2E9;
        if (SkinEngine.document() != null) {
            org.telegram.ox.ui.skin.ResolvedStyle page =
                    SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
            bg = page.color("background", 0xFFF6F2E9);
        }
        getWindow().setStatusBarColor(bg);
        getWindow().setNavigationBarColor(bg);
        getWindow().getDecorView().setBackgroundColor(bg);
        // M3.2：底部手势条的深浅跟着页面底色走。
        //
        // 原来这一支无条件要求「浅色系统栏」（深色图标/深色小白条），
        // 在深色皮肤上等于把小白条压成和背景同色——桌面实测几乎看不见。
        // 现在按背景相对亮度选：亮底用深色手势条，暗底保留白色手势条。
        boolean lightBars = org.telegram.ox.ui.skin.Contrast.needsDarkSystemBars(bg);
        int mask;
        if (android.os.Build.VERSION.SDK_INT >= 30) {
            try {
                android.view.WindowInsetsController c = getWindow().getInsetsController();
                if (c == null) return;
                mask = android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                        | android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                c.setSystemBarsAppearance(lightBars ? mask : 0, mask);
            } catch (Throwable t) {
                org.telegram.ox.OxLog.ignorable("OxHomeActivity", "低版本系统不支持该 API", t);
            }
            return;
        }
        int legacyMask = android.view.View.SYSTEM_UI_FLAG_LIGHT_STATUS_BAR;
        if (android.os.Build.VERSION.SDK_INT >= 26) {
            legacyMask |= android.view.View.SYSTEM_UI_FLAG_LIGHT_NAVIGATION_BAR;
        }
        int flags = getWindow().getDecorView().getSystemUiVisibility();
        getWindow().getDecorView().setSystemUiVisibility(
                lightBars ? (flags | legacyMask) : (flags & ~legacyMask));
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
        org.telegram.ox.OxLog.w("OxHomeActivity", "操作失败", t);
        }

        if (SkinEngine.document() != null) return;
        try {
            InputStream in = getAssets().open(ASSET);
            byte[] buf = new byte[in.available()];
            int read = in.read(buf);
            in.close();
            JSONObject all = new JSONObject(new String(buf, 0, read, "UTF-8"));
            JSONObject first = all.optJSONObject(org.telegram.ox.OxMode.isModernMaterialEnabled()
                    ? "qingmo-dark" : "qingmo-light");
            if (first != null) {
                SkinDocument doc = SkinDocument.fromJson(first);
                SkinEngine.setDocument(doc, doc.tokens, doc.isDark());
            }
        } catch (Exception t) {
        org.telegram.ox.OxLog.e("OxHomeActivity", "解析 JSON 失败", t);
        }
    }
}
