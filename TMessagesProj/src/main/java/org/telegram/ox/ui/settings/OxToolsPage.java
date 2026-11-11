package org.telegram.ox.ui.settings;

import android.os.Bundle;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxAgent;
import org.telegram.ox.OxAgentStore;
import org.telegram.ox.OxTool;
import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.shell.OxMaterial;
import org.telegram.ox.ui.skin.SkinEngine;
import org.telegram.ox.ui.shell.OxInsets;
import org.telegram.ox.ui.shell.OxMaterialScene;

import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;
import java.util.Map;

/**
 * 工具与权限页（OxUI 原生，L3 后替代 org.telegram.ui.OxToolsActivity）。
 *
 * <p>三块内容：
 * <ol>
 *   <li>内置工具清单（{@link org.telegram.ox.OxBuiltinTools#ALL}，34 个）</li>
 *   <li>远端 MCP 工具数（{@link org.telegram.ox.OxMcpManager#mcpToolCount()}）</li>
 *   <li>每个 Agent 的工具策略覆盖（{@link OxAgent#toolsPolicy}）</li>
 * </ol>
 *
 * <p>策略三档：{@code auto} 直接跑、{@code ask} 每次问、{@code deny} 禁止。
 * 默认值来自工具自己声明的 {@link OxTool#defaultPolicy()}。
 *
 * <pre>
 * adb shell am start -n &lt;pkg&gt;/org.telegram.ox.ui.settings.OxToolsPage
 * </pre>
 */
public class OxToolsPage extends org.telegram.ox.ui.shell.OxMaterialActivity {

    @Nullable private LinearLayout column;

    @Override
    protected void onCreate(@Nullable Bundle b) {
        super.onCreate(b);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.addView(OxPages.header(this, "工具与权限", this::finish),
                new LinearLayout.LayoutParams(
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
        OxPages.systemBars(this);
    }

    @Override
    protected void onResume() {
        super.onResume();
        rebuild();
        // 远端工具表是内存态：进程重启后归零，必须拉一次才有。
        // 用同步版放在后台线程，完成后重绘 —— 异步版在页面里等不到结果，
        // 用户会看到「0 个」以为没配上（实测过）。
        if (org.telegram.ox.OxMcpManager.hasEnabledServers()) {
            new Thread(() -> {
                try {
                    org.telegram.ox.OxMcpManager.refreshEnabledServersSync();
                } catch (Throwable ignore) {
                }
                if (column != null) column.post(this::rebuild);
            }, "ox-tools-refresh").start();
        }
    }

    // ══════════════════════════════════════════════════════

    @NonNull
    private static final Object[][] CAPABILITIES = {
            {"文件", new String[]{"read_file", "write_file", "edit_file", "glob", "grep",
                    "list_dir", "file_info", "delete_file", "move_file", "copy_file",
                    "make_dir", "read_document", "search_document"}},
            {"终端与容器", new String[]{"shell", "shell_in_container", "container_state",
                    "container_status", "container_install", "container_run"}},
            {"界面操作", new String[]{"ui_tap", "ui_tap_text", "ui_long_press",
                    "ui_long_press_text", "ui_input_text", "ui_scroll_tap_text",
                    "ui_swipe", "ui_wait_text", "ui_find_text", "ui_ocr",
                    "gesture_dispatch", "global_action", "app_open"}},
            {"网络", new String[]{"http_get", "http_post", "web_search", "web_fetch"}},
            {"Agent 与记忆", new String[]{"agent_list", "agent_memory_append",
                    "agent_memory_read", "get_me", "get_time", "device_info"}},
            {"其他", new String[]{}},
    };

    /** 折叠状态，按组名记。默认全折叠。 */
    @NonNull
    private final java.util.Set<String> expanded = new java.util.HashSet<>();

    /** 把工具名归到能力组。 */
    @NonNull
    private static String capabilityOf(@NonNull String toolName) {
        for (Object[] cap : CAPABILITIES) {
            String group = (String) cap[0];
            String[] names = (String[]) cap[1];
            for (String n : names) {
                if (n.equals(toolName)) return group;
            }
        }
        return "其他";
    }

    private void rebuild() {
        LinearLayout col = column;
        if (col == null) return;
        col.removeAllViews();

        Map<String, OxTool> registered;
        try {
            registered = org.telegram.ox.OxBuiltinTools.ALL;
        } catch (Throwable t) {
            registered = new LinkedHashMap<>();
        }
        final Map<String, OxTool> builtin = registered;
        int counted;
        try {
            counted = org.telegram.ox.OxMcpManager.mcpToolCount();
        } catch (Throwable t) {
            counted = 0;
        }
        final int mcpCount = counted;

        // G-08：顶部显示总体状态「已启用 N/M 个工具」。
        int enabled = 0;
        for (OxTool t : builtin.values()) {
            if (!OxTool.POLICY_DENY.equals(t.defaultPolicy())) enabled++;
        }
        col.addView(OxRows.groupTitle(this, "概览"), OxRows.lp(this));
        LinearLayout sum = OxRows.card(this);
        sum.addView(OxRows.row(this, "已启用工具",
                enabled + " / " + builtin.size() + " 个", null));
        sum.addView(OxRows.divider(this));
        // G-09：点开要能看到「有哪些工具」，不是只说一句「共 N 个」。
        // 没有任何清单。现在按策略分组列出全部工具名 + 一句说明。
        sum.addView(OxRows.row(this, "内置工具", String.valueOf(builtin.size()),
                () -> OxDialog.form(this, "内置工具",
                        buildToolList(builtin), "知道了", () -> {})));
        sum.addView(OxRows.divider(this));
        sum.addView(OxRows.row(this, "远端 MCP 工具",
                mcpCount < 0 ? "未知" : String.valueOf(mcpCount),
                () -> OxDialog.alert(this, "远端 MCP 工具",
                        mcpCount <= 0
                                ? "还没有从 MCP 服务器取到工具。\n\n"
                                  + "远端工具表是内存态，进程重启后要重新拉一次。"
                                  + "本页每次打开都会自动刷新；也可以去「MCP 服务器」页手动点刷新。"
                                : "共 " + mcpCount + " 个，从已启用的 MCP 服务器取得。")));
        col.addView(sum, OxRows.lp(this));

        col.addView(OxRows.gap(this, OxRows.GROUP_GAP));

        // ── G-08：内置工具按能力折叠 ──
        //
        // 现在按能力分 6 组，每组一行，点开才列工具。
        col.addView(OxRows.groupTitle(this, "内置工具 " + builtin.size()), OxRows.lp(this));

        // 先按能力分桶
        java.util.Map<String, List<OxTool>> buckets = new java.util.LinkedHashMap<>();
        for (Object[] cap : CAPABILITIES) {
            buckets.put((String) cap[0], new ArrayList<>());
        }
        for (OxTool t : builtin.values()) {
            String cap = capabilityOf(t.name());
            List<OxTool> b = buckets.get(cap);
            if (b == null) {
                b = new ArrayList<>();
                buckets.put(cap, b);
            }
            b.add(t);
        }

        LinearLayout capCard = OxRows.card(this);
        boolean firstCap = true;
        for (java.util.Map.Entry<String, List<OxTool>> e : buckets.entrySet()) {
            List<OxTool> bucket = e.getValue();
            if (bucket.isEmpty()) continue;
            if (!firstCap) capCard.addView(OxRows.divider(this));
            firstCap = false;

            String capName = e.getKey();
            boolean open = expanded.contains(capName);
            // 组行：能力名 + 「N 个」+ 展开/收起箭头
            capCard.addView(OxRows.actionRow(this, capName,
                    bucket.size() + " 个" + (open ? "  \u2212" : "  +"),
                    () -> {
                        if (expanded.contains(capName)) {
                            expanded.remove(capName);
                        } else {
                            expanded.add(capName);
                        }
                        rebuild();
                    }));

            // 展开时才列工具
            if (!open) continue;
            for (OxTool t : bucket) {
                String policy = t.defaultPolicy();
                String label = OxTool.POLICY_AUTO.equals(policy) ? "\u5b8c\u5168\u5141\u8bb8"
                        : OxTool.POLICY_DENY.equals(policy) ? "\u7981\u6b62" : "\u6bcf\u6b21\u8be2\u95ee";
                LinearLayout line = new LinearLayout(this);
                line.setOrientation(LinearLayout.VERTICAL);
                line.setPadding(OxRows.dp(this, 28), OxRows.dp(this, 8),
                        OxRows.dp(this, 14), OxRows.dp(this, 8));
                TextView nm = new TextView(this);
                nm.setText(t.name() + "  \u00b7  " + label);
                nm.setTextSize(13);
                nm.setTextColor(OxMaterial.foreground(SkinEngine.isDark()));
                line.addView(nm);
                String desc = safeDescription(t);
                if (desc != null && !desc.isEmpty()) {
                    TextView sub = new TextView(this);
                    sub.setText(desc);
                    sub.setTextSize(11);
                    sub.setTextColor(OxMaterial.muted(SkinEngine.isDark()));
                    sub.setMaxLines(2);
                    line.addView(sub);
                }
                line.setOnClickListener(v ->
                        OxDialog.alert(this, t.name(), safeDescription(t)));
                capCard.addView(line);
                capCard.addView(OxRows.divider(this));
            }
        }
        col.addView(capCard, OxRows.lp(this));
    }

    /** 打开某个 Agent 的策略编辑器。 */
    private void editAgent(@NonNull OxAgent agent) {
        List<OxTool> tools = new ArrayList<>(org.telegram.ox.OxBuiltinTools.ALL.values());
        if (tools.isEmpty()) {
            OxDialog.alert(this, "没有工具", "内置工具表是空的。");
            return;
        }
        String[] labels = new String[tools.size()];
        for (int i = 0; i < tools.size(); i++) {
            OxTool t = tools.get(i);
            labels[i] = t.name() + "  ·  " + policyLabel(agent, t);
        }
        OxDialog.list(this, labels, index -> {
            if (index < 0 || index >= tools.size()) return;
            OxTool t = tools.get(index);
            OxDialog.list(this,
                    new String[]{"\u8ddf\u968f\u9ed8\u8ba4\uff08" + defaultLabel(t) + "\uff09",
                            "\u5b8c\u5168\u5141\u8bb8", "\u6bcf\u6b21\u8be2\u95ee", "\u7981\u6b62"},
                    which -> {
                        org.json.JSONObject map = agent.toolsPolicy;
                        if (map == null) {
                            map = new org.json.JSONObject();
                            agent.toolsPolicy = map;
                        }
                        try {
                            switch (which) {
                                case 0: map.remove(t.name()); break;
                                case 1: map.put(t.name(), OxTool.POLICY_AUTO); break;
                                case 2: map.put(t.name(), OxTool.POLICY_ASK); break;
                                default: map.put(t.name(), OxTool.POLICY_DENY); break;
                            }
                        } catch (org.json.JSONException e) {
                            OxDialog.toast(this, "写策略失败：" + e.getMessage());
                            return;
                        }
                        try {
                            OxAgentStore.saveAgent(agent);
                        } catch (Throwable x) {
                            OxDialog.toast(this, "保存失败：" + x.getMessage());
                        }
                        rebuild();
                    });
        });
    }

    @NonNull
    private static String policyLabel(@NonNull OxAgent agent, @NonNull OxTool t) {
        org.json.JSONObject map = agent.toolsPolicy;
        String p = map == null ? null : map.optString(t.name(), null);
        if (p == null || p.isEmpty()) return "默认";
        switch (p) {
            case OxTool.POLICY_AUTO: return "\u5b8c\u5168\u5141\u8bb8";
            case OxTool.POLICY_DENY: return "\u7981\u6b62";
            default: return "\u6bcf\u6b21\u8be2\u95ee";
        }
    }

    @NonNull
    private static String defaultLabel(@NonNull OxTool t) {
        String p = t.defaultPolicy();
        if (OxTool.POLICY_AUTO.equals(p)) return "\u5b8c\u5168\u5141\u8bb8";
        if (OxTool.POLICY_DENY.equals(p)) return "\u7981\u6b62";
        return "\u6bcf\u6b21\u8be2\u95ee";
    }

    private static int countOverrides(@NonNull OxAgent a) {
        return a.toolsPolicy == null ? 0 : a.toolsPolicy.length();
    }

    @NonNull
    private static String safeDescription(@NonNull OxTool t) {
        try {
            String d = t.description();
            return d == null || d.isEmpty() ? "（无说明）" : d;
        } catch (Throwable x) {
            return "（读说明失败）";
        }
    }

    /**
     * G-09：列出全部内置工具，按策略分组。
     *
     * <p>每组一个标题（直接跑 / 每次问 / 已禁止），下面每行是
     * 「工具名 — 一句说明」。可滚动，工具再多也看得完。
     */
    @NonNull
    private View buildToolList(@NonNull Map<String, OxTool> tools) {
        LinearLayout col = new LinearLayout(this);
        col.setOrientation(LinearLayout.VERTICAL);

        LinearLayout summary = OxRows.card(this);
        summary.addView(OxRows.note(this,
                "共 " + tools.size() + " 个，全部在 app 进程内执行，不联网。"
                        + "策略在下面每个 Agent 的卡片里改。"), OxRows.lp(this));
        col.addView(summary, OxRows.lp(this));

        // G-10：按策略分组，文案统一成「完全允许 / 每次询问 / 已禁止」。
        String[][] groups = {
                {org.telegram.ox.OxTool.POLICY_AUTO, "\u5b8c\u5168\u5141\u8bb8"},
                {org.telegram.ox.OxTool.POLICY_ASK, "\u6bcf\u6b21\u8be2\u95ee"},
                {org.telegram.ox.OxTool.POLICY_DENY, "\u5df2\u7981\u6b62"},
        };
        for (String[] group : groups) {
            List<OxTool> bucket = new ArrayList<>();
            for (OxTool tool : tools.values()) {
                String policy = tool.defaultPolicy();
                if (group[0].equals(policy)) bucket.add(tool);
            }
            if (bucket.isEmpty()) continue;
            col.addView(OxRows.gap(this, 8));
            col.addView(OxRows.groupTitle(this, group[1] + "（" + bucket.size() + "）"),
                    OxRows.lp(this));
            LinearLayout card = OxRows.card(this);
            boolean first = true;
            for (OxTool tool : bucket) {
                if (!first) card.addView(OxRows.divider(this));
                first = false;
                LinearLayout line = new LinearLayout(this);
                line.setOrientation(LinearLayout.VERTICAL);
                line.setPadding(OxRows.dp(this, 14), OxRows.dp(this, 10),
                        OxRows.dp(this, 14), OxRows.dp(this, 10));
                TextView name = new TextView(this);
                name.setText(tool.name());
                name.setTextSize(14);
                name.setTypeface(OxFonts.medium(this));
                name.setTextColor(OxMaterial.foreground(SkinEngine.isDark()));
                line.addView(name);
                String desc = tool.description();
                if (desc != null && !desc.isEmpty()) {
                    TextView sub = new TextView(this);
                    sub.setText(desc);
                    sub.setTextSize(12);
                    sub.setTextColor(OxMaterial.muted(SkinEngine.isDark()));
                    sub.setMaxLines(3);
                    line.addView(sub);
                }
                card.addView(line);
            }
            col.addView(card, OxRows.lp(this));
        }

        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(false);
        scroll.addView(col);
        return scroll;
    }

}
