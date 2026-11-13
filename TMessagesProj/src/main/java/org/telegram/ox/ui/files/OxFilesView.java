package org.telegram.ox.ui.files;

import android.content.Context;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * 设定文件页。按设计稿 D1 定稿 7-3。
 *
 * <p>四个分组：人设与指令 / 记忆 / 系统 / 私密。
 * 文件名全大写，右侧只显示大小，不显示类型徽章。
 * 「记忆」组标题右边有一个齿轮，快捷跳到记忆设置。
 */
public class OxFilesView extends FrameLayout {

    // ---------- 规格（dp / sp）----------

    /** 状态栏高度。系统绘制。 */
    private static final float STATUS_BAR_H = 48f;
    /** 手势条高度。 */
    private static final float GESTURE_BAR_H = 24f;

    /** 顶栏高度。 */
    private static final float HEADER_H = 52f;
    /** 顶栏图标按钮尺寸。 */
    private static final float HEADER_BTN = 44f;
    /** 顶栏左右内边距。 */
    private static final float HEADER_PAD_H = 8f;
    /** 顶栏标题字号。 */
    private static final float HEADER_SP = 16f;

    /** 内容区左右内边距。 */
    private static final float PAD_H = 16f;
    /** 内容区顶部内边距。 */
    private static final float PAD_TOP = 16f;

    /** 分组标题字号。 */
    private static final float GROUP_SP = 12f;
    /** 分组标题行高。 */
    private static final float GROUP_H = 26f;
    /** 分组标题左边距。 */
    private static final float GROUP_PAD_L = 4f;
    /** 分组标题到卡片的间距。 */
    private static final float GROUP_GAP = 0f;
    /** 分组之间的间距。 */
    private static final float GROUP_BLOCK_GAP = 16f;

    /** 卡片圆角。 */
    private static final float CARD_RADIUS = 16f;
    /** 行高。 */
    private static final float ROW_H = 45.5f;
    /** 行左右内边距。 */
    private static final float ROW_PAD_H = 16f;
    /** 文件名字号。 */
    private static final float NAME_SP = 16f;
    /** 文件名字距。 */
    private static final float NAME_LETTER_SPACING = 0.3f;
    /** 大小字号。 */
    private static final float SIZE_SP = 12f;



    /** 新建文件按钮高度。 */
    private static final float NEW_H = 48f;
    /** 新建文件按钮圆角。 */
    private static final float NEW_RADIUS = 16f;
    /** 新建文件按钮字号。 */
    private static final float NEW_SP = 15f;
    /** 新建按钮顶部间距。 */
    private static final float NEW_GAP = 16f;
    /** 加号图标尺寸。 */
    private static final float NEW_ICON = 16f;
    /** 加号到文字的间距。 */
    private static final float NEW_ICON_GAP = 8f;

    /**
     * 四个分组。每组是「标题 + 若干文件」。
     *
     * <p>第一组三个文件，第二组一个，第三组两个，第四组两个。
     */
    @NonNull
    private static final String[][] GROUPS = {
            {"\u4eba\u8bbe\u4e0e\u6307\u4ee4", "PERSONA.MD", "4.2 KB",
                    "AGENTS.MD", "2.8 KB", "CLAUDE.MD", "1.1 KB"},
            {"\u8bb0\u5fc6", "MEMORY.MD", "18.6 KB"},
            {"\u7cfb\u7edf", "WAIFU.MD", "0.9 KB", "OX.MD", "6.4 KB"},
            {"\u79c1\u5bc6", "SECRET.MD", "1.4 KB", "NSFW.MD", "0.6 KB"},
    };

    /**
     * 用真实文件列表刷新界面。
     *
     * <p>原来 GROUPS 是写死的假数据，文件根本不存在。
     * 这个方法把真实文件名和大小填进去。
     *
     * @param names 文件名（含扩展名）
     * @param sizes 对应的大小文字，如 "2.8 KB"
     */
    public void setFiles(@NonNull java.util.List<String> names,
                         @NonNull java.util.List<String> sizes) {
        // 空列表：给明确空状态，不要渲染一个只有标题的空组
        if (names.isEmpty()) {
            renderEmpty("\u8fd8\u6ca1\u6709\u6587\u4ef6",
                    "\u70b9\u53f3\u4e0b\u89d2 + \u65b0\u5efa\uff0c"
                            + "\u6216\u4ece Agent \u8d44\u6599\u9875\u5bfc\u5165\u3002");
            return;
        }
        // 全部归到一个「工作区文件」分组里，按名字排序
        int n = names.size();
        String[] data = new String[1 + n * 2];
        data[0] = "\u5de5\u4f5c\u533a\u6587\u4ef6";
        for (int i = 0; i < n; i++) {
            data[1 + i * 2] = names.get(i);
            data[2 + i * 2] = sizes.get(i);
        }
        renderGroups(new String[][]{data});
    }

    /**
     * 渲染空状态。
     *
     * <p>说清「为什么空」+「怎么让它不空」，不要只写「暂无数据」。
     */
    private void renderEmpty(@NonNull String title, @NonNull String hint) {
        content.removeAllViews();

        LinearLayout col = new LinearLayout(getContext());
        col.setOrientation(LinearLayout.VERTICAL);
        col.setGravity(android.view.Gravity.CENTER);
        col.setPadding(dp(32), dp(80), dp(32), dp(80));

        TextView t = new TextView(getContext());
        t.setText(title);
        t.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 16);
        t.setTypeface(OxFonts.medium(getContext()));
        t.setIncludeFontPadding(false);
        t.setGravity(android.view.Gravity.CENTER);
        t.setTag("emptyTitle");
        col.addView(t, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        TextView h = new TextView(getContext());
        h.setText(hint);
        h.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 13);
        h.setTypeface(OxFonts.regular(getContext()));
        h.setIncludeFontPadding(false);
        h.setGravity(android.view.Gravity.CENTER);
        h.setTag("emptyHint");
        LinearLayout.LayoutParams hlp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        hlp.topMargin = dp(10);
        col.addView(h, hlp);

        content.addView(col, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        applyStyle();
    }

    private View buildWorkspaceCard() {
        LinearLayout card = new LinearLayout(getContext());
        card.setOrientation(LinearLayout.VERTICAL);
        card.setTag("workspaceCard");
        card.setPadding(dp(16), dp(14), dp(16), dp(14));

        // 标题行：工作区 + 路径
        TextView head = new TextView(getContext());
        head.setText("\u5de5\u4f5c\u533a");
        head.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        head.setTypeface(OxFonts.medium(getContext()));
        head.setIncludeFontPadding(false);
        head.setTag("wsHead");
        card.addView(head, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        TextView path = new TextView(getContext());
        path.setText(workspacePath == null ? "\u672a\u8bbe\u7f6e" : workspacePath);
        path.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);
        path.setTypeface(OxFonts.regular(getContext()));
        path.setIncludeFontPadding(false);
        path.setSingleLine(true);
        path.setEllipsize(android.text.TextUtils.TruncateAt.MIDDLE);
        path.setTag("wsPath");
        LinearLayout.LayoutParams pLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        pLp.topMargin = dp(6);
        card.addView(path, pLp);

        // 一句人话说明（H-04 要求「做清楚」）
        TextView hint = new TextView(getContext());
        hint.setText("\u8fd9\u4e9b\u6587\u4ef6\u4f1a\u88ab\u6ce8\u5165\u5230 Agent \u7684\u4e0a\u4e0b\u6587\u3002"
                + "\u6bcf\u4e2a\u6587\u4ef6\u5c31\u662f\u4e00\u4e2a markdown\uff0c"
                + "\u53ef\u4ee5\u968f\u65f6\u7f16\u8f91\u3002");
        hint.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);
        hint.setTypeface(OxFonts.regular(getContext()));
        hint.setIncludeFontPadding(false);
        hint.setLineSpacing(dp(3), 1f);
        hint.setTag("wsHint");
        LinearLayout.LayoutParams hLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        hLp.topMargin = dp(8);
        card.addView(hint, hLp);

        // 打开配置文件按钮
        TextView open = new TextView(getContext());
        open.setText("\u6253\u5f00\u5de5\u4f5c\u533a\u76ee\u5f55");
        open.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        open.setTypeface(OxFonts.medium(getContext()));
        open.setIncludeFontPadding(false);
        open.setGravity(android.view.Gravity.CENTER);
        open.setClickable(true);
        open.setFocusable(true);
        open.setContentDescription("\u6253\u5f00\u5de5\u4f5c\u533a\u76ee\u5f55");
        open.setTag("wsOpen");
        open.setPadding(dp(14), dp(9), dp(14), dp(9));
        open.setOnClickListener(v -> {
            if (onOpenWorkspace != null) onOpenWorkspace.onOpenWorkspace();
        });
        org.telegram.ox.ui.motion.OxMotion.press(open);
        LinearLayout.LayoutParams oLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        oLp.topMargin = dp(12);
        card.addView(open, oLp);

        return card;
    }

    /** 用给定分组重建内容区。 */
    private void renderGroups(@NonNull String[][] groups) {
        content.removeAllViews();
        // H-04：先放工作区说明卡，再放文件分组。
        content.addView(buildWorkspaceCard());
        View wsGap = new View(getContext());
        content.addView(wsGap, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(GROUP_BLOCK_GAP)));
        for (int i = 0; i < groups.length; i++) {
            content.addView(buildGroup(i, groups[i]));
            if (i < groups.length - 1) {
                View gap = new View(getContext());
                content.addView(gap, new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, dp(GROUP_BLOCK_GAP)));
            }
        }
        applyStyle();
    }

    /** H-04：打开工作区目录。 */
    public interface OnOpenWorkspace {
        void onOpenWorkspace();
    }

    /** 返回回调。 */
    public interface OnBack {
        void onBack();
    }

    /** 文件点击回调。 */
    public interface OnFile {
        void onFile(@NonNull String name);
    }

    /** 高级设置回调。 */
    public interface OnAdvancedSettings {
        void onAdvancedSettings();
    }

    @Nullable private OnAdvancedSettings onAdvancedSettings;

    /** 设置高级设置回调。 */
    public void setOnAdvancedSettings(@Nullable OnAdvancedSettings l) {
        this.onAdvancedSettings = l;
    }

    /** 齿轮回调。 */
    public interface OnMemorySettings {
        void onMemorySettings();
    }

    /** 新建文件回调。 */
    public interface OnNewFile {
        void onNewFile();
    }

    /** 删除文件回调。长按文件行触发。 */
    public interface OnDeleteFile {
        void onDeleteFile(@NonNull String name);
    }

    /** 导入文件回调。 */
    public interface OnImportFile {
        void onImportFile();
    }

    @Nullable private OnBack onBack;
    @Nullable private OnFile onFile;
    @Nullable private OnMemorySettings onMemorySettings;
    @Nullable private OnNewFile onNewFile;
    @Nullable private OnDeleteFile onDeleteFile;
    @Nullable private OnImportFile onImportFile;
    /** 导入按钮。跟新建并排浮在右下角。 */
    @NonNull private LinearLayout importRow;
    @Nullable private Runnable onChooseAgent;
    public void setOnChooseAgent(Runnable action){onChooseAgent=action;}
    public void setAgentTitle(String name){titleView.setText("设定文件 · "+name);}

    /** H-04：设置工作区路径，重建说明卡。 */
    public void setWorkspacePath(@Nullable String path) {
        this.workspacePath = path;
        View card = content.findViewWithTag("workspaceCard");
        if (card != null) {
            TextView p = card.findViewWithTag("wsPath");
            if (p != null) p.setText(path == null ? "\u672a\u8bbe\u7f6e" : path);
        }
    }

    /** H-04：打开工作区目录回调。 */
    public void setOnOpenWorkspace(@Nullable OnOpenWorkspace l) {
        this.onOpenWorkspace = l;
    }
    public void setNoAgent(){newRow.setEnabled(false);renderEmpty("先选择一个Agent","点右上角选择需要管理设定文件的Agent。");}
    public void setAgentFiles(java.util.List<String> names,java.util.List<String> sizes,String waifuStatus){
        setAgentFiles(names, sizes, waifuStatus, null, null, null);
    }

    /** M5.2 / D1 7-3：将人设与性格、AGENTS.md、长期记忆（memory.md）、waifu.md 统一纳入设定文件页分组。 */
    public void setAgentFiles(java.util.List<String> names,
                              java.util.List<String> sizes,
                              String waifuStatus,
                              @Nullable String personaStatus,
                              @Nullable String agentsMdStatus,
                              @Nullable String memoryStatus) {
        newRow.setEnabled(true);
        java.util.List<String> data = new java.util.ArrayList<>();
        data.add("工作区文件");
        for (int i = 0; i < names.size(); i++) {
            String n = names.get(i);
            if (!org.telegram.ox.OxWaifuStore.NAME.equals(n)) {
                data.add(n);
                data.add(sizes.get(i));
            }
        }
        java.util.List<String[]> groups = new java.util.ArrayList<>();
        if (personaStatus != null || agentsMdStatus != null) {
            groups.add(new String[]{
                    "人设与指令",
                    "人设与性格", personaStatus == null ? "未启用" : personaStatus,
                    "AGENTS.md", agentsMdStatus == null ? "0 B" : agentsMdStatus
            });
        }
        if (memoryStatus != null) {
            groups.add(new String[]{
                    "记忆与切句",
                    "长期记忆 (memory.md)", memoryStatus,
                    "waifu.md", waifuStatus
            });
        } else {
            groups.add(new String[]{"回复与切句", "waifu.md", waifuStatus});
        }
        if (data.size() > 1) {
            groups.add(data.toArray(new String[0]));
        }
        renderGroups(groups.toArray(new String[0][]));
        int fileCount = Math.max(0, (data.size() - 1) / 2);
        android.view.View fan = findViewWithTag("ox.effect.fan_preview");
        if (fan instanceof org.telegram.ox.ui.shell.OxFanPreviewView) {
            org.telegram.ox.ui.shell.OxFanPreviewView preview =
                    (org.telegram.ox.ui.shell.OxFanPreviewView) fan;
            preview.setCount(fileCount);
            preview.setOpen(true);
            preview.setImportantForAccessibility(
                    android.view.View.IMPORTANT_FOR_ACCESSIBILITY_YES);
            preview.setClickable(true);
            preview.setFocusable(true);
            preview.setContentDescription("扇形预览，" + fileCount + " 个文件");
        }
    }

    @NonNull private final LinearLayout root;
    @NonNull private final LinearLayout content;
    @NonNull private final TextView titleView;
    /** H-04：工作区路径，显示在说明卡里。 */
    @Nullable private String workspacePath;
    /** H-04：打开工作区目录回调。 */
    @Nullable private OnOpenWorkspace onOpenWorkspace;
    @NonNull private final TextView newButton;
    @NonNull private final LinearLayout newRow;

    public OxFilesView(@NonNull Context context) {
        super(context);

        root = new LinearLayout(context);
        root.setOrientation(LinearLayout.VERTICAL);
        // 状态栏由 Activity 的 fitsSystemWindows 处理，View 里不再加 padding。

        // ---------- 顶栏 ----------
        LinearLayout header = new LinearLayout(context);
        header.setOrientation(LinearLayout.HORIZONTAL);
        header.setGravity(Gravity.CENTER_VERTICAL);
        header.setPadding(dp(HEADER_PAD_H), 0, dp(HEADER_PAD_H), 0);

        ImageView back = new ImageView(context);
        back.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        back.setImageDrawable(new OxIconDrawable(OxIcons.get("back")));
        back.setTag("back");
        // 去掉系统给可点击 ImageView 的默认灰底
        back.setBackground(null);
        header.addView(back, new LinearLayout.LayoutParams(dp(HEADER_BTN), dp(HEADER_BTN)));

        titleView = new TextView(context);
        titleView.setText("\u8bbe\u5b9a\u6587\u4ef6");
        titleView.setTextSize(TypedValue.COMPLEX_UNIT_SP, HEADER_SP);
        titleView.setTypeface(OxFonts.medium(context));
        titleView.setIncludeFontPadding(false);
        titleView.setSingleLine(true);titleView.setEllipsize(android.text.TextUtils.TruncateAt.END);
        titleView.setGravity(Gravity.CENTER);
        header.addView(titleView, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        // 页头「…」给三个入口：选择 Agent / 记忆设置 / 高级设置。
        //
        // 原来这里只做「选择 Agent」，而记忆设置的齿轮挂在「记忆」组标题上，
        // 可动态数据里记忆组常常不存在，齿轮就永远不显示——设置入口实际
        // 不可达（E03 实测）。把两个设置项都提到页头，不依赖某个组存在。
        ImageView choose=org.telegram.ox.ui.shell.OxAction.icon(context,"more","更多",org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);
        choose.setOnClickListener(v->{
            if (!(getContext() instanceof android.app.Activity)) return;
            // M4.15：这一项切换的是「这些设定文件属于哪个 Agent」，不是选择某个文件。
            // 标题已显示当前归属（设定文件 · X），菜单文案也按真实对象写。
            String[] labels = {"切换归属 Agent", "记忆设置", "高级设置"};
            org.telegram.ox.ui.component.OxDialog.list(
                    (android.app.Activity) getContext(), labels, which -> {
                        if (which == 0) {
                            if (onChooseAgent != null) onChooseAgent.run();
                        } else if (which == 1) {
                            if (onMemorySettings != null) onMemorySettings.onMemorySettings();
                        } else if (which == 2) {
                            if (onAdvancedSettings != null) onAdvancedSettings.onAdvancedSettings();
                        }
                    });
        });
        header.addView(choose,new LinearLayout.LayoutParams(dp(HEADER_BTN),dp(HEADER_BTN)));

        root.addView(header, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(HEADER_H)));

        // ---------- 滚动区 ----------
        ScrollView scroll = new ScrollView(context);
        scroll.setFillViewport(true);
        content = new LinearLayout(context);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(dp(PAD_H), dp(PAD_TOP), dp(PAD_H), dp(96));


        // 新建文件按钮：加号 + 文字，整体居中。
        // 原来用 drawableLeft，加号贴在按钮最左边，跟文字离很远。
        newRow = new LinearLayout(context);
        newRow.setPadding(dp(18),dp(10),dp(18),dp(10));newRow.setMinimumHeight(dp(44));
        newRow.setOrientation(LinearLayout.HORIZONTAL);
        newRow.setGravity(Gravity.CENTER);
        newRow.setClickable(true);
        newRow.setContentDescription("新建文件");
        newRow.setFocusable(true);
        newRow.setTag("newFile");

        ImageView plusIcon = new ImageView(context);
        plusIcon.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        plusIcon.setImageDrawable(new OxIconDrawable(OxIcons.get("plus")));
        plusIcon.setTag("newFileIcon");
        LinearLayout.LayoutParams piLp = new LinearLayout.LayoutParams(
                dp(NEW_ICON), dp(NEW_ICON));
        piLp.rightMargin = dp(NEW_ICON_GAP);
        newRow.addView(plusIcon, piLp);

        newButton = new TextView(context);
        newButton.setText("\u65b0\u5efa\u6587\u4ef6");
        newButton.setTextSize(TypedValue.COMPLEX_UNIT_SP, NEW_SP);
        newButton.setTypeface(OxFonts.regular(context));
        newButton.setIncludeFontPadding(false);
        newButton.setGravity(Gravity.CENTER);
        newButton.setTag("newFileLabel");
        newRow.addView(newButton, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 导入按钮（G01）。
        //
        // 原来只有「新建文件」，没有导入入口——onImportFile 回调定义了、
        // Activity 也接了，但界面上没有任何地方触发它，等于死代码。
        // 用户没法把外部文件导进 Agent 的设定文件里。
        importRow = new LinearLayout(context);
        importRow.setPadding(dp(18), dp(10), dp(18), dp(10));
        importRow.setMinimumHeight(dp(44));
        importRow.setOrientation(LinearLayout.HORIZONTAL);
        importRow.setGravity(Gravity.CENTER);
        importRow.setClickable(true);
        importRow.setFocusable(true);
        importRow.setContentDescription("导入文件");
        importRow.setTag("importFile");

        ImageView importIcon = new ImageView(context);
        importIcon.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        importIcon.setImageDrawable(new OxIconDrawable(OxIcons.get("file")));
        importIcon.setTag("importFileIcon");
        LinearLayout.LayoutParams iiLp = new LinearLayout.LayoutParams(
                dp(NEW_ICON), dp(NEW_ICON));
        iiLp.rightMargin = dp(NEW_ICON_GAP);
        importRow.addView(importIcon, iiLp);

        TextView importLabel = new TextView(context);
        importLabel.setText("\u5bfc\u5165\u6587\u4ef6");
        importLabel.setTextSize(TypedValue.COMPLEX_UNIT_SP, NEW_SP);
        importLabel.setTypeface(OxFonts.regular(context));
        importLabel.setIncludeFontPadding(false);
        importLabel.setGravity(Gravity.CENTER);
        importLabel.setTag("importFileLabel");
        importRow.addView(importLabel, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        scroll.addView(content, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        root.addView(scroll, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

        addView(root,new LayoutParams(-1,-1));

        // 文件页的可选特效层（LeiBox）。
        //
        // 挂在最外层 FrameLayout 的 index 0（root 之下）：装饰在文件列表
        // 背后，不挡点击、不进无障碍树、开关关着时 GONE。文件名和路径
        // 必须始终清晰可读。
        attachFilesEffect("fan_preview", "ox.effect.fan_preview",
                () -> new org.telegram.ox.ui.shell.OxFanPreviewView(context));
        attachFilesEffect("depth_browse", "ox.effect.depth_browse",
                () -> new org.telegram.ox.ui.shell.OxDepthBrowseView(context));

        // 两个按钮并排浮在右下角。
        //
        // 不用 translationX 硬推——新建按钮的文字宽度随字号变，硬推会错位。
        // 包一个横向容器，让布局自己算。
        LinearLayout fabRow = new LinearLayout(context);
        fabRow.setOrientation(LinearLayout.HORIZONTAL);
        fabRow.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout.LayoutParams importInRow = new LinearLayout.LayoutParams(-2, -2);
        importInRow.rightMargin = dp(8);
        fabRow.addView(importRow, importInRow);
        fabRow.addView(newRow, new LinearLayout.LayoutParams(-2, -2));
        FrameLayout.LayoutParams floating=new FrameLayout.LayoutParams(-2,-2,Gravity.BOTTOM|Gravity.END);
        floating.rightMargin=dp(16);floating.bottomMargin=dp(16);addView(fabRow,floating);
        org.telegram.ox.ui.shell.OxAction.apply(back,org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);

        back.setOnClickListener(v -> {
            if (onBack != null) onBack.onBack();
        });
        org.telegram.ox.ui.motion.OxMotion.press(back);
        newRow.setOnClickListener(v -> {
            if (onNewFile != null) onNewFile.onNewFile();
        });
        org.telegram.ox.ui.motion.OxMotion.press(newButton);
        importRow.setOnClickListener(v -> {
            if (onImportFile != null) onImportFile.onImportFile();
        });
        org.telegram.ox.ui.motion.OxMotion.press(importRow);

        applyStyle();
    }

    // ---------- 对外 ----------

    public void setOnBack(@Nullable OnBack l) {
        this.onBack = l;
    }

    public void setOnFile(@Nullable OnFile l) {
        this.onFile = l;
    }

    public void setOnMemorySettings(@Nullable OnMemorySettings l) {
        this.onMemorySettings = l;
    }

    public void setOnDeleteFile(@Nullable OnDeleteFile l) {
        this.onDeleteFile = l;
    }

    public void setOnImportFile(@Nullable OnImportFile l) {
        this.onImportFile = l;
    }

    public void setOnNewFile(@Nullable OnNewFile l) {
        this.onNewFile = l;
    }

    public void onSkinChanged() {
        applyStyle();
    }

    // ---------- 内部 ----------

    /**
     * 建一个分组。
     *
     * @param index 组序号，用来生成 tag
     * @param data  第一个是组标题，后面是「文件名 / 大小」成对
     */
    @NonNull
    private View buildGroup(int index, @NonNull String[] data) {
        LinearLayout block = new LinearLayout(getContext());
        block.setOrientation(LinearLayout.VERTICAL);
        // 打 tag：applyStyle 靠它数实际有几组
        block.setTag("groupWrap:" + index);
        LinearLayout.LayoutParams blockLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        if (index > 0) blockLp.topMargin = dp(GROUP_BLOCK_GAP);
        block.setLayoutParams(blockLp);

        // 组标题行
        LinearLayout headRow = new LinearLayout(getContext());
        headRow.setOrientation(LinearLayout.HORIZONTAL);
        headRow.setGravity(Gravity.CENTER_VERTICAL);
        headRow.setPadding(dp(GROUP_PAD_L), 0, 0, 0);

        TextView head = new TextView(getContext());
        head.setText(data[0]);
        head.setTextSize(TypedValue.COMPLEX_UNIT_SP, GROUP_SP);
        head.setTypeface(OxFonts.medium(getContext()));
        head.setIncludeFontPadding(false);
        head.setTag("groupTitle:" + index);
        headRow.addView(head, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        // H-05：删掉组标题右侧的齿轮。
        //
        // 原来「记忆」组标题右边挂一个齿轮，点开是「记忆设置 / 高级设置」。
        // 两个入口在设置页都有独立子页（记忆组 / 高级设置），这里是重复的。
        // 文件行本身没有齿轮——H-05 说的「文件右边的设置按钮」就是这一个。

        block.addView(headRow, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(GROUP_H)));

        // 卡片
        LinearLayout card = new LinearLayout(getContext());
        card.setOrientation(LinearLayout.VERTICAL);
        card.setTag("groupCard:" + index);
        LinearLayout.LayoutParams cardLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        cardLp.topMargin = dp(GROUP_GAP);

        for (int i = 1; i + 1 < data.length; i += 2) {
            card.addView(buildRow(data[i], data[i + 1]));
        }

        block.addView(card, cardLp);
        return block;
    }

    @NonNull
    private View buildRow(@NonNull String name, @NonNull String size) {
        LinearLayout row = new LinearLayout(getContext());
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(ROW_PAD_H), 0, dp(ROW_PAD_H), 0);
        row.setClickable(true);
        // F-09：文件行。
        row.setContentDescription("\u6587\u4ef6");
        row.setFocusable(true);
        row.setTag("file:" + name);
        row.setOnLongClickListener(v -> {
            if (onDeleteFile != null) {
                onDeleteFile.onDeleteFile(name);
                return true;
            }
            return false;
        });
        row.setOnClickListener(v -> {
            if (onFile != null) onFile.onFile(name);
        });
        org.telegram.ox.ui.motion.OxMotion.press(row);

        TextView nameView = new TextView(getContext());
        nameView.setText(name);
        nameView.setTextSize(TypedValue.COMPLEX_UNIT_SP, NAME_SP);
        nameView.setTypeface(OxFonts.regular(getContext()));
        nameView.setIncludeFontPadding(false);
        nameView.setSingleLine(true);
        nameView.setLetterSpacing(NAME_LETTER_SPACING / NAME_SP);
        nameView.setTag("fileName");
        row.addView(nameView, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        TextView sizeView = new TextView(getContext());
        sizeView.setText(size);
        sizeView.setTextSize(TypedValue.COMPLEX_UNIT_SP, SIZE_SP);
        sizeView.setTypeface(OxFonts.regular(getContext()));
        sizeView.setIncludeFontPadding(false);
        sizeView.setSingleLine(true);
        sizeView.setTag("fileSize");
        row.addView(sizeView, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        row.setMinimumHeight(dp(ROW_H));
        return row;
    }

    private void applyStyle() {
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int bg = page.color("background", 0xFFF6F2E9);
        int fg = page.color("foreground", 0xFF0A251F);
        int muted = page.color("muted", 0xFF666D60);
        int surface = page.color("surface", 0xFFFFFCF3);
        int sunken = page.color("surfaceSunken", 0xFFF1EEE5);
        int border = page.color("borderColor", 0xFFDAD9CD);
        int accentText = page.color("accentText", 0xFF567500);

        root.setBackgroundColor(bg);
        titleView.setTextColor(fg);

        // H-04：工作区说明卡配色。
        View wsCard = content.findViewWithTag("workspaceCard");
        if (wsCard != null) {
            GradientDrawable d = new GradientDrawable();
            d.setColor(surface);
            d.setCornerRadius(dp(CARD_RADIUS));
            d.setStroke(dp(1), border);
            wsCard.setBackground(d);
            View h = wsCard.findViewWithTag("wsHead");
            if (h != null) ((TextView) h).setTextColor(fg);
            View pv = wsCard.findViewWithTag("wsPath");
            if (pv != null) ((TextView) pv).setTextColor(muted);
            View hv = wsCard.findViewWithTag("wsHint");
            if (hv != null) ((TextView) hv).setTextColor(muted);
            View ov = wsCard.findViewWithTag("wsOpen");
            if (ov != null) {
                GradientDrawable od = new GradientDrawable();
                od.setColor(sunken);
                od.setCornerRadius(dp(CARD_RADIUS));
                od.setStroke(dp(1), border);
                ov.setBackground(od);
                ((TextView) ov).setTextColor(accentText);
            }
        }

        View back = root.findViewWithTag("back");
        if (back != null) ((ImageView) back).setColorFilter(fg);

        // 分组标题
        //
        // 不能用 GROUPS.length：setFiles 传的是动态数据，
        // 组数是运行时决定的，跟静态 GROUPS 对不上。
        // 按 content 的实际子 View 数量遍历（每组一个卡片 + 可能的间距）。
        int groupCount = 0;
        for (int i = 0; i < content.getChildCount(); i++) {
            if (content.getChildAt(i).getTag() != null
                    && content.getChildAt(i).getTag().toString().startsWith("groupWrap:")) {
                groupCount++;
            }
        }
        for (int i = 0; i < groupCount; i++) {
            View t = content.findViewWithTag("groupTitle:" + i);
            if (t != null) ((TextView) t).setTextColor(accentText);

            View card = content.findViewWithTag("groupCard:" + i);
            if (card != null) {
                GradientDrawable d = new GradientDrawable();
                d.setShape(GradientDrawable.RECTANGLE);
                d.setColor(surface);
                d.setCornerRadius(dp(CARD_RADIUS));
                card.setBackground(d);
            }
        }


        // 文件名和大小
        //
        // H-09：状态是「未创建」的行，文件名也变灰——一眼看出这个文件还不存在。
        for (View v : findAll(content, "fileName")) ((TextView) v).setTextColor(fg);
        for (View v : findAll(content, "fileSize")) {
            TextView tv = (TextView) v;
            tv.setTextColor(muted);
            // 同一行里找文件名，看状态是不是「未创建」。
            View row = (View) tv.getParent();
            View name = row == null ? null : row.findViewWithTag("fileName");
            if (name instanceof TextView) {
                String status = tv.getText() == null ? "" : tv.getText().toString();
                if (status.startsWith("\u672a\u521b\u5efa")) {
                    ((TextView) name).setTextColor(muted);
                }
            }
        }

        newButton.setBackground(null);
        org.telegram.ox.ui.shell.OxAction.apply(newRow,org.telegram.ox.ui.shell.OxAction.Role.PRIMARY);
    }

    /** 递归找所有带指定 tag 的 View。 */
    @NonNull
    private static java.util.List<View> findAll(@NonNull View rootView, @NonNull String tag) {
        java.util.List<View> out = new java.util.ArrayList<>();
        collect(rootView, tag, out);
        return out;
    }

    private static void collect(@NonNull View v, @NonNull String tag,
                                @NonNull java.util.List<View> out) {
        if (tag.equals(v.getTag())) out.add(v);
        if (v instanceof ViewGroup) {
            ViewGroup g = (ViewGroup) v;
            for (int i = 0; i < g.getChildCount(); i++) {
                collect(g.getChildAt(i), tag, out);
            }
        }
    }

    private int dp(float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics()));
    }

    /**
     * 挂一层文件页特效（LeiBox）。
     *
     * <p>跟其他页面同一套规则：复用、不接收触摸、不进无障碍树、
     * 开关关着时 GONE。文件页额外一条：文件名和路径必须始终清晰可读。
     */
    private void attachFilesEffect(@NonNull String effectId,
                                   @NonNull String tag,
                                   @NonNull java.util.function.Supplier<android.view.View> factory) {
        android.view.View layer = findViewWithTag(tag);
        if (layer == null) {
            layer = factory.get();
            layer.setTag(tag);
            layer.setClickable(false);
            layer.setFocusable(false);
            layer.setImportantForAccessibility(android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            // 加在最上层，不是 index 0——index 0 被滚动内容完全盖住，
            // 层在画但用户看不见（设置页/聊天页踩过同一个坑）。
            addView(layer, new FrameLayout.LayoutParams(-1, -1));
        }
        boolean on = org.telegram.ox.ui.shell.OxEffect.shouldDraw(effectId, isShown());
        layer.setVisibility(on ? android.view.View.VISIBLE : android.view.View.GONE);
    }

    /**
     * attach 之后重新校正文件页效果层。
     *
     * <p>构建期 {@code isShown()} 还是 false，{@code attachFilesEffect} 会把层
     * 设成 GONE。attach 之后才知道真的可见。
     */
    @Override
    protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        post(() -> {
            refreshFilesEffect("fan_preview", "ox.effect.fan_preview");
            refreshFilesEffect("depth_browse", "ox.effect.depth_browse");
        });
    }

    private void refreshFilesEffect(@NonNull String effectId, @NonNull String tag) {
        android.view.View layer = findViewWithTag(tag);
        if (layer == null) return;
        boolean on = org.telegram.ox.ui.shell.OxEffect.shouldDraw(effectId, isShown());
        layer.setVisibility(on ? android.view.View.VISIBLE : android.view.View.GONE);
        org.telegram.ox.ui.shell.OxEffect.setFrozen(layer,
                org.telegram.ox.OxMode.isReducedMotion());
    }
}
