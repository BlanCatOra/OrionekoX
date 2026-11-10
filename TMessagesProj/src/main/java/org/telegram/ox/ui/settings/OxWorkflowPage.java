package org.telegram.ox.ui.settings;

import android.widget.TextView;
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
import org.telegram.ox.OxWorkflow;
import org.telegram.ox.OxWorkflowScheduler;
import org.telegram.ox.OxWorkflowStore;
import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.shell.OxInsets;
import org.telegram.ox.ui.shell.OxMaterialScene;

import java.util.ArrayList;
import java.util.List;

/**
 * 定时工作流页（OxUI 原生，L3 后替代 org.telegram.ui.OxWorkflowActivity）。
 *
 * <p>数据层：{@link OxWorkflowStore}（89 行，增删改查）+
 * {@link OxWorkflowScheduler}（135 行，AlarmManager 排程与重启恢复）。
 * 这一页只做三件事：列出来、开关、新建/删除。
 *
 * <pre>
 * adb shell am start -n &lt;pkg&gt;/org.telegram.ox.ui.settings.OxWorkflowPage
 * </pre>
 */
public class OxWorkflowPage extends org.telegram.ox.ui.shell.OxMaterialActivity {

    @Nullable private LinearLayout column;

    @Override
    protected void onCreate(@Nullable Bundle b) {
        super.onCreate(b);

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.addView(OxPages.header(this, "定时工作流", this::finish),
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

        List<OxWorkflow> list;
        try {
            list = OxWorkflowStore.list();
        } catch (Throwable t) {
            list = new ArrayList<>();
        }

        col.addView(OxRows.note(this,
                "到点自动让某个 Agent 跑一段提示词。时间到之前进程被杀也没关系，"
                        + "排程存在系统闹钟里，开机后会自动恢复。"), OxRows.lp(this));
        col.addView(OxRows.gap(this, 6));

        if (list.isEmpty()) {
            // H-01：空态不再带按钮。
            //
            // 原来这里传了 (this::newWorkflow, "新建工作流")，底部第 115 行
            // 还有一个常驻的「新建工作流」——空列表时两个按钮同时出现，
            // 用户看到的就是「有两个新建工作流按钮」。
            // 空态只留说明文字，新建入口统一走底部那一个。
            col.addView(OxRows.empty(this, "还没有工作流",
                    "点下面的「新建工作流」，选一个 Agent，写一句提示词，设个时间。",
                    null, null), OxRows.lp(this));
        } else {
            col.addView(OxRows.groupTitle(this, "工作流 " + list.size()), OxRows.lp(this));
            LinearLayout box = OxRows.card(this);
            for (int i = 0; i < list.size(); i++) {
                if (i > 0) box.addView(OxRows.divider(this));
                box.addView(buildRow(list.get(i)));
            }
            col.addView(box, OxRows.lp(this));
        }

        col.addView(OxRows.gap(this, OxRows.GROUP_GAP));
        col.addView(OxPages.button(this, "新建工作流", this::newWorkflow), OxRows.lp(this));
    }

    @NonNull
    private View buildRow(@NonNull OxWorkflow w) {
        LinearLayout block = new LinearLayout(this);
        block.setOrientation(LinearLayout.VERTICAL);

        String sub = scheduleText(w);
        if (w.lastResult != null && !w.lastResult.isEmpty()) {
            sub += "\n上次：" + clip(w.lastResult, 40);
        }

        block.addView(OxRows.switchRow(this,
                w.name == null || w.name.isEmpty() ? "(未命名)" : w.name,
                sub, w.enabled, checked -> {
                    w.enabled = checked;
                    try {
                        OxWorkflowStore.save(w);
                        if (checked) {
                            OxWorkflowScheduler.schedule(w);
                        } else {
                            OxWorkflowScheduler.cancel(w.id);
                        }
                    } catch (Throwable t) {
                        OxDialog.toast(this, "保存失败：" + t.getMessage());
                    }
                }));

        block.addView(OxRows.divider(this));
        block.addView(OxRows.actionRow(this, "提示词",
                clip(w.prompt == null ? "" : w.prompt, 30),
                () -> OxDialog.alert(this, "提示词",
                        w.prompt == null || w.prompt.isEmpty() ? "（空）" : w.prompt)));
        block.addView(OxRows.divider(this));
        block.addView(OxRows.actionRow(this, "Agent",
                agentName(w.agentId), () -> OxDialog.alert(this, "执行 Agent",
                        "这个工作流会让「" + agentName(w.agentId) + "」执行上面那段提示词。")));
        block.addView(OxRows.divider(this));
        // H-01：每项右侧放「立即运行一次」的播放三角，不是文字按钮。
        // 运行中禁用并换成转圈，防止重复点击。
        block.addView(buildRunNowRow(w));

        block.addView(OxRows.divider(this));
        block.addView(OxRows.actionRow(this, "删除", "", () ->
                OxDialog.confirm(this, "删除工作流",
                        "「" + w.name + "」及其运行记录会一起删除。", "删除", () -> {
                            try {
                                if(!OxWorkflowStore.deleteChecked(w.id)){OxDialog.alert(this,"删除未完成","工作流记录未能保存，请重试。");return;}
                                OxWorkflowScheduler.cancel(w.id);
                            } catch (Throwable t) {
                                OxDialog.toast(this, "删除失败：" + t.getMessage());
                            }
                            rebuild();
                        }, true)));
        return block;
    }

    @NonNull
    private static String scheduleText(@NonNull OxWorkflow w) {
        if (w.isDaily()) {
            int m = Math.max(0, w.dailyMinute);
            return String.format(java.util.Locale.CHINA,
                    "每天 %02d:%02d", m / 60, m % 60);
        }
        if (w.isScheduled()) {
            int mins = Math.max(1, w.intervalMinutes);
            if (mins % 60 == 0) return "每 " + (mins / 60) + " 小时";
            return "每 " + mins + " 分钟";
        }
        return "未排程";
    }

    private String agentName(@Nullable String id) {
        if (id == null || id.isEmpty()) return "未指定";
        try {
            List<OxAgent> all = OxAgentStore.listAgents();
            for (OxAgent a : all) {
                if (id.equals(a.id)) {
                    return a.name == null || a.name.isEmpty() ? id : a.name;
                }
            }
        } catch (Throwable ignore) {
        }
        return id;
    }

    // ══════════════════════════════════════════════════════

    private void newWorkflow() {
        List<OxAgent> agents;
        try {
            agents = OxAgentStore.listAgents();
        } catch (Throwable t) {
            agents = new ArrayList<>();
        }
        if (agents.isEmpty()) {
            OxDialog.alert(this, "没有 Agent",
                    "先在 Agents 页创建一个 Agent，工作流才有执行者。");
            return;
        }

        final List<OxAgent> list = agents;
        String[] names = new String[list.size()];
        for (int i = 0; i < list.size(); i++) {
            OxAgent a = list.get(i);
            names[i] = a.name == null || a.name.isEmpty() ? a.id : a.name;
        }

        OxDialog.list(this, names, index -> {
            if (index < 0 || index >= list.size()) return;
            chooseSchedule(list.get(index));
        });
    }

    /**
     * 第二步：一个表单里同时收「名字 + 提示词」，再选频率。
     *
     * <p>为什么不用三次 {@code OxDialog.prompt}：第二个 prompt 是从第一个的
     * 保存回调里开的，而那个回调发生在弹窗退场动画期间 —— 第二个窗会被丢掉，
     * 表现为点了保存什么也没发生（实测复现）。
     */
    private void chooseSchedule(@NonNull OxAgent agent) {
        OxDialog.list(this,
                new String[]{"每 30 分钟", "每 1 小时", "每 6 小时", "每天 09:00"},
                which -> nameAndPrompt(agent, which));
    }

    private void nameAndPrompt(@NonNull OxAgent agent, int scheduleIndex) {
        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);

        final android.widget.EditText nameField =
                OxPages.field(this, "工作流名称", "", false);
        content.addView(nameField, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        final android.widget.EditText promptField =
                OxPages.field(this, "到点发给 Agent 的提示词", "", true);
        LinearLayout.LayoutParams pfLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        pfLp.topMargin = OxRows.dp(this, 10);
        content.addView(promptField, pfLp);

        OxDialog.form(this, "新建工作流", content, "创建", () -> {
            String name = nameField.getText() == null ? "" : nameField.getText().toString().trim();
            String prompt = promptField.getText() == null
                    ? "" : promptField.getText().toString().trim();
            if (name.isEmpty()) {
                OxDialog.toast(this, "名字不能为空");
                return;
            }
            if (prompt.isEmpty()) {
                OxDialog.toast(this, "提示词不能为空");
                return;
            }
            create(name, agent, prompt, scheduleIndex);
        });
    }

    private void create(@NonNull String name, @NonNull OxAgent agent,
                        @NonNull String prompt, int which) {
        OxWorkflow w = new OxWorkflow(
                "wf" + java.util.UUID.randomUUID().toString().substring(0, 8),
                name, agent.id, prompt);
        switch (which) {
            case 0: w.intervalMinutes = 30; break;
            case 1: w.intervalMinutes = 60; break;
            case 2: w.intervalMinutes = 360; break;
            default: w.dailyMinute = 9 * 60; break;
        }
        w.enabled = true;
        try {
            OxWorkflowStore.save(w);
            OxWorkflowScheduler.schedule(w);
            OxDialog.toast(this, "已创建：" + scheduleText(w));
        } catch (Throwable t) {
            OxDialog.toast(this, "创建失败：" + t.getMessage());
        }
        rebuild();
    }

    @NonNull
    private static String clip(@NonNull String s, int max) {
        String one = s.replace('\n', ' ').trim();
        return one.length() <= max ? one : one.substring(0, max) + "…";
    }

    /**
     * H-01：「立即运行一次」行。
     *
     * <p>右侧是播放三角（自绘 Path，不用图标资源——OxIcons 里没有 play）。
     * 点击后三角换成转圈、整行禁用，跑完刷新列表显示结果摘要。
     *
     * <p>走的是和闹钟到点完全相同的路径：起 {@code OxWorkflowService} 并带
     * {@code ACTION_RUN}。不另写一套执行逻辑，避免「手动跑」和「定时跑」
     * 行为不一致。
     */
    @NonNull
    private View buildRunNowRow(@NonNull OxWorkflow w) {
        LinearLayout line = new LinearLayout(this);
        line.setOrientation(LinearLayout.HORIZONTAL);
        line.setGravity(android.view.Gravity.CENTER_VERTICAL);
        line.setPadding(OxRows.dp(this, 16), OxRows.dp(this, 12),
                OxRows.dp(this, 12), OxRows.dp(this, 12));
        line.setMinimumHeight(OxRows.dp(this, 52));

        TextView label = new TextView(this);
        label.setText("立即运行一次");
        label.setTextSize(15);
        label.setTextColor(org.telegram.ox.ui.shell.OxMaterial.foreground(
                org.telegram.ox.ui.skin.SkinEngine.isDark()));
        line.addView(label, new LinearLayout.LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        // 播放三角：自绘，44dp 触摸区。
        final PlayTriangleView icon = new PlayTriangleView(this);
        icon.setContentDescription("立即运行一次");
        line.addView(icon, new LinearLayout.LayoutParams(
                OxRows.dp(this, 44), OxRows.dp(this, 44)));

        final boolean[] running = {false};
        line.setOnClickListener(v -> {
            if (running[0]) return;
            running[0] = true;
            icon.setRunning(true);
            try {
                android.content.Context app = getApplicationContext();
                android.content.Intent svc = new android.content.Intent(
                        app, org.telegram.ox.OxWorkflowService.class)
                        .setAction(org.telegram.ox.OxWorkflowScheduler.ACTION_RUN)
                        .putExtra(org.telegram.ox.OxWorkflowScheduler.EXTRA_ID, w.id);
                if (android.os.Build.VERSION.SDK_INT >= 26) {
                    app.startForegroundService(svc);
                } else {
                    app.startService(svc);
                }
                OxDialog.toast(this, "已开始运行");
            } catch (Throwable t) {
                running[0] = false;
                icon.setRunning(false);
                OxDialog.toast(this, "启动失败：" + t.getMessage());
                return;
            }
            // 3 秒后恢复：service 是异步的，这里只负责把按钮解锁，
            // 真实结果由 rebuild() 从 lastResult 读出来显示。
            line.postDelayed(() -> {
                running[0] = false;
                icon.setRunning(false);
                rebuild();
            }, 3000);
        });
        return line;
    }

    /** H-01：播放三角 / 运行中转圈。 */
    private static final class PlayTriangleView extends View {
        private final android.graphics.Paint paint = new android.graphics.Paint(
                android.graphics.Paint.ANTI_ALIAS_FLAG);
        private final android.graphics.Path tri = new android.graphics.Path();
        private boolean running;
        private float spin;

        PlayTriangleView(@NonNull android.content.Context c) {
            super(c);
            paint.setStyle(android.graphics.Paint.Style.FILL);
            paint.setColor(org.telegram.ox.ui.shell.OxMaterial.muted(
                    org.telegram.ox.ui.skin.SkinEngine.isDark()));
        }

        void setRunning(boolean value) {
            running = value;
            spin = 0f;
            invalidate();
            if (value) postOnAnimation(ticker);
        }

        private final Runnable ticker = new Runnable() {
            @Override public void run() {
                if (!running) return;
                spin = (spin + 12f) % 360f;
                invalidate();
                postOnAnimation(this);
            }
        };

        @Override protected void onDraw(@NonNull android.graphics.Canvas canvas) {
            super.onDraw(canvas);
            float w = getWidth(), h = getHeight();
            float cx = w / 2f, cy = h / 2f;
            float r = Math.min(w, h) * 0.22f;
            if (running) {
                // 转圈：三段弧。
                paint.setStyle(android.graphics.Paint.Style.STROKE);
                paint.setStrokeWidth(r * 0.5f);
                android.graphics.RectF box = new android.graphics.RectF(
                        cx - r, cy - r, cx + r, cy + r);
                for (int i = 0; i < 3; i++) {
                    canvas.drawArc(box, spin + i * 120f, 70f, false, paint);
                }
                paint.setStyle(android.graphics.Paint.Style.FILL);
            } else {
                // 播放三角：向右的等边三角形。
                tri.reset();
                tri.moveTo(cx - r * 0.7f, cy - r);
                tri.lineTo(cx + r * 0.9f, cy);
                tri.lineTo(cx - r * 0.7f, cy + r);
                tri.close();
                canvas.drawPath(tri, paint);
            }
        }
    }

}
