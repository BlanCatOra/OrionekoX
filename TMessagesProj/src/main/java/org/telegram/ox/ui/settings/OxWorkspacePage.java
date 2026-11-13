package org.telegram.ox.ui.settings;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxAgent;
import org.telegram.ox.OxAgentStore;
import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.shell.OxInsets;
import org.telegram.ox.ui.shell.OxMaterialScene;

import java.io.File;
import java.util.ArrayList;
import java.util.List;

/**
 * 工作区浏览页（OxUI 原生，L3 后替代 org.telegram.ui.OxWorkspaceActivity）。
 *
 * <p>数据层：{@link OxAgentStore#workspaceDir(String)} /
 * {@link OxAgentStore#resolveWorkspace(String, String)}。每个 Agent 一个工作区目录，
 * Agent 的文件读写工具都限制在这个目录里。
 *
 * <p>这一页做三件事：看有哪些 Agent 的工作区、看目录内容、看文件正文。
 * 不做删除 —— 工作区是 Agent 的生产数据，误删代价高。
 *
 * <pre>
 * adb shell am start -n &lt;pkg&gt;/org.telegram.ox.ui.settings.OxWorkspacePage
 * </pre>
 */
public class OxWorkspacePage extends org.telegram.ox.ui.shell.OxMaterialActivity {

    /** 子目录上溯用。null 表示在 Agent 列表。 */
    @Nullable private String openAgentId;
    /** 当前相对路径，"" 表示工作区根。 */
    @NonNull private String path = "";

    @Nullable private LinearLayout column;
    private boolean listingAgents = true;

    @Override
    protected void onCreate(@Nullable Bundle b) {
        super.onCreate(b);
        // adb -e agent <id> 直接进某个 Agent
        String pre = getIntent() == null ? null : getIntent().getStringExtra("agent");
        if (pre != null && !pre.isEmpty()) {
            openAgentId = pre;
            listingAgents = false;
        }
        build();
    }

    @Override
    protected void onResume() {
        super.onResume();
        rebuild();
    }

    private void build() {
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.addView(OxPages.header(this, "工作区", this::onBack),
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

    /** 返回：先上溯目录，到根了再回 Agent 列表，最后才退出。 */
    private void onBack() {
        if (listingAgents) {
            finish();
            return;
        }
        if (path != null && !path.isEmpty()) {
            int slash = path.lastIndexOf('/');
            path = slash <= 0 ? "" : path.substring(0, slash);
            rebuild();
            return;
        }
        listingAgents = true;
        openAgentId = null;
        rebuild();
    }

    // ══════════════════════════════════════════════════════

    private void rebuild() {
        LinearLayout col = column;
        if (col == null) return;
        col.removeAllViews();
        if (listingAgents) {
            buildAgentList(col);
        } else {
            buildDirList(col);
        }
    }

    private void buildAgentList(@NonNull LinearLayout col) {
        List<OxAgent> agents;
        try {
            agents = OxAgentStore.listAgents();
        } catch (Throwable t) {
            agents = new ArrayList<>();
        }

        col.addView(OxRows.note(this,
                "每个 Agent 有自己的工作区目录。Agent 的读写工具只能碰这个目录里的文件，"
                        + "越界会被 resolveWorkspace 拒绝。"), OxRows.lp(this));
        col.addView(OxRows.gap(this, 6));

        if (agents.isEmpty()) {
            col.addView(OxRows.empty(this, "还没有 Agent",
                    "先在 Agents 页创建一个，它才会分配工作区。", null, null),
                    OxRows.lp(this));
            return;
        }

        col.addView(OxRows.groupTitle(this, "Agent " + agents.size()), OxRows.lp(this));
        LinearLayout box = OxRows.card(this);
        for (int i = 0; i < agents.size(); i++) {
            if (i > 0) box.addView(OxRows.divider(this));
            OxAgent a = agents.get(i);
            String name = a.name == null || a.name.isEmpty() ? a.id : a.name;
            box.addView(OxRows.actionRow(this, name, fileCount(a.id), () -> {
                openAgentId = a.id;
                path = "";
                listingAgents = false;
                rebuild();
            }));
        }
        col.addView(box, OxRows.lp(this));
    }

    private void buildDirList(@NonNull LinearLayout col) {
        String agentId = openAgentId;
        if (agentId == null) {
            listingAgents = true;
            rebuild();
            return;
        }

        String where = agentId + (path.isEmpty() ? " / 根目录" : " / " + path);
        col.addView(OxRows.note(this, where), OxRows.lp(this));
        col.addView(OxRows.gap(this, 6));

        File dir;
        try {
            dir = OxAgentStore.resolveWorkspace(agentId, path);
        } catch (Throwable t) {
            col.addView(OxRows.empty(this, "打不开这个目录",
                    String.valueOf(t.getMessage()), null, null), OxRows.lp(this));
            return;
        }

        File[] children = dir.listFiles();
        if (children == null || children.length == 0) {
            col.addView(OxRows.empty(this, "空目录",
                    "Agent 还没往这里写过文件。", null, null), OxRows.lp(this));
            return;
        }

        // 目录在前，文件在后，各自按名字排
        java.util.Arrays.sort(children, (l, r) -> {
            if (l.isDirectory() != r.isDirectory()) return l.isDirectory() ? -1 : 1;
            return l.getName().compareToIgnoreCase(r.getName());
        });

        col.addView(OxRows.groupTitle(this, children.length + " 项"), OxRows.lp(this));
        LinearLayout box = OxRows.card(this);
        int shown = 0;
        for (File f : children) {
            if (shown > 0) box.addView(OxRows.divider(this));
            shown++;
            String size = f.isDirectory() ? "目录" : humanSize(f.length());
            box.addView(OxRows.actionRow(this, f.getName(), size, () -> {
                if (f.isDirectory()) {
                    path = path.isEmpty() ? f.getName() : path + "/" + f.getName();
                    rebuild();
                } else {
                    openFile(agentId, f);
                }
            }));
            // 单页最多列 300 项，超出的不画，避免大目录卡住
            if (shown >= 300) break;
        }
        col.addView(box, OxRows.lp(this));

        if (children.length > shown) {
            col.addView(OxRows.note(this,
                    "还有 " + (children.length - shown) + " 项没显示。用下面的「打开工作区」在文件管理器里看。"),
                    OxRows.lp(this));
        }

        col.addView(OxRows.gap(this, OxRows.GROUP_GAP));
        col.addView(OxPages.button(this, "打开工作区目录", () -> {
            try {
                File base = OxAgentStore.workspaceDir(agentId);
                Intent i = new Intent(Intent.ACTION_VIEW);
                i.setDataAndType(android.net.Uri.parse("file://" + base.getAbsolutePath()), "resource/folder");
                startActivity(i);
            } catch (Throwable t) {
                OxDialog.alert(this, "打不开", "系统没有可用的文件管理器，或这个目录不存在。");
            }
        }), OxRows.lp(this));
    }

    private void openFile(@NonNull String agentId, @NonNull File f) {
        String text;
        try {
            if (f.length() > 512 * 1024) {
                OxDialog.alert(this, f.getName(),
                        "文件 " + humanSize(f.length()) + "，超过 512 KB，不在这里预览。");
                return;
            }
            byte[] buf = new byte[(int) f.length()];
            try (java.io.FileInputStream in = new java.io.FileInputStream(f)) {
                int off = 0;
                while (off < buf.length) {
                    int n = in.read(buf, off, buf.length - off);
                    if (n <= 0) break;
                    off += n;
                }
            }
            text = new String(buf, java.nio.charset.StandardCharsets.UTF_8);
        } catch (Throwable t) {
            OxDialog.alert(this, f.getName(), "读取失败：" + t.getMessage());
            return;
        }
        // 二进制文件在 UTF-8 下会出现大量替换符，提示一下
        if (text.indexOf('\uFFFD') >= 0 && text.length() > 0) {
            OxDialog.alert(this, f.getName(),
                    "看起来不是文本文件（" + humanSize(f.length()) + "），不预览。");
            return;
        }
        OxDialog.alert(this, f.getName(),
                text.length() > 4000 ? text.substring(0, 4000) + "\n…（截断）" : text);
    }

    @NonNull
    private String fileCount(@NonNull String agentId) {
        try {
            File dir = OxAgentStore.workspaceDir(agentId);
            if (!dir.exists()) return "未创建";
            File[] kids = dir.listFiles();
            if (kids == null) return "未创建";
            return kids.length + " 项";
        } catch (Throwable t) {
            return "—";
        }
    }

    @NonNull
    private static String humanSize(long bytes) {
        if (bytes < 1024) return bytes + " B";
        if (bytes < 1024 * 1024) {
            return String.format(java.util.Locale.US, "%.1f KB", bytes / 1024.0);
        }
        return String.format(java.util.Locale.US, "%.1f MB", bytes / (1024.0 * 1024.0));
    }
}
