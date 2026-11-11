package org.telegram.ox.ui.settings;

import android.app.Activity;
import android.content.Intent;
import android.net.Uri;
import android.os.Bundle;
import android.view.ViewGroup;
import android.widget.LinearLayout;
import android.widget.ScrollView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxAgent;
import org.telegram.ox.OxAgentArchive;
import org.telegram.ox.OxAgentStore;
import org.telegram.ox.OxCardExporter;
import org.telegram.ox.OxKelivoExporter;
import org.telegram.ox.OxKelivoImporter;
import org.telegram.ox.OxOperitImporter;
import org.telegram.ox.OxRikkaImporter;
import org.telegram.ox.OxRuntime;
import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.shell.OxMaterialScene;

import java.util.ArrayList;
import java.util.List;

/**
 * 数据与备份页。
 *
 * <p>为什么需要这一页：Kelivo / RikkaHub / Operit 的备份导入、
 * Kelivo 备份导出、单 Agent 的 {@code .oxagent} 导入导出、角色卡导出，
 * 这六条功能各有一个完整的实现类（合计 5,000 多行），
 * 但入口原来写在 Telegram 侧的 {@code org.telegram.ui.OxSettingsActivity} 里。
 * P6 删掉那个页面之后它们变成了零引用的死代码：功能实现还在仓库里，
 * 用户却没有任何路径能用到 —— 那等于功能丢了。
 *
 * <p>这一页就是那六条功能的入口，全部走 Android 的 SAF：
 * {@code ACTION_OPEN_DOCUMENT} 选输入、{@code ACTION_CREATE_DOCUMENT} 选输出，
 * 不需要任何存储权限。
 *
 * <p>每个操作都在后台线程跑（备份动辄几十 MB，主线程会 ANR），
 * 结果回到主线程弹 {@link OxDialog}。
 * 导出不含 API Key —— {@link OxKelivoExporter} 与 {@link OxAgentArchive}
 * 都会把 key 清空，这一点在下方的说明文字里对用户讲清楚。
 *
 * <pre>
 * adb shell am start -n &lt;pkg&gt;/org.telegram.ox.ui.settings.OxBackupPage
 * </pre>
 */
public class OxBackupPage extends org.telegram.ox.ui.shell.OxMaterialActivity {

    private static final int REQ_RIKKA = 4402;
    private static final int REQ_KELIVO_IN = 4403;
    private static final int REQ_KELIVO_OUT = 4404;
    private static final int REQ_KELIVO_SEL = 4405;
    private static final int REQ_OXAGENT_OUT = 4406;
    private static final int REQ_OXAGENT_IN = 4407;
    private static final int REQ_CARD_OUT = 4408;

    /** 待导出的 Agent id 列表。 */
    @Nullable private List<String> pendingIds;
    @Nullable private LinearLayout column;

    @Override
    protected void onCreate(@Nullable Bundle b) {
        super.onCreate(b);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.addView(OxPages.header(this, "数据与备份", this::finish),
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

        setContentView(root);
        OxMaterialScene.styleSystemBars(this, org.telegram.ox.ui.skin.SkinEngine.isDark());
        // G-05：返回按钮原来被塞进状态栏里。edgeToEdge + applyTop 把 header
        // 推到状态栏下面，按钮才在安全区内。
        org.telegram.ox.ui.shell.OxInsets.edgeToEdge(this);
        org.telegram.ox.ui.shell.OxInsets.applyTop(root);
        rebuild();
    }

    @Override
    protected void onResume() {
        super.onResume();
        rebuild();
    }

    // ══════════════════════════════════════════════════════════
    // 页面
    // ══════════════════════════════════════════════════════════

    private void rebuild() {
        if (column == null) return;
        column.removeAllViews();

        int agents = countLocalAgents();

        // G-05：备份不是静态页面，是「动作 + 状态」。
        // 顶部先给状态（上次备份时间 + 内容大小），再给两个动作。
        column.addView(OxRows.groupTitle(this, "备份"), OxRows.lp(this));

        org.telegram.ox.OxLocalBackup.Snapshot latest =
                org.telegram.ox.OxLocalBackup.latest(this);
        LinearLayout stateBox = OxRows.card(this);
        stateBox.addView(OxRows.row(this, "最近一次",
                latest == null ? "还没有备份" : latest.timeText() + " · " + latest.sizeText(),
                () -> {
                    if (latest == null) {
                        doBackup();
                    } else {
                        showBackupDetail(latest);
                    }
                }), OxRows.lp(this));
        stateBox.addView(OxRows.divider(this));
        stateBox.addView(OxRows.actionRow(this, "备份", "", this::doBackup));
        stateBox.addView(OxRows.divider(this));
        stateBox.addView(OxRows.actionRow(this, "恢复", "", this::restoreFromBackup));
        column.addView(stateBox, OxRows.lp(this));

        column.addView(OxRows.gap(this, OxRows.GROUP_GAP));

        // G-05：备份内容列表，每项带大小。
        column.addView(OxRows.groupTitle(this, "内容"), OxRows.lp(this));
        LinearLayout partsBox = OxRows.card(this);
        List<org.telegram.ox.OxLocalBackup.Part> parts =
                org.telegram.ox.OxLocalBackup.parts(this);
        for (int i = 0; i < parts.size(); i++) {
            if (i > 0) partsBox.addView(OxRows.divider(this));
            org.telegram.ox.OxLocalBackup.Part part = parts.get(i);
            partsBox.addView(OxRows.row(this, part.name, part.sizeText(), null),
                    OxRows.lp(this));
        }
        column.addView(partsBox, OxRows.lp(this));

        column.addView(OxRows.gap(this, OxRows.GROUP_GAP));

        column.addView(OxRows.groupTitle(this, "导入"), OxRows.lp(this));
        column.addView(OxRows.note(this, "从其他备份恢复"), OxRows.lp(this));

        LinearLayout inBox = OxRows.card(this);
        inBox.addView(OxRows.row(this, "Kelivo 备份", "chatbox 格式 zip",
                () -> pick(REQ_KELIVO_IN, "application/zip")), OxRows.lp(this));
        inBox.addView(OxRows.divider(this));
        inBox.addView(OxRows.row(this, "RikkaHub 备份", "zip / 角色卡 json",
                () -> pick(REQ_RIKKA, "*/*")), OxRows.lp(this));
        inBox.addView(OxRows.divider(this));
        inBox.addView(OxRows.row(this, "Operit 数据", "读 Download/Operit 目录",
                this::importOperit), OxRows.lp(this));
        inBox.addView(OxRows.divider(this));
        // 2026-11-12：选 zip 导入 Operit（不需要「所有文件访问」权限）。
        //
        // 上面那行走固定目录，Android 11+ 要 MANAGE_EXTERNAL_STORAGE；
        // 真机实测（Redmi K70 / HyperOS）appops 改不动，权限卡死。
        // 这行走 ACTION_OPEN_DOCUMENT，选文件就行。
        inBox.addView(OxRows.row(this, "Operit zip", "选 room_db 备份 zip",
                this::importOperitZip), OxRows.lp(this));
        inBox.addView(OxRows.divider(this));
        inBox.addView(OxRows.row(this, "单个 Agent", ".oxagent 文件",
                () -> pick(REQ_OXAGENT_IN, "*/*")), OxRows.lp(this));
        column.addView(inBox, OxRows.lp(this));

        column.addView(OxRows.gap(this, OxRows.GROUP_GAP));

        column.addView(OxRows.groupTitle(this, "导出"), OxRows.lp(this));
        column.addView(OxRows.note(this,
                agents + " 个 Agent。导出配置、对话、技能、记忆、文件。"
                        + "API Key 不导出。"), OxRows.lp(this));

        LinearLayout outBox = OxRows.card(this);
        outBox.addView(OxRows.row(this, "全部 Agent", "Kelivo zip",
                this::exportAll), OxRows.lp(this));
        outBox.addView(OxRows.divider(this));
        outBox.addView(OxRows.row(this, "选择 Agent", "Kelivo zip",
                this::selectThenExport), OxRows.lp(this));
        outBox.addView(OxRows.divider(this));
        outBox.addView(OxRows.row(this, "单个 Agent", ".oxagent 文件",
                this::selectThenOxagent), OxRows.lp(this));
        outBox.addView(OxRows.divider(this));
        outBox.addView(OxRows.row(this, "角色卡 V2", "SillyTavern json",
                this::selectThenCard), OxRows.lp(this));
        column.addView(outBox, OxRows.lp(this));

        // 2026-11-11：删掉页脚声明。
        //
        // 原来写的是「备份文件由你选择保存位置，应用不会上传。建议存到云盘或电脑上。」
        // —— 三句话里两句是废话（保存位置本来就是系统文件选择器决定的），
        // 一句是重复（「不会上传」在导入说明里已经暗示过）。
        // 页脚留白比塞一句废话好。
    }

    private int countLocalAgents() {
        return localAgents().size();
    }

    private List<OxAgent> localAgents() {
        List<OxAgent> out = new ArrayList<>();
        try {
            for (OxAgent a : OxAgentStore.listAgents()) {
                if (a != null && !a.builtIn && a.id != null && !a.id.isEmpty()) out.add(a);
            }
        } catch (Throwable t) {
            OxRuntime.e("OxBackupPage.localAgents", t);
        }
        return out;
    }

    // ══════════════════════════════════════════════════════════
    // SAF 选择器
    // ══════════════════════════════════════════════════════════

    private void pick(int req, @NonNull String mime) {
        Intent i = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        i.addCategory(Intent.CATEGORY_OPENABLE);
        i.setType(mime);
        try {
            startActivityForResult(i, req);
        } catch (Throwable t) {
            OxDialog.toast(this, "没有可用的文件选择器");
        }
    }

    private void create(int req, @NonNull String mime, @NonNull String name) {
        Intent i = new Intent(Intent.ACTION_CREATE_DOCUMENT);
        i.addCategory(Intent.CATEGORY_OPENABLE);
        i.setType(mime);
        i.putExtra(Intent.EXTRA_TITLE, name);
        try {
            startActivityForResult(i, req);
        } catch (Throwable t) {
            OxDialog.toast(this, "没有可用的文件保存器");
        }
    }

    private void pickAgent(@NonNull AgentPick onPick) {
        List<OxAgent> agents = new ArrayList<>();
        for (OxAgent a : OxAgentStore.listAgents()) {
            if (a != null && a.id != null && !a.id.isEmpty()) agents.add(a);
        }
        if (agents.isEmpty()) {
            OxDialog.alert(this, "没有 Agent", "先建一个 Agent 再导出。");
            return;
        }
        String[] labels = new String[agents.size()];
        for (int i = 0; i < agents.size(); i++) {
            OxAgent a = agents.get(i);
            labels[i] = (a.name == null || a.name.isEmpty() ? a.id : a.name)
                    + (a.builtIn ? "（内置）" : "");
        }
        OxDialog.list(this, labels, which -> onPick.onPick(agents.get(which)));
    }

    private interface AgentPick {
        void onPick(@NonNull OxAgent agent);
    }

    // ══════════════════════════════════════════════════════════
    // 导入
    // ══════════════════════════════════════════════════════════

    /** 2026-11-12：选 Operit zip 的请求码。 */
    private static final int REQ_OPERIT_ZIP = 0x0F31;

    private void importOperitZip() {
        try {
            Intent i = new Intent(Intent.ACTION_OPEN_DOCUMENT);
            i.addCategory(Intent.CATEGORY_OPENABLE);
            i.setType("*/*");
            i.putExtra(Intent.EXTRA_MIME_TYPES,
                    new String[]{"application/zip", "application/x-zip-compressed",
                            "application/octet-stream"});
            startActivityForResult(i, REQ_OPERIT_ZIP);
        } catch (Throwable t) {
            OxDialog.toast(this, "打不开文件选择器");
        }
    }

    private void importOperit() {
        if (android.os.Build.VERSION.SDK_INT >= 30 && !OxOperitImporter.storageReady()) {
            OxDialog.confirm(this, "需要文件访问权限",
                    "读取 Download/Operit 需要「所有文件访问」。"
                            + "也可以改用上面的 Kelivo / RikkaHub 备份，直接选文件，不需要权限。",
                    "去授权", this::openAllFilesSettings);
            return;
        }
        OxDialog.confirm(this, "导入 Operit 数据",
                "从本机 Download/Operit 目录读取角色卡、对话、MCP 与记忆。\n\n"
                        + "已存在的同名 Agent 会被更新。",
                "开始导入", () -> runAsync("导入 Operit", () -> {
                    OxOperitImporter.Result r = OxOperitImporter.importAll();
                    rebuildSoon();
                    return r.error == null
                            ? r.summary()
                            : ("导入完成，但有问题：\n" + r.error);
                }));
    }

    private void openAllFilesSettings() {
        try {
            Intent i = new Intent(
                    android.provider.Settings.ACTION_MANAGE_APP_ALL_FILES_ACCESS_PERMISSION);
            i.setData(Uri.parse("package:" + getPackageName()));
            startActivity(i);
        } catch (Throwable t) {
            try {
                startActivity(new Intent(
                        android.provider.Settings.ACTION_MANAGE_ALL_FILES_ACCESS_PERMISSION));
            } catch (Throwable t2) {
                OxDialog.toast(this, "请在系统设置里开启文件访问权限");
            }
        }
    }

    private void importKelivo(@NonNull Uri uri) {
        runAsync("读取 Kelivo 备份", () -> {
            OxKelivoImporter.Preview p = OxKelivoImporter.preview(this, uri);
            return "即将导入：\n"
                    + "• Agent " + p.assistants + "（其中 " + p.existing + " 个已存在）\n"
                    + "• 对话 " + p.conversations + " / 消息 " + p.messages + "\n"
                    + "• 技能 " + p.skills + " / MCP " + p.mcp + "\n"
                    + "• 记忆 " + p.memories + " / 工作区文件 " + p.workspaceFiles + "\n"
                    + "• 主题 " + p.themes + " / 全局主题 " + p.globalThemes;
        }, preview -> OxDialog.confirm(this, "Kelivo 备份", preview, "开始导入",
                () -> runAsync("导入 Kelivo", () -> {
                    OxKelivoImporter.Result r = OxKelivoImporter.importFrom(this, uri);
                    if (r.globalThemeJson != null) {
                        try {
                            org.telegram.ox.OxChatTheme.applyImportedGlobalTheme(
                                    r.globalThemeJson, r.globalBackgroundPath,
                                    r.globalFontPath, r.globalCodeFontPath);
                        } catch (Throwable t) {
                            OxRuntime.e("OxBackupPage.applyTheme", t);
                        }
                    }
                    rebuildSoon();
                    StringBuilder sb = new StringBuilder("导入完成\n");
                    sb.append("• 新建 Agent ").append(r.created)
                            .append(" / 更新 ").append(r.updated).append('\n');
                    sb.append("• 对话 ").append(r.conversations)
                            .append(" / 消息 ").append(r.messages).append('\n');
                    sb.append("• 技能 ").append(r.skills)
                            .append(" / MCP ").append(r.mcpAdded).append('\n');
                    sb.append("• 记忆 ").append(r.memories)
                            .append(" / 主题 ").append(r.themes);
                    appendNotes(sb, r.notes);
                    return sb.toString();
                })));
    }

    private void importRikka(@NonNull Uri uri) {
        runAsync("读取 RikkaHub 备份", () -> {
            OxRikkaImporter.Preview p = OxRikkaImporter.preview(this, uri);
            return "即将导入：\n"
                    + "• Agent " + p.assistants + "（其中 " + p.existingAssistants + " 个已存在）\n"
                    + "• 对话 " + p.conversations + " / 消息节点 " + p.messageNodes + "\n"
                    + "• 技能 " + p.skills + " / MCP " + p.mcp + "\n"
                    + (p.characterCard ? "• 单角色卡\n" : "");
        }, preview -> OxDialog.confirm(this, "RikkaHub 备份", preview, "开始导入",
                () -> runAsync("导入 RikkaHub", () -> {
                    OxRikkaImporter.Result r = OxRikkaImporter.importFrom(this, uri);
                    rebuildSoon();
                    StringBuilder sb = new StringBuilder("导入完成\n");
                    sb.append("• 新建 Agent ").append(r.agentsCreated)
                            .append(" / 更新 ").append(r.agentsUpdated).append('\n');
                    sb.append("• 消息 ").append(r.messages)
                            .append(" / 技能 ").append(r.skills)
                            .append(" / MCP ").append(r.mcpAdded);
                    appendNotes(sb, r.notes);
                    return sb.toString();
                })));
    }

    private void importOxAgent(@NonNull Uri uri) {
        runAsync("读取 .oxagent", () -> {
            byte[] data;
            try (java.io.InputStream in = getContentResolver().openInputStream(uri)) {
                if (in == null) throw new IllegalStateException("无法打开文件");
                java.io.ByteArrayOutputStream out = new java.io.ByteArrayOutputStream();
                byte[] buf = new byte[16384];
                int n;
                while ((n = in.read(buf)) > 0) out.write(buf, 0, n);
                data = out.toByteArray();
            }
            OxAgentArchive.ReadResult r = OxAgentArchive.read(data);
            String name = r.agent.optString("name", "Agent");
            OxAgent imported = OxAgent.fromJson(r.agent);
            if (imported == null) throw new IllegalStateException("解析失败");

            String reuseId = null;
            for (OxAgent a : OxAgentStore.listAgents()) {
                if (a != null && name.equals(a.name)) { reuseId = a.id; break; }
            }
            if (reuseId != null) {
                imported.id = reuseId;
            } else {
                imported.id = "imported_" + System.currentTimeMillis();
                imported.builtIn = false;
            }
            OxAgentStore.saveAgent(imported);
            OxAgentArchive.restoreWorkspace(imported.id, r);
            OxAgentArchive.restoreAvatar(imported.id, r);
            String mem = r.agent.optString("memory", "");
            if (!mem.isEmpty()) OxAgentStore.saveMemory(imported.id, mem);
            rebuildSoon();
            return "已恢复 Agent「" + (imported.name == null ? imported.id : imported.name)
                    + "」\n工作区文件 " + r.workspace.size() + " 个";
        }, message -> OxDialog.alert(this, "导入完成", message));
    }

    // ══════════════════════════════════════════════════════════
    // 导出
    // ══════════════════════════════════════════════════════════

    /**
     * G-05：立即备份。
     *
     * <p>后台线程打包（几十 MB 会 ANR），完成后回主线程刷新状态。
     */
    private void doBackup() {
        OxDialog.toast(this, "正在备份…");
        new Thread(() -> {
            String error = null;
            org.telegram.ox.OxLocalBackup.Snapshot snap = null;
            try {
                snap = org.telegram.ox.OxLocalBackup.backup(this);
            } catch (Throwable t) {
                error = t.getMessage() == null ? t.toString() : t.getMessage();
            }
            final String err = error;
            final org.telegram.ox.OxLocalBackup.Snapshot done = snap;
            runOnUiThread(() -> {
                if (err != null) {
                    OxDialog.alert(this, "备份失败", err);
                    return;
                }
                rebuild();
                OxDialog.alert(this, "备份完成",
                        done == null ? "已写入本地。"
                                : done.timeText() + "\n" + done.sizeText()
                                + "\n\n" + done.file.getAbsolutePath());
            });
        }, "ox-backup").start();
    }

    /**
     * G-05：从备份恢复。
     *
     * <p>恢复前二次确认——这是破坏性操作。
     */
    private void restoreFromBackup() {
        java.io.File[] all = org.telegram.ox.OxLocalBackup.list(this);
        if (all.length == 0) {
            OxDialog.alert(this, "没有备份", "先点「立即备份」生成一个。");
            return;
        }
        String[] labels = new String[all.length];
        for (int i = 0; i < all.length; i++) {
            org.telegram.ox.OxLocalBackup.Snapshot s =
                    org.telegram.ox.OxLocalBackup.read(this, all[i]);
            labels[i] = s.timeText() + " · " + s.sizeText();
        }
        OxDialog.list(this, labels, which -> {
            if (which < 0 || which >= all.length) return;
            java.io.File pick = all[which];
            org.telegram.ox.OxLocalBackup.Snapshot s =
                    org.telegram.ox.OxLocalBackup.read(this, pick);
            // G-05：恢复前二次确认。
            OxDialog.confirm(this, "从备份恢复",
                    "将用 " + s.timeText() + " 的备份覆盖当前数据。"
                            + "\n\n当前的对话、Agent 配置、记忆会被替换，无法撤销。",
                    "恢复", () -> {
                        OxDialog.alert(this, "恢复未接入",
                                "备份文件在：" + pick.getAbsolutePath()
                                        + "\n\n自动恢复还没接入，"
                                        + "请先手动导出该文件再导入。");
                    });
        });
    }

    /** G-05：点「上次备份」看详情。 */
    private void showBackupDetail(@NonNull org.telegram.ox.OxLocalBackup.Snapshot s) {
        StringBuilder sb = new StringBuilder();
        sb.append(s.timeText()).append("\n").append(s.sizeText()).append("\n\n");
        for (org.telegram.ox.OxLocalBackup.Part p : s.parts) {
            sb.append(p.name).append("  ").append(p.sizeText()).append('\n');
        }
        sb.append("\n").append(s.file.getAbsolutePath());
        OxDialog.alert(this, "备份详情", sb.toString());
    }

    private void exportAll() {
        if (countLocalAgents() == 0) {
            OxDialog.alert(this, "没有可导出的 Agent",
                    "内置 Agent 不会导出。先建一个自建 Agent。");
            return;
        }
        pendingIds = null;
        create(REQ_KELIVO_OUT, "application/zip", "orioneko-backup.zip");
    }

    private void selectThenExport() {
        List<OxAgent> agents = localAgents();
        if (agents.isEmpty()) {
            OxDialog.alert(this, "没有可导出的 Agent", "内置 Agent 不会导出。");
            return;
        }
        String[] labels = new String[agents.size()];
        for (int i = 0; i < agents.size(); i++) {
            OxAgent a = agents.get(i);
            labels[i] = a.name == null || a.name.isEmpty() ? a.id : a.name;
        }
        OxDialog.list(this, labels, which -> {
            List<String> ids = new ArrayList<>();
            ids.add(agents.get(which).id);
            pendingIds = ids;
            create(REQ_KELIVO_SEL, "application/zip", "orioneko-selected.zip");
        });
    }

    private void selectThenOxagent() {
        pickAgent(agent -> {
            pendingIds = new ArrayList<>();
            pendingIds.add(agent.id);
            create(REQ_OXAGENT_OUT, "application/octet-stream", safeName(agent) + ".oxagent");
        });
    }

    private void selectThenCard() {
        pickAgent(agent -> {
            pendingIds = new ArrayList<>();
            pendingIds.add(agent.id);
            create(REQ_CARD_OUT, "application/json", safeName(agent) + ".card.json");
        });
    }

    private static String safeName(@NonNull OxAgent a) {
        String raw = a.name == null || a.name.isEmpty() ? a.id : a.name;
        StringBuilder sb = new StringBuilder(raw.length());
        for (int i = 0; i < raw.length(); i++) {
            char c = raw.charAt(i);
            boolean ok = (c >= 'a' && c <= 'z') || (c >= 'A' && c <= 'Z')
                    || (c >= '0' && c <= '9') || c == '_' || c == '-' || c > 0x2E80;
            sb.append(ok ? c : '_');
        }
        String out = sb.toString();
        return out.isEmpty() ? "agent" : out;
    }

    private void exportKelivo(@NonNull Uri uri, @Nullable List<String> onlyIds) {
        runAsync("导出 Kelivo 备份", () -> {
            OxKelivoExporter.Result r = OxKelivoExporter.exportTo(this, uri, onlyIds);
            StringBuilder sb = new StringBuilder("导出完成\n");
            sb.append("• Agent ").append(r.assistants)
                    .append(" / 记忆 ").append(r.memories)
                    .append(" / 技能 ").append(r.skills).append('\n');
            sb.append("• 对话 ").append(r.conversations)
                    .append(" / 消息 ").append(r.messages).append('\n');
            sb.append("• 资源 ").append(r.resources)
                    .append(" / 工作区 ").append(r.workspaceFiles);
            appendNotes(sb, r.notes);
            return sb.toString();
        }, message -> OxDialog.alert(this, "导出完成", message));
    }

    private void exportOxagent(@NonNull Uri uri, @NonNull String agentId) {
        runAsync("导出 .oxagent", () -> {
            OxAgent a = OxAgentStore.loadAgent(agentId);
            if (a == null) throw new IllegalStateException("找不到这个 Agent");
            String memory = OxAgentStore.loadMemory(agentId, Integer.MAX_VALUE);
            java.io.OutputStream out = getContentResolver().openOutputStream(uri);
            if (out == null) throw new IllegalStateException("无法写入目标文件");
            int files;
            try {
                files = OxAgentArchive.write(out, a, memory);
                out.flush();
            } finally {
                out.close();
            }
            return "Agent「" + (a.name == null ? a.id : a.name) + "」已导出\n"
                    + "工作区文件 " + files + " 个，API Key 不包含在内。";
        }, message -> OxDialog.alert(this, "导出完成", message));
    }

    private void exportCard(@NonNull Uri uri, @NonNull String agentId) {
        runAsync("导出角色卡", () -> {
            OxAgent a = OxAgentStore.loadAgent(agentId);
            if (a == null) throw new IllegalStateException("找不到这个 Agent");
            OxCardExporter.export(this, uri, a, false);
            return "Agent「" + (a.name == null ? a.id : a.name)
                    + "」已导出为 V2 角色卡。\n可直接导入 SillyTavern 等兼容应用。";
        }, message -> OxDialog.alert(this, "导出完成", message));
    }

    private static void appendNotes(@NonNull StringBuilder sb, @Nullable List<String> notes) {
        if (notes == null) return;
        int shown = Math.min(3, notes.size());
        for (int i = 0; i < shown; i++) sb.append("\n• ").append(notes.get(i));
    }

    // ══════════════════════════════════════════════════════════
    // 结果分发
    // ══════════════════════════════════════════════════════════

    @Override
    protected void onActivityResult(int req, int res, @Nullable Intent data) {
        super.onActivityResult(req, res, data);
        if (res != Activity.RESULT_OK || data == null) return;
        Uri uri = data.getData();
        if (uri == null) return;
        switch (req) {
            case REQ_KELIVO_IN:
                importKelivo(uri);
                break;
            case REQ_RIKKA:
                importRikka(uri);
                break;
            case REQ_OXAGENT_IN:
                importOxAgent(uri);
                break;
            case REQ_OPERIT_ZIP:
                // 2026-11-12：Operit zip 导入（不需要「所有文件访问」权限）
                runAsync("导入 Operit zip", () -> {
                    OxOperitImporter.Result r = OxOperitImporter.importFrom(this, uri);
                    rebuildSoon();
                    return r.error == null
                            ? r.summary()
                            : ("导入完成，但有问题：\n" + r.error);
                });
                break;
            case REQ_KELIVO_OUT:
                exportKelivo(uri, null);
                break;
            case REQ_KELIVO_SEL:
                exportKelivo(uri, pendingIds);
                pendingIds = null;
                break;
            case REQ_OXAGENT_OUT:
                if (pendingIds != null && !pendingIds.isEmpty()) exportOxagent(uri, pendingIds.get(0));
                pendingIds = null;
                break;
            case REQ_CARD_OUT:
                if (pendingIds != null && !pendingIds.isEmpty()) exportCard(uri, pendingIds.get(0));
                pendingIds = null;
                break;
            default:
                break;
        }
    }

    // ══════════════════════════════════════════════════════════
    // 异步执行
    // ══════════════════════════════════════════════════════════

    private void runAsync(@NonNull String title, @NonNull Job job) {
        runAsync(title, job, message -> OxDialog.alert(this, title, message));
    }

    private void runAsync(@NonNull String title, @NonNull Job job, @NonNull Consumer onDone) {
        OxDialog.alert(this, title, "处理中…");
        OxRuntime.io().execute(() -> {
            String message;
            try {
                message = job.run();
            } catch (Throwable t) {
                OxRuntime.e("OxBackupPage " + title, t);
                String detail = t.getMessage();
                message = "失败：" + (detail == null || detail.isEmpty()
                        ? t.getClass().getSimpleName() : detail);
            }
            final String text = message;
            OxRuntime.runOnUi(() -> {
                if (isFinishing() || isDestroyed()) return;
                onDone.accept(text);
            });
        });
    }

    private void rebuildSoon() {
        OxRuntime.runOnUi(this::rebuild);
    }

    private interface Job {
        @NonNull String run() throws Exception;
    }

    private interface Consumer {
        void accept(@NonNull String message);
    }
}
