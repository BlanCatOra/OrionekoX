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

import org.telegram.ox.OxSkillStore;
import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.shell.OxInsets;
import org.telegram.ox.ui.shell.OxMaterialScene;

import java.util.ArrayList;
import java.util.List;

/**
 * Skills 浏览页（OxUI 原生，L3 后替代 org.telegram.ui.OxSkillsActivity）。
 *
 * <p>数据层：{@link OxSkillStore}（327 行）。它读 Operit 的 SKILL.md 包，
 * 提供列表、读取正文、导入 zip、导出 zip、删除。
 *
 * <pre>
 * adb shell am start -n &lt;pkg&gt;/org.telegram.ox.ui.settings.OxSkillsPage
 * </pre>
 */
public class OxSkillsPage extends org.telegram.ox.ui.shell.OxMaterialActivity {

    private static final int REQ_IMPORT = 4301;
    private static final int REQ_EXPORT = 4302;

    private final Handler ui = new Handler(Looper.getMainLooper());
    @Nullable private LinearLayout column;

    @Override
    protected void onCreate(@Nullable Bundle b) {
        super.onCreate(b);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.addView(OxPages.header(this, "Skills", this::finish),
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
    }

    // ══════════════════════════════════════════════════════

    private void rebuild() {
        LinearLayout col = column;
        if (col == null) return;
        col.removeAllViews();

        List<OxSkillStore.Skill> list;
        try {
            list = OxSkillStore.list();
        } catch (Throwable t) {
            list = new ArrayList<>();
        }

        // H-03：顶部显示总状态。
        int total = list.size();
        col.addView(OxRows.groupTitle(this, "概览"), OxRows.lp(this));
        LinearLayout overview = OxRows.card(this);
        overview.addView(OxRows.statusRow(this, "已安装技能",
                total + " 个"));
        col.addView(overview, OxRows.lp(this));
        col.addView(OxRows.gap(this, OxRows.GROUP_GAP));

        if (list.isEmpty()) {
            col.addView(OxRows.empty(this, "还没有 Skill",
                    "从 Operit 的 skills 目录导入，或点下面选一个 zip 包。",
                    this::importZip, "导入 Skill"), OxRows.lp(this));
        } else {
            col.addView(OxRows.groupTitle(this, "已安装 " + list.size()), OxRows.lp(this));
            LinearLayout box = OxRows.card(this);
            for (int i = 0; i < list.size(); i++) {
                if (i > 0) box.addView(OxRows.divider(this));
                box.addView(buildRow(list.get(i)));
            }
            col.addView(box, OxRows.lp(this));
        }

        // H-03：只留一个按钮。原来「导入 zip」行和底部「导入 Skill」大按钮
        // 功能完全一样，大小还不同——用户看到两个按钮不知道点哪个。
        col.addView(OxRows.gap(this, OxRows.GROUP_GAP));
        LinearLayout io = OxRows.card(this);
        io.addView(OxRows.actionRow(this, "导出全部 zip", "", this::exportZip));
        col.addView(io, OxRows.lp(this));
        // H-03：空列表时不再重复给按钮——空态里已经有一个了。
        if (!list.isEmpty()) {
            col.addView(OxRows.gap(this, 12));
            col.addView(OxPages.button(this, "导入 Skill", this::importZip), OxRows.lp(this));
        }
    }

    @NonNull
    private View buildRow(@NonNull OxSkillStore.Skill skill) {
        LinearLayout block = new LinearLayout(this);
        block.setOrientation(LinearLayout.VERTICAL);
        block.addView(OxRows.pickerRow(this,
                skill.name == null || skill.name.isEmpty() ? skill.id : skill.name,
                skill.description == null ? "" : clip(skill.description, 24),
                () -> showSkill(skill)));
        block.addView(OxRows.divider(this));
        block.addView(OxRows.actionRow(this, "删除", "", () ->
                OxDialog.confirm(this, "删除 Skill",
                        "「" + skill.name + "」的包文件会被删除。", "删除", () -> {
                            try {
                                OxSkillStore.delete(skill);
                            } catch (Throwable t) {
                                OxDialog.toast(this, "删除失败：" + t.getMessage());
                            }
                            rebuild();
                        }, true)));
        return block;
    }

    private void showSkill(@NonNull OxSkillStore.Skill skill) {
        String body;
        try {
            body = OxSkillStore.read(skill.id);
        } catch (Throwable t) {
            body = "读取失败：" + t.getMessage();
        }
        if (body == null) body = "（空）";
        OxDialog.alert(this, skill.name == null ? "Skill" : skill.name,
                body.length() > 2000 ? body.substring(0, 2000) + "\n…" : body);
    }

    // ══════════════════════════════════════════════════════

    private void importZip() {
        Intent i = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        i.addCategory(Intent.CATEGORY_OPENABLE);
        i.setType("*/*");
        try {
            startActivityForResult(i, REQ_IMPORT);
        } catch (Throwable t) {
            OxDialog.toast(this, "没有可用的文件选择器");
        }
    }

    private void exportZip() {
        Intent i = new Intent(Intent.ACTION_CREATE_DOCUMENT);
        i.addCategory(Intent.CATEGORY_OPENABLE);
        i.setType("application/zip");
        i.putExtra(Intent.EXTRA_TITLE, "ox-skills.zip");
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
                int n = 0;
                try {
                    n = OxSkillStore.importFromUri(this, uri);
                } catch (Throwable t) {
                    err = t.getMessage() == null ? t.toString() : t.getMessage();
                }
                final int count = n;
                final String message = err;
                ui.post(() -> {
                    rebuild();
                    OxDialog.alert(this, "导入结果",
                            message == null ? ("导入 " + count + " 个 Skill。") : ("失败：" + message));
                });
            }, "ox-skills-import").start();
        } else if (req == REQ_EXPORT) {
            new Thread(() -> {
                String err = null;
                int n = 0;
                try {
                    n = OxSkillStore.exportZip(this, uri);
                } catch (Throwable t) {
                    err = t.getMessage() == null ? t.toString() : t.getMessage();
                }
                final int count = n;
                final String message = err;
                ui.post(() -> OxDialog.alert(this, "导出结果",
                        message == null ? ("已导出 " + count + " 个 Skill。") : ("失败：" + message)));
            }, "ox-skills-export").start();
        }
    }

    @NonNull
    private static String clip(@NonNull String s, int max) {
        String one = s.replace('\n', ' ').trim();
        return one.length() <= max ? one : one.substring(0, max) + "…";
    }
}
