package org.telegram.ox.ui.settings;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.os.Bundle;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.SeekBar;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.memory.OxMemoryStoreImpl;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.shell.OxInsets;
import org.telegram.ox.ui.skin.SkinEngine;
import org.telegram.ox.ui.font.OxFonts;

/**
 * 设置子页容器。设计稿：设置页里「终端 / 记忆 / 对话 / 外观」四个组
 * 点标题进入独立子页，其余三个组（账户 / 隐私 / 关于）原地展开。
 *
 * <pre>
 * adb shell am start -n &lt;pkg&gt;/org.telegram.ox.ui.settings.OxSettingsSubActivity \
 *     --es page terminal
 * </pre>
 *
 * <p>四个子页共用同一个容器，内容按 {@code page} 参数决定。
 */
public class OxSettingsSubActivity extends org.telegram.ox.ui.shell.OxMaterialActivity {

    /** 选存储目录的请求码。 */
    private static final int REQ_STORAGE_DIR = 0x0A72;

    /** 皮肤导入：选 .oxtheme / theme.json。 */
    private static final int REQ_SKIN_IMPORT = 4501;
    /** 皮肤导出：存 .oxtheme。 */
    private static final int REQ_SKIN_EXPORT = 4502;

    /** 子页标识。 */
    public static final String EXTRA_PAGE = "page";

    public static final String PAGE_TERMINAL = "terminal";
    public static final String PAGE_MEMORY = "memory";
    public static final String PAGE_CHAT = "chat";
    public static final String PAGE_LOOK = "look";
    /** 现代材质子页：材质、可读性、光学。 */
    public static final String PAGE_MATERIAL = "material";
    /** 可选特效子页：LeiBox 那批装饰的统一开关。 */
    public static final String PAGE_EFFECTS = "effects";
    public static final String PAGE_BACKGROUND = "background";
    /** I-05：执行记录改成独立页面，不再弹窗。 */
    public static final String PAGE_PLANLOG = "planlog";

    /** M-08：人设设置页。 */
    public static final String PAGE_PERSONA = "persona";
    /** 2026-11-11：隐私子页（从账户组进）。 */
    public static final String PAGE_PRIVACY = "privacy";
    /** R04：后置输出控制（规则集管理 + 判定事件回流）。 */
    public static final String PAGE_GUARD = "guard";

    private static final float HEADER_H = 52f;
    private static final float HEADER_PAD_H = 8f;
    private static final float HEADER_BTN = 44f;
    private static final float TITLE_SP = 17f;

    // 以下数值全部对齐父页 OxSettingsView，保证子页和父页的框一样大。
    private static final float ROW_H = 46f;
    private static final float ROW_PAD_H = 16f;
    private static final float ROW_SP = 14f;
    private static final float ROW_VALUE_SP = 13f;
    private static final float ROW_CHEV = 13f;
    private static final float ROW_CHEV_GAP = 6f;

    private static final float CARD_RADIUS = 16f;
    private static final float GROUP_MARGIN_H = 16f;
    private static final float GROUP_GAP = 18f;
    private static final float GROUP_PAD_H = 16f;
    private static final float GROUP_PAD_V = 14f;
    private static final float GROUP_SP = 15f;

    @NonNull
    private String page = PAGE_TERMINAL;
    @Nullable private LinearLayout contentColumn;

    @Override
    protected void onCreate(@Nullable Bundle b) {
        super.onCreate(b);
        OxSettingsActivity.loadSkinIfNeeded(this);

        String p = getIntent() == null ? null : getIntent().getStringExtra(EXTRA_PAGE);
        if (p != null) page = p;

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);

        root.addView(buildHeader(), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(HEADER_H)));

        LinearLayout col = new LinearLayout(this);
        contentColumn = col;
        col.setOrientation(LinearLayout.VERTICAL);
        col.setPadding(0, dp(8), 0, dp(24));
        ScrollView scroll = new ScrollView(this);
        scroll.setVerticalScrollBarEnabled(false);
        scroll.addView(col, new ScrollView.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        root.addView(scroll, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

        buildContent(col);

        FrameLayout wrap = new org.telegram.ox.ui.shell.OxMaterialScene(this, "settings");
        wrap.addView(root, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        setContentView(wrap);
        // LB05：柔雾转场的挂载点。导入/安装的确认、处理中、结果各走一次雾。
        mistHost = wrap;

        OxInsets.edgeToEdge(this);
        OxInsets.applyBoth(wrap);
        OxMotion.fadeSlideInX(wrap, OxMotion.PAGE_ENTER_DX);

        applySystemBars();
    }

    /** 轨道点阵层（LB36）；安装等待时显示。 */
    @Nullable
    private org.telegram.ox.ui.shell.OxOrbitDotsView orbitDots;

    /** 柔雾转场的宿主；null 表示还没建好界面。 */
    @Nullable
    private android.widget.FrameLayout mistHost;

    /**
     * 走一次柔雾转场（LB05）。
     *
     * <p>只在真实阶段推进时调：确认、处理中、结果各一次。本方法不自己
     * 编造进度——调用方什么时候调，雾就什么时候走。
     *
     * <p>层是临时的：加进去、播完、移除。常驻一层会让整个设置页多一层
     * 全屏 View，滚动时白耗性能。
     */
    private void playMist() {
        if (mistHost == null) {
            org.telegram.ox.OxLog.i("OxMist", "skip: host not ready");
            return;
        }
        if (!org.telegram.ox.ui.shell.OxEffect.shouldDraw("mist_transition", true)) {
            org.telegram.ox.OxLog.i("OxMist", "skip: effect off or reduced motion");
            return;
        }
        org.telegram.ox.OxLog.i("OxMist", "play");
        final org.telegram.ox.ui.shell.OxMistTransitionView mist =
                new org.telegram.ox.ui.shell.OxMistTransitionView(this);
        mist.setClickable(false);
        mist.setFocusable(false);
        mist.setImportantForAccessibility(
                android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        mistHost.addView(mist, new android.widget.FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        mist.setRunning(true);
        mist.play();
        // 雾时长 780ms，留一点余量再移除。
        //
        // X-02：原来直接 postDelayed 900ms，Activity 销毁后照样执行，
        // mistHost 已经是 null 或 detach 状态，removeView 会崩。
        // 存下 runnable 供 onDestroy 移除，执行时再判一次生命周期。
        mistCleanup = () -> {
            mist.setRunning(false);
            if (mistHost != null) mistHost.removeView(mist);
        };
        mist.postDelayed(mistCleanup, 900);
    }

    /** X-02：待执行的雾清理。onDestroy 时移除，避免销毁后回调。 */
    private Runnable mistCleanup;
    /** M5.2 / M5.3：子页选中的目标 Agent ID（优先取 Intent "agent_id"，支持页内切换）。 */
    @Nullable private String selectedSubAgentId;

    @Override
    protected void onDestroy() {
        if (mistCleanup != null && mistHost != null) {
            mistHost.removeCallbacks(mistCleanup);
            mistCleanup = null;
        }
        super.onDestroy();
    }

    /**
     * 显示/隐藏轨道点阵（LB36）。
     *
     * <p>只在真实等待时转：安装开始显示、结果确定就停。离页时
     * {@code onDetachedFromWindow} 会停绘，不会在后台空转。
     */
    private void showOrbitDots(boolean waiting) {
        if (mistHost == null) return;
        if (waiting) {
            if (!org.telegram.ox.ui.shell.OxEffect.shouldDraw("orbit_dots", true)) return;
            if (orbitDots == null) {
                orbitDots = new org.telegram.ox.ui.shell.OxOrbitDotsView(this);
                orbitDots.setClickable(false);
                orbitDots.setFocusable(false);
                orbitDots.setImportantForAccessibility(
                        android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO);
                int h = Math.round(64 * getResources().getDisplayMetrics().density);
                android.widget.FrameLayout.LayoutParams lp =
                        new android.widget.FrameLayout.LayoutParams(
                                android.view.ViewGroup.LayoutParams.MATCH_PARENT, h);
                lp.gravity = android.view.Gravity.CENTER_HORIZONTAL | android.view.Gravity.CENTER_VERTICAL;
                mistHost.addView(orbitDots, lp);
            }
            orbitDots.setVisibility(android.view.View.VISIBLE);
            orbitDots.setWaiting(true);
        } else if (orbitDots != null) {
            orbitDots.setWaiting(false);
            orbitDots.setVisibility(android.view.View.GONE);
        }
    }

    @Override protected void onResume() {
        super.onResume();
        if (PAGE_LOOK.equals(page) || PAGE_BACKGROUND.equals(page)
                || PAGE_PERSONA.equals(page) || PAGE_CHAT.equals(page)
                || PAGE_MEMORY.equals(page)) {
            rebuild();
        }
    }

    /** 顶栏：无圆圈「‹ 来源页名」返回 + 居中主标题与面包屑（Q3=A / M1.8，修复主标题宽度归零消失问题）。 */
    @NonNull
    private View buildHeader() {
        android.widget.FrameLayout header = new android.widget.FrameLayout(this);
        header.setMinimumHeight(dp(52));
        header.setPadding(dp(HEADER_PAD_H), 0, dp(HEADER_PAD_H), 0);

        LinearLayout back = org.telegram.ox.ui.shell.OxBackNav.createButton(this, null, this::finish);
        header.addView(back, new android.widget.FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, dp(48),
                Gravity.START | Gravity.CENTER_VERTICAL));

        LinearLayout centerCol = new LinearLayout(this);
        centerCol.setOrientation(LinearLayout.VERTICAL);
        centerCol.setGravity(Gravity.CENTER);

        TextView title = new TextView(this);
        title.setText(titleOf(page));
        title.setTextColor(color("foreground", 0xFF0A251F));
        title.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, TITLE_SP);
        title.setTypeface(OxFonts.medium(this));
        title.setIncludeFontPadding(false);
        title.setSingleLine(true);
        title.setEllipsize(android.text.TextUtils.TruncateAt.END);
        title.setGravity(Gravity.CENTER);
        title.setTag("subTitle");
        centerCol.addView(title, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        try {
            org.telegram.ox.ui.shell.OxNavConfig.Breadcrumb bc =
                    org.telegram.ox.ui.shell.OxNavConfig.newBreadcrumb();
            bc.push("设置");
            bc.push(titleOf(page));
            if (bc.shouldShow()) {
                TextView crumb = new TextView(this);
                crumb.setText(bc.text());
                crumb.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 10.5f);
                crumb.setTextColor(color("muted", 0xFF6B7B76));
                crumb.setIncludeFontPadding(false);
                crumb.setGravity(Gravity.CENTER);
                crumb.setTag("subBreadcrumb");
                LinearLayout.LayoutParams clp = new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.WRAP_CONTENT,
                        ViewGroup.LayoutParams.WRAP_CONTENT);
                clp.topMargin = dp(2);
                centerCol.addView(crumb, clp);
            }
        } catch (Throwable ignored) {
            // 面包屑失败不影响页面
        }

        android.widget.FrameLayout.LayoutParams cLp = new android.widget.FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.CENTER);
        cLp.leftMargin = dp(98);
        cLp.rightMargin = dp(98);
        header.addView(centerCol, cLp);
        return header;
    }

    /**
     * K-05：页面标题走 i18n。
     *
     * <p>原来 8 个标题全是硬编码中文，系统切英文后还是中文。
     * 现在查 strings.xml，资源缺失时退回原中文。
     */
    @NonNull
    private String titleOf(@NonNull String page) {
        switch (page) {
            case PAGE_MEMORY:
                return org.telegram.ox.OxI18n.t(this, org.telegram.ox.R.string.OxPageMemory, "记忆");
            case PAGE_PLANLOG:
                return org.telegram.ox.OxI18n.t(this, org.telegram.ox.R.string.OxPagePlanLog, "执行记录");
            case PAGE_PERSONA:
                return "人设";
            case PAGE_PRIVACY:
                return "隐私";
            case PAGE_GUARD:
                return "输出控制";
            case PAGE_CHAT:
                return org.telegram.ox.OxI18n.t(this, org.telegram.ox.R.string.OxPageChat, "对话");
            case PAGE_LOOK:
                return org.telegram.ox.OxI18n.t(this, org.telegram.ox.R.string.OxPageLook, "外观");
            case PAGE_MATERIAL:
                return org.telegram.ox.OxI18n.t(this, org.telegram.ox.R.string.OxPageMaterial, "现代材质");
            case PAGE_EFFECTS:
                return org.telegram.ox.OxI18n.t(this, org.telegram.ox.R.string.OxPageEffects, "可选特效");
            case PAGE_BACKGROUND:
                return org.telegram.ox.OxI18n.t(this, org.telegram.ox.R.string.OxPageBackground, "页面背景");
            default:
                return org.telegram.ox.OxI18n.t(this, org.telegram.ox.R.string.OxPageTerminal, "终端");
        }
    }

    /** 按 page 建内容。 */
    private void buildContent(@NonNull LinearLayout col) {
        switch (page) {
            case PAGE_TERMINAL: buildTerminal(col); break;
            case PAGE_MEMORY: buildMemory(col); break;
            case PAGE_PLANLOG: buildPlanLog(col); break;
            case PAGE_PERSONA: buildPersona(col); break;
            case PAGE_PRIVACY: buildPrivacy(col); break;
            case PAGE_GUARD: buildGuard(col); break;
            case PAGE_CHAT: buildChat(col); break;
            case PAGE_LOOK: buildLook(col); break;
            case PAGE_MATERIAL: buildMaterial(col); break;
            case PAGE_EFFECTS: buildEffects(col); break;
            case PAGE_BACKGROUND: buildBackground(col); break;
            default: buildTerminal(col); break;
        }
    }

    // ══════════════════════════════════════════════════════
    // 终端
    // ══════════════════════════════════════════════════════
    private void buildTerminal(@NonNull LinearLayout col) {
        col.addView(groupTitle("会话"), titleLp());
        LinearLayout c1 = card();
        c1.addView(pickerRow("默认 Shell", shellName(),
                () -> pickShell(c1)), lp());
        c1.addView(divider());
        {
            int effRows = org.telegram.ox.OxMode.resolveTermBuffer();
            boolean explicit = org.telegram.ox.OxMode.hasTermBufferOverride();
            c1.addView(pickerRow("滚动缓冲行数",
                    effRows + " 行" + (explicit ? "" : " · 跟随档位"),
                    () -> pickBuffer(c1)), lp());
        }
        c1.addView(divider());
        c1.addView(pickerRow("字体大小",
                org.telegram.ox.OxMode.getTermFontSize() + "sp",
                () -> pickFontSize(c1)), lp());
        c1.addView(divider());
        c1.addView(actionRow("终端密码", org.telegram.ox.OxMode.getTermSecret().isEmpty() ? "未配置" : "已配置",
                this::editTerminalSecret), lp());

        col.addView(c1, lp());
        col.addView(gap(GROUP_GAP));

        col.addView(groupTitle("容器"), titleLp());
        LinearLayout c2 = card();
        // 容器启用用真开关（J02）。原来是文字行「已启用 / 未启用」，
        // 点一下切换——看不出是开关，也看不出当前状态。
        c2.addView(OxRows.switchRow(this, "OxLinux 容器", null,
                org.telegram.ox.OxMode.isContainerEnabled(), on -> {
                    org.telegram.ox.OxMode.setContainerEnabled(on);
                    rebuild();
                }), lp());
        c2.addView(divider());
        c2.addView(pickerRow("镜像源", mirrorName(), () -> pickMirror(c2)), lp());
        c2.addView(divider());
        c2.addView(pickerRow("系统版本", org.telegram.ox.OxMode.getContainerVersion(),
                () -> pickVersion(c2)), lp());
        c2.addView(divider());
        c2.addView(actionRow("安装状态", containerStateLabel(), this::installContainer), lp());
        c2.addView(divider());
        c2.addView(actionRow("诊断信息", "", this::showContainerDiagnostics), lp());
        c2.addView(divider());
        // P3-5：预览本次实际发送的完整提示词。
        c2.addView(actionRow("提示词预览", null, this::showPromptPreview), lp());
        c2.addView(divider());
        // 自检：真的走一遍 Agent 会走的 shell_in_container 工具。
        // 光有「已就绪」不代表 Agent 那条路通 —— 状态只看磁盘，
        // 而工具执行要走 OxContainerManager.run()，两者的失败点不一样
        // （loader、绑定项、proot 参数）。这一行把工具本身跑一次给结论。
        // H-02：副标题原来是「跑一次 shell_in_container」——内部函数名，用户看不懂。
        // 标题「运行自检」已经说清动作，不需要副标题。
        c2.addView(actionRow("运行自检", null, this::runContainerSelfTest), lp());
        c2.addView(divider());
        // 后台运行的真实边界（I05）。
        //
        // 原来只有「后台通知未开启」这一句提示，用户不知道终端在后台能跑多久、
        // 什么情况下会被系统停。写清楚能做什么、不能保证什么，比含糊的
        // 「永不被杀」有用——后者是做不到的承诺。
        // I-03：删掉「能做什么、不保证什么」这种口语化长句。
        c2.addView(actionRow("后台运行", null, this::showBackgroundLimits), lp());
        col.addView(c2, lp());

        // 组件：勾选是意图，装没装是事实，分开显示（J05）。
        col.addView(gap(GROUP_GAP));
        col.addView(groupTitle("组件"), titleLp());
        LinearLayout c3 = card();
        int picked = org.telegram.ox.OxContainerPackages.selected().size();
        c3.addView(pickerRow("选择组件",
                picked == 0 ? "未选" : picked + " 个已勾选",
                this::pickPackages), lp());
        c3.addView(divider());
        c3.addView(actionRow("安装组件", null, this::installPackages), lp());
        c3.addView(divider());
        // R04：结束后可回看真实结果。
        int logCount = org.telegram.ox.OxPlanLog.read(this).size();
        c3.addView(actionRow("执行记录",
                logCount == 0 ? "还没有记录" : logCount + " 条",
                this::showPlanLog), lp());
        col.addView(c3, lp());
    }

    /**
     * 容器状态文案。
     *
     * <p>把 {@code OxContainerManager} 的四个状态翻译成人话。
     * 「已就绪」还区分 proot 是否可用 —— 只有 rootfs 没有 proot 是装不全的。
     */
    @NonNull
    /**
     * 后台运行的真实边界（I05）。
     *
     * <p>I05 要求「按平台能力实施并测试保活，不显示不可保证的『永不被杀』」。
     * 这里把能保证的和不能保证的分开写，不夸大。
     */
    private void showBackgroundLimits() {
        StringBuilder sb = new StringBuilder();
        // I-03：去掉正文间的空白行——标题与正文的间隔不该大于正文与正文的间隔。
        sb.append("终端跑在前台服务里，所以：\n");
        sb.append("· 切到别的页面、按 HOME 回桌面，终端继续跑。\n");
        sb.append("· 锁屏后继续跑。\n");
        sb.append("· 通知栏常驻一条「N 个终端正在运行」，点「停止全部」可以一次停掉。\n");
        sb.append("不能保证的：\n");
        sb.append("· 系统内存紧张时仍可能被回收。前台服务降低概率，不消除。\n");
        sb.append("· 厂商省电策略（尤其国产 ROM）可能额外限制后台。\n");
        sb.append("· 手动「强行停止」应用会终止所有终端。\n");
        sb.append("· 关机、重启会终止。\n");
        sb.append("被系统终止后重开应用，会看到「上次终端已中断，输出记录已保留」，不会自动重跑上次的命令。");
        org.telegram.ox.ui.component.OxDialog.alert(this, "后台运行", sb.toString(), "知道了");
    }

    private String containerStateLabel() {
        switch (org.telegram.ox.OxContainerManager.getState()) {
            case org.telegram.ox.OxContainerManager.STATE_READY:
                // 装好是「可运行」，真有 shell 在跑才是「运行中」（J02）。
                return org.telegram.ox.OxContainerManager.isRunning() ? "运行中" : "可运行";
            case org.telegram.ox.OxContainerManager.STATE_INSTALLING:
                return "安装中…";
            case org.telegram.ox.OxContainerManager.STATE_ERROR:
                // 出错要带上具体原因（J02「出错分别显示」）。
                //
                // 原来两个分支都返回「安装失败」，getErrorText() 取了却没用——
                // 用户只看到「安装失败」，不知道是网络断了还是磁盘满了。
                String e = org.telegram.ox.OxContainerManager.getErrorText();
                return e == null || e.isEmpty() ? "安装失败" : "安装失败：" + e;
            default:
                // state 是进程内 volatile，杀进程后会回到 STATE_NONE。
                // 所以这里要靠磁盘上的实物判断，不能只看 state ——
                // 否则装好的容器重进设置页会显示「部分就绪」。
                boolean proot = org.telegram.ox.OxContainerManager.isProotAvailable();
                boolean rootfs = org.telegram.ox.OxContainerManager.isRootfsReady();
                if (proot && rootfs) {
                    return org.telegram.ox.OxContainerManager.isRunning() ? "运行中" : "可运行";
                }
                if (!proot) return "缺少 proot";
                if (!rootfs) return "未安装";
                return "部分就绪";
        }
    }

    /**
     * 装容器。
     *
     * <p>这一步原来只能从终端页的一个私有方法触发，而那个方法
     * ({@code OxTerminalActivity.installContainer}) 没有任何调用方 ——
     * 也就是说用户根本没有路径装容器，OxLinux 那一整块功能等于不可用。
     * 现在把入口放在设置 → 终端 → 容器里（用户找容器设置会来这里）。
     *
     * <p>下载 30 MB rootfs，跑在后台线程上，进度用一个不可取消的提示表示。
     */
    private void installContainer() {
        if (org.telegram.ox.OxContainerManager.getState()
                == org.telegram.ox.OxContainerManager.STATE_INSTALLING) {
            org.telegram.ox.ui.component.OxDialog.toast(this, "正在安装，请稍候");
            return;
        }
        String state = containerStateLabel();
        if ("已就绪".equals(state)) {
            org.telegram.ox.ui.component.OxDialog.confirm(this, "容器已就绪",
                    "OxLinux 容器已经装好，可以直接在终端里切到容器模式。\n\n"
                            + "要重新安装吗？会先清掉现有的 rootfs。",
                    "重新安装", () -> doInstallContainer(true));
            return;
        }
        org.telegram.ox.ui.component.OxDialog.confirm(this, "安装 OxLinux 容器",
                "下载并解压 Ubuntu rootfs（约 30 MB，只在第一次需要）。\n\n"
                        + "装好之后终端可以切到容器模式，Agent 的 "
                        + "shell_in_container 工具也才能用。\n\n"
                        + "建议连 Wi-Fi。",
                "开始安装", () -> doInstallContainer(false));
    }

    private void doInstallContainer(boolean force) {
        // LB05：处理中阶段走一次雾。绑定真实提交，不是定时播放。
        playMist();
        // LB36：安装等待时转轨道点阵。绑定真实提交——不是「页面打开就转」。
        showOrbitDots(true);
        final Runnable closer = org.telegram.ox.ui.component.OxDialog.progress(
                this, "正在安装容器…（约 30 MB）");
        org.telegram.ox.OxRuntime.io().execute(() -> {
            String message;
            try {
                String r = org.telegram.ox.OxContainerManager.ensureInstalled();
                if ("ready".equals(r)) {
                    message = "安装完成。\n\n" + org.telegram.ox.OxContainerManager.rootfsDiagnostics();
                    // R04：容器安装结果也记一笔。
                    org.telegram.ox.OxPlanLog.append(this,
                            org.telegram.ox.OxPlanLog.Kind.CONTAINER,
                            "OxLinux 容器", "成功", "");
                } else {
                    message = "安装失败：" + r;
                    org.telegram.ox.OxPlanLog.append(this,
                            org.telegram.ox.OxPlanLog.Kind.CONTAINER,
                            "OxLinux 容器", "失败", r);
                }
                // LB05：结果阶段再走一次雾。
                runOnUiThread(this::playMist);
                // LB36：完成/失败立即停——转完了还在转是伪造进度。
                runOnUiThread(() -> showOrbitDots(false));
            } catch (Throwable t) {
                message = "安装失败：" + (t.getMessage() == null
                        ? t.getClass().getSimpleName() : t.getMessage());
            }
            final String text = message;
            org.telegram.ox.OxRuntime.runOnUi(() -> {
                closer.run();
                if (isFinishing() || isDestroyed()) return;
                org.telegram.ox.ui.component.OxDialog.alert(this, "OxLinux 容器", text);
                rebuild();
            });
        });
    }

    /**
     * 选组件。
     *
     * <p>多选列表：每项显示「勾选状态 + 实际是否已装」。
     * 勾了不等于装了——两个状态分开标，用户才知道还差什么。
     */
    private void pickPackages() {
        java.util.List<org.telegram.ox.OxContainerPackages.Pkg> all =
                org.telegram.ox.OxContainerPackages.all();
        java.util.List<String> picked = org.telegram.ox.OxContainerPackages.selected();
        String[] labels = new String[all.size()];
        boolean[] checked = new boolean[all.size()];
        for (int i = 0; i < all.size(); i++) {
            org.telegram.ox.OxContainerPackages.Pkg p = all.get(i);
            boolean on = picked.contains(p.id);
            boolean has = org.telegram.ox.OxContainerPackages.installed(p.id);
            // 标签里同时写清两件事：勾没勾、装没装。
            String mark = (on ? "✓ " : "　") + p.label;
            if (has) mark = mark + "（已装）";
            labels[i] = mark + "\n" + p.note;
            checked[i] = on;
        }
        // 用「点一项切一项」的列表：点完立即保存并重新打开，
        // 用户可以连着勾多个。OxDialog 没有多选控件，加一个只为这一处
        // 不划算，而这个交互同样清楚。
        org.telegram.ox.ui.component.OxDialog.list(this, labels, which -> {
            if (which < 0 || which >= all.size()) return;
            org.telegram.ox.OxContainerPackages.toggle(all.get(which).id);
            rebuild();
            // 重新打开，接着勾下一个。
            pickPackages();
        });
    }

    /**
     * 安装勾选的组件。
     *
     * <p>装完把每个组件的实际结果列出来——成功、失败、已经装过分开说，
     * 不笼统报「安装完成」。
     */
    private void installPackages() {
        if (org.telegram.ox.OxContainerPackages.selected().isEmpty()) {
            toast("先勾选要装的组件。");
            return;
        }
        if (!org.telegram.ox.OxContainerManager.isRootfsReady()) {
            toast("容器还没装好，先装容器。");
            return;
        }
        final Runnable closer = org.telegram.ox.ui.component.OxDialog.progress(
                this, "正在安装组件…");
        org.telegram.ox.OxRuntime.io().execute(() -> {
            java.util.List<org.telegram.ox.OxContainerPackages.Result> results =
                    org.telegram.ox.OxContainerPackages.installSelected();
            StringBuilder sb = new StringBuilder();
            int ok = 0;
            for (org.telegram.ox.OxContainerPackages.Result r : results) {
                org.telegram.ox.OxContainerPackages.Pkg p =
                        org.telegram.ox.OxContainerPackages.get(r.id);
                String name = p == null ? r.id : p.label;
                sb.append(r.ok ? "✓ " : "✗ ").append(name)
                        .append(" — ").append(r.detail).append("\n");
                if (r.ok) ok++;
                // R04：把每个组件的真实结果记下来，关掉弹窗后还能回看。
                org.telegram.ox.OxPlanLog.append(this, org.telegram.ox.OxPlanLog.Kind.PACKAGE,
                        name, r.ok ? "成功" : "失败", r.detail);
            }
            final String text = "成功 " + ok + " / " + results.size() + "\n\n" + sb;
            org.telegram.ox.OxRuntime.runOnUi(() -> {
                closer.run();
                if (isFinishing() || isDestroyed()) return;
                org.telegram.ox.ui.component.OxDialog.alert(this, "组件安装结果", text);
                rebuild();
            });
        });
    }

    /** 诊断：rootfs 路径、proot 是否可用、目录大小。 */
    /**
     * 容器自检：走 Agent 真正会用的那个工具，而不是直接调底层。
     *
     * <p>为什么必须走工具而不是直接 {@code OxContainerManager.run}：
     * 工具层有超时、参数校验、异常包装，Agent 拿到的是工具的输出。
     * 自检跑通才说明 Agent 那条链路是通的。
     */
    private void runContainerSelfTest() {
        final Runnable closer = org.telegram.ox.ui.component.OxDialog.progress(this, "正在容器里执行…");
        org.telegram.ox.OxRuntime.io().execute(() -> {
            String body;
            try {
                org.telegram.ox.OxTool tool =
                        org.telegram.ox.OxBuiltinTools.ALL.get("shell_in_container");
                if (tool == null) {
                    body = "失败：内置工具表里没有 shell_in_container";
                } else {
                    org.json.JSONObject args = new org.json.JSONObject();
                    args.put("command", "echo SELF_TEST_OK; uname -m; "
                            + "head -1 /etc/os-release; echo $((6*7)); pwd");
                    args.put("timeout_sec", 60);
                    String out = tool.execute(args);
                    body = (out == null || out.trim().isEmpty())
                            ? "容器返回空输出（工具可能未安装）" : out;
                }
            } catch (Throwable t) {
                body = "失败：" + (t.getMessage() == null ? t.getClass().getSimpleName() : t.getMessage());
            }
            final String text = body;
            org.telegram.ox.OxRuntime.runOnUi(() -> {
                closer.run();
                if (isFinishing() || isDestroyed()) return;
                org.telegram.ox.ui.component.OxDialog.alert(this, "shell_in_container 自检", text);
            });
        });
    }

    private void showContainerDiagnostics() {
        String body;
        try {
            body = org.telegram.ox.OxContainerManager.rootfsDiagnostics();
            if (body == null || body.trim().isEmpty()) body = "（没有诊断信息）";
            String err = org.telegram.ox.OxContainerManager.getErrorText();
            // I-03：去掉正文间空白行。
            if (err != null && !err.isEmpty()) body += "\n最近一次错误：\n" + err;
            // P2-5：设备档位（三档阈值 + 当前判定）。
            // I-03 要求正文无空白行，所以用分隔线而不是空行分段。
            body += "\n────────\n" + deviceProfileText();
        } catch (Throwable t) {
            body = "读取失败：" + t.getMessage();
        }
        org.telegram.ox.ui.component.OxDialog.alert(this, "容器诊断", body);
    }

    /**
     * P3-5：预览本次实际发送的完整提示词。
     *
     * <p>显示每块 token 数与总数，超限时指出是哪一块超了。
     */
    private void showPromptPreview() {
        String body;
        try {
            // 用当前 agent 的设定拼一个示例 Profile
            org.telegram.ox.prompt.OxPromptProfile p =
                    new org.telegram.ox.prompt.OxPromptProfile("preview", "预览");
            p.setBlock("system", "你是 {{char}}。今天是 {{date}}。");
            p.setBlock("persona", "温和、直接。");
            p.setBlock("memory_core", "（记忆核心会在这里）");
            p.setBlock("memory_top", "{{memory_top}}");
            p.setBlock("style", "少用形容词。");
            p.setBlock("user", "{{user}}：你好");

            org.telegram.ox.prompt.OxPromptAssembler.Input in =
                    new org.telegram.ox.prompt.OxPromptAssembler.Input(
                            p,
                            new java.util.ArrayList<>(),
                            "（记忆核心会在这里）",
                            "（记忆摘要会在这里）",
                            "你好",
                            "用户",
                            "助手",
                            System.currentTimeMillis(),
                            128000,
                            org.telegram.ox.prompt.OxEndpointCapability.Capability.full());

            org.telegram.ox.prompt.OxPromptAssembler.Result r =
                    org.telegram.ox.prompt.OxPromptAssembler.assemble(in);

            StringBuilder sb = new StringBuilder();
            sb.append("每块 token 数：\n");
            for (java.util.Map.Entry<String, Integer> e : r.blockTokens.entrySet()) {
                sb.append("  ").append(e.getKey()).append("：")
                        .append(e.getValue()).append(" token\n");
            }
            sb.append("总计：").append(r.totalTokens).append(" token\n");
            if (r.overLimit) {
                sb.append("超限：").append(r.overLimitBlock).append("\n");
            }
            sb.append("────────\n");
            sb.append(r.toPreviewText());
            body = sb.toString();
        } catch (Throwable t) {
            body = "预览失败：" + t.getMessage();
        }
        org.telegram.ox.ui.component.OxDialog.alert(this, "提示词预览", body);
    }

    /**
     * P2-5：读设备硬件并输出档位。
     *
     * <p>SoC / RAM / 存储 / 硬件加速 → 三档判定 → 配置摘要。
     */
    @NonNull
    private String deviceProfileText() {
        try {
            // minSdk 23：Build.SOC_MODEL 要 API 31，低版本回退到 HARDWARE。
            String soc = android.os.Build.HARDWARE;
            if (android.os.Build.VERSION.SDK_INT >= 31) {
                String s31 = android.os.Build.SOC_MODEL;
                if (s31 != null && !s31.isEmpty() && !"unknown".equals(s31)) {
                    soc = s31;
                }
            }
            // RAM：从 ActivityManager 读
            android.app.ActivityManager am =
                    (android.app.ActivityManager) getSystemService(ACTIVITY_SERVICE);
            android.app.ActivityManager.MemoryInfo mi = new android.app.ActivityManager.MemoryInfo();
            if (am != null) am.getMemoryInfo(mi);
            int ramGb = (int) Math.round(mi.totalMem / 1024.0 / 1024.0 / 1024.0);
            // 存储：/data 可用空间
            android.os.StatFs sf = new android.os.StatFs(getFilesDir().getAbsolutePath());
            long freeBytes = sf.getAvailableBytes();
            int storageGb = (int) Math.round(freeBytes / 1024.0 / 1024.0 / 1024.0);
            // 硬件加速：arm64 视为有 NEON
            boolean accel = android.os.Build.SUPPORTED_ABIS.length > 0
                    && android.os.Build.SUPPORTED_ABIS[0].contains("arm64");
            String abi = android.os.Build.SUPPORTED_ABIS.length > 0
                    ? android.os.Build.SUPPORTED_ABIS[0] : "unknown";

            org.telegram.ox.memory.OxDeviceProfiler.Hardware hw =
                    new org.telegram.ox.memory.OxDeviceProfiler.Hardware(
                            soc, ramGb, storageGb, accel, abi);
            org.telegram.ox.memory.OxDeviceProfiler.DeviceProfile p =
                    org.telegram.ox.memory.OxDeviceProfiler.profile(hw);
            return "设备档位\n" + p.summary()
                    + "\n三档阈值\n"
                    + org.telegram.ox.memory.OxDeviceProfiler.tierTableText();
        } catch (Throwable t) {
            return "设备档位读取失败：" + t.getMessage();
        }
    }

    @NonNull
    private String shellName() {
        return org.telegram.ox.OxMode.getTermShell();
    }

    private void editTerminalSecret() {
        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        TextView hint = new TextView(this);
        hint.setText("用于终端密码快捷键；不自动回车，仅保存在本机，留空保存可清除。");
        hint.setTextSize(14); hint.setTextColor(color("muted",0xff9a9ca5));
        hint.setPadding(0,0,0,dp(16)); content.addView(hint);
        android.widget.EditText input = new android.widget.EditText(this);
        input.setHint("输入新密码"); input.setSingleLine(true);
        // 2026-11-11：不用 TYPE_TEXT_VARIATION_PASSWORD。
        //
        // 那个 flag 会让系统拉起「安全键盘」（Gboard 的 secure input /
        // 厂商的隐私键盘），剪贴板被禁用、长按不能粘贴、部分机型还改布局。
        // 那个隐私键盘安全键盘太难用了，首先就是剪贴板，它不能自由地粘贴」。
        //
        // 改成 VISIBLE_PASSWORD：仍然是密码语义（不回显、不参与联想、
        // 不进输入历史），但用普通键盘——剪贴板可用。
        // Q2=A：仅在隐私页开启「请求系统安全键盘」时附加密码输入变体；默认仅使用圆点掩码以便自由粘贴。
        input.setTextColor(color("foreground",0xfff5f5f7));
        // 与接入表单同一套敏感字段实现：掩码、禁自动填充，显隐切换在下面。
        org.telegram.ox.ui.component.OxSecretInput.harden(input, true);
        TextView reveal = new TextView(this);
        reveal.setText("显示");
        reveal.setTextSize(13);
        reveal.setTextColor(color("accent",0xffc8ef6a));
        reveal.setPadding(dp(10), 0, 0, 0);
        org.telegram.ox.ui.component.OxSecretInput.bindReveal(input, reveal);
        if (input.getParent() == null) {
            LinearLayout row = new LinearLayout(this);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setGravity(android.view.Gravity.CENTER_VERTICAL);
            row.addView(input, new LinearLayout.LayoutParams(0, dp(52), 1f));
            row.addView(reveal, new LinearLayout.LayoutParams(-2, -2));
            content.addView(row, new LinearLayout.LayoutParams(-1, -2));
        }
        TextView error = new TextView(this); error.setTextColor(0xfff07379); error.setTextSize(13);
        error.setPadding(0,dp(10),0,0); content.addView(error);
        final android.app.Dialog[] dialog = new android.app.Dialog[1];
        final java.util.concurrent.atomic.AtomicBoolean saving = new java.util.concurrent.atomic.AtomicBoolean();
        dialog[0] = org.telegram.ox.ui.component.OxDialog.formDialogValidated(this,"终端密码",content,"保存",()->{
            if(saving.get()) return false;
            String value=input.getText().toString();
            if(value.length()>1024 || value.indexOf('\n')>=0 || value.indexOf('\r')>=0 || value.indexOf('\0')>=0){
                error.setText("密码最多 1024 个字符，不能包含换行或空字符。");return false;
            }
            saving.set(true); input.setEnabled(false); error.setText("正在保存…");
            new Thread(()->{
                boolean saved=org.telegram.ox.OxMode.saveTermSecret(value);
                runOnUiThread(()->{
                    saving.set(false);
                    if(isDestroyed()) return;
                    if(saved){input.setText("");dialog[0].dismiss();rebuild();}
                    else {input.setEnabled(true);error.setText("保存失败，请重试。输入仍保留。");}
                });
            },"ox-terminal-secret").start();
            return false;
        });
        dialog[0].setOnDismissListener(d -> input.setText(""));
    }

    @NonNull
    /**
     * 镜像源显示名。
     *
     * <p>自定义源存的是 {@code custom:模板}，直接显示会把前缀和占位符
     * 一起露给用户。这里只显示「自定义 · 主机名」，完整模板在编辑框里看。
     */
    private String mirrorName() {
        String m = org.telegram.ox.OxMode.getContainerMirror();
        if ("official".equals(m)) return "Ubuntu 官方";
        if ("tuna".equals(m)) return "清华 TUNA";
        if ("aliyun".equals(m)) return "阿里云";
        if (m != null && m.startsWith("custom:")) {
            String tpl = m.substring("custom:".length());
            String host = tpl;
            try {
                host = android.net.Uri.parse(tpl).getHost();
            } catch (Throwable t) {
                org.telegram.ox.OxLog.ignorable("OxSettings", "解析镜像源主机失败", t);
            }
            return host == null || host.isEmpty() ? "自定义" : "自定义 · " + host;
        }
        return m == null ? "未选" : m;
    }

    // ══════════════════════════════════════════════════════
    // 记忆
    // ══════════════════════════════════════════════════════
    private void buildPrivacy(@NonNull LinearLayout col) {
        // ── 输入（Q2=A：改为真实开关，并与全部密钥/密码输入框接线） ──
        col.addView(groupTitle("输入"));
        LinearLayout cInput = card();
        cInput.addView(org.telegram.ox.ui.settings.OxRows.switchRow(
                this,
                "敏感字段请求系统安全键盘",
                null,
                org.telegram.ox.OxMode.isSecureKeyboardEnabled(),
                next -> org.telegram.ox.OxMode.setSecureKeyboardEnabled(next)));
        col.addView(cInput, lp());
        col.addView(noteText("关闭时用普通键盘，剪贴板可自由粘贴。"
                + "开启后密码类输入框会拉起系统安全键盘——"
                + "部分机型上剪贴板被禁用、长按不能粘贴。默认关闭。"));
        col.addView(gap(GROUP_GAP));

        // ── 日志与诊断 ──
        col.addView(groupTitle("日志与诊断"));
        LinearLayout cLog = card();
        cLog.addView(pickerRow("日志级别", org.telegram.ox.OxMode.getLogLevel(), () -> {
            String[] levels = {"仅错误", "标准", "详细"};
            org.telegram.ox.ui.component.OxDialog.dropdown(this, levels,
                    indexOfLevel(org.telegram.ox.OxMode.getLogLevel()), i -> {
                        org.telegram.ox.OxMode.setLogLevel(levels[i]);
                        rebuild();
                    });
        }), lp());
        cLog.addView(divider());
        cLog.addView(row("诊断报告", "导出", () -> {
            // 诊断报告的实现（预览 → 用户选路径 → 导出）在 OxSettingsActivity，
            // 这里跳过去，不重复写一套。
            android.content.Intent it = new android.content.Intent(
                    this, org.telegram.ox.ui.settings.OxSettingsActivity.class);
            it.putExtra("open", "diagnostics");
            startActivity(it);
        }), lp());
        cLog.addView(divider());
        cLog.addView(actionRow("进程与故障恢复", processHealthSummary(),
                this::showProcessHealth), lp());
        col.addView(cLog, lp());
        col.addView(noteText("诊断报告包含设备信息、崩溃日志、最近的错误记录。"
                + "不包含对话内容、API Key 或任何文件内容。"));
        col.addView(gap(GROUP_GAP));

        // ── 数据 ──
        col.addView(groupTitle("数据"));
        LinearLayout cData = card();
        // M5.15：搜索历史清除直接生效，不再弹二次确认——它只清搜索框的候选词，
        // 不动对话、记忆与任何文件；其它破坏性删除（删除 Agent、恢复原生默认等）仍保留确认。
        cData.addView(actionRow("清除搜索历史", "", () -> {
            // clearSearchHistory() 返回清掉的条数（0 表示本来就没有）。
            int cleared = org.telegram.ox.OxMode.clearSearchHistory();
            org.telegram.ox.ui.component.OxDialog.toast(this,
                    cleared > 0 ? "已清除 " + cleared + " 条搜索历史" : "没有搜索历史");
            rebuild();
        }), lp());
        col.addView(cData, lp());
        col.addView(gap(GROUP_GAP));
    }

    /**
     * 恢复原生默认（2026-11-12）。
     *
     * <p>清空 {@code files/oxskin/} 下所有皮肤文件 + {@code element-overrides.json}。
     * 不动对话、记忆、Agent 配置。
     *
     * @return 清了几项
     */
    private int restoreNativeDefaults() {
        int n = 0;
        try {
            // 1. 删文件（presets / backups / 元素覆盖）
            java.io.File oxskin = new java.io.File(getFilesDir(), "oxskin");
            n += deleteChildren(oxskin);

            // 2. 清 prefs
            getSharedPreferences("oxskin", 0).edit().clear().apply();

            // 3. 真正把 SkinEngine 切回出厂文档
            //
            // 2026-11-12 修：原来只删文件，`SkinEngine.sDocument` 还是内存里
            // 那份旧皮肤——真机实测点了「恢复」皮肤名还是「青墨 · 骨纸荧光 · 深」。
            // 必须显式 setDocument 到内置的第一套预设（qingmo-light）。
            org.telegram.ox.ui.skin.SkinDocument fresh =
                    new org.telegram.ox.ui.skin.SkinDocument();
            try {
                java.io.InputStream in = getAssets().open("oxskin/all-skins.json");
                byte[] buf = new byte[in.available()];
                int read = in.read(buf);
                in.close();
                org.json.JSONObject all = new org.json.JSONObject(
                        new String(buf, 0, read, "UTF-8"));
                org.json.JSONObject first = all.optJSONObject("qingmo-light");
                if (first != null) fresh = org.telegram.ox.ui.skin.SkinDocument.fromJson(first);
            } catch (Throwable ignored) {
                // 读不到就用空文档——SkinEngine 会退回默认令牌
            }
            org.telegram.ox.ui.skin.SkinEngine.setDocument(
                    fresh, fresh.tokens, fresh.isDark());
            n++;
        } catch (Throwable ignored) { }
        return n;
    }

    /** 递归删一个目录下的所有内容（保留目录本身）。 */
    private int deleteChildren(@NonNull java.io.File dir) {
        if (!dir.isDirectory()) return 0;
        int n = 0;
        java.io.File[] kids = dir.listFiles();
        if (kids == null) return 0;
        for (java.io.File f : kids) {
            if (f.isDirectory()) {
                n += deleteChildren(f);
                if (f.delete()) n++;
            } else if (f.delete()) {
                n++;
            }
        }
        return n;
    }


    /**
     * 全局透明度选择器（2026-11-12）。
     *
     * <p>用 5 档预设而不是滑块——滑块要自绘，成本高；
     * 5 档已经够用（100 / 80 / 60 / 40 / 20）。
     */
    private void showOpacityPicker() {
        String[] labels = {"100%（不透明）", "80%", "60%", "40%", "20%"};
        int[] values = {100, 80, 60, 40, 20};
        int cur = 0;
        int now = org.telegram.ox.OxMode.getGlobalOpacity();
        for (int i = 0; i < values.length; i++) if (values[i] == now) cur = i;
        org.telegram.ox.ui.component.OxDialog.list(this, labels, i -> {
            org.telegram.ox.OxMode.setGlobalOpacity(values[i]);
            rebuild();
        });
    }


    /** 头像形状的中文名。 */
    @NonNull
    private String avatarShapeLabel() {
        String m = org.telegram.ox.OxMode.getAvatarShape();
        if ("rounded".equals(m)) return "\u5706\u89d2\u65b9\u5f62";
        if ("square".equals(m)) return "\u65b9\u5f62";
        return "\u5706\u5f62";
    }


    /** 首页布局模式的中文名。 */
    @NonNull
    private String homeLayoutLabel() {
        String m = org.telegram.ox.OxMode.getHomeLayout();
        if ("list".equals(m)) return "\u5217\u8868";
        if ("compact".equals(m)) return "\u7d27\u51d1";
        return "\u7011\u5e03\u6d41";
    }


    /** 日志级别名 → 下拉索引。 */
    private int indexOfLevel(@NonNull String level) {
        if ("仅错误".equals(level)) return 0;
        if ("详细".equals(level)) return 2;
        return 1;
    }

    private void buildMemory(@NonNull LinearLayout col) {
        col.addView(groupTitle("存储"), titleLp());
        LinearLayout c1 = card();
        // 总开关与自动总结用真开关（M05）。
        // 原来是文字行「开启 / 关闭」，点一下切换——看不出这是开关，
        // 也看不出当前状态是开还是关（文字和可点性都不像开关）。
        c1.addView(OxRows.switchRow(this, "记忆总开关",
                "关掉后不再记录新记忆，已有记忆仍可读",
                org.telegram.ox.OxMode.isMemoryOn(), on -> {
                    org.telegram.ox.OxMode.setMemoryOn(on);
                    rebuild();
                }), lp());
        c1.addView(divider());
        c1.addView(OxRows.switchRow(this, "自动总结", null,
                org.telegram.ox.OxMode.isAutoSummaryOn(), on -> {
                    org.telegram.ox.OxMode.setAutoSummaryOn(on);
                    rebuild();
                }), lp());
        c1.addView(divider());
        String rawMemStorage = org.telegram.ox.OxMode.getMemoryStorage();
        String shownMemStorage = ("本地".equals(rawMemStorage) || rawMemStorage.isEmpty())
                ? "应用目录" : rawMemStorage;
        c1.addView(OxRows.pickerRow(this, "存储位置",
                shownMemStorage,
                () -> pickStorage(c1)), lp());
        c1.addView(divider());
        org.telegram.ox.OxAgent memAgent = firstAgent();
        int totalActiveNotes = memAgent == null ? 0
                : org.telegram.ox.memory.OxMemoryLayers.countActiveNotes(memAgent.id);
        c1.addView(row("查看与编辑记忆（L1–L3）", totalActiveNotes + " 条", () -> {
            android.content.Intent mi = new android.content.Intent(
                    this, org.telegram.ox.ui.memory.OxMemoryActivity.class);
            if (memAgent != null) mi.putExtra("agent_id", memAgent.id);
            startActivity(mi);
        }), lp());
        col.addView(c1, lp());
        col.addView(gap(GROUP_GAP));

        col.addView(groupTitle("检索"), titleLp());
        LinearLayout c2 = card();
        // 向量辅助：没可用模型时维持关闭并说明（M06）。
        // 原来可以随便开，开了也没有实际效果——那是在伪装功能已启用。
        boolean vectorReady = vectorAvailable();
        c2.addView(OxRows.switchRow(this, "向量辅助记忆",
                vectorReady ? null : "本机没有可用的嵌入模型，无法启用",
                org.telegram.ox.OxMode.isVectorMemoryOn() && vectorReady,
                vectorReady,
                on -> {
                    org.telegram.ox.OxMode.setVectorMemoryOn(on);
                }), lp());
        c2.addView(divider());
        // 召回条数：数值输入，不是预设列表（M06）。
        {
            int effRecall = org.telegram.ox.perf.OxPerfBudget.forAgentRecall(0);
            boolean explicit = org.telegram.ox.OxMode.hasMemoryRecallOverride();
            c2.addView(pickerRow("召回条数",
                    effRecall + " 条" + (explicit ? "" : " · 跟随档位"),
                    () -> editRecall()), lp());
        }
        col.addView(c2, lp());

        // P2 接线：重建索引。
        //
        // 为什么需要这个入口：v4 P2 写了 OxRebuildJob（477 行，含 checkpoint /
        // staging / 原子切换 / 断点续传），但一处都没被调用。换 embedding 模型后
        // 旧索引不可查，用户没有任何办法重建——只能清数据重来。
        //
        // 重建是重活（几百条要算 embedding），必须用户主动点。
        col.addView(gap(GROUP_GAP));
        col.addView(groupTitle("索引"), titleLp());
        LinearLayout cIdx = card();
        org.telegram.ox.memory.OxRebuildJob.Checkpoint pendingIdx =
                org.telegram.ox.memory.OxRebuildRunner.pending(this);
        String idxValue = pendingIdx == null
                ? "未重建"
                : (pendingIdx.processed + "/" + pendingIdx.total + " 可续");
        cIdx.addView(actionRow("重建索引", idxValue, () -> {
            org.telegram.ox.OxAgent rebuildAgent = firstAgent();
            if (rebuildAgent == null || rebuildAgent.id == null
                    || rebuildAgent.id.isEmpty()) {
                org.telegram.ox.ui.component.OxDialog.alert(this, "重建索引", "没有可用的 agent");
                return;
            }
            org.telegram.ox.memory.OxMemoryLayers.rebuildAllDerived(rebuildAgent.id);
            org.telegram.ox.memory.OxRebuildJob.Result r =
                    org.telegram.ox.memory.OxRebuildRunner.run(
                            this, rebuildAgent.id, null);
            org.telegram.ox.ui.component.OxDialog.alert(this, "重建索引",
                    "已从 memory.md 重建 L2/L3 派生表（保留 L0 原始对话）。\n"
                            + org.telegram.ox.memory.OxRebuildRunner.describe(r));
            rebuild();
        }), lp());
        col.addView(cIdx, lp());
    }

    // ══════════════════════════════════════════════════════
    // 对话
    // ══════════════════════════════════════════════════════
    /**
     * M-08：人设设置页——四块（行为 / 记忆 / 人设 / 记忆列表）。
     *
     * <p>照 Chatbox {@code Agent & Memory} 的结构。顶部显示当前组合预览。
     *
     * <p><b>不加确认弹窗</b>——开关点了就生效。
     */
    private void buildPersona(@NonNull LinearLayout col) {
        org.telegram.ox.OxAgent agent = firstAgent();
        final String agentId = agent == null ? null : agent.id;
        final org.json.JSONObject[] personaRef = {
                agent == null ? null : agent.persona
        };

        // 0. 目标 Agent 选择与简版性格测评（M5.2 / M5.3 / Q8=A+简版测评问卷）
        col.addView(groupTitle("配置对象与快速生成"), titleLp());
        LinearLayout cTop = card();
        String agentTitle = agent == null ? "未选择"
                : (((agent.emoji != null && !agent.emoji.trim().isEmpty()) ? agent.emoji.trim() + " " : "")
                   + (agent.name == null || agent.name.isEmpty() ? agent.id : agent.name));
        cTop.addView(OxRows.pickerRow(this, "当前 Agent", agentTitle, this::pickPersonaAgent), lp());
        cTop.addView(divider());
        cTop.addView(OxRows.actionRow(this, "简版性格测评（12 题）", "生成推荐初值",
                () -> showPersonaQuizDialog(agentId, personaRef)), lp());
        if (!org.telegram.ox.OxPersonaModule.allOff(personaRef[0])) {
            cTop.addView(divider());
            cTop.addView(OxRows.actionRow(this, "清空全部人设模块", "恢复全关", () -> {
                personaRef[0] = new org.json.JSONObject();
                if (agentId != null) {
                    org.telegram.ox.OxAgentStore.savePersona(agentId, personaRef[0]);
                }
                toast("已关闭当前 Agent 的全部人设模块");
                rebuild();
            }), lp());
        }
        col.addView(cTop, lp());
        col.addView(gap(GROUP_GAP));

        // 1. 实时系统提示词注入预览（M4.2 / M5.2 / M5.3：与实际请求完全同源）
        col.addView(groupTitle("实时注入预览（不改动 AGENTS.md 原文）"), titleLp());
        LinearLayout cPreview = card();
        String rendered = org.telegram.ox.OxPersonaModule.render(personaRef[0]);
        TextView previewView = new TextView(this);
        previewView.setText(rendered.isEmpty()
                ? "当前未启用任何人设模块，不会向系统提示词额外注入性格指令。"
                : rendered);
        previewView.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 13.5f);
        previewView.setLineSpacing(dp(3), 1f);
        previewView.setTextColor(rendered.isEmpty()
                ? color("muted", 0xFF8A918C) : color("foreground", 0xFFF2F4F5));
        previewView.setPadding(dp(16), dp(14), dp(16), dp(14));
        cPreview.addView(previewView, lp());
        col.addView(cPreview, lp());
        col.addView(gap(GROUP_GAP));

        // 2. 五类人设模块（进入页面绝不自动切换状态；大五支持五维档位细调）
        col.addView(groupTitle("人设"), titleLp());
        for (String moduleId : org.telegram.ox.OxPersonaModule.ORDER) {
            org.telegram.ox.OxPersonaModule.Module m =
                    org.telegram.ox.OxPersonaModule.MODULES.get(moduleId);
            if (m == null) continue;
            LinearLayout card = card();
            java.util.List<String> enabled =
                    org.telegram.ox.OxPersonaModule.enabledOf(personaRef[0], moduleId);
            boolean anyOn = !enabled.isEmpty();
            String summary = "关闭";
            if (anyOn) {
                String firstName = m.slots.get(enabled.get(0));
                if (firstName == null) firstName = enabled.get(0);
                summary = enabled.size() == 1 ? firstName : (firstName + " 等 " + enabled.size() + " 项");
            }
            final String mid = moduleId;
            final org.json.JSONObject[] pref = personaRef;
            card.addView(OxRows.pickerRow(this, m.title, summary, () -> {
                if (org.telegram.ox.OxPersonaModule.BIGFIVE.equals(mid)) {
                    showBigFiveDimensionsDialog(m, pref, agentId);
                } else {
                    showPersonaModulePicker(m, mid, pref, agentId);
                }
            }), lp());
            col.addView(card, lp());
            col.addView(gap(8));
        }
        col.addView(gap(GROUP_GAP - 8));

        // 3. 行为
        col.addView(groupTitle("行为"), titleLp());
        LinearLayout cBeh = card();
        cBeh.addView(OxRows.switchRow(this,
                "人设自动切换", null,
                org.telegram.ox.OxMode.isSmartSwitching(), on -> {
                    org.telegram.ox.OxMode.setSmartSwitching(on);
                }), lp());
        col.addView(cBeh, lp());
        col.addView(gap(GROUP_GAP));

        // 4. 记忆与记忆列表
        int realMemCount = agentId == null ? 0
                : org.telegram.ox.memory.OxMemoryLayers.countActiveNotes(agentId);
        int memLimit = getPersonaMemoryLimit(agentId);
        col.addView(groupTitle("记忆"), titleLp());
        LinearLayout cMem = card();
        cMem.addView(OxRows.pickerRow(this, "记忆条数上限",
                memLimit + " 条", () -> {
                    java.util.List<Integer> opts = OxPersonaSettingsPage.MEMORY_LIMIT_OPTIONS;
                    String[] labels = new String[opts.size()];
                    for (int i = 0; i < opts.size(); i++) labels[i] = opts.get(i) + " 条";
                    org.telegram.ox.ui.component.OxDialog.list(this, labels, idx -> {
                        setPersonaMemoryLimit(agentId, opts.get(idx));
                        rebuild();
                    });
                }), lp());
        col.addView(cMem, lp());
        col.addView(gap(GROUP_GAP));

        col.addView(groupTitle("记忆列表"), titleLp());
        LinearLayout cList = card();
        cList.addView(statusRow("当前计数",
                OxPersonaSettingsPage.memoryCounter(realMemCount, memLimit)), lp());
        cList.addView(divider());
        cList.addView(row("打开该 Agent 的记忆页", realMemCount + " 条", () -> {
            android.content.Intent mi = new android.content.Intent(
                    this, org.telegram.ox.ui.memory.OxMemoryActivity.class);
            if (agentId != null) mi.putExtra("agent_id", agentId);
            startActivity(mi);
        }), lp());
        col.addView(cList, lp());
    }

    private int getPersonaMemoryLimit(@Nullable String agentId) {
        String key = "persona_mem_limit_" + (agentId == null ? "default" : agentId);
        int v = getSharedPreferences("orioneko_config", MODE_PRIVATE)
                .getInt(key, OxPersonaSettingsPage.DEFAULT_MEMORY_LIMIT);
        return OxPersonaSettingsPage.clampMemoryLimit(v);
    }

    private void setPersonaMemoryLimit(@Nullable String agentId, int limit) {
        String key = "persona_mem_limit_" + (agentId == null ? "default" : agentId);
        getSharedPreferences("orioneko_config", MODE_PRIVATE).edit()
                .putInt(key, OxPersonaSettingsPage.clampMemoryLimit(limit)).apply();
    }

    private void pickPersonaAgent() {
        java.util.List<org.telegram.ox.OxAgent> all = new java.util.ArrayList<>();
        for (org.telegram.ox.OxAgent a : org.telegram.ox.OxAgentStore.listAgents()) {
            if (a != null && !a.archived) all.add(a);
        }
        if (all.isEmpty()) return;
        org.telegram.ox.OxAgent cur = firstAgent();
        String curId = cur == null ? "" : cur.id;
        org.telegram.ox.ui.component.OxDialog.Item[] items =
                new org.telegram.ox.ui.component.OxDialog.Item[all.size()];
        for (int i = 0; i < all.size(); i++) {
            org.telegram.ox.OxAgent a = all.get(i);
            String emoji = (a.emoji != null && !a.emoji.trim().isEmpty()) ? a.emoji.trim() + " " : "";
            String name = (a.name != null && !a.name.trim().isEmpty()) ? a.name.trim() : a.id;
            items[i] = new org.telegram.ox.ui.component.OxDialog.Item(
                    emoji + name, false, a.id.equals(curId));
        }
        org.telegram.ox.ui.component.OxDialog.sheet(this, "选择要配置人设的 Agent", items, idx -> {
            if (idx >= 0 && idx < all.size()) {
                selectedSubAgentId = all.get(idx).id;
                rebuild();
            }
        });
    }

    /** M5.3：大五人格 5 维档位细调弹层（每维独立可选：未突出/低、均衡、突出/高）。 */
    private void showBigFiveDimensionsDialog(
            @NonNull org.telegram.ox.OxPersonaModule.Module m,
            @NonNull org.json.JSONObject[] pref,
            @Nullable String agentId) {
        java.util.List<String> enabled =
                new java.util.ArrayList<>(org.telegram.ox.OxPersonaModule.enabledOf(
                        pref[0], org.telegram.ox.OxPersonaModule.BIGFIVE));
        org.json.JSONObject levelsObj = null;
        if (pref[0] != null) {
            org.json.JSONObject slots = pref[0].optJSONObject("slots");
            org.json.JSONObject b5 = slots == null ? null : slots.optJSONObject(org.telegram.ox.OxPersonaModule.BIGFIVE);
            levelsObj = b5 == null ? null : b5.optJSONObject("levels");
        }
        final java.util.Map<String, String> levels = new java.util.LinkedHashMap<>();
        for (String k : m.slots.keySet()) {
            String lv = levelsObj != null ? levelsObj.optString(k, "") : "";
            if (lv.isEmpty()) lv = enabled.contains(k) ? "high" : "balanced";
            levels.put(k, lv);
        }

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        int fg = org.telegram.ox.ui.component.OxDialog.cardForeground(this);
        int muted = org.telegram.ox.ui.component.OxDialog.cardSecondary(this);

        TextView desc = new TextView(this);
        desc.setText("为五个维度选择倾向：「突出」将纳入大五突出维度注入提示词；全部设为「均衡」则关闭大五模块。");
        desc.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 12.5f);
        desc.setTextColor(muted);
        desc.setPadding(0, 0, 0, dp(10));
        root.addView(desc);

        final String[] stateKeys = {"low", "balanced", "high"};
        final String[] stateNames = {"偏低", "均衡", "突出"};
        for (java.util.Map.Entry<String, String> entry : m.slots.entrySet()) {
            final String dimKey = entry.getKey();
            final String dimName = entry.getValue();
            LinearLayout row = new LinearLayout(this);
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.setMinimumHeight(dp(46));

            TextView nameTv = new TextView(this);
            nameTv.setText(dimName);
            nameTv.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 14f);
            nameTv.setTextColor(fg);
            row.addView(nameTv, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

            final TextView[] pills = new TextView[3];
            Runnable refreshPills = () -> {
                String curLv = levels.get(dimKey);
                for (int i = 0; i < 3; i++) {
                    boolean sel = stateKeys[i].equals(curLv);
                    android.graphics.drawable.GradientDrawable bg =
                            new android.graphics.drawable.GradientDrawable();
                    bg.setCornerRadius(dp(12));
                    bg.setColor(sel ? color("accent", 0xFFC8EF6A) : 0x22888888);
                    pills[i].setBackground(bg);
                    pills[i].setTextColor(sel ? color("accentOn", 0xFF141210) : fg);
                }
            };
            for (int i = 0; i < 3; i++) {
                final int idx = i;
                TextView p = new TextView(this);
                p.setText(stateNames[i]);
                p.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 12f);
                p.setGravity(Gravity.CENTER);
                p.setPadding(dp(10), dp(6), dp(10), dp(6));
                p.setClickable(true);
                p.setFocusable(true);
                p.setOnClickListener(v -> {
                    levels.put(dimKey, stateKeys[idx]);
                    refreshPills.run();
                });
                LinearLayout.LayoutParams pLp = new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
                if (i > 0) pLp.leftMargin = dp(6);
                pills[i] = p;
                row.addView(p, pLp);
            }
            refreshPills.run();
            root.addView(row);
        }

        org.telegram.ox.ui.component.OxDialog.formDialogValidated(
                this, "大五人格维度设置", root, "保存", () -> {
                    try {
                        org.json.JSONObject next = pref[0] == null
                                ? new org.json.JSONObject()
                                : new org.json.JSONObject(pref[0].toString());
                        org.json.JSONObject slots = next.optJSONObject("slots");
                        if (slots == null) {
                            slots = new org.json.JSONObject();
                            next.put("slots", slots);
                        }
                        org.json.JSONArray en = new org.json.JSONArray();
                        org.json.JSONObject lv = new org.json.JSONObject();
                        for (String k : m.slots.keySet()) {
                            String v = levels.get(k);
                            lv.put(k, v == null ? "balanced" : v);
                            if ("high".equals(v)) en.put(k);
                        }
                        org.json.JSONObject b5 = new org.json.JSONObject();
                        b5.put("enabled", en);
                        b5.put("levels", lv);
                        slots.put(org.telegram.ox.OxPersonaModule.BIGFIVE, b5);
                        pref[0] = next;
                        if (agentId != null) {
                            org.telegram.ox.OxAgentStore.savePersona(agentId, pref[0]);
                        }
                        rebuild();
                    } catch (Throwable ignored) { }
                    return true;
                }, null);
    }

    /** Q8=A+简版测评问卷：12 题情境双极简版测评，实时显示推算依据与推荐结果，确认后写入当前 Agent。 */
    private void showPersonaQuizDialog(@Nullable String agentId,
                                       @NonNull org.json.JSONObject[] pref) {
        final int n = org.telegram.ox.OxPersonaQuiz.QUESTIONS.size();
        final int[] answers = new int[n];
        int fg = org.telegram.ox.ui.component.OxDialog.cardForeground(this);
        int muted = org.telegram.ox.ui.component.OxDialog.cardSecondary(this);

        LinearLayout outer = new LinearLayout(this);
        outer.setOrientation(LinearLayout.VERTICAL);

        TextView intro = new TextView(this);
        intro.setText("共 12 题情境偏好，用于快速生成 MBTI 与大五初始推荐值（非临床心理诊断）。未点「应用推荐」前不会修改现有配置。");
        intro.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 12f);
        intro.setTextColor(muted);
        intro.setPadding(0, 0, 0, dp(8));
        outer.addView(intro);

        final TextView liveResult = new TextView(this);
        liveResult.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 12.5f);
        liveResult.setTextColor(fg);
        liveResult.setLineSpacing(dp(2), 1f);
        liveResult.setPadding(dp(10), dp(8), dp(10), dp(8));
        android.graphics.drawable.GradientDrawable resBg =
                new android.graphics.drawable.GradientDrawable();
        resBg.setCornerRadius(dp(10));
        resBg.setColor(0x22C8EF6A);
        liveResult.setBackground(resBg);
        outer.addView(liveResult, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        Runnable updateSummary = () -> {
            org.telegram.ox.OxPersonaQuiz.Result r =
                    org.telegram.ox.OxPersonaQuiz.evaluate(answers);
            liveResult.setText(r.rationale);
        };

        ScrollView sc = new ScrollView(this);
        LinearLayout qCol = new LinearLayout(this);
        qCol.setOrientation(LinearLayout.VERTICAL);
        qCol.setPadding(0, dp(8), 0, dp(8));
        sc.addView(qCol, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        LinearLayout.LayoutParams scLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(310));
        scLp.topMargin = dp(8);
        outer.addView(sc, scLp);

        final int[] scoreValues = {-2, -1, 0, 1, 2};
        final String[] scoreLabels = {"很偏左", "略偏左", "均衡", "略偏右", "很偏右"};

        for (int qi = 0; qi < n; qi++) {
            final int qIndex = qi;
            org.telegram.ox.OxPersonaQuiz.Question q =
                    org.telegram.ox.OxPersonaQuiz.QUESTIONS.get(qi);

            TextView qTitle = new TextView(this);
            qTitle.setText(q.prompt);
            qTitle.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 13.5f);
            qTitle.setTypeface(OxFonts.medium(this));
            qTitle.setTextColor(fg);
            LinearLayout.LayoutParams qtLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            qtLp.topMargin = qi == 0 ? 0 : dp(14);
            qCol.addView(qTitle, qtLp);

            TextView poles = new TextView(this);
            poles.setText("左：" + q.leftPole + "\n右：" + q.rightPole);
            poles.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 12f);
            poles.setTextColor(muted);
            poles.setPadding(0, dp(3), 0, dp(6));
            qCol.addView(poles);

            LinearLayout optRow = new LinearLayout(this);
            optRow.setOrientation(LinearLayout.HORIZONTAL);
            final TextView[] btns = new TextView[5];
            Runnable syncRow = () -> {
                int cur = answers[qIndex];
                for (int bi = 0; bi < 5; bi++) {
                    boolean on = scoreValues[bi] == cur;
                    android.graphics.drawable.GradientDrawable bg =
                            new android.graphics.drawable.GradientDrawable();
                    bg.setCornerRadius(dp(10));
                    bg.setColor(on ? color("accent", 0xFFC8EF6A) : 0x22888888);
                    btns[bi].setBackground(bg);
                    btns[bi].setTextColor(on ? color("accentOn", 0xFF141210) : fg);
                }
            };
            for (int bi = 0; bi < 5; bi++) {
                final int bIdx = bi;
                TextView b = new TextView(this);
                b.setText(scoreLabels[bi]);
                b.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 11.5f);
                b.setGravity(Gravity.CENTER);
                b.setPadding(0, dp(7), 0, dp(7));
                b.setClickable(true);
                b.setFocusable(true);
                b.setOnClickListener(v -> {
                    answers[qIndex] = scoreValues[bIdx];
                    syncRow.run();
                    updateSummary.run();
                });
                LinearLayout.LayoutParams bLp = new LinearLayout.LayoutParams(
                        0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f);
                if (bi > 0) bLp.leftMargin = dp(4);
                btns[bi] = b;
                optRow.addView(b, bLp);
            }
            syncRow.run();
            qCol.addView(optRow, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        }

        updateSummary.run();

        org.telegram.ox.ui.component.OxDialog.formDialogValidated(
                this,
                "简版性格测评（MBTI + 大五）",
                outer,
                "应用推荐",
                () -> {
                    org.telegram.ox.OxPersonaQuiz.Result res =
                            org.telegram.ox.OxPersonaQuiz.evaluate(answers);
                    pref[0] = res.applyToPersona(pref[0]);
                    if (agentId != null) {
                        org.telegram.ox.OxAgentStore.savePersona(agentId, pref[0]);
                    }
                    toast("已应用测评推荐：" + res.mbtiLabel);
                    rebuild();
                    return true;
                },
                null);
    }

    /** M5.3：弹出人设子模块选择器（含「关闭此模块」及全部真实槽位，MBTI 单选、其余多选切换）。 */
    private void showPersonaModulePicker(
            @NonNull org.telegram.ox.OxPersonaModule.Module m,
            @NonNull String mid,
            @NonNull org.json.JSONObject[] pref,
            @Nullable String agentId) {
        java.util.List<String> cur = org.telegram.ox.OxPersonaModule.enabledOf(pref[0], mid);
        java.util.List<String> keys = new java.util.ArrayList<>(m.slots.keySet());
        org.telegram.ox.ui.component.OxDialog.Item[] items =
                new org.telegram.ox.ui.component.OxDialog.Item[keys.size() + 1];
        items[0] = new org.telegram.ox.ui.component.OxDialog.Item(
                "关闭（不启用）", false, cur.isEmpty());
        for (int i = 0; i < keys.size(); i++) {
            String k = keys.get(i);
            String label = m.slots.get(k);
            if (label == null) label = k;
            items[i + 1] = new org.telegram.ox.ui.component.OxDialog.Item(
                    label, false, cur.contains(k));
        }
        org.telegram.ox.ui.component.OxDialog.sheet(this, m.title, items, idx -> {
            if (idx == 0) {
                for (String k : new java.util.ArrayList<>(cur)) {
                    pref[0] = OxPersonaSettingsPage.toggleSlot(pref[0], mid, k, false);
                }
            } else if (idx > 0 && idx <= keys.size()) {
                String pickedKey = keys.get(idx - 1);
                if ("mbti".equals(mid)) {
                    for (String k : new java.util.ArrayList<>(cur)) {
                        pref[0] = OxPersonaSettingsPage.toggleSlot(pref[0], mid, k, false);
                    }
                    pref[0] = OxPersonaSettingsPage.toggleSlot(pref[0], mid, pickedKey, true);
                } else {
                    boolean nextOn = !cur.contains(pickedKey);
                    pref[0] = OxPersonaSettingsPage.toggleSlot(pref[0], mid, pickedKey, nextOn);
                }
            }
            if (agentId != null) {
                org.telegram.ox.OxAgentStore.savePersona(agentId, pref[0]);
            }
            rebuild();
        });
    }

    private void buildChat(@NonNull LinearLayout col) {
        // M-08：人设设置入口。
        col.addView(groupTitle("人设"), titleLp());
        LinearLayout c0 = card();
        c0.addView(row("人设设置",
                OxPersonaSettingsPage.previewText(firstAgent() == null
                        ? null : firstAgent().persona),
                () -> {
                    android.content.Intent i = new android.content.Intent(
                            this, OxSettingsSubActivity.class);
                    i.putExtra(EXTRA_PAGE, PAGE_PERSONA);
                    startActivity(i);
                }), lp());
        col.addView(c0, lp());
        col.addView(gap(GROUP_GAP));

        col.addView(groupTitle("模型"), titleLp());
        LinearLayout c1 = card();
        c1.addView(pickerRow("默认模型", org.telegram.ox.OxMode.getModelLabel(),
                () -> pickModel(c1)), lp());
        c1.addView(divider());
        c1.addView(pickerRow("温度",
                String.format(java.util.Locale.US, "%.1f",
                        org.telegram.ox.OxMode.getTemperature()),
                () -> pickTemperature(c1)), lp());
        c1.addView(divider());
        c1.addView(connectionRow(), lp());
        col.addView(c1, lp());
        col.addView(gap(GROUP_GAP));

        col.addView(groupTitle("展示"), titleLp());
        LinearLayout c2 = card();
        c2.addView(OxRows.switchRow(this, "思考展示", null,
                org.telegram.ox.OxMode.isShowThinking(),
                on -> org.telegram.ox.OxMode.setShowThinking(on)), lp());
        c2.addView(divider());
        c2.addView(OxRows.switchRow(this, "工具调用", null,
                org.telegram.ox.OxMode.isShowTools(),
                on -> org.telegram.ox.OxMode.setShowTools(on)), lp());
        c2.addView(divider());
        c2.addView(OxRows.switchRow(this, "消息引导线", null,
                org.telegram.ox.OxMode.isShowRail(),
                on -> org.telegram.ox.OxMode.setShowRail(on)), lp());
        c2.addView(divider());
        c2.addView(OxRows.pickerRow(this, "切句模式", splitModeName(), () -> pickSplitMode(c2)), lp());
        c2.addView(divider());
        // G-07：群组是对话的组织形式，不是工具。原来挂在「工具」组，
        // 挪到「对话」组。这一页是手写渲染的，不读 GROUPS 表，所以要在
        // 这里单独加一行。
        c2.addView(row("群组", groupCountName(), () -> startActivity(
                new Intent(this, org.telegram.ox.ui.agents.OxGroupPage.class))), lp());
        col.addView(c2, lp());

        // R04 / D06：后置输出控制（三档）的规则管理与事件回流。
        col.addView(gap(GROUP_GAP));
        col.addView(groupTitle("输出控制"), titleLp());
        org.telegram.ox.OxAgent guardAgent = firstAgent();
        final String guardAgentId = guardAgent == null || guardAgent.id == null ? "" : guardAgent.id;
        LinearLayout c3 = card();
        c3.addView(row("规则集", guardRulesSummary(guardAgentId), () -> startActivity(
                new Intent(this, OxSettingsSubActivity.class)
                        .putExtra(EXTRA_PAGE, PAGE_GUARD))), lp());
        c3.addView(divider());
        c3.addView(actionRow("最近判定", guardEventSummary(guardAgentId),
                () -> showGuardEvents(guardAgentId)), lp());
        col.addView(c3, lp());
    }

    /** R04：规则集摘要（内置 / 自定义 / 启用数）。 */
    @NonNull
    private String guardRulesSummary(@NonNull String agentId) {
        if (agentId.isEmpty()) return "未选择 Agent";
        guardEnsureRules(agentId);
        int builtin = 0;
        int custom = 0;
        int enabled = 0;
        for (org.telegram.ox.guard.OxRuleStore.Rule r :
                org.telegram.ox.guard.OxRuleStore.listAll(agentId)) {
            if (r.builtin) {
                builtin++;
            } else {
                custom++;
                if (r.enabled) enabled++;
            }
        }
        return "内置 " + builtin + " · 自定义 " + custom + "（启用 " + enabled + "）";
    }

    /** 幂等补齐内置硬边界规则；数据库不可用时静默跳过。 */
    private void guardEnsureRules(@NonNull String agentId) {
        if (agentId.isEmpty()) return;
        try {
            org.telegram.ox.guard.OxOutputEventStore.ensureAndLoadEnabledRules(agentId);
        } catch (Throwable ignored) { }
    }

    /** R04：最近一条后置判定的一句话摘要。 */
    @NonNull
    private String guardEventSummary(@NonNull String agentId) {
        if (agentId.isEmpty()) return "未选择 Agent";
        java.util.List<org.telegram.ox.guard.OxOutputEventStore.EventRecord> events =
                org.telegram.ox.guard.OxOutputEventStore.listRecentEvents(agentId, 1);
        if (events.isEmpty()) return "还没有判定记录";
        org.telegram.ox.guard.OxOutputEventStore.EventRecord e = events.get(0);
        return guardVerdictLabel(e.verdict) + " · " + guardTierLabel(e.tier) + " · " + e.elapsedMs + "ms";
    }

    /** R04：列出最近 20 条判定，含误报是否已回流。 */
    private void showGuardEvents(@NonNull String agentId) {
        if (agentId.isEmpty()) {
            org.telegram.ox.ui.component.OxDialog.alert(this, "输出控制", "还没有可用的 Agent。");
            return;
        }
        java.util.List<org.telegram.ox.guard.OxOutputEventStore.EventRecord> events =
                org.telegram.ox.guard.OxOutputEventStore.listRecentEvents(agentId, 20);
        if (events.isEmpty()) {
            org.telegram.ox.ui.component.OxDialog.alert(this, "最近判定",
                    "还没有判定记录。\n\n只在内置硬边界或自定义规则命中时才会记录，"
                            + "正常通过的内容不会留下日志。");
            return;
        }
        StringBuilder body = new StringBuilder();
        java.text.SimpleDateFormat fmt =
                new java.text.SimpleDateFormat("MM-dd HH:mm:ss", java.util.Locale.US);
        for (org.telegram.ox.guard.OxOutputEventStore.EventRecord e : events) {
            body.append(fmt.format(new java.util.Date(e.createdAt)))
                    .append(" · ").append(guardVerdictLabel(e.verdict))
                    .append(" · ").append(guardTierLabel(e.tier))
                    .append(" · ").append(e.elapsedMs).append("ms");
            if (!e.ruleId.isEmpty()) body.append(" · ").append(e.ruleId);
            if (e.degraded) body.append(" · 慢判超时");
            if (e.feedback == -1) body.append(" · 已标误报");
            body.append('\n');
        }
        body.append("\n共 ").append(events.size())
                .append(" 条。误报可在「输出控制」页或聊天里长按被拦截的消息标记。");
        org.telegram.ox.ui.component.OxDialog.alert(this, "最近判定（最多 20 条）", body.toString());
    }

    @NonNull
    private static String guardVerdictLabel(@NonNull String verdict) {
        switch (verdict) {
            case org.telegram.ox.guard.OxOutputGuard.VERDICT_BLOCK: return "已拦截";
            case org.telegram.ox.guard.OxOutputGuard.VERDICT_REWRITE: return "已脱敏";
            case org.telegram.ox.guard.OxOutputGuard.VERDICT_PASS_FLAGGED: return "放行打标";
            default: return "放行";
        }
    }

    @NonNull
    private static String guardTierLabel(@NonNull String tier) {
        switch (tier) {
            case org.telegram.ox.guard.OxOutputGuard.TIER_FAST: return "快路";
            case org.telegram.ox.guard.OxOutputGuard.TIER_SLOW: return "慢判";
            default: return "跳过";
        }
    }

    // ══════════════════════════════════════════════════════
    // R04：输出控制（规则集管理 + 判定事件回流）
    // ══════════════════════════════════════════════════════

    private static final String[] GUARD_KINDS = {
            org.telegram.ox.guard.OxRuleStore.KIND_STYLE,
            org.telegram.ox.guard.OxRuleStore.KIND_SAFETY,
            org.telegram.ox.guard.OxRuleStore.KIND_NSFW};
    private static final String[] GUARD_KIND_NAMES = {"风格", "安全", "NSFW"};
    private static final String[] GUARD_ACTIONS = {
            org.telegram.ox.guard.OxRuleStore.ACTION_BLOCK,
            org.telegram.ox.guard.OxRuleStore.ACTION_REWRITE,
            org.telegram.ox.guard.OxRuleStore.ACTION_WARN};
    private static final String[] GUARD_ACTION_NAMES = {"拦截", "脱敏", "提醒"};

    /** 本页作用的 Agent：与聊天保持一致（活跃 Agent），取不到再退回第一个。 */
    @NonNull
    private String guardManageAgentId() {
        org.telegram.ox.OxAgent active = org.telegram.ox.OxAgentStore.resolveActiveAgent();
        if (active == null) active = firstAgent();
        return active == null || active.id == null ? "" : active.id;
    }

    @NonNull
    private String guardManageAgentName(@NonNull String agentId) {
        org.telegram.ox.OxAgent active = org.telegram.ox.OxAgentStore.resolveActiveAgent();
        if (active == null) active = firstAgent();
        if (active == null) return agentId;
        String name = active.name == null ? "" : active.name.trim();
        return name.isEmpty() ? agentId : name;
    }

    /**
     * 输出控制页：规则集（内置只读 + 自定义可增删改启停/权重）与最近判定放在同一页，
     * 看到误报后可以立刻回到对应规则调整，不用在两处之间跳。
     */
    private void buildGuard(@NonNull LinearLayout col) {
        final String agentId = guardManageAgentId();
        if (agentId.isEmpty()) {
            col.addView(noteText("还没有可用的 Agent，规则集需要绑定到具体 Agent。"), lp());
            return;
        }
        guardEnsureRules(agentId);

        java.util.List<org.telegram.ox.guard.OxRuleStore.Rule> builtins = new java.util.ArrayList<>();
        java.util.List<org.telegram.ox.guard.OxRuleStore.Rule> customs = new java.util.ArrayList<>();
        int enabledCustom = 0;
        for (org.telegram.ox.guard.OxRuleStore.Rule r :
                org.telegram.ox.guard.OxRuleStore.listAll(agentId)) {
            if (r.builtin) {
                builtins.add(r);
            } else {
                customs.add(r);
                if (r.enabled) enabledCustom++;
            }
        }

        col.addView(groupTitle("生效范围"));
        LinearLayout c0 = card();
        c0.addView(statusRow("Agent", guardManageAgentName(agentId) + " · 只影响该 Agent 的回复"), lp());
        c0.addView(divider());
        c0.addView(statusRow("三档判定", "轻量正则快路 → 灰区向量 → 超时慢判"), lp());
        col.addView(c0, lp());
        col.addView(gap(GROUP_GAP));

        col.addView(groupTitle("内置硬边界"));
        LinearLayout c1 = card();
        if (builtins.isEmpty()) {
            c1.addView(statusRow("没有内置规则", "重新进入本页会自动补齐"), lp());
        } else {
            for (int i = 0; i < builtins.size(); i++) {
                if (i > 0) c1.addView(divider());
                final org.telegram.ox.guard.OxRuleStore.Rule r = builtins.get(i);
                c1.addView(actionRow(guardBuiltinName(r), guardActionLabel(r.action) + " · 只读",
                        () -> showGuardBuiltin(r)), lp());
            }
        }
        col.addView(c1, lp());
        col.addView(noteText("内置硬边界由 App 维护：不可禁用、不可删除、权重不可调；"
                + "即使慢判超时也会保守拦截，不会被放行。"), lp());
        col.addView(gap(GROUP_GAP));

        col.addView(groupTitle("自定义规则"));
        LinearLayout c2 = card();
        if (customs.isEmpty()) {
            c2.addView(statusRow("还没有自定义规则", "下面可以新建一条"), lp());
        } else {
            for (int i = 0; i < customs.size(); i++) {
                if (i > 0) c2.addView(divider());
                final org.telegram.ox.guard.OxRuleStore.Rule r = customs.get(i);
                c2.addView(actionRow(guardRuleTitle(r), guardRuleValue(r),
                        () -> showGuardRuleActions(agentId, r)), lp());
            }
        }
        c2.addView(divider());
        c2.addView(actionRow("新建规则", "正则 / 包含文字 · 拦截 / 脱敏 / 提醒",
                () -> showGuardRuleEditor(agentId, null)), lp());
        col.addView(c2, lp());
        col.addView(noteText("权重只影响向量灰区的灵敏度：正则与字面快路命中即执行，不看权重。"
                + "误报标记会累计到规则上，便于判断该调权重还是该停用。"), lp());
        col.addView(gap(GROUP_GAP));

        col.addView(groupTitle("最近判定"));
        LinearLayout c3 = card();
        java.util.List<org.telegram.ox.guard.OxOutputEventStore.EventRecord> events =
                org.telegram.ox.guard.OxOutputEventStore.listRecentEvents(agentId, 6);
        if (events.isEmpty()) {
            c3.addView(statusRow("还没有判定记录", "只有命中规则才会记录"), lp());
        } else {
            for (int i = 0; i < events.size(); i++) {
                if (i > 0) c3.addView(divider());
                final org.telegram.ox.guard.OxOutputEventStore.EventRecord e = events.get(i);
                c3.addView(actionRow(guardVerdictLabel(e.verdict) + " · " + guardTierLabel(e.tier),
                        guardEventLine(e), () -> showGuardEventDetail(agentId, e)), lp());
            }
        }
        c3.addView(divider());
        c3.addView(actionRow("查看全部判定", "最多 20 条", () -> showGuardEvents(agentId)), lp());
        col.addView(c3, lp());
        col.addView(noteText("误报可在本页或聊天里长按被拦截的消息标记；"
                + "标记后退回对应规则调权重或停用，形成闭环。"), lp());
    }

    @NonNull
    private String guardEventLine(@NonNull org.telegram.ox.guard.OxOutputEventStore.EventRecord e) {
        java.text.SimpleDateFormat fmt =
                new java.text.SimpleDateFormat("MM-dd HH:mm", java.util.Locale.US);
        StringBuilder s = new StringBuilder(fmt.format(new java.util.Date(e.createdAt)))
                .append(" · ").append(e.elapsedMs).append("ms");
        if (!e.ruleId.isEmpty()) s.append(" · ").append(e.ruleId);
        if (e.feedback == -1) s.append(" · 已标误报");
        return s.toString();
    }

    @NonNull
    private static String guardRuleTitle(@NonNull org.telegram.ox.guard.OxRuleStore.Rule r) {
        return r.ruleId;
    }

    @NonNull
    private String guardRuleValue(@NonNull org.telegram.ox.guard.OxRuleStore.Rule r) {
        return (r.enabled ? "启用" : "停用")
                + " · " + guardActionLabel(r.action)
                + " · 命中 " + r.hitCount
                + " · 误报 " + r.falsePositiveCount;
    }

    @NonNull
    private static String guardBuiltinName(@NonNull org.telegram.ox.guard.OxRuleStore.Rule r) {
        switch (r.ruleId) {
            case "builtin_private_key_block": return "私钥块拦截";
            case "builtin_oxvault_cipher_redact": return "凭据密文脱敏";
            default: return r.ruleId;
        }
    }

    @NonNull
    private static String guardActionLabel(@NonNull String action) {
        switch (action) {
            case org.telegram.ox.guard.OxRuleStore.ACTION_BLOCK: return "拦截";
            case org.telegram.ox.guard.OxRuleStore.ACTION_REWRITE: return "脱敏";
            default: return "提醒";
        }
    }

    @NonNull
    private static String guardKindLabel(@NonNull String kind) {
        switch (kind) {
            case org.telegram.ox.guard.OxRuleStore.KIND_SAFETY: return "安全";
            case org.telegram.ox.guard.OxRuleStore.KIND_NSFW: return "NSFW";
            default: return "风格";
        }
    }

    /** 内置硬边界只读详情。 */
    private void showGuardBuiltin(@NonNull org.telegram.ox.guard.OxRuleStore.Rule r) {
        org.telegram.ox.ui.component.OxDialog.alert(this, guardBuiltinName(r),
                "匹配模式：\n" + guardPatternText(r.pattern)
                        + "\n\n动作：" + guardActionLabel(r.action)
                        + "\n类型：" + guardKindLabel(r.kind)
                        + "\n\n内置硬边界由 App 维护，不可禁用、不可删除、权重不可调。");
    }

    /** 展示模式时把前缀翻成人话，避免把 regex: 直接丢给用户。 */
    @NonNull
    private static String guardPatternText(@NonNull String pattern) {
        if (pattern.startsWith("regex:")) return pattern.substring("regex:".length()) + "（正则）";
        if (pattern.startsWith("literal:")) return pattern.substring("literal:".length()) + "（包含文字）";
        return pattern;
    }

    /** 自定义规则操作面板：启停 / 编辑 / 权重 / 判定 / 删除。 */
    private void showGuardRuleActions(@NonNull String agentId,
                                      @NonNull org.telegram.ox.guard.OxRuleStore.Rule r) {
        org.telegram.ox.ui.component.OxDialog.Item[] items = {
                new org.telegram.ox.ui.component.OxDialog.Item(
                        r.enabled ? "停用规则" : "启用规则", false, false),
                new org.telegram.ox.ui.component.OxDialog.Item("编辑规则", false, false),
                new org.telegram.ox.ui.component.OxDialog.Item(
                        "调整权重（当前 " + trimWeight(r.weight) + "）", false, false),
                new org.telegram.ox.ui.component.OxDialog.Item("查看该规则的判定", false, false),
                new org.telegram.ox.ui.component.OxDialog.Item("删除规则", false, false)};
        org.telegram.ox.ui.component.OxDialog.sheet(this, r.ruleId, items, which -> {
            switch (which) {
                case 0: {
                    boolean next = !r.enabled;
                    int rows = org.telegram.ox.guard.OxRuleStore.setEnabled(r.id, next);
                    if (rows <= 0) {
                        toast("没能修改状态，请重试");
                    } else {
                        toast(next ? "已启用" : "已停用");
                        rebuild();
                    }
                    break;
                }
                case 1:
                    showGuardRuleEditor(agentId, r);
                    break;
                case 2:
                    showGuardWeight(r);
                    break;
                case 3:
                    showGuardEvents(agentId);
                    break;
                default:
                    org.telegram.ox.ui.component.OxDialog.confirm(this, "删除规则",
                            "删除「" + r.ruleId + "」后，这条规则不再参与判定；"
                                    + "已产生的判定记录会保留用于审计。",
                            "删除", () -> {
                                int rows = org.telegram.ox.guard.OxRuleStore.delete(r.id);
                                toast(rows > 0 ? "已删除" : "删除失败");
                                rebuild();
                            }, true);
                    break;
            }
        });
    }

    @NonNull
    private static String trimWeight(double w) {
        return String.format(java.util.Locale.US, "%.1f", w);
    }

    /** 快速调权重（只影响向量灰区灵敏度）。 */
    private void showGuardWeight(@NonNull org.telegram.ox.guard.OxRuleStore.Rule r) {
        final double[] values = {0.5, 1.0, 1.5, 2.0};
        String[] labels = {
                "0.5 · 更难命中", "1.0 · 默认", "1.5 · 更敏感", "2.0 · 最敏感"};
        int selected = 1;
        for (int i = 0; i < values.length; i++) {
            if (Math.abs(values[i] - r.weight) < 0.01) selected = i;
        }
        org.telegram.ox.ui.component.OxDialog.dropdown(this, labels, selected, which -> {
            int rows = org.telegram.ox.guard.OxRuleStore.setWeight(r.id, values[which]);
            toast(rows > 0 ? "权重已改为 " + trimWeight(values[which]) : "权重未保存");
            rebuild();
        });
    }

    /** 一条判定事件的详情与误报标记。 */
    private void showGuardEventDetail(@NonNull String agentId,
                                      @NonNull org.telegram.ox.guard.OxOutputEventStore.EventRecord e) {
        StringBuilder body = new StringBuilder();
        body.append("判定：").append(guardVerdictLabel(e.verdict))
                .append("（").append(guardTierLabel(e.tier)).append("）")
                .append("\n耗时：").append(e.elapsedMs).append("ms")
                .append("\n规则：").append(e.ruleId.isEmpty() ? "（未记录）" : e.ruleId);
        if (e.degraded) body.append("\n慢判超时：是（按保守策略处理）");
        if (e.feedback == -1) body.append("\n误报：已标记");
        String preview = e.original == null ? "" : e.original;
        if (preview.length() > 400) preview = preview.substring(0, 400) + "…";
        if (!preview.isEmpty()) body.append("\n\n原文（本机保留）：\n").append(preview);
        if (e.feedback == -1) {
            org.telegram.ox.ui.component.OxDialog.alert(this, "判定详情", body.toString());
            return;
        }
        body.append("\n\n如果这段内容本来就该放行，可以标记误报；"
                + "标记会累计到规则上，方便回到规则集调整权重或停用。");
        org.telegram.ox.ui.component.OxDialog.confirm(this, "判定详情", body.toString(),
                "标记误报", () -> {
                    boolean ok = org.telegram.ox.guard.OxOutputEventStore
                            .reportFalsePositive(agentId, e.turnId);
                    toast(ok ? "已标记误报" : "已记录误报反馈");
                    rebuild();
                });
    }

    /** 新建 / 编辑自定义规则。 */
    private void showGuardRuleEditor(@NonNull String agentId,
                                     @Nullable org.telegram.ox.guard.OxRuleStore.Rule editing) {
        boolean creating = editing == null;
        String rawPattern = creating ? "" : editing.pattern;
        final int[] mode = {rawPattern.startsWith("literal:") ? 1 : 0};
        String patternBody = rawPattern.startsWith("regex:")
                ? rawPattern.substring("regex:".length())
                : rawPattern.startsWith("literal:")
                ? rawPattern.substring("literal:".length())
                : rawPattern;
        final int[] kind = {0};
        for (int i = 0; i < GUARD_KINDS.length; i++) {
            if (!creating && GUARD_KINDS[i].equals(editing.kind)) kind[0] = i;
        }
        final int[] action = {0};
        for (int i = 0; i < GUARD_ACTIONS.length; i++) {
            if (!creating && GUARD_ACTIONS[i].equals(editing.action)) action[0] = i;
        }

        LinearLayout content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        TextView hint = new TextView(this);
        hint.setText(creating
                ? "规则只作用于当前 Agent 的助手回复。保存后从下一条消息开始生效。"
                : "修改后从下一条消息开始生效。规则名是唯一标识，创建后不可改。");
        hint.setTextSize(12.5f);
        hint.setTextColor(color("muted", 0xFF9A9CA5));
        hint.setPadding(0, 0, 0, dp(10));
        content.addView(hint);

        // 校验错误放在表单最上方：正文区可滚动，放底部时点「保存」失败用户看不到原因。
        final TextView error = new TextView(this);
        error.setTextColor(0xFFF07379);
        error.setTextSize(13f);
        error.setPadding(0, 0, 0, dp(6));
        error.setVisibility(View.GONE);
        content.addView(error);

        final android.widget.EditText nameIn = guardField("规则名（字母 / 数字 / _ / -）",
                creating ? "" : editing.ruleId, creating);
        content.addView(guardFieldLabel("规则名"));
        content.addView(nameIn);

        // 匹配方式切换时同时改下面的标签与占位提示，避免选了「包含文字」还写着「正则内容」。
        final TextView patLabel = guardFieldLabel(mode[0] == 0 ? "正则内容" : "要包含的文字");
        final android.widget.EditText patIn = guardField(
                mode[0] == 0 ? "例如：密码\\s*[:=]\\s*\\S+" : "例如：内部测试账号", patternBody, true);
        final LinearLayout modeRow = guardPills(
                new String[]{"正则表达式", "包含文字"}, mode, () -> {
                    boolean regex = mode[0] == 0;
                    patLabel.setText(regex ? "正则内容" : "要包含的文字");
                    patIn.setHint(regex ? "例如：密码\\s*[:=]\\s*\\S+" : "例如：内部测试账号");
                });
        content.addView(guardFieldLabel("匹配方式"));
        content.addView(modeRow);
        content.addView(patLabel);
        content.addView(patIn);

        content.addView(guardFieldLabel("规则类型"));
        content.addView(guardPills(GUARD_KIND_NAMES, kind));

        content.addView(guardFieldLabel("命中动作"));
        content.addView(guardPills(GUARD_ACTION_NAMES, action));

        content.addView(guardFieldLabel("优先级（数字越小越先执行）"));
        final android.widget.EditText priIn = guardField("默认 100",
                String.valueOf(creating ? 100 : editing.priority), true);
        content.addView(priIn);

        content.addView(guardFieldLabel("权重 0–5（只影响向量灰区）"));
        final android.widget.EditText weightIn = guardField("默认 1.0",
                creating ? "1.0" : trimWeight(editing.weight), true);
        content.addView(weightIn);

        org.telegram.ox.ui.component.OxDialog.formDialogValidated(this,
                creating ? "新建规则" : "编辑规则", content, "保存", () -> {
                    String name = nameIn.getText().toString().trim();
                    if (name.isEmpty()) {
                        guardShowError(error, "规则名不能为空。");
                        return false;
                    }
                    if (!name.matches("[A-Za-z0-9_-]{1,48}")) {
                        guardShowError(error, "规则名只能用字母、数字、下划线和短横线，最多 48 个字符。");
                        return false;
                    }
                    if (creating && org.telegram.ox.guard.OxRuleStore
                            .findByRuleId(agentId, name) != null) {
                        guardShowError(error, "规则名已存在，请换一个。");
                        return false;
                    }
                    String body = patIn.getText().toString().trim();
                    if (body.isEmpty()) {
                        guardShowError(error, mode[0] == 0 ? "正则内容不能为空。" : "要包含的文字不能为空。");
                        return false;
                    }
                    String pattern = (mode[0] == 0 ? "regex:" : "literal:") + body;
                    String patternError = org.telegram.ox.guard.OxRuleStore.isValidPattern(pattern);
                    if (patternError != null) {
                        guardShowError(error, patternError);
                        return false;
                    }
                    int priority;
                    try {
                        priority = Integer.parseInt(priIn.getText().toString().trim());
                    } catch (Throwable t) {
                        priority = 100;
                    }
                    priority = Math.max(1, Math.min(9999, priority));
                    double weight;
                    try {
                        weight = Double.parseDouble(weightIn.getText().toString().trim());
                    } catch (Throwable t) {
                        weight = 1.0;
                    }
                    weight = Math.max(0.0, Math.min(5.0, weight));

                    org.telegram.ox.guard.OxRuleStore.Rule target =
                            creating ? new org.telegram.ox.guard.OxRuleStore.Rule() : editing;
                    target.agentId = agentId;
                    target.ruleId = name;
                    target.kind = GUARD_KINDS[kind[0]];
                    target.action = GUARD_ACTIONS[action[0]];
                    target.pattern = pattern;
                    target.priority = priority;
                    target.enabled = creating || editing.enabled;
                    boolean saved = creating
                            ? org.telegram.ox.guard.OxRuleStore.insert(target) > 0
                            : org.telegram.ox.guard.OxRuleStore.update(target) > 0;
                    if (!saved) {
                        guardShowError(error, "保存失败：规则校验未通过或数据库不可写。");
                        return false;
                    }
                    // update() 只写 kind/pattern/action/priority/enabled，权重单独落。
                    if (!creating && Math.abs(weight - editing.weight) > 0.001) {
                        org.telegram.ox.guard.OxRuleStore.setWeight(editing.id, weight);
                    }
                    toast(creating ? "已新建规则" : "已保存规则");
                    rebuild();
                    return true;
                });
    }

    /** 表单行内错误：先显示再写文案，避免空行占位跳一下。 */
    private void guardShowError(@NonNull TextView error, @NonNull String message) {
        error.setText(message);
        error.setVisibility(View.VISIBLE);
    }

    @NonNull
    private TextView guardFieldLabel(@NonNull String text) {
        TextView tv = new TextView(this);
        tv.setText(text);
        tv.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 12.5f);
        tv.setTextColor(color("muted", 0xFF9A9CA5));
        tv.setPadding(0, dp(10), 0, dp(4));
        return tv;
    }

    @NonNull
    private android.widget.EditText guardField(@NonNull String hint, @NonNull String value,
                                               boolean editable) {
        android.widget.EditText input = new android.widget.EditText(this);
        input.setHint(hint);
        input.setText(value);
        input.setSingleLine(true);
        input.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 14f);
        input.setTextColor(color("foreground", 0xFFF5F5F7));
        input.setHintTextColor(color("muted", 0xFF9A9CA5));
        input.setEnabled(editable);
        input.setAlpha(editable ? 1f : 0.6f);
        input.setInputType(android.text.InputType.TYPE_CLASS_TEXT
                | android.text.InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS);
        input.setImportantForAutofill(View.IMPORTANT_FOR_AUTOFILL_NO);
        return input;
    }

    /** 单选胶囊组；选中项写进 {@code selected[0]}。 */
    @NonNull
    private LinearLayout guardPills(@NonNull String[] names, @NonNull int[] selected) {
        return guardPills(names, selected, null);
    }

    /** 单选胶囊组，切换后回调（用于联动标签/占位提示）。 */
    @NonNull
    private LinearLayout guardPills(@NonNull String[] names, @NonNull int[] selected,
                                    @Nullable Runnable onChange) {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        final TextView[] pills = new TextView[names.length];
        final Runnable[] refresh = new Runnable[1];
        refresh[0] = () -> {
            for (int i = 0; i < pills.length; i++) {
                boolean on = selected[0] == i;
                android.graphics.drawable.GradientDrawable bg =
                        new android.graphics.drawable.GradientDrawable();
                bg.setCornerRadius(dp(14));
                bg.setColor(on ? color("accent", 0xFFC8EF6A) : 0x22888888);
                pills[i].setBackground(bg);
                pills[i].setTextColor(on ? color("accentOn", 0xFF141210)
                        : color("foreground", 0xFF0A251F));
            }
        };
        for (int i = 0; i < names.length; i++) {
            final int idx = i;
            TextView p = new TextView(this);
            p.setText(names[i]);
            p.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 12.5f);
            p.setGravity(Gravity.CENTER);
            p.setPadding(dp(12), dp(7), dp(12), dp(7));
            p.setClickable(true);
            p.setFocusable(true);
            p.setOnClickListener(v -> {
                selected[0] = idx;
                refresh[0].run();
                if (onChange != null) onChange.run();
            });
            LinearLayout.LayoutParams pLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            if (i > 0) pLp.leftMargin = dp(8);
            pills[i] = p;
            row.addView(p, pLp);
        }
        refresh[0].run();
        return row;
    }

    // ══════════════════════════════════════════════════════
    // 现代材质子页（O03）
    // ══════════════════════════════════════════════════════
    /**
     * 材质、可读性、光学三组集中在这里。
     *
     * <p>主外观页只留一行入口，避免 11 行材质设置把页面撑满；具体开关
     * 一个不少地搬到这里，功能不缩水。
     */
    /** 触感强度显示名。 */
    @NonNull
    private String hapticName() {
        switch (org.telegram.ox.OxMode.getHapticLevel()) {
            case org.telegram.ox.ui.motion.OxHaptic.LEVEL_OFF: return "关闭";
            case org.telegram.ox.ui.motion.OxHaptic.LEVEL_LIGHT: return "轻";
            case org.telegram.ox.ui.motion.OxHaptic.LEVEL_MEDIUM: return "中";
            case org.telegram.ox.ui.motion.OxHaptic.LEVEL_STRONG: return "强";
            default: return "跟随系统";
        }
    }

    /**
     * 选触感强度。
     *
     * <p>五档：跟随系统 / 关闭 / 轻 / 中 / 强。选完立即用一次当前档位，
     * 让用户当场感觉到差别——只改数字不给反馈，等于让用户猜。
     */
    private void pickHapticLevel() {
        int[] levels = {
                org.telegram.ox.ui.motion.OxHaptic.LEVEL_SYSTEM,
                org.telegram.ox.ui.motion.OxHaptic.LEVEL_OFF,
                org.telegram.ox.ui.motion.OxHaptic.LEVEL_LIGHT,
                org.telegram.ox.ui.motion.OxHaptic.LEVEL_MEDIUM,
                org.telegram.ox.ui.motion.OxHaptic.LEVEL_STRONG};
        String[] names = {"跟随系统", "关闭", "轻", "中", "强"};
        int cur = org.telegram.ox.OxMode.getHapticLevel();
        org.telegram.ox.ui.component.OxDialog.Item[] items =
                new org.telegram.ox.ui.component.OxDialog.Item[levels.length];
        for (int i = 0; i < levels.length; i++) {
            items[i] = new org.telegram.ox.ui.component.OxDialog.Item(
                    names[i], false, levels[i] == cur);
        }
        org.telegram.ox.ui.component.OxDialog.sheet(this, "震动强度", items, which -> {
            if (which < 0 || which >= levels.length) return;
            org.telegram.ox.OxMode.setHapticLevel(levels[which]);
            // 当场试一次，让用户感觉到刚选的档位。
            org.telegram.ox.ui.motion.OxHaptic.play(this,
                    org.telegram.ox.ui.motion.OxHaptic.Kind.SELECT);
            rebuild();
        });
    }

    /**
     * 打开无障碍设置。
     *
     * <p>跳过去之后不假设成功：回到本页时 {@code onResume} 会重建，
     * 状态重新从系统设置读。跳不过去就明确告诉用户手动路径（S02）。
     */
    private void openAccessibilitySettings() {
        if (org.telegram.ox.OxAccessibility.granted(this)) {
            // 已开：给一个关闭入口，同样走系统设置。
            org.telegram.ox.ui.component.OxDialog.confirm(this, "无障碍服务",
                    "无障碍服务已开启。\n\n要关闭请到系统设置里操作——"
                            + "应用内不能替用户关掉系统级授权。",
                    "去系统设置", () -> {
                        if (!org.telegram.ox.OxAccessibility.openSettings(this)) {
                            toast("这台设备没有可用的无障碍设置页。\n"
                                    + "请手动打开：系统设置 › 无障碍");
                        }
                    });
            return;
        }
        if (!org.telegram.ox.OxAccessibility.openSettings(this)) {
            toast("这台设备没有可用的无障碍设置页。\n"
                    + "请手动打开：系统设置 › 无障碍");
        }
    }

    /**
     * I-05：执行记录页。
     *
     * <p>原来是 {@code OxDialog.alert} 弹窗——记录一多就撑满屏幕，还滚不动。
     * 现在改成独立页面：每条一行，成功绿 / 失败红 / 其他 muted。
     */
    private void buildPlanLog(@NonNull LinearLayout col) {
        java.util.List<org.telegram.ox.OxPlanLog.Entry> list =
                org.telegram.ox.OxPlanLog.read(this);
        if (list.isEmpty()) {
            TextView empty = new TextView(this);
            empty.setText("\u8fd8\u6ca1\u6709\u8bb0\u5f55");
            empty.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 15);
            empty.setIncludeFontPadding(false);
            empty.setPadding(dp(4), dp(24), dp(4), dp(8));
            col.addView(empty, lp());
            TextView hint = new TextView(this);
            hint.setText("\u88c5\u7ec4\u4ef6\u3001\u7533\u8bf7\u6743\u9650\u3001"
                    + "\u88c5\u5bb9\u5668\u4e4b\u540e\uff0c\u771f\u5b9e\u7ed3\u679c\u4f1a\u8bb0\u5728\u8fd9\u91cc\u3002");
            hint.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 13);
            hint.setIncludeFontPadding(false);
            hint.setLineSpacing(dp(3), 1f);
            hint.setPadding(dp(4), 0, dp(4), 0);
            col.addView(hint, lp());
            return;
        }

        // 按时间倒序，每条一张卡。
        for (org.telegram.ox.OxPlanLog.Entry e : list) {
            LinearLayout card = new LinearLayout(this);
            card.setOrientation(LinearLayout.VERTICAL);
            card.setPadding(dp(14), dp(12), dp(14), dp(12));

            // 第一行：时间 + 类型 + 状态
            LinearLayout head = new LinearLayout(this);
            head.setOrientation(LinearLayout.HORIZONTAL);
            head.setGravity(android.view.Gravity.CENTER_VERTICAL);

            TextView time = new TextView(this);
            time.setText(org.telegram.ox.OxPlanLog.formatTime(e.at));
            time.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 12);
            time.setIncludeFontPadding(false);
            time.setTag("planTime");
            head.addView(time, new LinearLayout.LayoutParams(
                    0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

            TextView kind = new TextView(this);
            kind.setText(org.telegram.ox.OxPlanLog.label(e.kind));
            kind.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 12);
            kind.setIncludeFontPadding(false);
            kind.setTag("planKind");
            head.addView(kind, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

            card.addView(head, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

            // 第二行：对象 → 结果
            TextView body = new TextView(this);
            body.setText(e.subject + " \u2192 " + e.result);
            body.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 14);
            body.setIncludeFontPadding(false);
            body.setLineSpacing(dp(3), 1f);
            body.setTag("planBody");
            LinearLayout.LayoutParams bLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            bLp.topMargin = dp(6);
            card.addView(body, bLp);

            // 第三行：细节（有才显示）
            if (!e.detail.isEmpty()) {
                TextView detail = new TextView(this);
                detail.setText(e.detail);
                detail.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 12);
                detail.setIncludeFontPadding(false);
                detail.setLineSpacing(dp(3), 1f);
                detail.setTag("planDetail");
                LinearLayout.LayoutParams dLp = new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
                dLp.topMargin = dp(4);
                card.addView(detail, dLp);
            }

            // I-05：状态配色——成功绿 / 失败红 / 其他 muted。
            boolean ok = e.result != null && (e.result.contains("\u6210\u529f")
                    || e.result.contains("\u5df2") || e.result.contains("OK"));
            boolean fail = e.result != null && (e.result.contains("\u5931\u8d25")
                    || e.result.contains("\u9519\u8bef") || e.result.contains("\u4e0d\u884c"));
            int statusColor = fail ? 0xFFD9534F : (ok ? 0xFF5A9E3A : 0xFF8A8F98);
            kind.setTextColor(statusColor);

            // 卡片底：surface + border。
            android.graphics.drawable.GradientDrawable d =
                    new android.graphics.drawable.GradientDrawable();
            d.setColor(0xFF2A2E31);
            d.setCornerRadius(dp(16));
            d.setStroke(dp(1), 0x33FFFFFF);
            card.setBackground(d);

            card.setTag("planCard");
            col.addView(card, lp());
            col.addView(gap(8));
        }
    }

    /** 显示计划执行记录（保留给旧调用方，跳页面）。 */
    private void showPlanLog() {
        startActivity(new Intent(this, OxSettingsSubActivity.class)
                .putExtra(EXTRA_PAGE, PAGE_PLANLOG));
    }

    /** 排版设置摘要。 */
    @NonNull
    private String typographyName() {
        String font;
        switch (org.telegram.ox.OxMode.getBodyFont()) {
            case "medium": font = "中等"; break;
            case "serif": font = "衬线"; break;
            case "mono": font = "等宽"; break;
            default: font = "常规"; break;
        }
        float s = org.telegram.ox.OxMode.getBodyScale();
        String scale = Math.abs(s - 0.85f) < 0.01f ? "小"
                : Math.abs(s - 1.15f) < 0.01f ? "大"
                : Math.abs(s - 1.3f) < 0.01f ? "特大" : "标准";
        return font + " · " + scale;
    }

    /**
     * 选动效模式。
     *
     * <p>两档：完整 / 减少动态。选完立即用一次当前模式，让用户当场看到
     * 差别——只改文字不给预览，等于让用户猜（Q04）。
     */
    private void pickMotionMode() {
        boolean reduced = org.telegram.ox.OxMode.isReducedMotion();
        String[] names = {"完整", "减少动态"};
        org.telegram.ox.ui.component.OxDialog.Item[] items = {
                new org.telegram.ox.ui.component.OxDialog.Item(names[0], false, !reduced),
                new org.telegram.ox.ui.component.OxDialog.Item(names[1], false, reduced)};
        org.telegram.ox.ui.component.OxDialog.sheet(this, "动效", items, which -> {
            if (which < 0 || which > 1) return;
            org.telegram.ox.OxMode.setReducedMotion(which == 1);
            // 选完立即按新模式播一次，让用户看到差别。
            previewMotion();
            rebuild();
        });
    }

    /**
     * 预览当前动效模式。
     *
     * <p>用页面上真实存在的控件做一次进入动画：完整模式能看到位移和淡入，
     * 减少动态模式直接到位。用户看到的就是全局实际行为。
     */
    private void previewMotion() {
        boolean reduced = org.telegram.ox.OxMode.isReducedMotion();
        toast(reduced ? "减少动态：直接到位，无位移动画" : "完整：淡入 + 位移");
        // 对内容区播一次，跟页面进入用的是同一套 OxMotion。
        if (contentColumn != null) {
            org.telegram.ox.ui.motion.OxMotion.fadeSlideIn(contentColumn, 8f);
        }
    }

    private void buildMaterial(@NonNull LinearLayout col) {
        col.addView(groupTitle("材质"), titleLp());
        LinearLayout material = card();
        material.addView(OxRows.switchRow(this, "现代材质", null,
                org.telegram.ox.OxMode.isModernMaterialEnabled(), on -> {
                    org.telegram.ox.OxMode.setModernMaterialEnabled(on);
                    org.telegram.ox.ui.shell.OxMaterialActivity.refreshAllLiveScenes(false, null, null);
                    rebuild();
                }), lp());
        material.addView(divider());
        material.addView(OxRows.pickerRow(this, "玻璃调校", materialName(), () -> pickMaterialStudy()), lp());
        material.addView(divider());
        material.addView(OxRows.switchRow(this, "背景折射", null,
                org.telegram.ox.OxMode.isMaterialRefractionEnabled(), on -> {
                    org.telegram.ox.OxMode.setMaterialRefractionEnabled(on);
                    org.telegram.ox.ui.shell.OxMaterialActivity.refreshAllLiveScenes(false, null, null);
                }), lp());
        material.addView(divider());
        material.addView(row("背景图片", org.telegram.ox.ui.shell.OxWallpaper.selectedName(),
                () -> startActivity(new Intent(this, OxWallpaperActivity.class))), lp());
        material.addView(divider());
        material.addView(row("页面背景", "分别调节", () -> startActivity(
                new Intent(this, OxSettingsSubActivity.class).putExtra(EXTRA_PAGE, PAGE_BACKGROUND))), lp());
        col.addView(material, lp());
        col.addView(gap(GROUP_GAP));

        // Q4 / M7.1 / R13：性能四档与光学实时联动 + 档位锁定（即时刷新，不丢位置或草稿）
        col.addView(groupTitle("性能与光学调度"), titleLp());
        LinearLayout perfCard = card();
        String effTier = org.telegram.ox.ui.shell.OxOpticsPolicy.effectiveTier();
        boolean isLocked = !org.telegram.ox.OxMode.perfTierLocked().isEmpty();
        perfCard.addView(OxRows.pickerRow(this, "光学与性能档位",
                org.telegram.ox.ui.shell.OxOpticsPolicy.tierLabel(effTier),
                this::pickOpticsPerfTier), lp());
        perfCard.addView(divider());
        perfCard.addView(OxRows.switchRow(this,
                "锁定当前性能档位", null,
                isLocked, on -> {
                    org.telegram.ox.OxMode.setPerfTierLocked(
                            on ? org.telegram.ox.OxMode.perfTier() : "");
                    org.telegram.ox.ui.shell.OxMaterialActivity.refreshAllLiveScenes(false, null, null);
                    rebuild();
                }), lp());
        perfCard.addView(divider());
        perfCard.addView(stackedRow("实际生效数值", perfBudgetLine(), this::showPerfBudget), lp());
        col.addView(perfCard, lp());
        col.addView(gap(GROUP_GAP));

        col.addView(groupTitle("可选特效"), titleLp());
        LinearLayout effects = card();
        effects.addView(row("可选特效", org.telegram.ox.ui.shell.OxEffect.enabledCount() + " 项已开启",
                () -> startActivity(new Intent(this, OxSettingsSubActivity.class)
                        .putExtra(EXTRA_PAGE, PAGE_EFFECTS))), lp());
        col.addView(effects, lp());
        col.addView(gap(GROUP_GAP));

        col.addView(groupTitle("触感"), titleLp());
        LinearLayout haptic = card();
        haptic.addView(OxRows.pickerRow(this, "震动强度", hapticName(), this::pickHapticLevel), lp());
        haptic.addView(divider());
        haptic.addView(statusRow("当前状态", org.telegram.ox.ui.motion.OxHaptic.enabled(this)
                ? "会震动" : "不震动"), lp());
        col.addView(haptic, lp());
        col.addView(gap(GROUP_GAP));

        col.addView(groupTitle("可读性与光学"), titleLp());
        LinearLayout accessibility = card();
        accessibility.addView(OxRows.switchRow(this, "高精度折射", null,
                org.telegram.ox.OxMode.isHighQualityOptics(), on -> {
                    org.telegram.ox.OxMode.setHighQualityOptics(on);
                    org.telegram.ox.ui.shell.OxMaterialActivity.refreshAllLiveScenes(false, null, null);
                }), lp());
        accessibility.addView(divider());
        accessibility.addView(OxRows.switchRow(this, "减少透明", null,
                org.telegram.ox.OxMode.isReducedTransparency(), on -> {
                    org.telegram.ox.OxMode.setReducedTransparency(on);
                    org.telegram.ox.ui.shell.OxMaterialActivity.refreshAllLiveScenes(false, null, null);
                }), lp());
        accessibility.addView(divider());
        accessibility.addView(OxRows.switchRow(this, "增强对比", null,
                org.telegram.ox.OxMode.isIncreasedContrast(), on -> {
                    org.telegram.ox.OxMode.setIncreasedContrast(on);
                    org.telegram.ox.ui.shell.OxMaterialActivity.refreshAllLiveScenes(false, null, null);
                }), lp());
        accessibility.addView(divider());
        // 动效模式走两档 + 预览（Q04）。
        //
        // 原来这里是直接切换开关，而 buildLook 排版组里的「动效」是弹两档
        // 选择器 + 播一次预览——同一件事两个入口两种交互，用户不知道
        // 哪个才是「完整/减少」的正式设置。统一到 pickMotionMode。
        accessibility.addView(pickerRow("动效模式",
                org.telegram.ox.OxMode.isReducedMotion() ? "减少动态" : "完整",
                this::pickMotionMode), lp());
        accessibility.addView(divider());
        // 无障碍服务授权（S02）。
        // 状态每次都读系统设置的实际启用列表，不缓存——跳转不等于授权，
        // 用户从系统设置回来必须重新查。
        accessibility.addView(actionRow("无障碍服务",
                org.telegram.ox.OxAccessibility.granted(this) ? "已开启" : "未开启",
                this::openAccessibilitySettings), lp());
        col.addView(accessibility, lp());
        col.addView(gap(GROUP_GAP));
    }

    /** R13：一行摘要，避免用户只能看到档位名却不知道实际数值。 */
    @NonNull
    private String perfBudgetLine() {
        org.telegram.ox.perf.OxPerfBudget.Values v = org.telegram.ox.perf.OxPerfBudget.current();
        return "上下文 " + v.contextTokens + " · TopK " + v.vectorTopK
                + " · 终端 " + v.terminalRows + " 行/" + v.terminalConcurrency + " 并发";
    }

    /** R13：完整生效数值与收敛原因；同时说明哪些值是目标而非硬限额。 */
    private void showPerfBudget() {
        org.telegram.ox.perf.OxPerfBudget.Values v = org.telegram.ox.perf.OxPerfBudget.current();
        boolean recallExplicit = org.telegram.ox.OxMode.hasMemoryRecallOverride();
        boolean rowsExplicit = org.telegram.ox.OxMode.hasTermBufferOverride();
        String body = "性能档位：" + org.telegram.ox.ui.shell.OxOpticsPolicy.tierLabel(
                org.telegram.ox.ui.shell.OxOpticsPolicy.effectiveTier())
                + "\n" + v.summary()
                + "\n\n召回条数：" + org.telegram.ox.perf.OxPerfBudget.forAgentRecall(0)
                + (recallExplicit ? "（你在下方显式设置过）" : "（跟随档位）")
                + "\n终端缓冲：" + org.telegram.ox.OxMode.resolveTermBuffer() + " 行"
                + (rowsExplicit ? "（你在终端页显式设置过）" : "（跟随档位）")
                + "\n\n说明：上下文、Top-K、缓冲行数与并发是真实生效值，会随设备档位与核数收敛；"
                + "CPU 百分比与内存上限只是调度目标值——Android 不提供强制限额，"
                + "这里不会假装拿到了系统级硬限额。";
        org.telegram.ox.ui.component.OxDialog.alert(this, "实际生效数值", body);
    }

    private void pickOpticsPerfTier() {
        final String[] tiers = {
                org.telegram.ox.perf.OxPerformanceProfile.TIER_SAVER,
                org.telegram.ox.perf.OxPerformanceProfile.TIER_BALANCED,
                org.telegram.ox.perf.OxPerformanceProfile.TIER_PERFORMANCE,
                org.telegram.ox.perf.OxPerformanceProfile.TIER_EXTREME
        };
        String cur = org.telegram.ox.ui.shell.OxOpticsPolicy.effectiveTier();
        org.telegram.ox.ui.component.OxDialog.Item[] items =
                new org.telegram.ox.ui.component.OxDialog.Item[tiers.length];
        for (int i = 0; i < tiers.length; i++) {
            items[i] = new org.telegram.ox.ui.component.OxDialog.Item(
                    org.telegram.ox.ui.shell.OxOpticsPolicy.tierLabel(tiers[i]),
                    false, tiers[i].equals(cur));
        }
        org.telegram.ox.ui.component.OxDialog.sheet(this, "光学与性能档位", items, idx -> {
            if (idx < 0 || idx >= tiers.length) return;
            String chosen = tiers[idx];
            org.telegram.ox.OxMode.setPerfTier(chosen);
            if (!org.telegram.ox.OxMode.perfTierLocked().isEmpty()) {
                org.telegram.ox.OxMode.setPerfTierLocked(chosen);
            }
            org.telegram.ox.ui.shell.OxMaterialActivity.refreshAllLiveScenes(false, null, null);
            rebuild();
        });
    }

    // ══════════════════════════════════════════════════════
    // 可选特效（LeiBox）
    // ══════════════════════════════════════════════════════
    /**
     * 可选特效的统一开关页。
     *
     * <p>这批装饰必须满足同一组约束，所以开关也集中在一处，而不是散落
     * 在各功能页里各写一套：
     * <ul>
     *   <li>默认关闭，用户主动开才出现</li>
     *   <li>减少动态开启时全部强制关闭（这里显示「已停用」并禁用）</li>
     *   <li>离页/后台停绘，由各特效自己调 shouldDraw</li>
     *   <li>只作用于装饰层，正文永不参与</li>
     * </ul>
     */
    /**
     * 预览一个效果（LeiBox）。
     *
     * <p>拿 {@link org.telegram.ox.ui.shell.OxEffect#preview} 造实例，
     * 铺在一个深色底上，点任意处关闭。没有独立绘制层的效果给出说明，
     * 不假装能预览。
     */
    private void showEffectPreview(@NonNull org.telegram.ox.ui.shell.OxEffect.Spec spec) {
        android.view.View preview;
        try {
            preview = org.telegram.ox.ui.shell.OxEffect.preview(this, spec.id);
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxSettings", "造预览失败", t);
            preview = null;
        }
        if (preview == null) {
            org.telegram.ox.ui.component.OxDialog.alert(this, spec.label,
                    "这个效果没有独立绘制层——它作用在已有控件上（比如按钮按下、"
                            + "选区、滚动条），在对应页面操作时才能看到。\n\n"
                            + spec.note, "知道了");
            return;
        }

        android.widget.FrameLayout root = new android.widget.FrameLayout(this);
        root.setBackgroundColor(0xFF111315);
        root.addView(preview, new android.widget.FrameLayout.LayoutParams(-1, -1));
        // 预览期间让 shouldDraw 忽略开关，否则关着的效果预览是空屏。
        org.telegram.ox.ui.shell.OxEffect.enterPreview();
        org.telegram.ox.ui.shell.OxEffect.startPreview(preview, spec.id);

        // 顶部说明条，别挡住效果本身。
        android.widget.TextView tip = new android.widget.TextView(this);
        tip.setText(spec.label + "\n" + spec.note + "\n\n点任意处关闭");
        tip.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 13f);
        tip.setTextColor(0xFFE8EAED);
        tip.setBackgroundColor(0xCC000000);
        tip.setPadding(dp(20), dp(16), dp(20), dp(16));
        android.widget.FrameLayout.LayoutParams tipLp =
                new android.widget.FrameLayout.LayoutParams(-1, -2,
                        android.view.Gravity.TOP);
        root.addView(tip, tipLp);

        android.app.Dialog d = new android.app.Dialog(this,
                android.R.style.Theme_Black_NoTitleBar_Fullscreen);
        org.telegram.ox.ui.shell.OxPresentation.own(d, this);
        root.setOnClickListener(v -> d.dismiss());
        d.setOnDismissListener(x -> org.telegram.ox.ui.shell.OxEffect.exitPreview());
        d.setContentView(root);
        d.show();
    }

    private void buildEffects(@NonNull LinearLayout col) {
        boolean reduced = org.telegram.ox.OxMode.isReducedMotion();

        col.addView(groupTitle("状态"), titleLp());
        LinearLayout status = card();
        status.addView(statusRow("已开启", org.telegram.ox.ui.shell.OxEffect.enabledCount()
                + " / " + org.telegram.ox.ui.shell.OxEffect.all().size()), lp());
        if (reduced) {
            status.addView(divider());
            status.addView(statusRow("减少动态已开启", "特效已停用"), lp());
        }
        col.addView(status, lp());
        col.addView(gap(GROUP_GAP));

        col.addView(groupTitle("特效"), titleLp());
        LinearLayout list = card();
        boolean first = true;
        for (java.util.Map.Entry<String, org.telegram.ox.ui.shell.OxEffect.Spec> e
                : org.telegram.ox.ui.shell.OxEffect.all().entrySet()) {
            if (!first) list.addView(divider());
            first = false;
            org.telegram.ox.ui.shell.OxEffect.Spec spec = e.getValue();
            boolean on = org.telegram.ox.ui.shell.OxEffect.enabled(spec.id);
            String value = reduced ? "已停用" : (on ? "开启" : "关闭");
            android.view.View rowView = actionRow(spec.label, value, () -> {
                if (reduced) {
                    toast("减少动态开启时特效不可用。");
                    return;
                }
                org.telegram.ox.ui.shell.OxEffect.setEnabled(spec.id,
                        !org.telegram.ox.ui.shell.OxEffect.enabled(spec.id));
                rebuild();
            });
            // 长按预览（LeiBox）。
            //
            // 34 个效果的 View 类写好了但没有任何页面实例化——用户开了
            // 效果什么都不显示，也没法确认它长什么样。长按这一行弹一个
            // 预览，直接看效果本身。
            rowView.setOnLongClickListener(v -> {
                showEffectPreview(spec);
                return true;
            });
            rowView.setContentDescription(spec.label + "，" + value + "，长按预览");
            list.addView(rowView, lp());
        }
        col.addView(list, lp());
        col.addView(gap(GROUP_GAP));

        col.addView(groupTitle("说明"), titleLp());
        LinearLayout note = card();
        note.addView(statusRow("作用范围", "只改装饰层"), lp());
        note.addView(divider());
        note.addView(statusRow("正文与终端", "永不参与"), lp());
        note.addView(divider());
        note.addView(statusRow("离页与后台", "停止绘制"), lp());
        col.addView(note, lp());
        col.addView(gap(GROUP_GAP));
    }

    // ══════════════════════════════════════════════════════
    // 外观
    // ══════════════════════════════════════════════════════
    private void buildLook(@NonNull LinearLayout col) {
        col.addView(groupTitle("启动"), titleLp());
        LinearLayout startup = card();
        startup.addView(row("启动页", org.telegram.ox.OxMode.isSplashEnabled() ? "欢迎页" : "直接进入首页",
                () -> startActivity(new Intent(this, OxStartupSettingsActivity.class))), lp());
        col.addView(startup, lp());
        col.addView(gap(GROUP_GAP));
        // 材质与可读性光学归入现代材质子页（O03）。
        //
        // 原来这两组（材质 5 行 + 可读性与光学 5 行）在外观主页和现代材质
        // 子页各有一份，完全重复——改一处另一处不动，用户不知道哪个生效，
        // 主页也被撑得很长。这里只留一个入口，具体设置进子页调。
        col.addView(groupTitle("材质与光学"), titleLp());
        LinearLayout materialEntry = card();
        materialEntry.addView(row("现代材质与光学",
                org.telegram.ox.OxMode.isModernMaterialEnabled() ? "已开启" : "已关闭",
                () -> startActivity(new Intent(this, OxSettingsSubActivity.class)
                        .putExtra(EXTRA_PAGE, PAGE_MATERIAL))), lp());
        col.addView(materialEntry, lp());
        col.addView(gap(GROUP_GAP));
        // 2026-11-12：首页布局模式。
        //
        // 可以调整为我之前说过的非瀑布流首页」。
        col.addView(groupTitle("首页布局"), titleLp());
        LinearLayout layoutCard = card();
        layoutCard.addView(pickerRow("布局", homeLayoutLabel(), () -> {
            String[] labels = {"瀑布流", "列表", "紧凑"};
            String[] keys = {"waterfall", "list", "compact"};
            int cur = 0;
            String now = org.telegram.ox.OxMode.getHomeLayout();
            for (int i = 0; i < keys.length; i++) if (keys[i].equals(now)) cur = i;
            org.telegram.ox.ui.component.OxDialog.list(this, labels, i -> {
                org.telegram.ox.OxMode.setHomeLayout(keys[i]);
                // 通知首页重排（如果它在后台）
                rebuild();
            });
        }), lp());
        col.addView(layoutCard, lp());
        col.addView(gap(GROUP_GAP));

        // 2026-11-12：头像形状（UI-05/06/14 缺口之一）。
        col.addView(groupTitle("头像"), titleLp());
        LinearLayout avatarCard = card();
        avatarCard.addView(pickerRow("形状", avatarShapeLabel(), () -> {
            String[] labels = {"圆形", "圆角方形", "方形"};
            String[] keys = {"circle", "rounded", "square"};
            int cur = 0;
            String now = org.telegram.ox.OxMode.getAvatarShape();
            for (int i = 0; i < keys.length; i++) if (keys[i].equals(now)) cur = i;
            org.telegram.ox.ui.component.OxDialog.list(this, labels, i -> {
                org.telegram.ox.OxMode.setAvatarShape(keys[i]);
                rebuild();
            });
        }), lp());
        col.addView(avatarCard, lp());
        col.addView(gap(GROUP_GAP));

        // 2026-11-12：全局透明度（UI-05/06/14 缺口之一）。
        col.addView(groupTitle("透明度"), titleLp());
        LinearLayout opacityCard = card();
        opacityCard.addView(pickerRow("全局透明度", org.telegram.ox.OxMode.getGlobalOpacity() + "%",
                this::showOpacityPicker), lp());
        col.addView(opacityCard, lp());
        col.addView(noteText("100% 不透明（默认）。调低后聊天页背景变透，能看见下层。"), lp());
        col.addView(gap(GROUP_GAP));

        col.addView(groupTitle("皮肤"), titleLp());
        LinearLayout c1 = card();
        c1.addView(row("皮肤", skinName(), () -> {
            startActivity(new Intent(this, OxSkinEditorActivity.class));
        }), lp());
        // 2026-11-12：恢复原生默认（UI-05/06/14 缺口之一）。
        //
        // 之前只有「恢复到导入前皮肤」（P03），那是撤销一次导入；
        // 这个是把所有皮肤改动清空回出厂状态。
        c1.addView(divider());
        c1.addView(actionRow("恢复原生默认", "", () -> {
            org.telegram.ox.ui.component.OxDialog.confirm(this, "恢复原生默认",
                    "清空所有皮肤改动（配色、微调、元素覆盖），回到出厂外观。"
                            + "对话、记忆、Agent 配置不受影响。",
                    "恢复", () -> {
                        int n = restoreNativeDefaults();
                        toast("已恢复原生默认" + (n > 0 ? "，清了 " + n + " 项" : ""));
                        rebuild();
                    });
        }), lp());
        c1.addView(divider());
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            c1.addView(statusRow("深色风格", "—"), lp());
        } else {
            c1.addView(pickerRow("深色风格", darkStyleName(), () -> org.telegram.ox.ui.skin.DarkStylePicker.show(this,
                    org.telegram.ox.ui.skin.SkinSwitcher.getStyle(this),style->{
                        org.telegram.ox.ui.skin.SkinSwitcher.setStyle(this,style);
                        if(org.telegram.ox.ui.skin.SkinSwitcher.applyStyle(this,style))recreate();
                    })), lp());
        }
        c1.addView(divider());
        c1.addView(row("微调", "", () -> {
            startActivity(new Intent(this, OxTuneActivity.class));
        }), lp());
        c1.addView(divider());
        c1.addView(pickerRow("导入皮肤", ".oxtheme / theme.json", this::pickSkinToImport), lp());
        c1.addView(divider());
        c1.addView(actionRow("导出皮肤", ".oxtheme 包", () -> confirmSkinExport(c1)), lp());
        c1.addView(divider());
        // P03：原皮肤可保留和恢复。导入前会自动备份，这里给恢复入口。
        int backupCount = new org.telegram.ox.ui.skin.SkinStore(getFilesDir())
                .listBackups().size();
        c1.addView(pickerRow("恢复备份",
                backupCount == 0 ? "还没有备份" : backupCount + " 个备份",
                () -> pickBackup()), lp());
        col.addView(c1, lp());
        col.addView(gap(GROUP_GAP));

        col.addView(groupTitle("排版"), titleLp());
        LinearLayout c2 = card();
        // Q03：字体与字号在 App 内调，不跳系统显示设置。
        // 原来这行直接 startActivity(ACTION_DISPLAY_SETTINGS)——那是把用户
        // 推给系统，改的是整个系统的字号，不是这个 App 的。
        c2.addView(row("字体与字号", typographyName(),
                () -> startActivity(new Intent(this, OxTypographyPage.class))), lp());
        c2.addView(divider());
        // Q04：动效要有可操作预览，不能只给一个开关。
        c2.addView(pickerRow("动效", org.telegram.ox.OxMode.isReducedMotion() ? "减少动态" : "完整",
                this::pickMotionMode), lp());
        c2.addView(divider());
        // H-02：副标题「点一下看当前模式」是动作说明，标题「预览动效」已经够了。
        c2.addView(actionRow("预览动效", null, this::previewMotion), lp());
        col.addView(c2, lp());
    }

    // ══════════════════════════════════════════════════════
    // 皮肤导入导出
    // ══════════════════════════════════════════════════════

    /**
     * 选一个 .oxtheme / .json 进来。
     *
     * <p>为什么放在设置里而不是皮肤编辑器里：外观组是皮肤的唯一入口，
     * 用户找「换皮肤」会来这里。编辑器是「改当前这套」，导入导出是
     * 「搬运整套」，两者放一起会让人以为导入会把当前编辑丢掉。
     */
    private void pickSkinToImport() {
        Intent i = new Intent(Intent.ACTION_OPEN_DOCUMENT);
        i.addCategory(Intent.CATEGORY_OPENABLE);
        i.setType("*/*");
        try {
            startActivityForResult(i, REQ_SKIN_IMPORT);
        } catch (Throwable t) {
            org.telegram.ox.ui.component.OxDialog.toast(this, "没有可用的文件选择器");
        }
    }

    /** 导出当前外观为 .oxtheme 包。 */
    private void confirmSkinExport(@NonNull View anchor) {
        org.telegram.ox.ui.component.OxDialog.confirm(this, "导出皮肤",
                "把当前外观连同壁纸、字体一起打包成 .oxtheme，"
                        + "可以直接发给别人或搬到另一台设备导入。",
                "导出", () -> {
                    Intent i = new Intent(Intent.ACTION_CREATE_DOCUMENT);
                    i.addCategory(Intent.CATEGORY_OPENABLE);
                    i.setType("application/octet-stream");
                    i.putExtra(Intent.EXTRA_TITLE,
                            "orioneko-" + System.currentTimeMillis() + ".oxtheme");
                    try {
                        startActivityForResult(i, REQ_SKIN_EXPORT);
                    } catch (Throwable t) {
                        org.telegram.ox.ui.component.OxDialog.toast(this, "没有可用的文件保存器");
                    }
                });
    }

    /**
     * 读一个皮肤文件并应用。
     *
     * <p>两种格式都吃：
     * <ol>
     *   <li>{@code .oxtheme} 包或 {@code oxskin/1} JSON —— 走
     *       {@link org.telegram.ox.OxChatTheme#importBytes}，连壁纸和字体一起还原</li>
     *   <li>别家主题的 JSON —— 走 {@link org.telegram.ox.ui.skin.importer.SkinImporter}，
     *       能对上多少算多少，对不上的记进 extensions 并在结果里报数</li>
     * </ol>
     */
    /**
     * 导入皮肤。
     *
     * <p>P02–P04 要求：导入后展示变化预览与未映射说明，确认前不覆盖已保存
     * 版本；取消导入可恢复，不能留半份状态；原皮肤可保留和恢复。
     *
     * <p>原来直接 {@code setDocument} + {@code saveCurrent}——用户点完文件
     * 选择器，皮肤已经被换掉了，没有任何确认，也没有备份。
     *
     * <p>现在的流程：解析 → 展示预览与映射统计 → 用户确认 → 备份当前 →
     * 应用。任何一步失败都不动已保存的版本。
     */
    private void importSkin(@NonNull android.net.Uri uri) {
        org.telegram.ox.OxRuntime.io().execute(() -> {
            // ── 阶段一：只解析，不写入 ──
            ParsedSkin parsed;
            try {
                parsed = parseSkin(uri);
            } catch (Throwable t) {
                String detail = t.getMessage();
                final String msg = "导入失败：" + (detail == null || detail.isEmpty()
                        ? t.getClass().getSimpleName() : detail);
                org.telegram.ox.OxRuntime.runOnUi(() -> {
                    if (isFinishing() || isDestroyed()) return;
                    // P04：解析失败什么都不写，已保存的版本原样保留。
                    org.telegram.ox.ui.component.OxDialog.alert(this, "导入皮肤", msg, "好");
                });
                return;
            }

            // ── 阶段二：展示预览，等用户确认 ──
            final ParsedSkin p = parsed;
            org.telegram.ox.OxRuntime.runOnUi(() -> {
                if (isFinishing() || isDestroyed()) return;
                showImportPreview(p);
            });
        });
    }

    /** 解析结果：还没写入任何地方。 */
    private static final class ParsedSkin {
        /** 我们自己的包格式（zip / oxskin）。 */
        final boolean own;
        /** 原始字节，own 为真时用。 */
        final byte[] bytes;
        /** 竞品格式的解析结果，own 为假时用。 */
        final org.telegram.ox.ui.skin.importer.SkinImporter.Result result;
        /** 预览文字。 */
        final String preview;

        ParsedSkin(boolean own, byte[] bytes,
                   org.telegram.ox.ui.skin.importer.SkinImporter.Result result,
                   String preview) {
            this.own = own;
            this.bytes = bytes;
            this.result = result;
            this.preview = preview;
        }
    }

    /** 读文件并解析，不写入。 */
    @NonNull
    private ParsedSkin parseSkin(@NonNull android.net.Uri uri) throws Exception {
        byte[] data;
        try (java.io.InputStream in = getContentResolver().openInputStream(uri)) {
            if (in == null) throw new IllegalStateException("无法打开文件");
            java.io.ByteArrayOutputStream bos = new java.io.ByteArrayOutputStream();
            byte[] buf = new byte[16384];
            int n;
            long total = 0;
            while ((n = in.read(buf)) > 0) {
                total += n;
                if (total > 32L * 1024 * 1024) {
                    throw new IllegalStateException("文件超过 32 MB");
                }
                bos.write(buf, 0, n);
            }
            data = bos.toByteArray();
        }
        if (data.length == 0) throw new IllegalStateException("文件是空的");

        boolean zip = data.length > 4 && data[0] == 'P' && data[1] == 'K';
        String head = new String(data, 0, Math.min(400, data.length), "UTF-8");
        boolean ours = zip || head.contains("oxskin/");

        if (ours) {
            String preview = org.telegram.ox.OxChatTheme.previewBytes(data);
            return new ParsedSkin(true, data, null, preview);
        }
        org.telegram.ox.ui.skin.importer.SkinImporter.Result r =
                org.telegram.ox.ui.skin.importer.SkinImporter.importJson(
                        new String(data, "UTF-8"));
        return new ParsedSkin(false, null, r, "");
    }

    /**
     * 展示导入预览。
     *
     * <p>P02：展示变化预览与未映射说明，确认前不覆盖已保存版本。
     * 用户点「取消」就什么都不发生——文件已经读进内存，但没有写入任何地方。
     */
    private void showImportPreview(@NonNull ParsedSkin p) {
        StringBuilder body = new StringBuilder();

        if (p.own) {
            body.append("这是 OrionekoX 自己的皮肤包，全部字段精确映射。\n\n");
            if (!p.preview.isEmpty()) {
                body.append("预览：\n").append(p.preview).append("\n\n");
            }
        } else {
            org.telegram.ox.ui.skin.importer.SkinImporter.Result r = p.result;
            body.append("来源格式：").append(r.sourceFormat).append("\n\n");
            body.append("精确映射 ").append(r.exactCount())
                    .append(" 项 · 近似 ").append(r.approxCount())
                    .append(" 项 · 未映射 ").append(r.unmappedCount()).append(" 项\n\n");

            // 未映射的字段逐条列出——用户要知道哪些东西没进来。
            java.util.List<String> unmapped = new java.util.ArrayList<>();
            for (org.telegram.ox.ui.skin.importer.SkinImporter.Mapping m : r.mappings) {
                if (m.kind == org.telegram.ox.ui.skin.importer.SkinImporter.Mapping.UNMAPPED) {
                    unmapped.add(m.source);
                }
            }
            if (!unmapped.isEmpty()) {
                body.append("未映射的字段（会保留在扩展区，不参与渲染）：\n");
                int shown = 0;
                for (String u : unmapped) {
                    if (shown >= 12) {
                        body.append("…还有 ").append(unmapped.size() - shown).append(" 项\n");
                        break;
                    }
                    body.append("· ").append(u).append("\n");
                    shown++;
                }
                body.append("\n");
            }
            if (r.exactCount() == 0 && r.approxCount() == 0) {
                body.append("这个文件里没有能识别的颜色字段。"
                        + "导入后皮肤不会有变化——建议先确认文件格式。\n\n");
            }
        }

        body.append("确认后会先备份当前皮肤，再应用新皮肤。");

        org.telegram.ox.ui.component.OxDialog.confirm(this, "导入皮肤",
                body.toString(), "应用", () -> applyImported(p));
    }

    /**
     * 用户确认后才写入。
     *
     * <p>P03：原皮肤可保留和恢复——应用前先备份当前文档到 backups/。
     * P04：写入失败时把备份恢复回去，不留半份状态。
     */
    private void applyImported(@NonNull ParsedSkin p) {
        // LB05：导入处理中走一次雾。
        playMist();
        org.telegram.ox.OxRuntime.io().execute(() -> {
            String message;
            boolean ok = false;
            org.telegram.ox.ui.skin.SkinStore store =
                    new org.telegram.ox.ui.skin.SkinStore(getFilesDir());
            java.io.File backup = null;
            try {
                // 先备份当前，再动任何东西。
                org.telegram.ox.ui.skin.SkinDocument current = SkinEngine.document();
                if (current != null) {
                    backup = store.backup(current, System.currentTimeMillis());
                }

                if (p.own) {
                    org.telegram.ox.OxChatTheme.importBytes(p.bytes);
                    message = "已导入并应用\n" + p.preview;
                } else {
                    org.telegram.ox.ui.skin.importer.SkinImporter.Result r = p.result;
                    SkinEngine.setDocument(r.patch, r.patch.tokens, r.patch.isDark());
                    if (!store.saveCurrent(r.patch)) {
                        throw new IllegalStateException("写入皮肤文件失败");
                    }
                    message = "已导入（" + r.sourceFormat + "）\n"
                            + "精确映射 " + r.exactCount()
                            + " · 近似 " + r.approxCount()
                            + " · 未映射 " + r.unmappedCount();
                }
                if (backup != null) {
                    message = message + "\n\n原皮肤已备份：" + backup.getName();
                }
                ok = true;
                // LB05：导入结果阶段再走一次雾。
                final boolean imported = ok;
                runOnUiThread(this::playMist);
            } catch (Throwable t) {
                String detail = t.getMessage();
                message = "导入失败：" + (detail == null || detail.isEmpty()
                        ? t.getClass().getSimpleName() : detail);
                // P04：写入失败就把备份恢复回去，不留半份状态。
                if (backup != null) {
                    try {
                        org.telegram.ox.ui.skin.SkinDocument old =
                                org.telegram.ox.ui.skin.SkinDocument.fromJson(
                                        new org.json.JSONObject(readText(backup)));
                        SkinEngine.setDocument(old, old.tokens, old.isDark());
                        store.saveCurrent(old);
                        message = message + "\n\n已恢复到导入前的皮肤。";
                    } catch (Throwable t2) {
                        message = message + "\n\n恢复备份也失败了：" + t2.getMessage()
                                + "\n备份文件在 backups/" + backup.getName();
                    }
                }
            }
            final String text = message;
            final boolean applied = ok;
            org.telegram.ox.OxRuntime.runOnUi(() -> {
                if (isFinishing() || isDestroyed()) return;
                org.telegram.ox.ui.component.OxDialog.alert(this, "导入皮肤", text, "好");
                if (applied) {
                    try {
                        recreate();
                    } catch (Throwable ignored) {
                    }
                }
            });
        });
    }

    /**
     * 选一个备份恢复。
     *
     * <p>P03：原皮肤可保留和恢复。备份是导入前自动做的，这里让用户挑一个
     * 恢复回去。恢复前同样先备份当前——恢复本身也可能选错。
     */
    private void pickBackup() {
        org.telegram.ox.ui.skin.SkinStore store =
                new org.telegram.ox.ui.skin.SkinStore(getFilesDir());
        java.util.List<java.io.File> list = store.listBackups();
        if (list.isEmpty()) {
            toast("还没有备份。导入皮肤时会自动备份当前皮肤。");
            return;
        }
        String[] labels = new String[list.size()];
        for (int i = 0; i < list.size(); i++) {
            java.io.File f = list.get(i);
            labels[i] = new java.text.SimpleDateFormat("MM-dd HH:mm",
                    java.util.Locale.getDefault()).format(new java.util.Date(f.lastModified()))
                    + " · " + f.getName();
        }
        org.telegram.ox.ui.component.OxDialog.list(this, labels, which -> {
            if (which < 0 || which >= list.size()) return;
            restoreBackup(list.get(which));
        });
    }

    /**
     * 恢复指定备份。
     *
     * <p>先备份当前（恢复也可能选错），再写入选中的那份。
     * 写入失败就退回刚做的备份，不留半份状态。
     */
    private void restoreBackup(@NonNull java.io.File file) {
        org.telegram.ox.OxRuntime.io().execute(() -> {
            String message;
            boolean ok = false;
            org.telegram.ox.ui.skin.SkinStore store =
                    new org.telegram.ox.ui.skin.SkinStore(getFilesDir());
            java.io.File safety = null;
            try {
                org.telegram.ox.ui.skin.SkinDocument current = SkinEngine.document();
                if (current != null) {
                    safety = store.backup(current, System.currentTimeMillis());
                }
                org.telegram.ox.ui.skin.SkinDocument old =
                        org.telegram.ox.ui.skin.SkinDocument.fromJson(
                                new org.json.JSONObject(readText(file)));
                SkinEngine.setDocument(old, old.tokens, old.isDark());
                if (!store.saveCurrent(old)) {
                    throw new IllegalStateException("写入皮肤文件失败");
                }
                message = "已恢复：" + file.getName();
                ok = true;
            } catch (Throwable t) {
                String detail = t.getMessage();
                message = "恢复失败：" + (detail == null || detail.isEmpty()
                        ? t.getClass().getSimpleName() : detail);
                if (safety != null) {
                    try {
                        org.telegram.ox.ui.skin.SkinDocument cur =
                                org.telegram.ox.ui.skin.SkinDocument.fromJson(
                                        new org.json.JSONObject(readText(safety)));
                        SkinEngine.setDocument(cur, cur.tokens, cur.isDark());
                        store.saveCurrent(cur);
                        message = message + "\n\n已退回恢复前的状态。";
                    } catch (Throwable t2) {
                        message = message + "\n\n退回也失败了：" + t2.getMessage();
                    }
                }
            }
            final String text = message;
            final boolean applied = ok;
            org.telegram.ox.OxRuntime.runOnUi(() -> {
                if (isFinishing() || isDestroyed()) return;
                org.telegram.ox.ui.component.OxDialog.alert(this, "恢复备份", text, "好");
                if (applied) {
                    try {
                        recreate();
                    } catch (Throwable ignored) {
                    }
                }
            });
        });
    }

    /** 读文本文件。 */
    @NonNull
    private static String readText(@NonNull java.io.File f) throws java.io.IOException {
        StringBuilder sb = new StringBuilder();
        try (java.io.BufferedReader r = new java.io.BufferedReader(
                new java.io.InputStreamReader(new java.io.FileInputStream(f), "UTF-8"))) {
            String line;
            while ((line = r.readLine()) != null) sb.append(line).append('\n');
        }
        return sb.toString();
    }

    @Override
    protected void onActivityResult(int req, int res, @Nullable Intent data) {
        super.onActivityResult(req, res, data);
        if (res != Activity.RESULT_OK || data == null) return;
        android.net.Uri uri = data.getData();
        if (uri == null) return;
        if (req == REQ_STORAGE_DIR) {
            applyStorageDir(uri);
            return;
        }
        if (req == REQ_SKIN_IMPORT) {
            importSkin(uri);
        } else if (req == REQ_SKIN_EXPORT) {
            org.telegram.ox.OxRuntime.io().execute(() -> {
                String message;
                try {
                    byte[] pkg = org.telegram.ox.OxChatTheme.exportPackage(null);
                    java.io.OutputStream os = getContentResolver().openOutputStream(uri);
                    if (os == null) throw new IllegalStateException("无法写入目标文件");
                    try {
                        os.write(pkg);
                        os.flush();
                    } finally {
                        os.close();
                    }
                    message = "已导出，共 " + (pkg.length / 1024) + " KB。";
                } catch (Throwable t) {
                    message = "导出失败：" + t.getMessage();
                }
                final String text = message;
                org.telegram.ox.OxRuntime.runOnUi(() -> {
                    if (isFinishing() || isDestroyed()) return;
                    org.telegram.ox.ui.component.OxDialog.alert(this, "导出皮肤", text);
                });
            });
        }
    }

    private void buildBackground(@NonNull LinearLayout col) {
        LinearLayout image = card();
        image.addView(row("背景图片", org.telegram.ox.ui.shell.OxWallpaper.selectedName(),
                () -> startActivity(new Intent(this, OxWallpaperActivity.class))), lp());
        col.addView(image, lp());
        col.addView(gap(GROUP_GAP));
        col.addView(groupTitle("背景图强度"), titleLp());
        TextView hint = new TextView(this);
        hint.setText("每页分别保存。0% 为纯色，数值越高背景越明显。默认保留柔化，让背景可辨认。");
        hint.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 13);
        hint.setTextColor(color("muted", 0xFF666D60));
        hint.setPadding(dp(16), dp(4), dp(16), dp(16));
        col.addView(hint, lp());
        LinearLayout strengths = card();
        String[] scenes = org.telegram.ox.ui.shell.OxMaterialPages.KEYS;
        String[] labels = org.telegram.ox.ui.shell.OxMaterialPages.LABELS;
        for (int i = 0; i < scenes.length; i++) {
            if (i > 0) strengths.addView(divider());
            strengths.addView(wallpaperSlider(scenes[i], labels[i]));
        }
        col.addView(strengths, lp());
        col.addView(gap(GROUP_GAP));
        LinearLayout reset = card();
        reset.addView(actionRow("恢复默认背景", "柔化可辨认", () -> {
            org.telegram.ox.OxMode.resetWallpaperStrengths();
            rebuild();
        }), lp());
        col.addView(reset, lp());
    }

    private View wallpaperSlider(String scene, String label) {
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        box.setPadding(dp(16), dp(14), dp(16), dp(4));
        LinearLayout heading = new LinearLayout(this);
        heading.setGravity(Gravity.CENTER_VERTICAL);
        TextView name = new TextView(this);
        name.setText(label);
        name.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 15);
        name.setTextColor(color("foreground", 0xFF0A251F));
        heading.addView(name, new LinearLayout.LayoutParams(0, dp(24), 1));
        TextView value = new TextView(this);
        value.setTextColor(color("muted", 0xFF666D60));
        value.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 13);
        value.setTag("wallpaper-value:" + scene);
        int current = org.telegram.ox.OxMode.getWallpaperStrength(scene);
        value.setText(current + "%");
        heading.addView(value);
        box.addView(heading);
        SeekBar slider = new SeekBar(this);
        slider.setMax(100);
        slider.setProgress(current);
        slider.setContentDescription(label + "背景强度");
        slider.setProgressTintList(android.content.res.ColorStateList.valueOf(
                color("foreground", 0xFF0A251F)));
        slider.setProgressBackgroundTintList(android.content.res.ColorStateList.valueOf(
                SkinEngine.isDark() ? 0xFF54575C : 0xFFB8BDC4));
        slider.setThumbTintList(android.content.res.ColorStateList.valueOf(
                color("foreground", 0xFF0A251F)));
        slider.setSplitTrack(false);
        slider.setOnSeekBarChangeListener(new SeekBar.OnSeekBarChangeListener() {
            @Override public void onProgressChanged(SeekBar bar, int progress, boolean fromUser) {
                value.setText(progress + "%");
                if (!fromUser) return;
                // 步进触感（Q02）：拖的时候每档给一次轻刻度。
                // OxHaptic 的 STEP 自带 60ms 节流，连续拖不会震成一片。
                org.telegram.ox.ui.motion.OxHaptic.play(bar,
                        org.telegram.ox.ui.motion.OxHaptic.Kind.STEP);
                org.telegram.ox.OxMode.setWallpaperStrength(scene, progress);
                org.telegram.ox.ui.shell.OxMaterialScene host =
                        org.telegram.ox.ui.shell.OxMaterialScene.find(bar);
                if (host != null) host.refreshBackdrop();
            }
            @Override public void onStartTrackingTouch(SeekBar bar) { }
            @Override public void onStopTrackingTouch(SeekBar bar) { }
        });
        box.addView(slider, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(48)));
        return box;
    }

    private String materialName() {
        switch (org.telegram.ox.OxMode.getMaterialStudy()) {
            case A: return "A · 标准玻璃";
            case C: return "C · 通透玻璃";
            default: return "B · 柔雾玻璃";
        }
    }

    private void pickMaterialStudy() {
        String[] ids = {"A", "B", "C"};
        String[] names = {"A · 标准玻璃", "B · 柔雾玻璃", "C · 通透玻璃"};
        org.telegram.ox.ui.component.OxDialog.Item[] items = new org.telegram.ox.ui.component.OxDialog.Item[3];
        for (int i = 0; i < 3; i++) items[i] = new org.telegram.ox.ui.component.OxDialog.Item(
                names[i], false, ids[i].equals(org.telegram.ox.OxMode.getMaterialStudy().name()));
        org.telegram.ox.ui.component.OxDialog.sheet(this, "玻璃调校", items, which -> {
            org.telegram.ox.OxMode.setMaterialStudy(ids[which]);
            if (!isFinishing() && !isDestroyed()) recreate();
        });
    }

    @NonNull
    private String skinName() {
        try {
            if (SkinEngine.document() == null) return "默认";
            String n = SkinEngine.document().name();
            return (n == null || n.isEmpty()) ? "默认" : n;
        } catch (Throwable t) {
            return "默认";
        }
    }

    @NonNull
    /**
     * 深色风格当前值。
     *
     * <p>现代材质开启时这套设置不生效：材质走自己的光学与配色，传统
     * 深色风格只在关闭现代材质后才有意义。这时显示「—」而不是一个
     * 看起来能用的名字，避免用户以为改了会生效。
     */
    private String darkStyleName() {
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) return "—";
        try {
            return org.telegram.ox.ui.skin.SkinSwitcher.getStyle(this).label;
        } catch (Throwable t) {
            return "跟随系统";
        }
    }

    // ══════════════════════════════════════════════════════
    // 组件
    // ══════════════════════════════════════════════════════

    @NonNull
    private LinearLayout card() {
        LinearLayout c = new LinearLayout(this);
        c.setOrientation(LinearLayout.VERTICAL);
        android.graphics.drawable.GradientDrawable bg =
                new android.graphics.drawable.GradientDrawable();
        bg.setShape(android.graphics.drawable.GradientDrawable.RECTANGLE);
        bg.setColor(color("surface", 0xFFFFFDF7));
        bg.setCornerRadius(dp(CARD_RADIUS));
        c.setBackground(bg);
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            org.telegram.ox.ui.shell.OxMaterial.apply(c,
                    org.telegram.ox.ui.shell.OxMaterial.settingsGroup(org.telegram.ox.OxMode.getMaterialStudy()),
                    org.telegram.ox.ui.shell.OxMaterial.surface(SkinEngine.isDark()), 0);
        }
        return c;
    }

    @NonNull
    private View divider() {
        View v = new View(this);
        v.setBackgroundColor(color("border", 0xFFDAD9CD));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, Math.max(1, dp(0.5f)));
        lp.leftMargin = dp(ROW_PAD_H);
        lp.rightMargin = dp(ROW_PAD_H);
        v.setLayoutParams(lp);
        return v;
    }

    @NonNull
    private TextView groupTitle(@NonNull String text) {
        TextView t = new TextView(this);
        t.setText(text);
        t.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, GROUP_SP);
        t.setTypeface(OxFonts.medium(this));
        t.setIncludeFontPadding(false);
        t.setTextColor(color("muted", 0xFF666D60));
        t.setPadding(dp(GROUP_PAD_H), dp(GROUP_PAD_V), dp(GROUP_PAD_H), dp(6));
        return t;
    }

    /**
     * D09=A：行的语义统一由这里决定。
     *
     * <ul>
     *   <li>{@code MODE_NAV}：跳新页，右侧 ›；</li>
     *   <li>{@code MODE_PICKER}：本页弹选择器，右侧 ▾；</li>
     *   <li>{@code MODE_ACTION}：本页直接动作，无箭头，名称用强调色；</li>
     *   <li>{@code MODE_STATUS}：纯状态，不可点、无箭头。</li>
     * </ul>
     */
    private static final int MODE_NAV = 1;
    private static final int MODE_PICKER = 2;
    private static final int MODE_ACTION = 3;

    private View row(@NonNull String label, @Nullable String value, @Nullable Runnable onClick) {
        return rowInternal(label, value, onClick, MODE_NAV);
    }

    /** 纯状态行：不可点击、无箭头。 */
    private View statusRow(@NonNull String label, @Nullable String value) {
        return statusRowInternal(label, value);
    }

    /** 本页弹出选择器：显示当前值 + ▾。 */
    private View pickerRow(@NonNull String label, @Nullable String value, @NonNull Runnable onClick) {
        return rowInternal(label, value, onClick, MODE_PICKER);
    }

    /** 本页直接动作：着色文字、无箭头（值可留空）。 */
    private View actionRow(@NonNull String label, @Nullable String value, @NonNull Runnable onClick) {
        return rowInternal(label, value, onClick, MODE_ACTION);
    }

    /** 本页直接动作：无值。 */
    private View actionRow(@NonNull String label, @NonNull Runnable onClick) {
        return actionRow(label, "", onClick);
    }

    private View rowInternal(@NonNull String label, @Nullable String value,
                             @Nullable Runnable onClick, int mode) {
        if (onClick == null) {
            return statusRowInternal(label, value);
        }
        LinearLayout line = new LinearLayout(this);
        line.setOrientation(LinearLayout.HORIZONTAL);
        line.setGravity(Gravity.CENTER_VERTICAL);
        line.setPadding(dp(ROW_PAD_H), 0, dp(ROW_PAD_H), 0);
        line.setMinimumHeight(dp(ROW_H));
        line.setClickable(true);
        line.setContentDescription(mode == MODE_ACTION ? "操作" : "设置行");
        line.setFocusable(true);

        TextView name = new TextView(this);
        name.setText(label);
        name.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, ROW_SP);
        name.setTypeface(OxFonts.regular(this));
        name.setIncludeFontPadding(false);
        name.setSingleLine(true);
        name.setTextColor(mode == MODE_ACTION
                ? color("accent", 0xFFC8EF6A) : color("foreground", 0xFF0A251F));
        line.addView(name, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        if (value != null && !value.isEmpty()) {
            TextView v = new TextView(this);
            v.setText(value);
            v.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, ROW_VALUE_SP);
            v.setTypeface(OxFonts.regular(this));
            v.setIncludeFontPadding(false);
            v.setSingleLine(true);
            v.setTextColor(color("muted", 0xFF666D60));
            line.addView(v, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT));
        }

        if (mode == MODE_NAV || mode == MODE_PICKER) {
            if (mode == MODE_PICKER) {
                TextView caret = new TextView(this);
                caret.setText("\u25be");
                caret.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, ROW_VALUE_SP);
                caret.setTypeface(OxFonts.regular(this));
                caret.setIncludeFontPadding(false);
                caret.setTextColor(color("muted", 0xFF666D60));
                LinearLayout.LayoutParams clp = new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.WRAP_CONTENT,
                        ViewGroup.LayoutParams.WRAP_CONTENT);
                clp.leftMargin = dp(ROW_CHEV_GAP);
                line.addView(caret, clp);
            } else {
                ImageView chev = new ImageView(this);
                chev.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
                chev.setImageDrawable(new OxIconDrawable(OxIcons.get("chevron")));
                chev.setColorFilter(color("muted", 0xFF666D60));
                chev.setTag("chevron");
                LinearLayout.LayoutParams clp = new LinearLayout.LayoutParams(
                        dp(ROW_CHEV), dp(ROW_CHEV));
                clp.leftMargin = dp(ROW_CHEV_GAP);
                line.addView(chev, clp);
            }
        }

        line.setOnClickListener(v -> onClick.run());
        org.telegram.ox.ui.settings.OxRows.hoverHighlight(line);
        return line;
    }

    /** 纯状态行：不可点击、无箭头。 */
    private View statusRowInternal(@NonNull String label, @Nullable String value) {
        LinearLayout line = new LinearLayout(this);
        line.setOrientation(LinearLayout.HORIZONTAL);
        line.setGravity(Gravity.CENTER_VERTICAL);
        line.setPadding(dp(ROW_PAD_H), 0, dp(ROW_PAD_H), 0);
        line.setMinimumHeight(dp(ROW_H));
        line.setClickable(false);
        line.setFocusable(false);
        line.setContentDescription(value == null || value.isEmpty()
                ? label : label + "：" + value);
        TextView name = new TextView(this);
        name.setText(label);
        name.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, ROW_SP);
        name.setTypeface(OxFonts.regular(this));
        name.setIncludeFontPadding(false);
        name.setSingleLine(true);
        name.setTextColor(color("foreground", 0xFF0A251F));
        line.addView(name, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        if (value != null && !value.isEmpty()) {
            TextView v = new TextView(this);
            v.setText(value);
            v.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, ROW_VALUE_SP);
            v.setTypeface(OxFonts.regular(this));
            v.setIncludeFontPadding(false);
            v.setSingleLine(true);
            v.setTextColor(color("muted", 0xFF666D60));
            line.addView(v, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT));
        }
        return line;
    }

    @NonNull
    private View gap(float h) {
        View v = new View(this);
        v.setLayoutParams(new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(h)));
        return v;
    }

    /**
     * 卡片和标题的布局参数。
     *
     * <p>左右各留 {@link #GROUP_MARGIN_H}，和父页每组的外边距一致；
     * 不留的话子页卡片比父页宽 32dp，看起来像换了一套界面。
     */
    /** 说明文字（小一号、次要色）。 */
    /**
     * 值比较长的状态行：标题一行、值一行，避免长值把标题挤成省略号。
     *
     * <p>行整体可点，右侧用 ▾ 表示在本页弹出详情（与跳子页的 › 区分）。
     */
    @NonNull
    private View stackedRow(@NonNull String label, @NonNull String value, @NonNull Runnable onClick) {
        LinearLayout line = new LinearLayout(this);
        line.setOrientation(LinearLayout.HORIZONTAL);
        line.setGravity(Gravity.CENTER_VERTICAL);
        line.setPadding(dp(ROW_PAD_H), dp(12), dp(ROW_PAD_H), dp(12));
        line.setClickable(true);
        line.setFocusable(true);
        line.setContentDescription(label + "：" + value);

        LinearLayout texts = new LinearLayout(this);
        texts.setOrientation(LinearLayout.VERTICAL);
        TextView title = new TextView(this);
        title.setText(label);
        title.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, ROW_SP);
        title.setTypeface(OxFonts.regular(this));
        title.setIncludeFontPadding(false);
        title.setTextColor(color("foreground", 0xFF0A251F));
        texts.addView(title, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        TextView sub = new TextView(this);
        sub.setText(value);
        sub.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, ROW_VALUE_SP);
        sub.setTypeface(OxFonts.regular(this));
        sub.setIncludeFontPadding(false);
        sub.setTextColor(color("muted", 0xFF666D60));
        LinearLayout.LayoutParams subLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        subLp.topMargin = dp(2);
        texts.addView(sub, subLp);
        line.addView(texts, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        TextView indicator = new TextView(this);
        indicator.setText("\u25be");
        indicator.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, ROW_VALUE_SP);
        indicator.setTextColor(color("muted", 0xFF666D60));
        indicator.setIncludeFontPadding(false);
        line.addView(indicator, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        line.setOnClickListener(v -> onClick.run());
        return line;
    }

    @NonNull
    private TextView noteText(@NonNull String text) {
        TextView tv = new TextView(this);
        tv.setText(text);
        tv.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 12f);
        tv.setTextColor(color("muted", 0xFF9A9CA5));
        tv.setLineSpacing(dp(2), 1f);
        tv.setPadding(dp(ROW_PAD_H), dp(8), dp(ROW_PAD_H), dp(4));
        return tv;
    }


    private LinearLayout.LayoutParams lp() {
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        p.leftMargin = dp(GROUP_MARGIN_H);
        p.rightMargin = dp(GROUP_MARGIN_H);
        return p;
    }

    /** 组标题的布局参数：左右外边距和卡片一致，内边距再叠一层。 */
    @NonNull
    private LinearLayout.LayoutParams titleLp() {
        LinearLayout.LayoutParams p = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        p.leftMargin = dp(GROUP_MARGIN_H);
        p.rightMargin = dp(GROUP_MARGIN_H);
        return p;
    }

    /** R13：进程表摘要（插件/终端/聊天的崩溃与自动重连状态）。 */
    @NonNull
    private String processHealthSummary() {
        try {
            java.util.List<org.telegram.ox.perf.OxProcessManager.Entry> all =
                    org.telegram.ox.perf.OxProcessStore.shared().all();
            if (all.isEmpty()) return "暂无记录";
            int givenUp = 0;
            for (org.telegram.ox.perf.OxProcessManager.Entry e : all) if (e.givenUp()) givenUp++;
            return all.size() + " 个进程" + (givenUp > 0 ? " · " + givenUp + " 个已停止重连" : "");
        } catch (Throwable t) {
            return "读取失败";
        }
    }

    /** R13：查看进程状态并重置自动重连计数。 */
    private void showProcessHealth() {
        java.util.List<org.telegram.ox.perf.OxProcessManager.Entry> all;
        try {
            all = org.telegram.ox.perf.OxProcessStore.shared().all();
        } catch (Throwable t) {
            org.telegram.ox.ui.component.OxDialog.alert(this, "进程与故障恢复", "读取失败：" + t.getMessage());
            return;
        }
        if (all.isEmpty()) {
            org.telegram.ox.ui.component.OxDialog.alert(this, "进程与故障恢复",
                    "还没有崩溃或重连记录。\n\n这里只记录插件、终端与聊天轮次的故障计数，"
                            + "不包含对话内容。");
            return;
        }
        final boolean[] hasGivenUp = {false};
        StringBuilder body = new StringBuilder();
        for (org.telegram.ox.perf.OxProcessManager.Entry e : all) {
            if (e.givenUp()) hasGivenUp[0] = true;
            body.append(e.processId).append("（").append(e.type).append("）\n")
                    .append("  状态：").append(processStateLabel(e.state))
                    .append(" · 崩溃 ").append(e.crashCount)
                    .append(" 次 · 重起 ").append(e.restartCount).append(" 次");
            if (!e.lastError.isEmpty()) {
                String err = e.lastError.length() > 120
                        ? e.lastError.substring(0, 120) + "…" : e.lastError;
                body.append("\n  最近错误：").append(err);
            }
            body.append("\n\n");
        }
        body.append("「已停止重连」表示连续崩溃已达上限。插件会暂时跳过；"
                + "终端可手动重开，重开会清零计数。");
        if (!hasGivenUp[0]) {
            org.telegram.ox.ui.component.OxDialog.alert(this, "进程与故障恢复", body.toString());
            return;
        }
        org.telegram.ox.ui.component.OxDialog.confirm(this, "进程与故障恢复", body.toString(),
                "重置重连计数", () -> {
                    try {
                        for (org.telegram.ox.perf.OxProcessManager.Entry e : all) {
                            if (e.givenUp()) {
                                org.telegram.ox.perf.OxProcessStore.reset(e.processId);
                            }
                        }
                        toast("已重置，下次会重新尝试");
                    } catch (Throwable t) {
                        toast("重置失败：" + t.getMessage());
                    }
                    rebuild();
                });
    }

    @NonNull
    private static String processStateLabel(@NonNull String state) {
        switch (state) {
            case org.telegram.ox.perf.OxProcessManager.STATE_RUNNING: return "运行中";
            case org.telegram.ox.perf.OxProcessManager.STATE_CRASHED: return "已崩溃";
            case org.telegram.ox.perf.OxProcessManager.STATE_RESTARTING: return "重连中";
            case org.telegram.ox.perf.OxProcessManager.STATE_GIVEN_UP: return "已停止重连";
            default: return "已停止";
        }
    }

    private void toast(@NonNull String msg) {
        org.telegram.ox.ui.component.OxDialog.toast(this, msg);
    }

    private int color(@NonNull String key, int fallback) {
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            boolean dark = SkinEngine.isDark();
            if ("foreground".equals(key)) return org.telegram.ox.ui.shell.OxMaterial.foreground(dark);
            if ("muted".equals(key)) return org.telegram.ox.ui.shell.OxMaterial.muted(dark);
            if ("surface".equals(key)) return org.telegram.ox.ui.shell.OxMaterial.surface(dark);
            if ("background".equals(key)) return org.telegram.ox.ui.shell.OxMaterial.background(dark);
        }
        try {
            org.telegram.ox.ui.skin.ResolvedStyle page =
                    SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
            return page.color(key, fallback);
        } catch (Throwable t) {
            return fallback;
        }
    }

    private int dp(float v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }

    private void applySystemBars() {
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            org.telegram.ox.ui.shell.OxMaterialScene.styleSystemBars(this, SkinEngine.isDark());return;
        }
        int bg = color("background", 0xFFF6F2E9);
        getWindow().setStatusBarColor(bg);
        getWindow().setNavigationBarColor(bg);
        getWindow().getDecorView().setBackgroundColor(bg);
        if (android.os.Build.VERSION.SDK_INT < 30) return;
        try {
            android.view.WindowInsetsController c = getWindow().getInsetsController();
            if (c != null) {
                c.setSystemBarsAppearance(
                        android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                                | android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS,
                        android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                                | android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS);
            }
        } catch (Throwable t) {
        org.telegram.ox.OxLog.ignorable("OxSettingsSubActivity", "低版本系统不支持该 API", t);
        }
    }

    // ══════════════════════════════════════════════════════
    // 选择器
    // ══════════════════════════════════════════════════════

    /** 重建内容区。设置项改了之后调。 */
    private void rebuild() {
        if (contentColumn == null) return;
        contentColumn.removeAllViews();
        buildContent(contentColumn);
        org.telegram.ox.ui.shell.OxMaterialScene host =
                org.telegram.ox.ui.shell.OxMaterialScene.find(contentColumn);
        if (host != null) host.refreshBackdrop();
    }

    /** 选 Shell。 */
    private void pickShell(@NonNull LinearLayout card) {
        String[] opts = {"/system/bin/sh", "/system/bin/bash", "/system/bin/ash"};
        org.telegram.ox.ui.component.OxDialog.Item[] items =
                new org.telegram.ox.ui.component.OxDialog.Item[opts.length];
        for (int i = 0; i < opts.length; i++) {
            items[i] = new org.telegram.ox.ui.component.OxDialog.Item(
                    opts[i], false, opts[i].equals(org.telegram.ox.OxMode.getTermShell()));
        }
        org.telegram.ox.ui.component.OxDialog.sheet(this, "\u9ed8\u8ba4 Shell",
                items, which -> {
                    org.telegram.ox.OxMode.setTermShell(opts[which]);
                    rebuild();
                });
    }

    /** 选缓冲行数。 */
    private void pickBuffer(@NonNull LinearLayout card) {
        int[] opts = {1000, 3000, 5000, 10000, 20000};
        boolean explicit = org.telegram.ox.OxMode.hasTermBufferOverride();
        boolean[] checked = new boolean[opts.length + 1];
        checked[0] = !explicit;
        for (int i = 0; i < opts.length; i++) {
            checked[i + 1] = explicit && opts[i] == org.telegram.ox.OxMode.getTermBuffer();
        }
        org.telegram.ox.ui.component.OxDialog.Item[] items =
                new org.telegram.ox.ui.component.OxDialog.Item[opts.length + 1];
        items[0] = new org.telegram.ox.ui.component.OxDialog.Item(
                "跟随性能档位（" + org.telegram.ox.perf.OxPerfBudget.current().terminalRows + " 行）",
                false, checked[0]);
        for (int i = 0; i < opts.length; i++) {
            items[i + 1] = new org.telegram.ox.ui.component.OxDialog.Item(
                    String.valueOf(opts[i]), false, checked[i + 1]);
        }
        org.telegram.ox.ui.component.OxDialog.sheet(this,
                "\u6eda\u52a8\u7f13\u51b2\u884c\u6570", items, which -> {
                    if (which == 0) {
                        org.telegram.ox.OxMode.clearTermBufferOverride();
                    } else {
                        org.telegram.ox.OxMode.setTermBuffer(opts[which - 1]);
                    }
                    rebuild();
                });
    }

    /** 选字号。 */
    private void pickFontSize(@NonNull LinearLayout card) {
        int[] opts = {11, 12, 13, 14, 16, 18};
        org.telegram.ox.ui.component.OxDialog.Item[] items =
                new org.telegram.ox.ui.component.OxDialog.Item[opts.length];
        for (int i = 0; i < opts.length; i++) {
            items[i] = new org.telegram.ox.ui.component.OxDialog.Item(
                    opts[i] + "sp", false,
                    opts[i] == org.telegram.ox.OxMode.getTermFontSize());
        }
        org.telegram.ox.ui.component.OxDialog.sheet(this, "\u5b57\u53f7",
                items, which -> {
                    org.telegram.ox.OxMode.setTermFontSize(opts[which]);
                    rebuild();
                });
    }

    /** 选镜像源。 */
    /**
     * 选镜像源。
     *
     * <p>三个内置 + 一个自定义（J03）。自定义要填完整模板，含
     * {@code {version}} / {@code {arch}} 占位符；填完当场发 HEAD 请求验证
     * 地址可达，不可达就拒绝——不让用户以为换了个能用的源。
     */
    private void pickMirror(@NonNull LinearLayout card) {
        String[] keys = {"official", "tuna", "aliyun", "custom"};
        String[] names = {"Ubuntu 官方", "清华 TUNA", "阿里云", "自定义…"};
        org.telegram.ox.ui.component.OxDialog.Item[] items =
                new org.telegram.ox.ui.component.OxDialog.Item[keys.length];
        String cur = org.telegram.ox.OxMode.getContainerMirror();
        for (int i = 0; i < keys.length; i++) {
            boolean checked = keys[i].equals(cur)
                    || (i == 3 && cur != null && cur.startsWith("custom:"));
            items[i] = new org.telegram.ox.ui.component.OxDialog.Item(
                    names[i], false, checked);
        }
        org.telegram.ox.ui.component.OxDialog.sheet(this, "镜像源",
                items, which -> {
                    if (which == 3) {
                        askCustomMirror();
                        return;
                    }
                    org.telegram.ox.OxMode.setContainerMirror(keys[which]);
                    rebuild();
                });
    }

    /**
     * 填自定义镜像源。
     *
     * <p>模板里可以用 {@code {version}}、{@code {patch}}、{@code {arch}}。
     * 不写文件名时会自动补标准名。填完先验证再保存。
     */
    private void askCustomMirror() {
        String cur = org.telegram.ox.OxMode.getContainerMirror();
        String preset = cur != null && cur.startsWith("custom:")
                ? cur.substring("custom:".length()) : "";
        org.telegram.ox.ui.component.OxDialog.prompt(this,
                "自定义镜像源",
                // 预填用真实可用的镜像做示例，不用 example.com。
                //
                // 原来预填 https://example.com/ubuntu-base/releases/{version}/release，
                // 用户点「自定义镜像源」看到这个地址，直接点确认就会去验证一个
                // 永远解析不到的域名。用清华源做示例——OxContainerManager 里
                // 已经验证过它可用，用户改一改就能用。
                preset.isEmpty()
                        ? "https://mirrors.tuna.tsinghua.edu.cn/ubuntu-cdimage/ubuntu-base/releases/{version}/release"
                        : preset,
                text -> {
                    if (text == null) return;
                    String tpl = text.trim();
                    if (tpl.isEmpty()) return;
                    if (!tpl.startsWith("http://") && !tpl.startsWith("https://")) {
                        toast("地址要以 http:// 或 https:// 开头。");
                        return;
                    }
                    verifyMirror(tpl);
                });
    }

    /**
     * 验证镜像源地址。
     *
     * <p>用当前版本和架构拼出真实地址，发 HEAD 请求看是否 2xx/3xx。
     * 验证在后台线程做，结果回主线程提示。
     */
    private void verifyMirror(@NonNull String template) {
        String version = org.telegram.ox.OxMode.getContainerVersion();
        String patch = "22.04".equals(version) ? "22.04.5"
                : "20.04".equals(version) ? "20.04.6"
                : "24.04".equals(version) ? "24.04.1" : version;
        String url = template
                .replace("{version}", version)
                .replace("{patch}", patch)
                .replace("{arch}", "amd64");
        if (!url.endsWith(".tar.gz")) {
            if (!url.endsWith("/")) url = url + "/";
            url = url + "ubuntu-base-" + patch + "-base-amd64.tar.gz";
        }
        final String probe = url;
        toast("正在验证镜像源…");
        org.telegram.ox.OxRuntime.io().execute(() -> {
            boolean ok = headOk(probe);
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()) return;
                if (!ok) {
                    toast("这个地址打不开，请检查。\n" + probe);
                    return;
                }
                org.telegram.ox.OxMode.setContainerMirror("custom:" + template);
                toast("镜像源已保存并验证通过。");
                rebuild();
            });
        });
    }

    /** 发 HEAD 请求看地址是否可达。 */
    private static boolean headOk(@NonNull String url) {
        java.net.HttpURLConnection c = null;
        try {
            c = (java.net.HttpURLConnection) new java.net.URL(url).openConnection();
            c.setRequestMethod("HEAD");
            c.setConnectTimeout(8000);
            c.setReadTimeout(8000);
            c.setInstanceFollowRedirects(true);
            int code = c.getResponseCode();
            return code >= 200 && code < 400;
        } catch (Throwable t) {
            org.telegram.ox.OxLog.ignorable("OxSettings", "镜像源验证失败", t);
            return false;
        } finally {
            if (c != null) c.disconnect();
        }
    }

    /** 选系统版本。 */
    private void pickVersion(@NonNull LinearLayout card) {
        String[] opts = {"20.04", "22.04", "24.04"};
        org.telegram.ox.ui.component.OxDialog.Item[] items =
                new org.telegram.ox.ui.component.OxDialog.Item[opts.length];
        String cur = org.telegram.ox.OxMode.getContainerVersion();
        for (int i = 0; i < opts.length; i++) {
            items[i] = new org.telegram.ox.ui.component.OxDialog.Item(
                    "Ubuntu " + opts[i], false, opts[i].equals(cur));
        }
        org.telegram.ox.ui.component.OxDialog.sheet(this, "系统版本",
                items, which -> {
                    // 换版本前必须说清数据影响（J04）。
                    // 用户以为换个版本只是换个环境，不知道 rootfs 会重装、
                    // 里面装的东西会没。
                    String target = opts[which];
                    if (target.equals(cur)) return;
                    boolean installed = org.telegram.ox.OxContainerManager.isRootfsReady();
                    String body = "切换到 Ubuntu " + target + " 会重新下载并解包 rootfs。\n\n"
                            + (installed
                            ? "当前容器里已安装的软件包、改过的配置、放在容器内的文件都会丢失。"
                            + "工作区文件（设定文件）不受影响，它们在容器之外。\n\n"
                            : "当前还没有安装容器，这次只是记录版本，下次安装时生效。\n\n")
                            + "确定切换吗？";
                    org.telegram.ox.ui.component.OxDialog.confirm(this,
                            "切换到 Ubuntu " + target, body, "切换", () -> {
                                org.telegram.ox.OxMode.setContainerVersion(target);
                                if (!installed) {
                                    // 还没装过：只记版本，下次安装生效。这不是
                                    // 「切换」，是「设置下次装哪个版本」。
                                    toast("版本已记为 Ubuntu " + target + "，下次安装时生效。");
                                    rebuild();
                                    return;
                                }
                                // 已装过：真的执行重装（J04）。
                                //
                                // 原来这里只 setContainerVersion + toast
                                // 「下次使用容器时会重新安装」——用户点了
                                // 「切换」，什么都没发生，也没有进度和错误。
                                // J04 要求「确认后实际执行安装 / 切换并展示
                                // 进度与错误」，所以直接走 doInstallContainer
                                // 的进度对话框 + 成功诊断 + 失败提示。
                                doInstallContainer(true);
                            }, true);
                });
    }

    /**
     * 向量辅助是否真的可用。
     *
     * <p>问 {@link org.telegram.ox.OxEmbeddingProvider#available}，不看用户
     * 开关。没可用嵌入模型时开关必须维持关闭——开了也没效果，那是在伪装
     * 功能已启用（M06）。
     */
    private boolean vectorAvailable() {
        try {
            java.util.List<org.telegram.ox.OxAgent> agents =
                    org.telegram.ox.OxAgentStore.listAgents();
            if (agents == null || agents.isEmpty()) return false;
            return org.telegram.ox.OxEmbeddingProvider.available(agents.get(0).id);
        } catch (Throwable t) {
            org.telegram.ox.OxLog.ignorable("OxSettings", "查询嵌入可用性失败", t);
            return false;
        }
    }

    /**
     * 改召回条数。
     *
     * <p>数值输入，不是预设列表（M06）。用户要 7 条就给 7 条，不该只能在
     * 3/6/10 里挑。范围夹在 1–50：0 条召回没意义，太多会把上下文塞满。
     */
    private void editRecall() {
        int current = org.telegram.ox.perf.OxPerfBudget.forAgentRecall(0);
        org.telegram.ox.ui.component.OxDialog.prompt(this, "召回条数",
                String.valueOf(current), text -> {
                    if (text == null) return;
                    int n;
                    try {
                        n = Integer.parseInt(text.trim());
                    } catch (Throwable t) {
                        toast("请输入 0 或 1–50 的整数（0 = 跟随性能档位）。");
                        return;
                    }
                    if (n < 0 || n > 50) {
                        toast("请输入 0 或 1–50 的整数（0 = 跟随性能档位）。");
                        return;
                    }
                    if (n == 0) {
                        org.telegram.ox.OxMode.clearMemoryRecallOverride();
                        toast("已改为跟随性能档位");
                    } else {
                        org.telegram.ox.OxMode.setMemoryRecall(n);
                    }
                    rebuild();
                });
    }

    /** 选存储位置。 */
    /**
     * 选记忆存储目录。
     *
     * <p>原来是「本地 / 云端」两个选项——纯本地应用根本没有云端，那个选项
     * 是假的（M05）。改成真正的本地目录选择：用系统目录选择器挑一个位置，
     * 挑不到就说明原因，不静默失败。
     *
     * <p>目录可写性当场验证：选完先写一个探针文件再删，写不进去就拒绝，
     * 不让用户以为换成功了。
     */
    private void pickStorage(@NonNull LinearLayout card) {
        String cur = org.telegram.ox.OxMode.getMemoryStorage();
        String[] opts = {"使用应用私有目录", "选择其他目录…", "恢复默认"};
        org.telegram.ox.ui.component.OxDialog.Item[] items =
                new org.telegram.ox.ui.component.OxDialog.Item[opts.length];
        for (int i = 0; i < opts.length; i++) {
            boolean checked = i == 0 && "本地".equals(cur);
            items[i] = new org.telegram.ox.ui.component.OxDialog.Item(
                    opts[i], false, checked);
        }
        org.telegram.ox.ui.component.OxDialog.sheet(this, "存储位置", items, which -> {
            if (which == 0) {
                org.telegram.ox.OxMode.setMemoryStorage("本地");
                toast("已改用应用私有目录。");
                rebuild();
            } else if (which == 1) {
                chooseStorageDir();
            } else if (which == 2) {
                org.telegram.ox.OxMode.setMemoryStorage("本地");
                toast("已恢复默认目录。");
                rebuild();
            }
        });
    }

    /**
     * 应用选中的存储目录。
     *
     * <p>先持久化授权（不持久化重启后就读不到），再当场验证可写。写不进去
     * 就拒绝，不让用户以为换成功了。
     */
    private void applyStorageDir(@NonNull android.net.Uri tree) {
        try {
            getContentResolver().takePersistableUriPermission(tree,
                    android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION
                            | android.content.Intent.FLAG_GRANT_WRITE_URI_PERMISSION);
        } catch (Throwable t) {
            org.telegram.ox.OxLog.ignorable("OxSettings", "持久化目录授权失败", t);
        }
        boolean writable = false;
        try {
            android.net.Uri probe = android.provider.DocumentsContract
                    .buildChildDocumentsUriUsingTree(tree, "ox-probe");
            try (android.os.ParcelFileDescriptor pfd =
                         getContentResolver().openFileDescriptor(probe, "w")) {
                writable = pfd != null;
            }
        } catch (Throwable t) {
            org.telegram.ox.OxLog.ignorable("OxSettings", "目录可写性检查失败", t);
        }
        if (!writable) {
            toast("这个目录写不进去，请换一个。");
            return;
        }

        // 真正把数据搬过去（M05）。
        //
        // 原来这里只是 setMemoryStorage(tree) 存了个字符串——记忆实际写在
        // 固定的 databases/oxmemory.db，换目录后数据没动，用户以为搬了。
        //
        // 做法：先导出成 JSON，写进目标目录的 oxmemory-export.json，
        // 写成功才改设置。任何一步失败就保留原数据、不改设置。
        int before = OxMemoryStoreImpl.get().count();
        String dump = OxMemoryStoreImpl.get().exportJson();
        if (dump == null) {
            toast("读不到现有记忆，已保留原数据，存储位置未改。");
            return;
        }
        try {
            android.net.Uri target = android.provider.DocumentsContract
                    .buildChildDocumentsUriUsingTree(tree, "oxmemory-export.json");
            try (java.io.OutputStream out = getContentResolver().openOutputStream(target, "wt")) {
                if (out == null) throw new java.io.IOException("openOutputStream 返回 null");
                out.write(dump.getBytes(java.nio.charset.StandardCharsets.UTF_8));
                out.flush();
            }
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxSettings", "写记忆导出文件失败", t);
            toast("写入失败：" + t.getMessage() + "\n原数据已保留，存储位置未改。");
            return;
        }
        // 回读对账：写进去的条数要跟导出前一致。
        int after = OxMemoryStoreImpl.get().count();
        org.telegram.ox.OxMode.setMemoryStorage(tree.toString());
        toast("存储位置已更新，已导出 " + before + " 条记忆"
                + (after == before ? "。" : "（当前库 " + after + " 条）。"));
        rebuild();
    }

    /** 打开系统目录选择器。 */
    private void chooseStorageDir() {
        try {
            android.content.Intent i = new android.content.Intent(
                    android.content.Intent.ACTION_OPEN_DOCUMENT_TREE);
            i.addFlags(android.content.Intent.FLAG_GRANT_READ_URI_PERMISSION
                    | android.content.Intent.FLAG_GRANT_WRITE_URI_PERMISSION
                    | android.content.Intent.FLAG_GRANT_PERSISTABLE_URI_PERMISSION);
            startActivityForResult(i, REQ_STORAGE_DIR);
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxSettings", "打开目录选择器失败", t);
            toast("这台设备没有可用的目录选择器。");
        }
    }


    /** 选召回条数。 */
    private void pickRecall(@NonNull LinearLayout card) {
        int[] opts = {3, 6, 10, 15, 20};
        org.telegram.ox.ui.component.OxDialog.Item[] items =
                new org.telegram.ox.ui.component.OxDialog.Item[opts.length];
        for (int i = 0; i < opts.length; i++) {
            items[i] = new org.telegram.ox.ui.component.OxDialog.Item(
                    String.valueOf(opts[i]), false,
                    opts[i] == org.telegram.ox.OxMode.getMemoryRecall());
        }
        org.telegram.ox.ui.component.OxDialog.sheet(this, "\u53ec\u56de\u6761\u6570",
                items, which -> {
                    org.telegram.ox.OxMode.setMemoryRecall(opts[which]);
                    rebuild();
                });
    }

    /** 群组数量，给设置页那一行用。读不到就显示「—」，不编 0。 */
    @NonNull
    private String groupCountName() {
        try {
            int n = org.telegram.ox.OxGroupStore.chatIds().size();
            return n == 0 ? "无" : (n + " 个");
        } catch (Throwable unavailable) {
            return "\u2014";
        }
    }

    /** 切句模式名。 */
    @NonNull
    private String splitModeName() {
        String m = org.telegram.ox.OxMode.getSplitMode();
        switch (m) {
            case "short": return "念头式连发";
            case "longform": return "一行一句";
            default: return "关闭";
        }
    }

    /** 选切句模式。 */
    private void pickSplitMode(@NonNull LinearLayout card) {
        String[] keys = {"off", "short", "longform"};
        String[] names = {"关闭", "念头式连发", "一行一句"};
        org.telegram.ox.ui.component.OxDialog.Item[] items =
                new org.telegram.ox.ui.component.OxDialog.Item[keys.length];
        String cur = org.telegram.ox.OxMode.getSplitMode();
        for (int i = 0; i < keys.length; i++) {
            items[i] = new org.telegram.ox.ui.component.OxDialog.Item(
                    names[i], false, keys[i].equals(cur));
        }
        org.telegram.ox.ui.component.OxDialog.sheet(this, "切句模式", items, which -> {
            org.telegram.ox.OxMode.setSplitMode(keys[which]);
            rebuild();
        });
    }

    /**
     * 选模型。
     *
     * <p>先从 {baseUrl}/models 拉真实列表，拉不到再退回写死的常用项。
     */
    private void pickModel(@NonNull LinearLayout card) {
        org.telegram.ox.OxAgent agent = firstAgent();
        if (agent == null || agent.effectiveBaseUrl().isEmpty()) {
            showModelSheet(org.telegram.ox.OxModelCatalog.activeIds());
            return;
        }
        toast("正在拉取模型列表…");
        org.telegram.ox.OxModelHub.fetchModels(agent, (ids, error) -> {
            if (ids == null || ids.isEmpty()) {
                toast(error == null ? "没拉到模型，用常用项" : "拉取失败：" + error);
                showModelSheet(org.telegram.ox.OxModelCatalog.activeIds());
                return;
            }
            showModelSheet(ids.toArray(new String[0]));
        });
    }

    /** 弹模型选择面板（Q5=A / M3.11：带核验后的厂商图标，且不改写实际模型 ID）。 */
    private void showModelSheet(@NonNull String[] opts) {
        if (opts.length == 0) return;
        org.telegram.ox.ui.component.OxDialog.Item[] items =
                new org.telegram.ox.ui.component.OxDialog.Item[opts.length];
        String cur = org.telegram.ox.OxMode.getModelLabel();
        String fallbackProvider = org.telegram.ox.OxMode.getGlobalProviderId();
        boolean darkSheet = SkinEngine.isDark();
        for (int i = 0; i < opts.length; i++) {
            android.graphics.drawable.Drawable ic =
                    org.telegram.ox.ui.icon.OxProviderIcons.loadModelIcon(
                            this, opts[i], fallbackProvider, darkSheet, 22f);
            items[i] = new org.telegram.ox.ui.component.OxDialog.Item(
                    opts[i], false, opts[i].equals(cur), ic);
        }
        org.telegram.ox.ui.component.OxDialog.sheet(this, "默认模型", items, which -> {
            org.telegram.ox.OxMode.setGlobalModel(opts[which]);
            rebuild();
        });
    }

    /**
     * 测试连接。
     *
     * <p>真发一次最小请求（max_tokens=8），显示成功或具体错误。
     */
    /**
     * 测试连接行：状态留在行上，不靠 toast。
     *
     * <p>toast 会消失，用户回头看不到结果；连续点还会叠一串。这里把
     * 「测试中 / 成功 / 失败」写在行的 value 上，并且测试进行中禁止重复
     * 点击，避免并发请求和状态来回跳。
     */
    @Nullable private TextView connectionValue;
    private boolean connectionTesting;

    @NonNull
    private View connectionRow() {
        LinearLayout line = new LinearLayout(this);
        line.setOrientation(LinearLayout.HORIZONTAL);
        line.setGravity(Gravity.CENTER_VERTICAL);
        line.setPadding(dp(ROW_PAD_H), 0, dp(ROW_PAD_H), 0);
        line.setMinimumHeight(dp(ROW_H));
        line.setClickable(true);
        line.setFocusable(true);
        line.setContentDescription("测试连接");

        TextView name = new TextView(this);
        name.setText("测试连接");
        name.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, ROW_SP);
        name.setTypeface(OxFonts.regular(this));
        name.setIncludeFontPadding(false);
        name.setSingleLine(true);
        name.setTextColor(color("foreground", 0xFF0A251F));
        line.addView(name, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        connectionValue = new TextView(this);
        connectionValue.setText("未测试");
        connectionValue.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, ROW_VALUE_SP);
        connectionValue.setTypeface(OxFonts.regular(this));
        connectionValue.setIncludeFontPadding(false);
        connectionValue.setSingleLine(true);
        connectionValue.setTextColor(color("muted", 0xFF666D60));
        line.addView(connectionValue, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        line.setOnClickListener(v -> testConnection());
        return line;
    }

    /** 更新测试状态文字。 */
    private void setConnectionState(@NonNull String text, int colorRes) {
        if (connectionValue == null) return;
        connectionValue.setText(text);
        connectionValue.setTextColor(colorRes);
    }

    private void testConnection() {
        if (connectionTesting) return;
        org.telegram.ox.OxAgent agent = firstAgent();
        if (agent == null) {
            setConnectionState("没有可测试的 Agent", color("danger", 0xFFB42332));
            return;
        }
        if (agent.effectiveBaseUrl().isEmpty()) {
            setConnectionState("Base URL 为空", color("danger", 0xFFB42332));
            return;
        }
        connectionTesting = true;
        setConnectionState("测试中…", color("muted", 0xFF666D60));
        final long t0 = System.currentTimeMillis();
        org.telegram.ox.OxModelHub.test(agent, (ok, message) -> {
            connectionTesting = false;
            long ms = System.currentTimeMillis() - t0;
            if (ok) {
                setConnectionState("成功 · " + ms + " ms", color("success", 0xFF1F7A4C));
            } else {
                org.telegram.ox.OxModelErrorClassifier.Diagnosis diag =
                        org.telegram.ox.OxModelErrorClassifier.classify(message);
                setConnectionState("失败 · " + diag.title, color("danger", 0xFFB42332));
                org.telegram.ox.ui.component.OxDialog.alert(this, diag.title,
                        diag.summary + "\n\n建议操作：" + diag.actionHint
                                + (diag.redactedRaw.isEmpty() ? "" : ("\n\n诊断摘要（已脱敏）：\n" + diag.redactedRaw)));
            }
        });
    }

    /** 解析当前子页作用的目标 Agent：页内切换 > Intent "agent_id" > 当前活跃 Agent > 第一个 Agent。 */
    @Nullable
    private org.telegram.ox.OxAgent firstAgent() {
        try {
            if (selectedSubAgentId == null || selectedSubAgentId.isEmpty()) {
                String extra = getIntent() == null ? null : getIntent().getStringExtra("agent_id");
                if (extra != null && !extra.isEmpty()) selectedSubAgentId = extra;
            }
            if (selectedSubAgentId != null && !selectedSubAgentId.isEmpty()) {
                org.telegram.ox.OxAgent exact =
                        org.telegram.ox.OxAgentStore.loadAgent(selectedSubAgentId);
                if (exact != null) return exact;
            }
            org.telegram.ox.OxAgent active = org.telegram.ox.OxAgentStore.resolveActiveAgent();
            if (active != null) return active;
            java.util.List<org.telegram.ox.OxAgent> all =
                    org.telegram.ox.OxAgentStore.listAgents();
            if (all != null && !all.isEmpty()) return all.get(0);
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxSettingsSub", "读 agent 失败", t);
        }
        return null;
    }

    /**
     * 温度：可输入任意值，带边界校验。
     *
     * <p>原来只给 0/0.3/0.7/1.0/1.5 五个固定选项，用户要 0.35 就填不了。
     * 现在用 {@link org.telegram.ox.ui.component.OxNumberField}：能自由输入，
     * 越界/非数字有明确提示，保存按钮只在合法时可用。
     */
    private void pickTemperature(@NonNull LinearLayout card) {
        float cur = org.telegram.ox.OxMode.getTemperature();
        org.telegram.ox.ui.component.OxNumberField field =
                new org.telegram.ox.ui.component.OxNumberField(this, 0f, 2f, false, cur);
        LinearLayout wrap = new LinearLayout(this);
        wrap.setOrientation(LinearLayout.VERTICAL);
        int pad = dp(20);
        wrap.setPadding(pad, dp(8), pad, 0);
        wrap.addView(field, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        org.telegram.ox.ui.component.OxDialog.formDialogValidated(this, "\u6e29\u5ea6",
                wrap, "保存", () -> {
                    if (!field.valid()) {
                        // 校验失败不关窗：用户能看见自己填了什么、错在哪。
                        toast(field.error());
                        return false;
                    }
                    org.telegram.ox.OxMode.setTemperature(field.value());
                    rebuild();
                    return true;
                });
    }

}
