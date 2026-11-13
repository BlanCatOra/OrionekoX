package org.telegram.ox.ui.settings;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxMcpManager;
import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.shell.OxInsets;
import org.telegram.ox.ui.shell.OxMaterialScene;

import java.util.List;

/**
 * MCP 服务器管理页（OxUI 原生，L3 后替代 org.telegram.ui.OxMcpActivity）。
 *
 * <p>数据层是 {@link OxMcpManager}，本来就有 484 行完整实现：
 * 增删改、刷新工具清单、导入导出 JSON、把远端工具合进 OxTool 注册表。
 * 这一页只是把它的状态显示出来、点上能改。
 *
 * <pre>
 * adb shell am start -n &lt;pkg&gt;/org.telegram.ox.ui.settings.OxMcpPage
 * </pre>
 */
public class OxMcpPage extends org.telegram.ox.ui.shell.OxMaterialActivity {

    private static final int REQ_IMPORT = 4101;
    private static final int REQ_EXPORT = 4102;

    private final Handler ui = new Handler(Looper.getMainLooper());
    @Nullable private LinearLayout column;
    /** 正在刷新的服务器 id，用于在行上显示「刷新中」。 */
    @Nullable private String refreshingId;

    @Override
    protected void onCreate(@Nullable Bundle b) {
        super.onCreate(b);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.addView(buildHeader(), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, OxRows.dp(this, 52)));

        column = new LinearLayout(this);
        column.setOrientation(LinearLayout.VERTICAL);
        column.setPadding(0, OxRows.dp(this, 8), 0, OxRows.dp(this, 24));
        ScrollView scroll = new ScrollView(this);
        scroll.setVerticalScrollBarEnabled(false);
        scroll.addView(column, new ScrollView.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        root.addView(scroll, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

        rebuild();

        FrameLayout wrap = new OxMaterialScene(this, "settings");
        wrap.addView(root, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        setContentView(wrap);
        OxInsets.edgeToEdge(this);
        OxInsets.applyBoth(wrap);
        OxMotion.fadeSlideInX(wrap, OxMotion.PAGE_ENTER_DX);
        applySystemBars();
    }

    @Override
    protected void onResume() {
        super.onResume();
        rebuild();
    }

    /** 状态栏/导航栏底色与图标色。材质开启时交给材质层。 */
    private void applySystemBars() {
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            org.telegram.ox.ui.shell.OxMaterialScene.styleSystemBars(
                    this, org.telegram.ox.ui.skin.SkinEngine.isDark());
            return;
        }
        int bg = OxRows.background(this);
        getWindow().setStatusBarColor(bg);
        getWindow().setNavigationBarColor(bg);
        getWindow().getDecorView().setBackgroundColor(bg);
        if (android.os.Build.VERSION.SDK_INT < 30) return;
        try {
            android.view.WindowInsetsController c = getWindow().getInsetsController();
            if (c != null) {
                boolean dark = org.telegram.ox.ui.skin.SkinEngine.isDark();
                int mask = android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                        | android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
                c.setSystemBarsAppearance(dark ? 0 : mask, mask);
            }
        } catch (Throwable ignore) {
        }
    }

    // ══════════════════════════════════════════════════════
    // 顶栏
    // ══════════════════════════════════════════════════════

    @NonNull
    private View buildHeader() {
        LinearLayout h = new LinearLayout(this);
        h.setOrientation(LinearLayout.HORIZONTAL);
        h.setGravity(android.view.Gravity.CENTER_VERTICAL);
        h.setPadding(OxRows.dp(this, 8), 0, OxRows.dp(this, 8), 0);

        android.widget.TextView back = new android.widget.TextView(this);
        back.setText("‹");
        back.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 24);
        back.setTextColor(OxRows.foreground(this));
        back.setGravity(android.view.Gravity.CENTER);
        back.setClickable(true);
        back.setFocusable(true);
        back.setContentDescription("返回");
        back.setOnClickListener(v -> finish());
        OxMotion.press(back);
        h.addView(back, new LinearLayout.LayoutParams(
                OxRows.dp(this, 44), OxRows.dp(this, 44)));

        android.widget.TextView title = new android.widget.TextView(this);
        title.setText("MCP 服务器");
        title.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 17);
        title.setTypeface(org.telegram.ox.ui.font.OxFonts.medium(this));
        title.setIncludeFontPadding(false);
        title.setTextColor(OxRows.foreground(this));
        title.setGravity(android.view.Gravity.CENTER);
        h.addView(title, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        android.widget.TextView refresh = new android.widget.TextView(this);
        refresh.setText("全部刷新");
        refresh.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 13);
        refresh.setTypeface(org.telegram.ox.ui.font.OxFonts.regular(this));
        refresh.setIncludeFontPadding(false);
        refresh.setTextColor(OxRows.accent(this));
        refresh.setGravity(android.view.Gravity.CENTER);
        refresh.setClickable(true);
        refresh.setFocusable(true);
        refresh.setContentDescription("全部刷新");
        refresh.setOnClickListener(v -> refreshAll());
        OxMotion.press(refresh);
        h.addView(refresh, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, OxRows.dp(this, 44)));

        return h;
    }

    // ══════════════════════════════════════════════════════
    // 内容
    // ══════════════════════════════════════════════════════

    private void rebuild() {
        LinearLayout col = column;
        if (col == null) return;
        col.removeAllViews();

        List<OxMcpManager.McpServer> servers;
        try {
            servers = OxMcpManager.getServers();
        } catch (Throwable t) {
            servers = new java.util.ArrayList<>();
        }

        if (servers.isEmpty()) {
            col.addView(OxRows.empty(this,
                    "还没有服务器",
                    "添加一个 MCP 地址。",
                    this::addServer, "添加服务器"), OxRows.lp(this));
        } else {
            col.addView(OxRows.groupTitle(this, "服务器 " + servers.size()), OxRows.lp(this));
            LinearLayout box = OxRows.card(this);
            for (int i = 0; i < servers.size(); i++) {
                if (i > 0) box.addView(OxRows.divider(this));
                box.addView(buildServerRow(servers.get(i)));
            }
            col.addView(box, OxRows.lp(this));
        }

        col.addView(OxRows.gap(this, OxRows.GROUP_GAP));

        col.addView(OxRows.groupTitle(this, "工具"), OxRows.lp(this));
        LinearLayout tools = OxRows.card(this);
        int counted;
        try {
            counted = OxMcpManager.mcpToolCount();
        } catch (Throwable t) {
            counted = 0;
        }
        final int toolCount = counted;
        tools.addView(OxRows.actionRow(this, "已注册 MCP 工具",
                toolCount < 0 ? "未知" : String.valueOf(toolCount),
                () -> OxDialog.alert(this, "MCP 工具",
                        toolCount <= 0
                                ? "还没有从服务器取到工具。先刷新一个服务器。"
                                : "共 " + toolCount + " 个，已并入 Agent 工具表。")));
        col.addView(tools, OxRows.lp(this));

        col.addView(OxRows.gap(this, OxRows.GROUP_GAP));

        col.addView(OxRows.groupTitle(this, "推荐服务器"), OxRows.lp(this));
        LinearLayout rec = OxRows.card(this);
        rec.addView(OxRows.actionRow(this, "DeepWiki",
                "代码库问答", () -> addRecommended("DeepWiki", "https://mcp.deepwiki.com/mcp")));
        rec.addView(OxRows.divider(this));
        rec.addView(OxRows.actionRow(this, "Context7",
                "库文档查询", () -> addRecommended("Context7", "https://mcp.context7.com/mcp")));
        col.addView(rec, OxRows.lp(this));

        col.addView(OxRows.gap(this, OxRows.GROUP_GAP));

        col.addView(OxRows.groupTitle(this, "导入导出"), OxRows.lp(this));
        LinearLayout io = OxRows.card(this);
        io.addView(OxRows.actionRow(this, "添加服务器", "", this::addServer));
        io.addView(OxRows.divider(this));
        io.addView(OxRows.actionRow(this, "从 JSON 导入", "", this::importJson));
        io.addView(OxRows.divider(this));
        io.addView(OxRows.actionRow(this, "导出 JSON", "", this::exportJson));
        col.addView(io, OxRows.lp(this));
    }

    @NonNull
    private View buildServerRow(@NonNull OxMcpManager.McpServer s) {
        // G-11：状态用「已连接 / 未连接 / 连接失败」，不用「刷新中 / 未刷新」。
        String state;
        if (refreshingId != null && refreshingId.equals(s.id)) {
            state = "连接中…";
        } else if (s.lastError != null && !s.lastError.isEmpty()) {
            state = "连接失败";
        } else if (s.toolCount >= 0) {
            state = "已连接 · " + s.toolCount + " 个工具";
        } else {
            state = "未连接";
        }
        if (!s.enabled) state = "已停用 · " + state;

        LinearLayout block = new LinearLayout(this);
        block.setOrientation(LinearLayout.VERTICAL);

        block.addView(OxRows.switchRow(this,
                s.name == null || s.name.isEmpty() ? "(未命名)" : s.name,
                s.url == null ? "" : s.url,
                s.enabled,
                checked -> {
                    s.enabled = checked;
                    try {
                        OxMcpManager.saveServer(s);
                    } catch (Throwable t) {
                        OxDialog.toast(this, "保存失败：" + t.getMessage());
                    }
                    ui.post(this::rebuild);
                }));

        block.addView(OxRows.divider(this));
        block.addView(OxRows.actionRow(this, "状态", state, () -> {
            if (s.lastError != null && !s.lastError.isEmpty()) {
                OxDialog.alert(this, "连接失败", s.lastError);
            } else {
                refreshOne(s);
            }
        }));
        block.addView(OxRows.divider(this));
        block.addView(OxRows.actionRow(this, "删除", "", () ->
                OxDialog.confirm(this, "删除服务器",
                        "「" + s.name + "」及其 MCP 工具会从工具表移除。",
                        "删除", () -> {
                            try {
                                OxMcpManager.deleteServer(s.id);
                            } catch (Throwable t) {
                                OxDialog.toast(this, "删除失败：" + t.getMessage());
                            }
                            ui.post(this::rebuild);
                        })));
        return block;
    }

    // ══════════════════════════════════════════════════════
    // 动作
    // ══════════════════════════════════════════════════════

    private void addServer() {
        addServerDialog();
    }

    /**
     * 一个表单收「名字 + 地址」。
     *
     * <p>为什么不用两次 {@code OxDialog.prompt}：第二个 prompt 从第一个的
     * 保存回调里开，而那个回调发生在弹窗退场动画期间 —— 第二个窗会被丢掉，
     * 表现为点了保存什么也没发生（工作流页实测复现过同一问题）。
     */
    private void addServerDialog() {
        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);

        final android.widget.EditText nameField =
                OxPages.field(this, "服务器名称", "", false);
        content.addView(nameField, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        final android.widget.EditText urlField =
                OxPages.field(this, "https://…", "", false);
        LinearLayout.LayoutParams uLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        uLp.topMargin = OxRows.dp(this, 10);
        content.addView(urlField, uLp);

        // G-11：加「测试连接」按钮，填完 URL 先试一次再添加。
        android.widget.TextView testBtn = new android.widget.TextView(this);
        testBtn.setText("测试连接");
        testBtn.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 14f);
        testBtn.setGravity(android.view.Gravity.CENTER);
        testBtn.setIncludeFontPadding(false);
        testBtn.setClickable(true);
        testBtn.setFocusable(true);
        testBtn.setPadding(0, OxRows.dp(this, 12), 0, OxRows.dp(this, 12));
        LinearLayout.LayoutParams tLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        tLp.topMargin = OxRows.dp(this, 10);
        content.addView(testBtn, tLp);
        testBtn.setOnClickListener(v -> {
            String url = urlField.getText() == null ? "" : urlField.getText().toString().trim();
            if (!(url.startsWith("http://") || url.startsWith("https://"))) {
                OxDialog.toast(this, "地址要以 http:// 或 https:// 开头");
                return;
            }
            testBtn.setEnabled(false);
            testBtn.setText("连接中…");
            new Thread(() -> {
                String error = null;
                int tools = -1;
                try {
                    // refreshServer 返回 null 表示成功，否则是错误信息。
                    OxMcpManager.McpServer probe = new OxMcpManager.McpServer("test", url);
                    error = OxMcpManager.refreshServer(probe);
                    tools = probe.toolCount;
                } catch (Throwable t) {
                    error = t.getMessage() == null ? t.toString() : t.getMessage();
                }
                final String err = error;
                final int count = tools;
                ui.post(() -> {
                    testBtn.setEnabled(true);
                    testBtn.setText("测试连接");
                    if (err != null) {
                        OxDialog.alert(this, "连接失败", err);
                    } else {
                        OxDialog.alert(this, "连接成功",
                                count >= 0 ? "取到 " + count + " 个工具。" : "服务器可达。");
                    }
                });
            }).start();
        });

        OxDialog.form(this, "添加 MCP 服务器", content, "添加", () -> {
            String name = nameField.getText() == null ? "" : nameField.getText().toString().trim();
            String url = urlField.getText() == null ? "" : urlField.getText().toString().trim();
            if (name.isEmpty()) {
                OxDialog.toast(this, "名字不能为空");
                return;
            }
            if (!(url.startsWith("http://") || url.startsWith("https://"))) {
                OxDialog.toast(this, "地址要以 http:// 或 https:// 开头");
                return;
            }
            try {
                OxMcpManager.saveServer(new OxMcpManager.McpServer(name, url));
            } catch (Throwable t) {
                OxDialog.toast(this, "添加失败：" + t.getMessage());
                return;
            }
            rebuild();
            // 加完自动刷一次，省得用户再点
            List<OxMcpManager.McpServer> all = OxMcpManager.getServers();
            for (OxMcpManager.McpServer s : all) {
                if (url.equals(s.url)) {
                    refreshOne(s);
                    break;
                }
            }
        });
    }

    /**
     * 一键加一个公共 MCP。地址已经在推荐列表里，只需确认。
     *
     * <p>这一块替代原来 Telegram 侧的 OxMcpMarketActivity —— 那个页面
     * 拉 Operit 的远端清单，接口随时会变，且失败时整页都是错误提示。
     * 这里只放两个确定可用的公共服务器，点了直接加。
     */
    private void addRecommended(@NonNull String name, @NonNull String url) {
        for (OxMcpManager.McpServer s : OxMcpManager.getServers()) {
            if (url.equals(s.url)) {
                OxDialog.alert(this, "已经有了",
                        "「" + name + "」已经在列表里，直接刷新它就行。");
                refreshOne(s);
                return;
            }
        }
        OxDialog.confirm(this, "添加 " + name, url + "\n\n加完会自动拉一次工具清单。",
                "添加", () -> {
                    try {
                        OxMcpManager.saveServer(new OxMcpManager.McpServer(name, url));
                    } catch (Throwable t) {
                        OxDialog.toast(this, "添加失败：" + t.getMessage());
                        return;
                    }
                    rebuild();
                    for (OxMcpManager.McpServer s : OxMcpManager.getServers()) {
                        if (url.equals(s.url)) {
                            refreshOne(s);
                            break;
                        }
                    }
                });
    }

    private void refreshOne(@NonNull OxMcpManager.McpServer s) {
        refreshingId = s.id;
        rebuild();
        new Thread(() -> {
            String status;
            try {
                status = OxMcpManager.refreshServer(s);
            } catch (Throwable t) {
                status = "error: " + (t.getMessage() == null ? t.toString() : t.getMessage());
            }
            final String message = status;
            ui.post(() -> {
                refreshingId = null;
                rebuild();
                OxDialog.toast(this, message);
            });
        }, "ox-mcp-refresh").start();
    }

    private void refreshAll() {
        List<OxMcpManager.McpServer> all;
        try {
            all = OxMcpManager.getServers();
        } catch (Throwable t) {
            return;
        }
        int n = 0;
        for (OxMcpManager.McpServer s : all) {
            if (s.enabled) n++;
        }
        if (n == 0) {
            OxDialog.toast(this, "没有启用的服务器");
            return;
        }
        OxDialog.toast(this, "正在刷新 " + n + " 个…");
        new Thread(() -> {
            int ok = 0, fail = 0;
            for (OxMcpManager.McpServer s : all) {
                if (!s.enabled) continue;
                try {
                    String status = OxMcpManager.refreshServer(s);
                    if (status != null && status.startsWith("error:")) fail++; else ok++;
                } catch (Throwable t) {
                    fail++;
                }
            }
            final int okN = ok, failN = fail;
            ui.post(() -> {
                rebuild();
                OxDialog.toast(this, "完成：成功 " + okN + "，失败 " + failN);
            });
        }, "ox-mcp-refresh-all").start();
    }

    private void importJson() {
        Intent i = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        i.addCategory(Intent.CATEGORY_OPENABLE);
        i.setType("application/json");
        try {
            startActivityForResult(i, REQ_IMPORT);
        } catch (Throwable t) {
            OxDialog.toast(this, "没有可用的文件选择器");
        }
    }

    private void exportJson() {
        Intent i = new Intent(Intent.ACTION_CREATE_DOCUMENT);
        i.addCategory(Intent.CATEGORY_OPENABLE);
        i.setType("application/json");
        i.putExtra(Intent.EXTRA_TITLE, "ox-mcp-servers.json");
        try {
            startActivityForResult(i, REQ_EXPORT);
        } catch (Throwable t) {
            OxDialog.toast(this, "没有可用的文件选择器");
        }
    }

    @Override
    protected void onActivityResult(int req, int res, @Nullable Intent data) {
        super.onActivityResult(req, res, data);
        if (res != Activity.RESULT_OK || data == null) return;
        Uri uri = data.getData();
        if (uri == null) return;
        if (req == REQ_IMPORT) {
            new Thread(() -> {
                String err = null;
                int added = 0;
                try {
                    added = OxMcpManager.importJson(this, uri);
                } catch (Throwable t) {
                    err = t.getMessage() == null ? t.toString() : t.getMessage();
                }
                final int n = added;
                final String message = err;
                ui.post(() -> {
                    rebuild();
                    OxDialog.alert(this, "导入结果",
                            message == null ? ("导入 " + n + " 个服务器。") : ("失败：" + message));
                });
            }, "ox-mcp-import").start();
        } else if (req == REQ_EXPORT) {
            new Thread(() -> {
                String err = null;
                int n = 0;
                try {
                    n = OxMcpManager.exportJson(this, uri);
                } catch (Throwable t) {
                    err = t.getMessage() == null ? t.toString() : t.getMessage();
                }
                final int count = n;
                final String message = err;
                ui.post(() -> OxDialog.alert(this, "导出结果",
                        message == null ? ("已导出 " + count + " 个服务器。") : ("失败：" + message)));
            }, "ox-mcp-export").start();
        }
    }
}
