package org.telegram.ox.ui.terminal;

import org.telegram.ox.terminalnative.TerminalPty;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.TextView;
import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import org.json.JSONObject;
import org.telegram.ox.ui.skin.SkinDocument;
import org.telegram.ox.ui.skin.SkinEngine;
import org.telegram.ox.ui.component.OxDialog;
import java.io.InputStream;

/** Terminal page observes application-owned sessions; closing the page never closes them. */
public class OxTerminalActivity extends org.telegram.ox.ui.shell.OxMaterialActivity {
    private static final String ASSET = "oxskin/all-skins.json";
    private TerminalRuntime runtime;
    private TerminalEngine engine;
    private OxTerminalView view;
    private TerminalEngine.Session displayed;
    private String tabsSignature = "", bannerMessage;
    private final Handler main = new Handler(Looper.getMainLooper());
    private volatile boolean observing;
    private long cpuWall, cpuTime;
    private String cpuLabel = "—";
    private final Runnable render = this::refresh;
    private final Runnable observer = () -> {
        if (!observing) return;
        main.removeCallbacks(render);
        main.postDelayed(render, 60);
    };
    private final Runnable statusTick = new Runnable() {
        public void run() {
            if (!observing) return;
            updateStatus();
            main.postDelayed(this, 1000);
        }
    };

    @Override protected void onCreate(@Nullable Bundle savedInstanceState) {
        super.onCreate(savedInstanceState);
        loadSkinIfNeeded();
        runtime = TerminalRuntime.get(this);
        engine = runtime.engine;
        view = new OxTerminalView(this);
        view.setOnBack(this::finish);
        view.setOnSelectTab(index -> { saveDraft(); engine.switchTo(index); refresh(); });
        view.setOnNewTab(() -> {
            saveDraft();
            try { engine.newSession(null); }
            catch (IllegalStateException error) { toast(error.getMessage()); }
            refresh();
        });
        view.setOnRenameTab(this::renameTab);
        view.setOnSettings(() -> {
            android.content.Intent intent = new android.content.Intent(this,
                    org.telegram.ox.ui.settings.OxSettingsSubActivity.class);
            intent.putExtra(org.telegram.ox.ui.settings.OxSettingsSubActivity.EXTRA_PAGE,
                    org.telegram.ox.ui.settings.OxSettingsSubActivity.PAGE_TERMINAL);
            startActivity(intent);
        });
        view.setOnAction(action -> {
            TerminalPty active=runtime.terminal(engine.current());
            if(active==null||!active.isAlive()){toast("终端尚未运行，请先打开会话");return;}
            if (action == OxTerminalView.OnAction.PASTE) {
                try {
                    android.content.ClipboardManager clipboard = (android.content.ClipboardManager)
                            getSystemService(CLIPBOARD_SERVICE);
                    android.content.ClipData clip = clipboard == null ? null : clipboard.getPrimaryClip();
                    if (clip == null || clip.getItemCount() == 0) { toast("剪贴板为空或暂不可读取"); return; }
                    CharSequence text = clip.getItemAt(0).coerceToText(this);
                    if (text != null) { view.appendInput(text.toString()); view.showKeyboard(); }
                } catch (SecurityException error) { toast("系统暂不允许读取剪贴板，请重试"); }
            } else if (action == OxTerminalView.OnAction.PASSWORD) {
                TerminalPty pty=runtime.terminal(engine.current());
                try {
                    if(pty==null||!pty.isAlive()){toast("终端尚未运行");return;}
                    if(pty.echoEnabled()){toast("请先进入密码输入提示，再使用密码快捷键");return;}
                    String password=org.telegram.ox.OxMode.getTermSecret();
                    if(password.isEmpty()){toast("请先在终端设置中配置密码");return;}
                    pty.text(password);view.showKeyboard();
                } catch(java.io.IOException error){toast("无法确认当前密码输入状态，请重试");}
            } else view.showKeyboard();
        });
        view.setOnKey(key -> {
            TerminalPty pty=runtime.terminal(engine.current());
            if(pty==null||!pty.isAlive()){toast("终端尚未运行，请先打开会话");return;}
            switch(key){
                case "ESC":view.terminalKey(4,0,false);break;
                case "TAB":view.terminalKey(2,0,false);break;
                case "↑":view.terminalKey(5,0,false);break;
                case "↓":view.terminalKey(6,0,false);break;
                case "←":view.terminalKey(7,0,false);break;
                case "→":view.terminalKey(8,0,false);break;
                case "⌘C":view.terminalKey('c',4,true);break;
                case "⌘D":view.terminalKey('d',4,true);break;
                case "⌘Z":view.terminalKey('z',4,true);break;
            }
        });
        view.setOnSubmit(command -> {
            TerminalPty pty=runtime.terminal(engine.current());
            if(pty!=null&&pty.isAlive()){pty.text(command);pty.key(1,0,false);}
        });
        FrameLayout wrap = new org.telegram.ox.ui.shell.OxMaterialScene(this, "terminal");
        wrap.addView(view, new FrameLayout.LayoutParams(-1, -1));
        wrap.setFitsSystemWindows(false);
        setContentView(wrap);
        org.telegram.ox.ui.shell.OxInsets.edgeToEdge(this);
        org.telegram.ox.ui.shell.OxInsets.applyBoth(wrap);
        org.telegram.ox.ui.motion.OxMotion.fadeSlideInX(wrap,
                org.telegram.ox.ui.motion.OxMotion.PAGE_ENTER_DX);
        applyBarColors();
        if (org.telegram.ox.ui.shell.OxMaterial.enabled())
            org.telegram.ox.ui.shell.OxMaterialScene.styleSystemBars(this, true);
        org.telegram.ox.ui.motion.OxMotion.applyPageTransition(this);
        refresh();
    }
    @Override protected void onStart() {
        super.onStart(); observing = true; runtime.observe(observer); refresh(); main.post(statusTick);
    }
    @Override protected void onResume() {
        super.onResume(); if (view != null) { view.onSkinChanged(); refresh();runtime.refreshNotification(); }
    }
    @Override protected void onStop() {
        saveDraft(); observing = false; runtime.unobserve(observer);
        main.removeCallbacks(render); main.removeCallbacks(statusTick); super.onStop();
    }
    @Override protected void onDestroy() {
        observing = false;
        if (runtime != null) runtime.unobserve(observer);
        main.removeCallbacksAndMessages(null);
        super.onDestroy();
    }
    private void saveDraft() { if (displayed != null) displayed.draft = view.inputDraft(); }
    private void refresh() {
        if (isDestroyed() || view == null) return;
        StringBuilder signature = new StringBuilder();
        java.util.List<String> names = new java.util.ArrayList<>();
        for (int i = 0; i < engine.count(); i++) {
            TerminalEngine.Session session = engine.get(i);
            signature.append(session.id).append(':').append(session.name).append('\n');
            names.add(session.name);
        }
        if (!signature.toString().equals(tabsSignature)) {
            tabsSignature = signature.toString();
            view.rebuildTabs(names, engine.currentIndex());
        } else view.selectTab(engine.currentIndex());
        TerminalEngine.Session selected = engine.current();
        if (displayed != selected) {
            saveDraft(); displayed = selected; view.clearOutput();
            view.setInputDraft(selected.draft);
        }
        if(observing)runtime.openInitial(selected);
        TerminalPty pty=runtime.terminal(selected);
        view.bindTerminal(pty!=null&&pty.isAlive()?pty:null,runtime::resize);
        if(pty==null||!pty.isAlive()){
            String output=engine.dump(selected.index);
            if(selected.interrupted)output+="[上次终端已中断，未自动重跑命令]\n";
            view.setTranscript(output);
        }
        String message=runtime.error();
        if(message==null)message=runtime.sessionError(selected);
        boolean active=pty!=null&&pty.isAlive();
        if(message==null)message=selected.running
                ? (selected.environment==TerminalEngine.Environment.CONTAINER?"Ubuntu 容器":"Android 本机")
                    +(active?" · 交互式终端":" · 正在启动…")
                : selected.interrupted?"上次终端已中断，输出记录已保留。"
                : selected.stoppedByUser?"终端已停止，输出记录已保留。":"终端尚未运行。";
        boolean notifications=androidx.core.app.NotificationManagerCompat.from(this).areNotificationsEnabled();
        if(selected.running&&!notifications)message+=" 后台通知未开启。";
        int activeCount=runtime.activeCount();
        // Banner actions capture this Session. Equal status text on another tab must
        // never retain callbacks which reopen/stop the previously selected session.
        String presentation=selected.id+"|"+message+"|"+active+"|"+selected.running+"|"+notifications+"|"+activeCount;
        if(!presentation.equals(bannerMessage)){
            bannerMessage=presentation;
            LinearLayout banner=new LinearLayout(this);banner.setOrientation(LinearLayout.VERTICAL);
            TextView note=new TextView(this);note.setText(message);note.setTextColor(0xFFD0D2D6);note.setTextSize(12);
            note.setPadding(dp(14),dp(12),dp(14),dp(12));banner.addView(note,new LinearLayout.LayoutParams(-1,-2));
            if(!selected.running){
                TextView open=new TextView(this);open.setText(selected.interrupted||selected.finished?"重新打开终端":"打开终端");
                banner.addView(open,new LinearLayout.LayoutParams(-1,-2));
                org.telegram.ox.ui.shell.OxAction.apply(open,org.telegram.ox.ui.shell.OxAction.Role.PRIMARY);
                open.setOnClickListener(v->{runtime.start(selected,false);refresh();});
            }else if(!notifications){
                TextView allow=new TextView(this);allow.setText("开启后台通知");banner.addView(allow,new LinearLayout.LayoutParams(-1,-2));
                org.telegram.ox.ui.shell.OxAction.apply(allow,org.telegram.ox.ui.shell.OxAction.Role.PRIMARY);
                allow.setOnClickListener(v->{
                    android.content.Intent settings=new android.content.Intent(android.provider.Settings.ACTION_APP_NOTIFICATION_SETTINGS);
                    settings.putExtra(android.provider.Settings.EXTRA_APP_PACKAGE,getPackageName());startActivity(settings);
                });
            }
            if(activeCount>0){
                TextView stop=new TextView(this);stop.setText("停止全部终端");
                stop.setContentDescription("停止全部终端");
                LinearLayout.LayoutParams stopLp=new LinearLayout.LayoutParams(-1,-2);
                stopLp.topMargin=dp(8);banner.addView(stop,stopLp);
                org.telegram.ox.ui.shell.OxAction.apply(stop,org.telegram.ox.ui.shell.OxAction.Role.DANGER);
                stop.setMinimumHeight(dp(48));
                stop.setOnClickListener(v->OxDialog.withDark(()->OxDialog.confirm(this,"停止全部终端？",
                        runtime.activeCount()+" 个正在运行的终端及其任务将停止，输出记录保留。",
                        "停止全部",()->{runtime.stopAll();refresh();},true)));
            }
            view.showBannerContent(banner);
        }
        updateStatus();
    }
    private int dp(float value) { return Math.round(value * getResources().getDisplayMetrics().density); }
    private void toast(String text) { android.widget.Toast.makeText(this, text, android.widget.Toast.LENGTH_SHORT).show(); }
    private void updateStatus() {
        TerminalEngine.Session session=engine.current();TerminalPty pty=runtime.terminal(session);
        // I-02：读不到时不能只显示一个破折号——用户不知道是「没启动」还是
        // 「读不到」。分三种情况说清楚：
        //   pty == null        → 还没启动
        //   !pty.isAlive()     → 进程已退出
        //   其它               → 正常，显示真实 PID
        String pid;
        if (pty == null) {
            pid = "未启动";
        } else if (!pty.isAlive()) {
            pid = "已退出";
        } else {
            pid = Integer.toString(pty.pid);
        }
        int foreground=pty!=null&&pty.isAlive()?pty.foregroundPid():-1;
        double cpu=runtime.cpu(session);
        // CPU 读不到分两种：进程没跑（不适用）和 /proc 读失败（不可用）。
        String usage;
        if (pty == null || !pty.isAlive()) {
            usage = "不适用";
        } else if (Double.isNaN(cpu)) {
            usage = "不可用";
        } else {
            usage = String.format(java.util.Locale.US,"%.0f%%",cpu);
        }
        view.setStatus((session.environment==TerminalEngine.Environment.CONTAINER?"容器 PID ":"Shell PID ")+pid+" · CPU "+usage
                +(foreground>0?" · 前台组 "+foreground:"")+" · "+engine.count()+" 会话"
                +(runtime.isSaving()?" · 保存中":""));
    }
    private void renameTab(int index, @NonNull String current) {
        final TerminalEngine.Session session = engine.get(index);
        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        android.widget.EditText input = new android.widget.EditText(this);
        input.setSingleLine(true); input.setText(current); input.setSelection(current.length());
        input.setTextColor(0xFFF5F5F7); input.setTextSize(16);
        input.setPadding(dp(16), dp(14), dp(16), dp(14));
        content.addView(input, new LinearLayout.LayoutParams(-1, -2));
        TextView remove = new TextView(this); remove.setText("删除此会话"); remove.setTextSize(15);
        LinearLayout.LayoutParams action = new LinearLayout.LayoutParams(-1, -2); action.topMargin = dp(16);
        content.addView(remove, action);
        org.telegram.ox.ui.shell.OxAction.apply(remove, org.telegram.ox.ui.shell.OxAction.Role.DANGER);
        remove.setTextColor(0xFFFF8A85);
        remove.setEnabled(engine.count() > 1);
        if (session.running && !session.interruptible) {
            remove.setEnabled(false);
            TextView hint = new TextView(this);
            hint.setText("容器命令执行中，当前接口不能可靠中止，请执行结束后再删除。");
            hint.setTextColor(0xFFD0D2D6); hint.setTextSize(13);
            hint.setPadding(0, dp(12), 0, dp(4));
            content.addView(hint, new LinearLayout.LayoutParams(-1, -2));
        }
        TextView restart=new TextView(this);restart.setText("按当前设置重新打开");
        LinearLayout.LayoutParams restartLp=new LinearLayout.LayoutParams(-1,-2);restartLp.topMargin=dp(12);content.addView(restart,restartLp);
        org.telegram.ox.ui.shell.OxAction.apply(restart,org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);
        final android.app.Dialog[] dialog = new android.app.Dialog[1];
        // Agent 占用（I02.2）。
        //
        // assignToAgent 一直有 API 但零调用方——用户没法把终端标签
        // 关联到某个 Agent。加在这里：编辑会话对话框里一行当前归属 +
        // 点击选 Agent 或解除。
        TextView owner = new TextView(this);
        owner.setText(session.assignedAgent == null || session.assignedAgent.isEmpty()
                ? "关联 Agent：本地" : "关联 Agent：" + session.ownerLabel());
        owner.setTextSize(15); owner.setTextColor(0xFFD0D2D6);
        owner.setPadding(0, dp(14), 0, dp(4));
        content.addView(owner, new LinearLayout.LayoutParams(-1, -2));
        owner.setOnClickListener(v -> {
            dialog[0].dismiss();
            java.util.List<org.telegram.ox.OxAgent> agents = org.telegram.ox.OxAgentStore.listAgents();
            java.util.List<String> labels = new java.util.ArrayList<>();
            labels.add("本地（不关联）");
            for (org.telegram.ox.OxAgent a : agents) labels.add(a.name);
            OxDialog.withDark(() -> OxDialog.list(this, labels.toArray(new String[0]), which -> {
                if (!engine.contains(session)) return;
                engine.assignToAgent(session.index, which == 0 ? null
                        : agents.get(which - 1).id);
                refresh();
            }));
        });

        restart.setOnClickListener(v->{dialog[0].dismiss();OxDialog.withDark(()->OxDialog.confirm(this,"重新打开终端？",
                "当前终端及其任务将停止，新终端使用当前 Shell 和容器设置。输出记录保留。","重新打开",()->{
                    if(runtime.restartSession(session,true)){refresh();}
                    else toast("当前终端未能停止，任务与记录已保留");
                }));});
        remove.setOnClickListener(v -> {
            dialog[0].dismiss();
            String impact = session.running ? "终端及其任务将被关闭。" : "该会话的输出记录将被移除。";
            if (session.assignedAgent != null) impact += "关联 Agent：" + session.ownerLabel() + "。";
            final String description = impact + "此操作无法撤销。";
            OxDialog.withDark(() -> OxDialog.confirm(this, "删除“" + session.name + "”？",
                    description, "删除会话", () -> {
                        if (engine.contains(session) && !runtime.closeSession(session))
                            toast("会话未能关闭，当前任务和记录已保留");
                        refresh();
                    }, true));
        });
        OxDialog.withDark(() -> dialog[0] = OxDialog.formDialog(this, "编辑会话", content, "保存", () -> {
            String name = input.getText().toString().trim();
            if (engine.contains(session)) engine.rename(session.index,
                    name.isEmpty() ? "TTY " + (session.index + 1) : name.substring(0, Math.min(80, name.length())));
            refresh();
        }));
    }
    private void installContainer() {
        final TerminalEngine.Session session = engine.current();
        engine.append(session, "[安装] 开始安装 Ubuntu 容器…");
        new Thread(() -> {
            String result = org.telegram.ox.OxContainerManager.ensureInstalled();
            engine.append(session, "ready".equals(result) ? "[安装] 完成；可在设置中启用容器模式。" : "[安装失败] " + result);
        }, "ox-container-install").start();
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
        org.telegram.ox.OxLog.w("OxTerminalActivity", "操作失败", t);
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
        org.telegram.ox.OxLog.e("OxTerminalActivity", "解析 JSON 失败", t);
        }
    }

    /**
     * 状态栏和导航栏配色。
     *
     * <p>终端页固定深色，不跟皮肤走 —— 跟终端输出区同一套底色。
     * 三样都要设：状态栏色、导航栏色、DecorView 底色。
     * 只设前两个的话，edge-to-edge 下 DecorView 的默认黑底会从
     * 状态栏那条缝透出来。
     */
    private void applyBarColors() {
        int bg = 0xFF0D100E;
        getWindow().setStatusBarColor(bg);
        getWindow().setNavigationBarColor(bg);
        getWindow().getDecorView().setBackgroundColor(bg);
        if (android.os.Build.VERSION.SDK_INT < 30) return;
        try {
            android.view.WindowInsetsController c = getWindow().getInsetsController();
            if (c == null) return;
            // 深色底配浅色图标：把 LIGHT 标志清掉
            c.setSystemBarsAppearance(0,
                    android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                            | android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS);
        } catch (Throwable t) {
        org.telegram.ox.OxLog.ignorable("OxTerminalActivity", "低版本系统不支持该 API", t);
        }
    }

}
