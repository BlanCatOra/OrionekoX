package org.telegram.ox.ui.memory;

import android.content.Intent;
import android.os.Bundle;
import android.text.Editable;
import android.text.TextWatcher;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.ox.OxAgent;
import org.telegram.ox.OxAgentStore;
import org.telegram.ox.OxLog;
import org.telegram.ox.OxMemoryOntology;
import org.telegram.ox.OxMode;
import org.telegram.ox.OxRuntime;
import org.telegram.ox.memory.OxMemoryLayers;
import org.telegram.ox.memory.OxMemoryStoreImpl;
import org.telegram.ox.memory.OxPromotedStore;
import org.telegram.ox.memory.dreaming.OxNoteVersionStore;
import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.component.OxInput;
import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.settings.OxRows;
import org.telegram.ox.ui.settings.OxSettingsSubActivity;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinDocument;
import org.telegram.ox.ui.skin.SkinEngine;

import java.io.InputStream;
import java.util.ArrayList;
import java.util.List;
import java.util.Locale;
import java.util.concurrent.atomic.AtomicBoolean;

/**
 * M5.1 / R01 / D04 / D05：可切换 Agent、支持 L1 摘要 / L3 常驻核心 / L2 结构化记忆编辑与 L0 回源的记忆页。
 */
public class OxMemoryActivity extends org.telegram.ox.ui.shell.OxMaterialActivity {

    private static final String EMPTY_SUMMARY_CARD =
            "\u6682\u65e0\u5bf9\u8bdd\u538b\u7f29\u6458\u8981\uff08L1\uff09\u3002\u957f\u5bf9\u8bdd\u89e6\u53d1\u81ea\u52a8\u603b\u7ed3\u540e\u4f1a\u5728\u6b64\u751f\u6210\u3002";
    private static final String EMPTY_SUMMARY_FULL =
            "\u5f53\u524d Agent \u8fd8\u6ca1\u6709\u751f\u6210\u5bf9\u8bdd\u538b\u7f29\u6458\u8981\uff08L1\uff09\u3002\n\n"
                    + "\u2022 L1 \u6458\u8981\u5728\u5386\u53f2\u8f6e\u6b21\u8fbe\u5230\u538b\u7f29\u9608\u503c\u65f6\u81ea\u52a8\u63d0\u70bc\uff0c\u4ec5\u7528\u4e8e\u6309\u9700\u53ec\u56de\uff0c\u4e0d\u8986\u76d6 L0 \u539f\u59cb\u5bf9\u8bdd\u3002\n"
                    + "\u2022 \u9700\u8981\u786e\u5b9a\u8bb0\u4f4f\u7684\u504f\u597d\u4e0e\u4e8b\u5b9e\uff0c\u53ef\u70b9\u53f3\u4e0a\u89d2\u300c\uff0b\u300d\u6dfb\u52a0\u5230 L2/L3\u3002";

    private static final String ASSET = "oxskin/all-skins.json";

    @Nullable private OxMemoryView memoryView;
    @Nullable private String currentAgentId;

    @Override
    protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        loadSkinIfNeeded();

        if (savedInstanceState != null) {
            currentAgentId = savedInstanceState.getString("memory.agent_id");
        }
        if (currentAgentId == null || currentAgentId.isEmpty()) {
            currentAgentId = getIntent().getStringExtra("agent_id");
        }
        resolveValidAgent();

        OxMemoryView view = new OxMemoryView(this);
        this.memoryView = view;
        view.setOnBack(this::finish);
        view.setOnSwitchAgent(this::showAgentSwitcher);
        view.setOnAddMemory(() -> openNoteEditor(null));
        view.setOnEntryClick(this::showEntryActions);
        view.setOnSection(this::onSectionMore);
        view.setOnMore(() -> {
            Intent i = new Intent(this, OxSettingsSubActivity.class);
            i.putExtra(OxSettingsSubActivity.EXTRA_PAGE, OxSettingsSubActivity.PAGE_MEMORY);
            if (currentAgentId != null) i.putExtra("agent_id", currentAgentId);
            startActivity(i);
        });

        FrameLayout wrap = new FrameLayout(this);
        wrap.addView(view, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        setContentView(wrap);

        org.telegram.ox.ui.shell.OxInsets.edgeToEdge(this);
        org.telegram.ox.ui.shell.OxInsets.applyTop(wrap);
        org.telegram.ox.ui.motion.OxMotion.fadeSlideInX(
                wrap, org.telegram.ox.ui.motion.OxMotion.PAGE_ENTER_DX);

        applySystemBars();
        org.telegram.ox.ui.motion.OxMotion.applyPageTransition(this);
        reloadData();
    }

    @Override
    protected void onResume() {
        super.onResume();
        reloadData();
    }

    @Override
    protected void onSaveInstanceState(@NonNull Bundle outState) {
        if (currentAgentId != null) outState.putString("memory.agent_id", currentAgentId);
        super.onSaveInstanceState(outState);
    }

    private void resolveValidAgent() {
        if (currentAgentId != null && !currentAgentId.isEmpty()
                && OxAgentStore.loadAgent(currentAgentId) != null) {
            return;
        }
        OxAgent active = OxAgentStore.resolveActiveAgent();
        if (active != null) {
            currentAgentId = active.id;
            return;
        }
        List<OxAgent> all = OxAgentStore.listAgents();
        if (all != null && !all.isEmpty()) {
            currentAgentId = all.get(0).id;
        }
    }

    private void reloadData() {
        final OxMemoryView view = memoryView;
        if (view == null) return;
        resolveValidAgent();
        final String agentId = currentAgentId;
        OxAgent agent = agentId == null ? null : OxAgentStore.loadAgent(agentId);
        String agentName = (agent != null && agent.name != null && !agent.name.trim().isEmpty())
                ? ((agent.emoji != null && !agent.emoji.trim().isEmpty() ? agent.emoji.trim() + " " : "") + agent.name.trim())
                : "Ox \u52a9\u624b";
        view.setAgentHeader(agentName);

        OxRuntime.io().execute(() -> {
            String summary = "";
            List<OxMemoryOntology.Entry> l3 = new ArrayList<>();
            List<OxMemoryOntology.Entry> l2 = new ArrayList<>();
            int l3Tok = 0;
            try {
                if (agentId != null && !agentId.isEmpty()) {
                    OxMemoryStoreImpl.get().ensureOntology(agentId);
                    summary = OxMemoryStoreImpl.get().latestSummary(agentId);
                    l3 = OxMemoryLayers.listPromotedL3(agentId);
                    l2 = OxMemoryLayers.listL2Only(agentId);
                    l3Tok = OxMemoryLayers.estimateL3Tokens(agentId);
                }
            } catch (Throwable t) {
                OxLog.w("OxMemoryActivity", "读取四层记忆失败", t);
            }
            final String finalSummary = summary == null ? "" : summary.trim();
            final List<OxMemoryOntology.Entry> finalL3 = l3;
            final List<OxMemoryOntology.Entry> finalL2 = l2;
            final int finalL3Tok = l3Tok;
            String rawStorage = OxMode.getMemoryStorage();
            final String storageDesc = ("本地".equals(rawStorage) || rawStorage.isEmpty()
                    ? "应用目录" : rawStorage)
                    + " · files/oxagents/" + (agentId == null ? "-" : agentId) + "/memory.md";

            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()) return;
                view.setL3BudgetStatus(
                        finalL3.size(), OxPromotedStore.MAX_ENTRIES,
                        finalL3Tok, OxPromotedStore.MAX_TOKENS,
                        storageDesc);
                view.setSummary(
                        "主摘要（L1 仅召回）",
                        "",
                        finalSummary.isEmpty() ? EMPTY_SUMMARY_CARD : finalSummary,
                        "原始对话保留于 L0，不被压缩覆盖",
                        "查看完整 ›");
                view.setMemoryLayers(finalL3, finalL2);
            });
        });
    }

    private void showAgentSwitcher() {
        List<OxAgent> all = new ArrayList<>();
        for (OxAgent a : OxAgentStore.listAgents()) {
            if (a != null && !a.archived) all.add(a);
        }
        if (all.isEmpty()) return;
        OxDialog.Item[] items = new OxDialog.Item[all.size()];
        for (int i = 0; i < all.size(); i++) {
            OxAgent a = all.get(i);
            String emoji = (a.emoji != null && !a.emoji.trim().isEmpty()) ? a.emoji.trim() + " " : "";
            String name = (a.name != null && !a.name.trim().isEmpty()) ? a.name.trim() : a.id;
            int cnt = OxMemoryLayers.countActiveNotes(a.id);
            items[i] = new OxDialog.Item(
                    emoji + name + "  ·  " + cnt + " 条记忆",
                    false,
                    a.id.equals(currentAgentId));
        }
        OxDialog.sheet(this, "切换记忆所属 Agent", items, idx -> {
            if (idx >= 0 && idx < all.size()) {
                currentAgentId = all.get(idx).id;
                reloadData();
            }
        });
    }

    private void onSectionMore(@NonNull String id) {
        if ("summary".equals(id)) {
            String s = currentAgentId == null ? ""
                    : OxMemoryStoreImpl.get().latestSummary(currentAgentId);
            OxDialog.alert(this, "主摘要（L1 仅召回）",
                    (s == null || s.trim().isEmpty()) ? EMPTY_SUMMARY_FULL : s.trim());
            return;
        }
        showAllNotesModal("l3".equals(id));
    }

    /** 打开全部记忆浏览与关键词搜索弹层。 */
    private void showAllNotesModal(boolean l3Only) {
        if (currentAgentId == null) return;
        List<OxMemoryOntology.Entry> source = l3Only
                ? OxMemoryLayers.listPromotedL3(currentAgentId)
                : OxMemoryLayers.listActiveNotes(currentAgentId);
        if (source.isEmpty()) {
            OxDialog.toast(this, "当前没有可查看的记忆条目");
            return;
        }

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);

        int fg = OxDialog.cardForeground(this);
        int muted = OxDialog.cardSecondary(this);

        EditText search = OxInput.raw(this);
        search.setHint("输入关键词筛选记忆…");
        search.setSingleLine(true);
        search.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f);
        search.setTextColor(fg);
        search.setHintTextColor(muted);
        int pad = Math.round(12 * getResources().getDisplayMetrics().density);
        search.setPadding(pad, pad, pad, pad);
        root.addView(search, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        ScrollView sc = new ScrollView(this);
        LinearLayout listCol = new LinearLayout(this);
        listCol.setOrientation(LinearLayout.VERTICAL);
        sc.addView(listCol, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        LinearLayout.LayoutParams scLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                Math.round(320 * getResources().getDisplayMetrics().density));
        scLp.topMargin = Math.round(8 * getResources().getDisplayMetrics().density);
        root.addView(sc, scLp);

        final android.app.Dialog[] holder = new android.app.Dialog[1];
        Runnable renderFilter = () -> {
            listCol.removeAllViews();
            String q = search.getText() == null ? "" : search.getText().toString().trim().toLowerCase(Locale.ROOT);
            for (OxMemoryOntology.Entry e : source) {
                String body = e.content == null ? "" : e.content.trim();
                if (!q.isEmpty() && !body.toLowerCase(Locale.ROOT).contains(q)) continue;
                String prefix = e.promoted ? "[L3 常驻] " : "[L2] ";
                View row = OxRows.actionRow(this, prefix + body, "v" + Math.max(1, e.version), () -> {
                    if (holder[0] != null) holder[0].dismiss();
                    showEntryActions(e);
                });
                listCol.addView(row);
            }
        };
        search.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int start, int count, int after) {}
            @Override public void onTextChanged(CharSequence s, int start, int before, int count) {}
            @Override public void afterTextChanged(Editable s) { renderFilter.run(); }
        });
        renderFilter.run();

        holder[0] = OxDialog.formDialogValidated(
                this,
                l3Only ? "全部常驻核心记忆（L3）" : "全部记忆与搜索",
                root,
                "关闭",
                () -> true,
                null);
    }

    /** 点击单条 L2/L3 记忆的操作面板。 */
    private void showEntryActions(@NonNull OxMemoryOntology.Entry entry) {
        if (currentAgentId == null) return;
        boolean isL3 = entry.promoted;
        OxDialog.Item[] items = new OxDialog.Item[]{
                new OxDialog.Item("编辑记忆内容（保留旧版本）", false, false),
                new OxDialog.Item(isL3 ? "降级回普通结构化记忆（L2）" : "晋级为常驻核心记忆（L3）", false, false),
                new OxDialog.Item("查看 L0 来源与版本历史", false, false),
                new OxDialog.Item("删除此条记忆", true, false)
        };
        OxDialog.sheet(this, isL3 ? "常驻核心记忆（L3）" : "结构化记忆（L2）", items, idx -> {
            if (idx == 0) {
                openNoteEditor(entry);
            } else if (idx == 1) {
                final String aid = currentAgentId;
                final boolean nextPromoted = !isL3;
                OxRuntime.io().execute(() -> {
                    boolean ok = OxMemoryLayers.setPromotedWithBarrier(aid, entry.id, nextPromoted);
                    runOnUiThread(() -> {
                        if (isFinishing() || isDestroyed()) return;
                        OxDialog.toast(this, ok
                                ? (nextPromoted ? "已晋级为常驻核心记忆（L3）" : "已撤回为普通结构化记忆（L2）")
                                : "写入失败，原状态已保留");
                        if (ok) reloadData();
                    });
                });
            } else if (idx == 2) {
                showProvenanceAndHistory(entry);
            } else if (idx == 3) {
                OxDialog.confirm(this, "删除记忆",
                        "将从 memory.md 与索引中归档移除这条记忆（L0 原始对话不会被删除）：\n\n"
                                + (entry.content == null ? "" : entry.content),
                        "删除", () -> {
                            final String aid = currentAgentId;
                            OxRuntime.io().execute(() -> {
                                boolean ok = OxMemoryLayers.deleteNoteWithBarrier(aid, entry.id);
                                runOnUiThread(() -> {
                                    if (isFinishing() || isDestroyed()) return;
                                    OxDialog.toast(this, ok ? "已删除记忆" : "删除失败，原数据已保留");
                                    if (ok) reloadData();
                                });
                            });
                        });
            }
        });
    }

    /** 新增或编辑一条记忆（D05：真正完成磁盘 fsync 后才关闭弹窗并提示成功）。 */
    private void openNoteEditor(@Nullable OxMemoryOntology.Entry editing) {
        if (currentAgentId == null) return;
        int fg = OxDialog.cardForeground(this);
        int muted = OxDialog.cardSecondary(this);
        float density = getResources().getDisplayMetrics().density;

        LinearLayout form = new LinearLayout(this);
        form.setOrientation(LinearLayout.VERTICAL);

        final String[] sections = {"ABOUT_USER", "ABOUT_AGENT", "CURRENT", ""};
        final String[] sectionLabels = {"关于我 (ABOUT_USER)", "关于助手 (ABOUT_AGENT)", "当前事项 (CURRENT)", "通用事实"};
        final int[] secIdx = {0};
        if (editing != null && editing.section != null) {
            for (int i = 0; i < sections.length; i++) {
                if (sections[i].equals(editing.section)) { secIdx[0] = i; break; }
            }
        }

        final View[] secRowHolder = new View[1];
        secRowHolder[0] = OxRows.pickerRow(this, "所属分区", sectionLabels[secIdx[0]], () -> {
            OxDialog.list(this, sectionLabels, picked -> {
                secIdx[0] = picked;
                View v = secRowHolder[0];
                if (v instanceof ViewGroup && ((ViewGroup) v).getChildCount() >= 2) {
                    View val = ((ViewGroup) v).getChildAt(1);
                    if (val instanceof TextView) {
                        ((TextView) val).setText(sectionLabels[picked] + "  ▾");
                    }
                }
            });
        });
        form.addView(secRowHolder[0]);

        final boolean[] promoteFlag = {editing != null && editing.promoted};
        if (editing == null) {
            form.addView(OxRows.switchRow(this, "同时晋级为常驻核心（L3）",
                    "每次对话固定注入（上限 20 条 / 2000 tok）",
                    promoteFlag[0], on -> promoteFlag[0] = on));
        }

        EditText input = OxInput.raw(this);
        input.setHint("输入清晰、可核实的偏好或事实，例如：偏好直接给结论，代码保持原文");
        if (editing != null && editing.content != null) {
            input.setText(editing.content);
            input.setSelection(editing.content.length());
        }
        input.setMinLines(3);
        input.setMaxLines(6);
        input.setGravity(Gravity.TOP | Gravity.START);
        input.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f);
        input.setTextColor(fg);
        input.setHintTextColor(muted);
        int pad = Math.round(12 * density);
        input.setPadding(pad, pad, pad, pad);
        LinearLayout.LayoutParams inLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        inLp.topMargin = Math.round(10 * density);
        form.addView(input, inLp);

        TextView err = new TextView(this);
        err.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f);
        err.setTextColor(0xFFFF8A80);
        err.setPadding(0, Math.round(6 * density), 0, 0);
        form.addView(err);

        final AtomicBoolean saving = new AtomicBoolean(false);
        final android.app.Dialog[] dialogRef = new android.app.Dialog[1];
        dialogRef[0] = OxDialog.formDialogValidated(
                this,
                editing == null ? "新增记忆" : ("编辑记忆 · v" + Math.max(1, editing.version)),
                form,
                "保存",
                () -> {
                    if (saving.get()) return false;
                    String text = input.getText() == null ? "" : input.getText().toString().trim();
                    if (text.isEmpty()) {
                        err.setText("记忆内容不能为空");
                        return false;
                    }
                    saving.set(true);
                    input.setEnabled(false);
                    err.setText("正在同步写入 memory.md…");
                    final String aid = currentAgentId;
                    final String sec = sections[secIdx[0]];
                    final boolean toL3 = promoteFlag[0];
                    OxRuntime.io().execute(() -> {
                        boolean ok;
                        if (editing == null) {
                            String newId = OxMemoryLayers.addNoteWithBarrier(
                                    aid, text, sec, "user:manual", "", toL3);
                            ok = !newId.isEmpty();
                        } else {
                            ok = OxMemoryLayers.editNoteWithBarrier(aid, editing.id, text, sec);
                        }
                        runOnUiThread(() -> {
                            saving.set(false);
                            if (isFinishing() || isDestroyed()) return;
                            if (ok) {
                                if (dialogRef[0] != null) dialogRef[0].dismiss();
                                OxDialog.toast(this, editing == null ? "已保存记忆" : "已更新记忆并保留旧版本");
                                reloadData();
                            } else {
                                input.setEnabled(true);
                                err.setText("磁盘落盘失败，输入草稿与原数据已保留，请重试");
                            }
                        });
                    });
                    return false;
                },
                null);
    }

    /** 展示 L0 来源回查详情及历史版本回滚入口。 */
    private void showProvenanceAndHistory(@NonNull OxMemoryOntology.Entry entry) {
        final String aid = currentAgentId;
        if (aid == null) return;
        OxRuntime.io().execute(() -> {
            String prov = OxMemoryLayers.describeProvenance(aid, entry);
            JSONArray hist = entry.history;
            StringBuilder sb = new StringBuilder();
            sb.append("记忆 ID：").append(entry.id)
              .append("\n当前版本：v").append(Math.max(1, entry.version))
              .append("\n创建时间：").append(OxMemoryLayers.formatTime(entry.createdAt))
              .append("\n\n").append(prov);
            if (hist != null && hist.length() > 0) {
                sb.append("\n\n── 历史版本（可回滚） ──");
                for (int i = hist.length() - 1; i >= 0; i--) {
                    OxNoteVersionStore.Version v =
                            OxNoteVersionStore.Version.fromJson(hist.optJSONObject(i));
                    if (v != null) {
                        sb.append("\n• v").append(v.version)
                          .append("（").append(OxMemoryLayers.formatTime(v.savedAt)).append("）：")
                          .append(v.text);
                    }
                }
            }
            final String fullText = sb.toString();
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()) return;
                if (hist != null && hist.length() > 0) {
                    OxDialog.confirm(this, "来源溯源与版本历史", fullText,
                            "回滚旧版本…", () -> pickRollbackVersion(aid, entry));
                } else {
                    OxDialog.alert(this, "来源溯源与版本历史", fullText);
                }
            });
        });
    }

    private void pickRollbackVersion(@NonNull String aid, @NonNull OxMemoryOntology.Entry entry) {
        JSONArray hist = entry.history;
        if (hist == null || hist.length() == 0) return;
        List<OxNoteVersionStore.Version> versions = new ArrayList<>();
        for (int i = hist.length() - 1; i >= 0; i--) {
            OxNoteVersionStore.Version v = OxNoteVersionStore.Version.fromJson(hist.optJSONObject(i));
            if (v != null) versions.add(v);
        }
        if (versions.isEmpty()) return;
        String[] labels = new String[versions.size()];
        for (int i = 0; i < versions.size(); i++) {
            OxNoteVersionStore.Version v = versions.get(i);
            labels[i] = "回滚到 v" + v.version + "：" + v.text;
        }
        OxDialog.list(this, labels, idx -> {
            if (idx < 0 || idx >= versions.size()) return;
            final int targetVer = versions.get(idx).version;
            OxRuntime.io().execute(() -> {
                boolean ok = OxMemoryLayers.rollbackNoteWithBarrier(aid, entry.id, targetVer);
                runOnUiThread(() -> {
                    if (isFinishing() || isDestroyed()) return;
                    OxDialog.toast(this, ok ? ("已回滚到 v" + targetVer) : "回滚失败，原版本已保留");
                    if (ok) reloadData();
                });
            });
        });
    }

    private void applySystemBars() {
        int bg = 0xFF121614;
        if (SkinEngine.document() != null) {
            ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
            bg = page.color("background", 0xFF121614);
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
            c.setSystemBarsAppearance(SkinEngine.isDark() ? 0 : mask, mask);
        } catch (Throwable t) {
            OxLog.ignorable("OxMemoryActivity", "低版本系统不支持该 API", t);
        }
    }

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
            OxLog.w("OxMemoryActivity", "操作失败", t);
        }

        if (SkinEngine.document() != null) return;
        try {
            InputStream in = getAssets().open(ASSET);
            byte[] buf = new byte[in.available()];
            int read = in.read(buf);
            in.close();
            JSONObject all = new JSONObject(new String(buf, 0, read, "UTF-8"));
            String defSkin = OxMode.isModernMaterialEnabled() ? "qingmo-dark" : "qingmo-light";
            JSONObject first = all.optJSONObject(defSkin);
            if (first == null) first = all.optJSONObject("qingmo-light");
            if (first != null) {
                SkinDocument doc = SkinDocument.fromJson(first);
                SkinEngine.setDocument(doc, doc.tokens, doc.isDark());
            }
        } catch (Exception t) {
            OxLog.e("OxMemoryActivity", "解析 JSON 失败", t);
        }
    }
}
