package org.telegram.ox.ui.home;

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
import org.telegram.ox.ui.shell.OxCharRainView;
import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.R;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.skin.Contrast;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

import java.util.ArrayList;
import java.util.List;

/**
 * 主页卡片瀑布流。按设计稿 D1 定稿 2-1。
 *
 * <p>顶栏 52dp（「家」+ 更多），下面是一列卡片：全宽大卡、两列小卡、全宽卡。
 * 卡片统一 118dp 高、16dp 圆角，两列之间 10dp，行间 10dp。
 * 右下角浮一个「编辑」胶囊，84×44，圆角 22（与顶栏设置按钮同为 44dp 高）。
 */
public class OxHomeView extends FrameLayout {

    // ---------- 规格（dp / sp）----------

    /** 状态栏高度。系统绘制。 */
    private static final float STATUS_BAR_H = 48f;

    /**
     * E-11：拖拽 ghost 的阴影高度（dp）。
     *
     * <p>静态卡片靠 {@code OxMaterial} 的 outline shadow。拖拽时卡片「离地」
     * 了，阴影该更深——elevation 12dp 让系统阴影自然加深，不用另画一层。
     *
     * <p>为什么不用模糊/液态玻璃：竞品实测（{@code O-竞品实测.md}）Chatbox
     * 的拖拽态是「放大 + 阴影」，没有液态玻璃。模糊要额外一层 RenderEffect
     * （API 31+）或 RenderScript（已废弃），拖拽时每帧重算会掉帧。
     */
    public static final float DRAG_GHOST_ELEVATION_DP = 12f;

    /** E-11：拖拽 ghost 的放大倍数。 */
    public static final float DRAG_GHOST_SCALE = 1.025f;
    /** 手势条高度。 */
    private static final float GESTURE_BAR_H = 24f;

    /** 顶栏高度。 */
    private static final float HEADER_H = 52f;
    /** 顶栏左右内边距。 */
    private static final float HEADER_PAD_H = 16f;
    /** 顶栏标题字号。 */
    private static final float HEADER_SP = 25f;
    /** 顶栏更多图标尺寸。 */
    private static final float HEADER_MORE = 20f;
    /** 顶栏更多的触摸区尺寸。图标 16dp，外面留够手指的位置。 */
    private static final float HEADER_MORE_BTN = 44f;

    /** 内容区左右内边距。 */
    private static final float PAD_H = 16f;
    /** 内容区顶部内边距。 */
    private static final float PAD_TOP = 6f;

    /** 卡片圆角。 */
    private static final float CARD_RADIUS = 18f;
    /** 卡片高度。 */
    private static final float CARD_H = 118f;
    /** 卡片内边距。 */
    private static final float CARD_PAD = 15f;
    /** 深色下卡片的描边宽度。内描边会吃掉内容区，内边距要减掉这个值。 */
    private static final float CARD_STROKE = 1.5f;
    /** 两列之间的间距。 */
    private static final float COL_GAP = 10f;
    /** 行之间的间距。 */
    private static final float ROW_GAP = 10f;

    /** 卡片标签字号。 */
    private static final float LABEL_SP = 12f;
    /** 卡片标签行高。 */
    private static final float LABEL_H = 15f;
    /** 卡片正文字号。 */
    private static final float BODY_SP = 14f;
    /** 卡片正文行高倍数。 */
    private static final float BODY_LINE_MULT = 1.45f;
    /** 卡片脚注字号。 */
    private static final float FOOT_SP = 11f;
    /** 卡片脚注行高。 */
    /**
     * 脚注行高。
     *
     * <p>原来是 15dp，但只有 foot 没有 big/body 时 foot 用 bodySp 字号
     * （约 20sp），15dp 装不下会被裁掉，看起来像贴顶。
     * 提到 22dp 装得下。
     */
    private static final float FOOT_H = 22f;

    /** 大数字字号。 */
    private static final float BIG_SP = 42f;
    /** 大数字行高。留够 44sp 字体的位置，又不挤掉下面的副标题。 */
    private static final float BIG_H = 46f;

    /** E-03：长按多久才进拖拽态。与 LB16.2 的 Agent 列表拖拽保持一致。 */
    private static final long DRAG_LONG_PRESS_MS = 400L;
    /** E-03：进拖拽前允许的手指抖动。超过就判定为滚动，取消长按。 */
    private static final float DRAG_SLOP = 8f;

    /** 编辑按钮宽度。 */
    private static final float EDIT_W = 84f;
    /** 编辑按钮高度。 */
    private static final float EDIT_H = 44f;
    /** 编辑按钮圆角。 */
    private static final float EDIT_RADIUS = 22f;
    /** 编辑按钮字号。 */
    private static final float EDIT_SP = 14f;
    /** 编辑按钮图标尺寸。 */
    private static final float EDIT_ICON = 17f;
    /** 编辑按钮图标到文字的间距。 */
    private static final float EDIT_ICON_GAP = 6f;
    /** 编辑按钮距右边距。 */
    private static final float EDIT_MARGIN_R = 16f;
    /** 编辑按钮距底边距。 */
    private static final float EDIT_MARGIN_B = 10f;

    /** 返回回调。 */
    public interface OnBack {
        void onBack();
    }

    /** 卡片点击回调。 */
    public interface OnCard {
        void onCard(@NonNull String id);
    }

    /** 编辑回调。 */
    public interface OnEdit {
        void onEdit();
    }

    /** 右上角更多回调。 */
    public interface OnMore {
        void onMore();
    }

    @Nullable private OnBack onBack;
    @Nullable private OnCard onCard;
    @Nullable private OnEdit onEdit;
    @Nullable private OnMore onMore;
    /** 是否在编辑态。 */
    private boolean editing = false;
    /** 编辑态下每张卡片右上角的显隐开关。 */
    @NonNull private final java.util.List<View> editToggles = new java.util.ArrayList<>();
    /** 编辑态下每张卡片右下角的尺寸手柄。 */
    @NonNull private final java.util.List<View> editHandles = new java.util.ArrayList<>();


    /** 卡片数据。顺序就是显示顺序。 */
    @NonNull private final List<OxCardData> cardData = new ArrayList<>();
    /** 卡片 id → 卡片视图。拖动和改尺寸时用。 */
    @NonNull private final java.util.Map<String, View> cardViews = new java.util.HashMap<>();
    /** 卡片 id → 外层包装（含编辑角标）。 */
    @NonNull private final java.util.Map<String, View> cardWraps = new java.util.HashMap<>();


    @NonNull private final FrameLayout root;
    @NonNull private final OxCardGrid cards;
    private final ScrollView cardScroll;
    private final TextView addButton;
    /** G-06：点标题回顶部要用。 */
    @Nullable private ScrollView scrollView;
    private final LinearLayout editActions;
    private List<OxCardStore.Entry> editBefore;
    private List<OxCardStore.Entry> dragBefore;
    @NonNull private final TextView titleView;
    /** Q6=B：标题「家」旁的当前活跃 Agent 胶囊（点击切换 Agent，移除无响应的左上汉堡图标）。 */
    @NonNull private final TextView agentCapsule;
    @Nullable private Runnable onSwitchAgent;

    /**
     * 当前视图（LB16）：false = 家，true = Agent。
     *
     * <p>两个视图是同一批卡片的不同顺序——不是两套列表。切换时同一张
     * 卡片从旧位置滑到新位置，靠 OxCardGrid 的 LayoutTransition。
     */
    private boolean agentView;
    /** Floating controls; the gaps let the card stream show and receive touches. */
    @NonNull private final FrameLayout headerBar;
    @NonNull private final FrameLayout moreButton;
    @NonNull private final ImageView moreIcon;
    /** M3.4：首页搜索入口。 */
    @NonNull private final ImageView searchIcon;
    @NonNull private final FrameLayout searchButton;
    @NonNull private final TextView doneButton;
    @NonNull private final LinearLayout editButton;

    public OxHomeView(@NonNull Context context) {
        super(context);

        root = new FrameLayout(context);
        // 状态栏由 Activity 的 window 处理，这里不再占位
        root.setPadding(0, 0, 0, 0);

        // ---------- 顶栏 ----------
        FrameLayout header = new FrameLayout(context);
        header.setTag("home-header");
        header.setClipChildren(false);
        header.setClipToPadding(false);
        headerBar = header;

        LinearLayout leftGroup = new LinearLayout(context);
        leftGroup.setOrientation(LinearLayout.HORIZONTAL);
        leftGroup.setGravity(Gravity.CENTER_VERTICAL);

        titleView = new TextView(context);
        titleView.setText("\u5bb6");
        titleView.setTextSize(TypedValue.COMPLEX_UNIT_SP, HEADER_SP);
        titleView.setTypeface(OxFonts.medium(context));
        titleView.setIncludeFontPadding(false);
        titleView.setTag("home-title");
        titleView.setClickable(true);
        titleView.setFocusable(true);
        titleView.setContentDescription("\u56de\u5230\u9876\u90e8");
        titleView.setOnClickListener(v -> {
            if (scrollView != null) {
                scrollView.smoothScrollTo(0, 0);
            }
        });
        titleView.setGravity(Gravity.CENTER);
        titleView.setMinHeight(dp(44));
        // Q6=B / LIVE02：对齐 Compare-v3 去掉左上角无响应汉堡图标，标题左对齐并在右侧紧跟当前 Agent 切换胶囊。
        titleView.setPadding(dp(16), dp(4), dp(10), dp(4));
        leftGroup.addView(titleView, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        agentCapsule = new TextView(context);
        agentCapsule.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f);
        agentCapsule.setTypeface(OxFonts.medium(context));
        agentCapsule.setIncludeFontPadding(false);
        agentCapsule.setGravity(Gravity.CENTER);
        agentCapsule.setSingleLine(true);
        agentCapsule.setMinHeight(dp(34));
        agentCapsule.setPadding(dp(12), dp(6), dp(12), dp(6));
        agentCapsule.setTag("home-agent-capsule");
        agentCapsule.setClickable(true);
        agentCapsule.setFocusable(true);
        agentCapsule.setOnClickListener(v -> {
            if (onSwitchAgent != null) onSwitchAgent.run();
        });
        org.telegram.ox.ui.motion.OxMotion.press(agentCapsule);
        updateAgentCapsuleText();
        leftGroup.addView(agentCapsule, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        header.addView(leftGroup, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.START | Gravity.CENTER_VERTICAL));

        // 右上角更多：做成真按钮，有触摸区域和点击反馈。
        // 图标本身 16dp，外面包一层 40dp 的触摸区，手指好点。
        moreButton = new FrameLayout(context);
        moreButton.setClickable(true);
        moreButton.setContentDescription("更多选项");
        moreButton.setFocusable(true);
        moreButton.setTag("more");
        moreIcon = new ImageView(context);
        moreIcon.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        moreIcon.setImageDrawable(new OxIconDrawable(OxIcons.get("more")));
        moreIcon.setTag("moreIcon");
        moreButton.addView(moreIcon, new FrameLayout.LayoutParams(
                dp(HEADER_MORE), dp(HEADER_MORE), Gravity.CENTER));
        header.addView(moreButton, new FrameLayout.LayoutParams(
                dp(HEADER_MORE_BTN), dp(HEADER_MORE_BTN), Gravity.END | Gravity.CENTER_VERTICAL));

        // M3.4：搜索放在「更多」左边，同样是 40dp 触摸区。
        searchButton = new FrameLayout(context);
        searchButton.setClickable(true);
        searchButton.setContentDescription("搜索");
        searchButton.setFocusable(true);
        searchButton.setTag("home-search");
        searchIcon = new ImageView(context);
        searchIcon.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        searchIcon.setImageDrawable(new OxIconDrawable(OxIcons.get("search")));
        searchIcon.setTag("searchIcon");
        searchButton.addView(searchIcon, new FrameLayout.LayoutParams(
                dp(HEADER_MORE), dp(HEADER_MORE), Gravity.CENTER));
        FrameLayout.LayoutParams searchLp = new FrameLayout.LayoutParams(
                dp(HEADER_MORE_BTN), dp(HEADER_MORE_BTN), Gravity.END | Gravity.CENTER_VERTICAL);
        searchLp.rightMargin = dp(HEADER_MORE_BTN);
        header.addView(searchButton, searchLp);
        searchButton.setOnClickListener(v -> {
            android.app.Activity activity = activityOf();
            if (activity == null) return;
            activity.startActivity(new android.content.Intent(activity,
                    org.telegram.ox.ui.home.OxHomeSearchActivity.class));
        });
        org.telegram.ox.ui.motion.OxMotion.press(searchButton,
                org.telegram.ox.ui.motion.OxMotion.PRESS_SCALE_SMALL);

        moreButton.setOnClickListener(v -> {
            if (onMore != null) onMore.onMore();
        });
        // 40dp 的小按钮，0.97 看不出来，用 0.90
        org.telegram.ox.ui.motion.OxMotion.press(moreButton,
                org.telegram.ox.ui.motion.OxMotion.PRESS_SCALE_SMALL);

        // 编辑态的「完成」：平时隐藏，进编辑态才出现，跟「更多」同一个位置。
        editActions=new LinearLayout(context);editActions.setOrientation(LinearLayout.HORIZONTAL);
        editActions.setGravity(Gravity.CENTER_VERTICAL);editActions.setPadding(dp(2),dp(2),dp(2),dp(2));
        editActions.setVisibility(GONE);editActions.setTag("edit-actions");
        addButton=new TextView(context);addButton.setText("+");addButton.setTextSize(TypedValue.COMPLEX_UNIT_DIP,22);
        addButton.setGravity(Gravity.CENTER);addButton.setTag("add-card");
        addButton.setContentDescription("添加卡片");addButton.setVisibility(GONE);
        LinearLayout.LayoutParams addLp=new LinearLayout.LayoutParams(dp(44),dp(44));addLp.rightMargin=dp(8);
        editActions.addView(addButton,addLp);addButton.setOnClickListener(v->openCardLibrary());
        doneButton = new TextView(context);
        doneButton.setText("保存");
        doneButton.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        doneButton.setTypeface(OxFonts.medium(context));
        doneButton.setIncludeFontPadding(false);
        doneButton.setGravity(Gravity.CENTER);
        doneButton.setClickable(true);
        doneButton.setContentDescription("保存卡片布局");
        doneButton.setFocusable(true);
        doneButton.setTag("done");
        doneButton.setVisibility(GONE);
        editActions.addView(doneButton,new LinearLayout.LayoutParams(-2,dp(HEADER_MORE_BTN)));
        header.addView(editActions,new FrameLayout.LayoutParams(-2,-2,Gravity.END | Gravity.CENTER_VERTICAL));

        doneButton.setOnClickListener(v -> saveEditing());

        FrameLayout.LayoutParams headerLayout = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        header.setMinimumHeight(dp(HEADER_H));header.setPadding(dp(4),dp(4),dp(HEADER_PAD_H),dp(4));
        headerLayout.topMargin = dp(4);

        // ---------- 滚动区 ----------
        ScrollView scroll = new ScrollView(context);
        scrollView = scroll;
        cardScroll=scroll;
        scroll.setVerticalScrollBarEnabled(false);
        scroll.setFillViewport(true);
        cards = new OxCardGrid(context);
        // 2026-11-12：应用用户选的布局模式（瀑布流 / 列表 / 紧凑）。
        applyHomeLayout();
        // 底部留白 = 编辑按钮高度 + 边距 + 手势条 + 呼吸。
        //
        // 手势条约 24dp，加上它之后最后一张卡才不会被裁
        // （实测「现在」卡片被切掉一半）。
        int bottomPad = dp(78);
        cards.setPadding(dp(PAD_H), dp(4 + HEADER_H + 6 + PAD_TOP), dp(PAD_H), bottomPad);

        buildCards();

        scroll.addView(cards, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        // E-08：滚动区铺满到屏幕底部，不再给手势条留 margin。
        //
        // 背后遮罩透明」。
        //
        // 原来这里 bottomMargin = 24dp，等于把手势条那一条从内容区里
        // 挖掉——卡片滚到那里就被截断，看起来像一层遮罩。
        //
        // 现在滚动区铺满，卡片可以滚到手势条下面（和澎湃 OS / Chatbox
        // 一样）。留白靠 cards 自己的 bottomPad（78dp），足够让最后一张
        // 卡停在一个舒服的位置，而不是被硬切。
        FrameLayout.LayoutParams scrollLayout = new FrameLayout.LayoutParams(-1, -1);
        root.addView(scroll, scrollLayout);
        // Only the initial resting position clears the controls. The viewport itself
        // starts at the page top, so cards can keep moving underneath the lenses.
        header.addOnLayoutChangeListener((v,l,t,r,b,ol,ot,or,ob) -> {
            int top = b + dp(6 + PAD_TOP);
            if (cards.getPaddingTop() != top) {
                cards.setPadding(cards.getPaddingLeft(), top,
                        cards.getPaddingRight(), cards.getPaddingBottom());
            }
        });

        addView(root, new LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        addView(header, headerLayout);

        // 列表底部留出编辑按钮的空间，不然最后一排卡片被压住。
        // 按钮高 EDIT_H + 底边距 EDIT_MARGIN_B + 12dp 呼吸。
        if (scroll != null) {
            scroll.setClipToPadding(false);
            scroll.setPadding(
                    scroll.getPaddingLeft(),
                    scroll.getPaddingTop(),
                    scroll.getPaddingRight(),
                    0);
        }

        // ---------- 编辑按钮（浮在最上层）----------
        editButton = new LinearLayout(context);
        editButton.setOrientation(LinearLayout.HORIZONTAL);
        editButton.setGravity(Gravity.CENTER);
        editButton.setClickable(true);
        editButton.setContentDescription("编辑");
        editButton.setFocusable(true);
        editButton.setTag("edit");
        editButton.setMinimumWidth(dp(EDIT_W));
        editButton.setMinimumHeight(dp(EDIT_H));
        editButton.setPadding(dp(14), dp(8), dp(14), dp(8));

        ImageView editIcon = new ImageView(context);
        editIcon.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        editIcon.setImageDrawable(new OxIconDrawable(OxIcons.get("edit")));
        editIcon.setTag("editIcon");
        LinearLayout.LayoutParams iconLp = new LinearLayout.LayoutParams(
                dp(EDIT_ICON), dp(EDIT_ICON));
        iconLp.rightMargin = dp(EDIT_ICON_GAP);
        editButton.addView(editIcon, iconLp);

        TextView editLabel = new TextView(context);
        editLabel.setText("\u7f16\u8f91");
        editLabel.setTextSize(TypedValue.COMPLEX_UNIT_SP, EDIT_SP);
        editLabel.setTypeface(OxFonts.medium(context));
        editLabel.setIncludeFontPadding(false);
        editLabel.setTag("editLabel");
        editButton.addView(editLabel, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 编辑按钮浮在右下角。
        FrameLayout.LayoutParams editLp = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.END | Gravity.BOTTOM);
        editLp.rightMargin = dp(EDIT_MARGIN_R);
        editLp.bottomMargin = dp(EDIT_MARGIN_B);
        addView(editButton, editLp);

        // 底部悬浮按钮要避开手势条，不然被压住。
        org.telegram.ox.ui.shell.OxInsets.liftAboveGestureBar(
                editButton, EDIT_MARGIN_B);

        editButton.setOnClickListener(v -> {
            if (onEdit != null) onEdit.onEdit();
        });
        org.telegram.ox.ui.motion.OxMotion.press(editButton);

        // 拖动浮层：构造时建好，常驻 View 树，永远在最上层。
        // 懒建的话第一次拖时还没 layout，实测 layerSize=0x0。
        dragOverlay = new FrameLayout(context);
        dragOverlay.setClipChildren(false);
        dragOverlay.setClipToPadding(false);
        dragOverlay.setVisibility(GONE);
        dragOverlay.setClickable(false);
        dragOverlay.setFocusable(false);

        dragGhost = new FrameLayout(context);dragGhost.setTag("drag-card-lens");
        dragGhost.setClickable(false);
        dragOverlay.addView(dragGhost, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT));

        addView(dragOverlay, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.MATCH_PARENT));
        dragOverlay.bringToFront();
        headerBar.bringToFront();

        applyStyle();
    }

    // ---------- 对外 ----------

    /**
     * 把壁纸铺到外层容器。
     *
     * <p>为什么需要单独调：{@code applyStyle()} 在构造函数里跑，
     * 那时这个 View 还没有 parent，壁纸只能设在自身。
     * 而顶栏和底部有 inset padding，只有外层容器铺满才能盖住状态栏和手势条。
     *
     * <p>Activity 在 setContentView + applyTop 之后调这个方法。
     */
    public void applyWallpaperToOuter() {
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            setBackground(null);
            root.setBackground(null);
            org.telegram.ox.ui.shell.OxMaterialScene scene =
                    org.telegram.ox.ui.shell.OxMaterialScene.find(this);
            if (scene != null) scene.invalidate();
        }
    }

    public void setOnBack(@Nullable OnBack l) {
        this.onBack = l;
    }

    public void setOnCard(@Nullable OnCard l) {
        this.onCard = l;
    }

    public void setOnEdit(@Nullable OnEdit l) {
        this.onEdit = l;
    }

    public void setOnMore(@Nullable OnMore l) {
        this.onMore = l;
    }

    /**
     * 进入或退出编辑态。
     *
     * <p>编辑态里每张卡片右上角出现显隐开关，右下角出现尺寸手柄，
     * 顶栏右侧的「更多」换成「完成」。点完成保存并退出。
     */
    public void setEditing(boolean on) {
        if(editing==on)return;
        if(on)editBefore=snapshot();
        editing=on;
        if(!on){stopJiggle();cancelDrag(false);}
        moreButton.setVisibility(on?GONE:VISIBLE);searchButton.setVisibility(on?GONE:VISIBLE);doneButton.setVisibility(on?VISIBLE:GONE);
        addButton.setVisibility(on?VISIBLE:GONE);editActions.setVisibility(on?VISIBLE:GONE);editButton.setVisibility(on?GONE:VISIBLE);
        rebuildCards();if(on)expandEditActions();
    }
    private android.animation.ValueAnimator editExpansion;
    private void expandEditActions(){
        if(editExpansion!=null)editExpansion.cancel();
        if(OxMotion.reduced())return;
        editActions.measure(MeasureSpec.makeMeasureSpec(0,MeasureSpec.UNSPECIFIED),MeasureSpec.makeMeasureSpec(0,MeasureSpec.UNSPECIFIED));
        int width=editActions.getMeasuredWidth();ViewGroup.LayoutParams lp=editActions.getLayoutParams();
        addButton.setAlpha(0);doneButton.setAlpha(0);
        editExpansion=android.animation.ValueAnimator.ofInt(dp(EDIT_W),width);editExpansion.setDuration(OxMotion.duration("base"));
        editExpansion.setInterpolator(new android.view.animation.DecelerateInterpolator());
        editExpansion.addUpdateListener(animation->{lp.width=(int)animation.getAnimatedValue();editActions.setLayoutParams(lp);
            float progress=animation.getAnimatedFraction();addButton.setAlpha(Math.min(1,progress*1.5f));doneButton.setAlpha(Math.max(0,(progress-.25f)/.75f));});
        editExpansion.addListener(new android.animation.AnimatorListenerAdapter(){@Override public void onAnimationEnd(android.animation.Animator animation){
            lp.width=ViewGroup.LayoutParams.WRAP_CONTENT;editActions.setLayoutParams(lp);addButton.setAlpha(1);doneButton.setAlpha(1);}});
        editExpansion.start();
    }

    private List<OxCardStore.Entry> snapshot(){
        List<OxCardStore.Entry> result=new ArrayList<>();
        for(OxCardData d:cardData)result.add(new OxCardStore.Entry(d.id,d.size,d.hidden));return result;
    }
    private void restoreSnapshot(List<OxCardStore.Entry> entries){
        if(entries==null)return;
        cardData.clear();cardData.addAll(OxCardStore.apply(defaultCards(),entries));
    }
    public boolean hasEditChanges(){
        if(!editing||editBefore==null)return false;
        List<OxCardStore.Entry> now=snapshot();if(now.size()!=editBefore.size())return true;
        for(int i=0;i<now.size();i++){OxCardStore.Entry a=now.get(i),b=editBefore.get(i);
            if(!a.id.equals(b.id)||a.size!=b.size||a.hidden!=b.hidden)return true;}return false;
    }
    private boolean savingLayout;
    private static final java.util.concurrent.ExecutorService layoutWriter=java.util.concurrent.Executors.newSingleThreadExecutor();
    public void saveEditing(){
        if(!editing||savingLayout)return;cancelDrag(false);savingLayout=true;
        doneButton.setEnabled(false);addButton.setEnabled(false);doneButton.setText("保存中");
        List<OxCardStore.Entry> entries=snapshot();Context app=getContext().getApplicationContext();
        layoutWriter.execute(()->{
            boolean saved=OxCardStore.save(app,entries);
            org.telegram.ox.OxRuntime.runOnUi(()->{savingLayout=false;doneButton.setEnabled(true);addButton.setEnabled(true);doneButton.setText("保存");
                if(saved){editBefore=null;setEditing(false);}
                android.app.Activity activity=activityOf();
                if(isAttachedToWindow()&&activity!=null)org.telegram.ox.ui.component.OxDialog.toast(activity,
                        saved?"布局已保存":"保存失败，改动仍保留在编辑中");
            });
        });
    }
    public void discardEditing(){cancelDrag(true);restoreSnapshot(editBefore);editBefore=null;setEditing(false);}
    public void requestLeaveEditing(){
        if(savingLayout)return;
        if(!hasEditChanges()){discardEditing();return;}
        android.app.Activity activity=activityOf();if(activity==null)return;
        org.telegram.ox.ui.component.OxDialog.sheet(activity,"保存卡片布局？",
                new org.telegram.ox.ui.component.OxDialog.Item[]{
                    new org.telegram.ox.ui.component.OxDialog.Item("保存布局"),
                    new org.telegram.ox.ui.component.OxDialog.Item("放弃改动",true,false),
                    new org.telegram.ox.ui.component.OxDialog.Item("继续编辑")},
                index->{if(index==0)saveEditing();else if(index==1)discardEditing();});
    }
    private void openCardLibrary(){
        android.app.Activity activity=activityOf();if(activity==null)return;
        OxCardLibrary.show(activity,addButton,defaultCards(),cardData,(template,size)->{
            OxCardData added=template.copy(template.kind()+"@"+java.util.UUID.randomUUID().toString().substring(0,12));
            added.size=size;added.hidden=false;cardData.add(added);rebuildCards();
            cards.post(()->{View v=cardViews.get(added.id);if(v!=null)cardScroll.smoothScrollTo(0,v.getBottom());});
        },id->{for(OxCardData d:cardData)if(d.id.equals(id))d.hidden=false;rebuildCards();});
    }

    public void saveEditState(android.os.Bundle state){
        if(!editing)return;state.putBoolean("ox.cards.editing",true);
        state.putStringArrayList("ox.cards.before",encodeEntries(editBefore));
        state.putStringArrayList("ox.cards.draft",encodeEntries(snapshot()));
    }
    public void restoreEditState(android.os.Bundle state){
        if(state==null||!state.getBoolean("ox.cards.editing"))return;
        List<OxCardStore.Entry> draft=decodeEntries(state.getStringArrayList("ox.cards.draft"));
        if(draft.isEmpty())return;setEditing(true);
        editBefore=decodeEntries(state.getStringArrayList("ox.cards.before"));restoreSnapshot(draft);rebuildCards();
    }
    private static java.util.ArrayList<String> encodeEntries(List<OxCardStore.Entry> entries){
        java.util.ArrayList<String> result=new java.util.ArrayList<>();
        if(entries!=null)for(OxCardStore.Entry e:entries)result.add(e.id+"|"+e.size.key+"|"+e.hidden);return result;
    }
    private static List<OxCardStore.Entry> decodeEntries(java.util.ArrayList<String> entries){
        List<OxCardStore.Entry> result=new ArrayList<>();if(entries==null)return result;
        for(String raw:entries){String[] parts=raw.split("\\|");if(parts.length==3)
            result.add(new OxCardStore.Entry(parts[0],OxCardSize.fromKey(parts[1]),Boolean.parseBoolean(parts[2])));}
        return result;
    }

    public boolean isEditing() {
        return editing;
    }

    /** 编辑态下关掉卡片点击。 */
    private void setCardsClickable(boolean clickable) {
        for (int i = 0; i < cards.getChildCount(); i++) {
            setClickableDeep(cards.getChildAt(i), clickable);
        }
    }

    private void setClickableDeep(@NonNull View v, boolean clickable) {
        if (v.getTag() instanceof String && ((String) v.getTag()).startsWith("card:")) {
            v.setClickable(clickable);
            return;
        }
        if (v instanceof android.view.ViewGroup) {
            android.view.ViewGroup g = (android.view.ViewGroup) v;
            for (int i = 0; i < g.getChildCount(); i++) {
                setClickableDeep(g.getChildAt(i), clickable);
            }
        }
    }

    public void setOnSwitchAgent(@Nullable Runnable l) {
        this.onSwitchAgent = l;
    }

    /** 刷新顶栏当前 Agent 胶囊文案，并在非编辑态下同步刷新各卡片真实数据。 */
    public void refreshActiveAgentData() {
        updateAgentCapsuleText();
        if (editing) return;
        cardData.clear();
        cards.removeAllViews();
        buildCards();
        applyStyle();
    }

    /** M3.5：当前 Agent 改名/换头像后，胶囊立刻更新（不相关的变化忽略）。 */
    private final org.telegram.ox.OxIdentityEvents.Listener identityListener = change -> {
        if (change.agentId == null) return; // 胶囊显示的是 Agent，不是本机资料
        org.telegram.ox.OxAgent active = org.telegram.ox.OxAgentStore.resolveActiveAgent();
        if (active == null || !change.agentId.equals(active.id)) return;
        post(this::updateAgentCapsuleText);
    };

    private void updateAgentCapsuleText() {
        org.telegram.ox.OxAgent active = org.telegram.ox.OxAgentStore.resolveActiveAgent();
        String name = (active != null && active.name != null && !active.name.trim().isEmpty())
                ? active.name.trim() : "Ox 助手";
        String emoji = (active != null && active.emoji != null && !active.emoji.trim().isEmpty())
                ? active.emoji.trim() + " " : "";
        agentCapsule.setText(emoji + name + " \u25be");
        agentCapsule.setContentDescription("\u5f53\u524d Agent\uff1a" + name + "\uff0c\u70b9\u51fb\u5207\u6362");
    }

    public void onSkinChanged() {
        applyStyle();
    }

    // ---------- 内部 ----------

    /**
     * 建卡片。
     *
     * <p>顺序按用途排：能用的排前面，没页面的排后面，工具类垫底。
     * 消息排第一，因为聊天是这个软件的主要功能。
     */
    /**
     * 建卡片。
     *
     * <p>先建默认数据，再把用户存的排布套上去，然后按顺序铺进网格。
     * 网格是 2 列，每张卡按自己的尺寸占 1 或 2 列、1 或 2 行。
     */
    public void applyHomeLayout() {
        String mode = org.telegram.ox.OxMode.getHomeLayout();
        int m;
        switch (mode) {
            case "list": m = OxCardGrid.MODE_LIST; break;
            case "compact": m = OxCardGrid.MODE_COMPACT; break;
            default: m = OxCardGrid.MODE_WATERFALL; break;
        }
        cards.setMode(m);
    }


    private void buildCards() {
        editToggles.clear();
        editHandles.clear();
        cardViews.clear();
        cardWraps.clear();

        if(cardData.isEmpty())cardData.addAll(OxCardStore.apply(defaultCards(),OxCardStore.load(getContext())));
        for(OxCardData d:cardData){
            if(d.hidden)continue;
            View wrap=withEditOverlay(buildCardFor(d),d);
            cards.addView(wrap,new ViewGroup.LayoutParams(-2,-2));cardViews.put(d.id,wrap);
        }
        cards.setOrder(cardData);
    }

    /**
     * 默认卡片数据。
     *
     * <p>顺序按用途排：能用的排前面，没页面的排后面，工具类垫底。
     * 消息排第一，因为聊天是这个软件的主要功能。
     */
    @NonNull
    /**
     * 切换家 / Agent 视图（LB16）。
     *
     * <p>两个视图用同一批卡片，只是顺序不同：
     * - 家：消息 → 记忆 → 设定文件 → 终端 → 待办 → 便签 → 日记
     * - Agent：设定文件 → 记忆 → 终端 → 消息 → 待办 → 便签 → 日记
     *
     * <p>卡片 id 不变，所以是「同一元素连续重排」——LayoutTransition
     * 负责把每张卡从旧位置滑到新位置。
     */
    public void setAgentView(boolean on) {
        if (agentView == on) return;
        agentView = on;
        titleView.setText(on ? "Agent" : "\u5bb6");
        titleView.setContentDescription(on ? "Agent 视图，点击切回家" : "家，点击切到 Agent 视图");
        List<OxCardData> next = new ArrayList<>(cardData);
        if (on) {
            // Agent 视图：把设定文件、记忆、终端提到前面。
            next.sort((a, b) -> Integer.compare(agentRank(a.id), agentRank(b.id)));
        } else {
            // 家视图：恢复默认顺序（按 defaultCards 的原始次序）。
            List<OxCardData> base = defaultCards();
            List<String> order = new ArrayList<>();
            for (OxCardData d : base) order.add(d.id);
            next.sort((a, b) -> Integer.compare(order.indexOf(a.id), order.indexOf(b.id)));
        }
        cardData.clear();
        cardData.addAll(next);
        cards.setOrder(cardData);
        // 顺序落盘：用户切过去再切回来，不该丢。
        persistOrder();
    }

    /** Agent 视图里的优先级：数字小的排前面。未知卡片排最后。 */
    private static int agentRank(@NonNull String id) {
        switch (id) {
            case "files": return 0;
            case "memory": return 1;
            case "terminal": return 2;
            case "messages": return 3;
            case "todo": return 4;
            case "notes": return 5;
            case "diary": return 6;
            default: return 99;
        }
    }

    /** 当前是否 Agent 视图。 */
    public boolean isAgentView() {
        return agentView;
    }

    private List<OxCardData> defaultCards() {
        List<OxCardData> out = new ArrayList<>();
        android.content.Context ctx = getContext();

        // ── 消息 ──
        int unread = OxHomeData.unreadCount(ctx);
        String lastAgent = OxHomeData.lastChatAgent(ctx);
        boolean hasHistory = OxHomeData.hasActiveChatHistory(ctx);
        String msgFoot = unread > 0
                ? unread + " \u672a\u8bfb"
                : (lastAgent.isEmpty() ? "\u8fd8\u6ca1\u6709\u5bf9\u8bdd"
                : (hasHistory ? "\u6700\u8fd1\u4e0e " + lastAgent : "\u5f53\u524d \u00b7 " + lastAgent));
        out.add(new OxCardData("messages", "\u6d88\u606f", null,
                unread > 0 ? String.valueOf(unread) : null,
                msgFoot, "cardAccent", false, OxCardSize.S2x1));

        // ── 记忆 ──
        int memCount = OxHomeData.memoryCount(ctx);
        String memLatest = OxHomeData.latestMemory(ctx);
        out.add(new OxCardData("memory", "\u8bb0\u5fc6",
                memLatest.isEmpty() ? "\u8fd8\u6ca1\u6709\u8bb0\u5fc6" : memLatest,
                null,
                memCount + " \u6761", "cardSurface", false, OxCardSize.S1x1));

        // ── 设定文件 ──
        int fileCount = OxHomeData.fileCount(ctx);
        String fileNames = OxHomeData.fileNames(ctx);
        out.add(new OxCardData("files", "\u8bbe\u5b9a\u6587\u4ef6",
                fileNames.isEmpty() ? "\u8fd8\u6ca1\u6709\u6587\u4ef6" : fileNames,
                null, fileCount + " \u4e2a",
                "cardSurface", false, OxCardSize.S1x1));

        // ── 终端 ──
        out.add(new OxCardData("terminal", "\u7ec8\u7aef",
                "\u547d\u4ee4\u884c", null, "\u5c31\u7eea",
                "cardSurface", false, OxCardSize.S1x1));

        // ── 待办 ──
        int todoCount = OxHomeData.listCount(ctx, "todo");
        String todoTitles = OxHomeData.listTitles(ctx, "todo");
        out.add(new OxCardData("todo", "\u5f85\u529e",
                todoTitles.isEmpty() ? "\u8fd8\u6ca1\u6709\u5f85\u529e" : todoTitles,
                null, todoCount + " \u9879",
                "cardSurface", false, OxCardSize.S1x1));

        // ── 便签 ──
        int noteCount = OxHomeData.listCount(ctx, "notes");
        String noteTitles = OxHomeData.listTitles(ctx, "notes");
        out.add(new OxCardData("notes", "\u4fbf\u7b7e",
                noteTitles.isEmpty() ? "\u8fd8\u6ca1\u6709\u4fbf\u7b7e" : noteTitles,
                null, noteCount + " \u9879",
                "cardSurface", false, OxCardSize.S1x1));

        // ── 日记 ──
        int diaryCount = OxHomeData.listCount(ctx, "diary");
        String diaryBody = OxHomeData.listFirstBody(ctx, "diary");
        out.add(new OxCardData("diary", "\u65e5\u8bb0",
                diaryBody.isEmpty() ? "\u8fd8\u6ca1\u6709\u65e5\u8bb0" : diaryBody,
                null, diaryCount + " \u7bc7",
                "cardWarm", true, OxCardSize.S1x1));

        // ── 在一起 ──
        int togetherDays = OxHomeData.togetherDays(ctx);
        String togetherStart = OxHomeData.togetherStart(ctx);
        String togetherFoot = togetherStart.isEmpty()
                ? "\u70b9\u4e00\u4e0b\u8bbe\u8d77\u59cb\u65e5"
                : "\u5929 \u00b7 \u4ece " + togetherStart + " \u8d77";
        out.add(new OxCardData("together", "\u5728\u4e00\u8d77", null,
                togetherStart.isEmpty() ? null : String.valueOf(togetherDays),
                togetherFoot, "cardAccent", false, OxCardSize.S2x1));

        // ── 现在 ──
        java.util.Calendar cal = java.util.Calendar.getInstance();
        String hhmm = String.format(java.util.Locale.US, "%02d:%02d",
                cal.get(java.util.Calendar.HOUR_OF_DAY), cal.get(java.util.Calendar.MINUTE));
        out.add(new OxCardData("now", "\u73b0\u5728", null, hhmm, null,
                "cardSurface", false, OxCardSize.S1x1));

        // ── 天气 ──
        boolean weatherOk = OxHomeData.weatherConfigured(ctx);
        out.add(new OxCardData("weather", "\u5929\u6c14", null,
                weatherOk ? null : null,
                weatherOk ? "\u5df2\u914d\u7f6e" : "\u672a\u914d\u7f6e",
                "cardSurface", false, OxCardSize.S1x1));

        // ── 最近在听 ──
        out.add(new OxCardData("music", "\u6700\u8fd1\u5728\u542c",
                "\u9700\u8981\u901a\u77e5\u4f7f\u7528\u6743", null,
                "\u70b9\u4e00\u4e0b\u53bb\u6388\u6743", "cardSurface", false,
                OxCardSize.S2x1));

        // ── 拍立得 ──
        int photoCount = OxHomeData.photoCount(ctx);
        out.add(new OxCardData("photo", "\u62cd\u7acb\u5f97", null, null,
                photoCount > 0 ? photoCount + " \u5f20" : "\u8fd8\u6ca1\u6709\u7167\u7247",
                "cardSurface", false, OxCardSize.S1x1));

        // ── 信件 ──
        int letterCount = OxHomeData.listCount(ctx, "letter");
        String letterTitles = OxHomeData.listTitles(ctx, "letter");
        out.add(new OxCardData("letter", "\u4fe1\u4ef6",
                letterTitles.isEmpty() ? "\u8fd8\u6ca1\u6709\u4fe1" : letterTitles,
                null, letterCount + " \u5c01",
                "cardSurface", false, OxCardSize.S1x1));

        // ── 这周 ──
        int weekCount = OxHomeData.listCount(ctx, "week");
        out.add(new OxCardData("week", "\u8fd9\u5468",
                weekCount > 0 ? weekCount + " \u4ef6\u4e8b" : "\u8fd8\u6ca1\u6709\u5b89\u6392",
                null, null, "cardSurface", false, OxCardSize.S1x1));

        // ── 纪念日 ──
        //
        // 卡片标题必须跟列表页一致：列表页 titleOf(KIND_ANNIVERSARY) 是
        // 「纪念日」，这里原来写「记录」——同一个模块两个名字，用户点进去
        // 会以为进错了地方。而且「记录」跟 KIND_RECORD 那个模块撞名。
        int annCount = OxHomeData.listCount(ctx, "anniversary");
        out.add(new OxCardData("anniversary", "\u7eaa\u5ff5\u65e5",
                annCount > 0 ? annCount + " \u6761" : "\u8fd8\u6ca1\u6709\u7eaa\u5ff5\u65e5",
                null, null, "cardWarm", true, OxCardSize.S1x1));

        return out;
    }

    /**
     * 按数据建一张卡片。
     *
     * <p>四种尺寸的排布不同：
     * 1×1 竖排标签+正文+脚注；2×1 横向；1×2 竖长多几行；2×2 放大。
     */
    @NonNull
    private View buildCardFor(@NonNull OxCardData d) {
        LinearLayout card = cardBase(d.id, d.style);
        card.setContentDescription(d.label+(d.body==null?"":"，"+d.body)+(d.big==null?"":"，"+d.big)+(d.foot==null?"":"，"+d.foot));
        if(android.os.Build.VERSION.SDK_INT>=28)card.setScreenReaderFocusable(true);
        card.setId(View.generateViewId());
        // 深色下卡片有 1.5dp 内描边，描边吃掉内容区。
        // 内边距减掉描边宽度，内容起点跟浅色一致。
        // 不减的话内容整体往内缩 1.5dp，视觉上就是「边距变小」。
        boolean dark = org.telegram.ox.ui.skin.SkinEngine.isDark();
        float pad = dark ? CARD_PAD - CARD_STROKE : CARD_PAD;
        card.setPadding(dp(pad), dp(pad), dp(pad), dp(pad));

        if (d.isHorizontal()) {
            buildHorizontal(card, d);
        } else {
            buildVertical(card, d);
        }
        return card;
    }

    /** 竖排：标签在上，正文/数字在下，脚注垫底。1×1 / 1×2 / 2×2 都用这个。 */
    private void buildVertical(@NonNull LinearLayout card, @NonNull OxCardData d) {
        TextView l = label(d.label, d.accentLabel ? "cardLabelAccent" : "cardLabel");
        l.setTextSize(TypedValue.COMPLEX_UNIT_SP, d.labelSp());
        l.setMinHeight(dp(LABEL_H));
        card.addView(l, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 标签贴顶，内容垂直居中。
        //
        // 原来是「标签贴顶 + 一个 weight=1 的空白 + 内容贴底」，
        // 卡片高 118dp 时中间会空出 40% 的高度，看起来像没填满。
        // 改成上下各一个半权重空白，内容落在垂直中线偏下，
        // 视觉上跟标签的距离更自然。
        // 上方空白。
        //
        // 三种情况：
        //   有 big/body + 有 foot → 0.6f（内容偏上，脚注贴底）
        //   有 big/body + 无 foot → 0.5f（真居中）
        //   只有 foot           → 0.5f（foot 就是唯一内容，也要居中）
        boolean hasFoot = d.foot != null;
        boolean hasMain = d.big != null || d.body != null;
        if (hasMain) {
            card.addView(new View(getContext()), new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, 0, hasFoot ? 0.6f : 0.5f));
        } else if (hasFoot) {
            // 只有 foot：上方补 0.5f，让 foot 落在垂直中线
            card.addView(new View(getContext()), new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, 0, 0.5f));
        }

        if (d.big != null) {
            TextView b = new TextView(getContext());
            b.setText(d.big);
            b.setTextSize(TypedValue.COMPLEX_UNIT_SP, d.bigSp());
            b.setTypeface(OxFonts.medium(getContext()));
            b.setIncludeFontPadding(false);
            b.setTag("cardBig");
            card.addView(b, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        } else if (d.body != null) {
            TextView b = new TextView(getContext());
            b.setText(d.body);
            b.setTextSize(TypedValue.COMPLEX_UNIT_SP, d.bodySp());
            b.setTypeface(OxFonts.regular(getContext()));
            b.setIncludeFontPadding(false);
            b.setLineSpacing(0, BODY_LINE_MULT);
            b.setMaxLines(d.bodyLines());
            b.setEllipsize(android.text.TextUtils.TruncateAt.END);
            b.setTag("cardBody");
            card.addView(b, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        }

        if (d.foot != null) {
            // 脚注前补空白，让脚注贴底。
            //
            // 但只有 big/body 存在时才补 —— 否则空白会全落在
            // 标签和脚注之间，中间就是一大片空（消息卡片、在一起卡片
            // 都是只有 foot 没有 big/body，实测中间空 40%）。
            if (d.big != null || d.body != null) {
                card.addView(new View(getContext()), new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, 0, 0.4f));
            }
            TextView f = new TextView(getContext());
            f.setText(d.foot);
            f.setTextSize(TypedValue.COMPLEX_UNIT_SP, d.footSp());
            f.setTypeface(OxFonts.regular(getContext()));
            f.setIncludeFontPadding(false);
            f.setTag("cardFoot");
            f.setMinHeight(dp(FOOT_H));f.setMaxLines(2);f.setEllipsize(android.text.TextUtils.TruncateAt.END);
            card.addView(f, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        } else if (hasMain) {
            // 没有脚注时补下方空白，让内容真正垂直居中
            card.addView(new View(getContext()), new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, 0, 0.5f));
        } else if (hasFoot) {
            // 只有 foot：下方也补 0.5f
            card.addView(new View(getContext()), new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, 0, 0.5f));
        }
    }

    /** 横排：标签浮左上，数字/正文在右下。2×1 用这个。 */
    /**
     * 横排卡片（S2x1）：标签在上，内容在下，垂直排列。
     *
     * <p>原来用 FrameLayout 叠加（标签浮左上、内容居中），
     * 实测标签被内容盖住看不见，中间还空一大片。
     * 改成跟 {@link #buildVertical} 一样的垂直排列，最稳。
     */
    private void buildHorizontal(@NonNull LinearLayout card, @NonNull OxCardData d) {
        card.setOrientation(LinearLayout.VERTICAL);

        // 标签
        TextView l = label(d.label, d.accentLabel ? "cardLabelAccent" : "cardLabel");
        l.setTextSize(TypedValue.COMPLEX_UNIT_SP, d.labelSp());
        l.setMinHeight(dp(LABEL_H));
        card.addView(l, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 内容 + 脚注
        boolean hasMain = d.big != null || d.body != null;
        boolean hasFoot = d.foot != null;

        // 上方空白。
        //
        // 有 big/body：0.6f（内容偏下，脚注贴底）或 0.5f（真居中）
        // 只有 foot：0.5f —— 让 foot 在标签下方的剩余空间里垂直居中。
        //   贴顶会显得头重，贴底会显得像脚注，居中才平衡。
        card.addView(new View(getContext()), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0,
                hasMain ? (hasFoot ? 0.6f : 0.5f) : 0.5f));

        if (d.big != null) {
            TextView b = new TextView(getContext());
            b.setText(d.big);
            b.setTextSize(TypedValue.COMPLEX_UNIT_SP, d.bigSp());
            b.setTypeface(OxFonts.medium(getContext()));
            b.setIncludeFontPadding(false);
            b.setTag("cardBig");
            card.addView(b, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        } else if (d.body != null) {
            TextView b = new TextView(getContext());
            b.setText(d.body);
            b.setTextSize(TypedValue.COMPLEX_UNIT_SP, d.bodySp());
            b.setTypeface(OxFonts.regular(getContext()));
            b.setIncludeFontPadding(false);
            b.setMaxLines(d.bodyLines());
            b.setEllipsize(android.text.TextUtils.TruncateAt.END);
            b.setTag("cardBody");
            card.addView(b, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        }

        if (hasFoot) {
            if (hasMain) {
                // 有正文 + 有脚注：中间补 0.4f，脚注贴底
                card.addView(new View(getContext()), new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, 0, 0.4f));
            }
            TextView f = new TextView(getContext());
            f.setText(d.foot);
            // 没有 big/body 时 foot 是唯一内容，用 body 字号
            f.setTextSize(TypedValue.COMPLEX_UNIT_SP,
                    hasMain ? d.footSp() : d.bodySp());
            f.setTypeface(OxFonts.regular(getContext()));
            f.setIncludeFontPadding(false);
            f.setTag("cardFoot");
            f.setMinHeight(dp(FOOT_H));f.setMaxLines(2);f.setEllipsize(android.text.TextUtils.TruncateAt.END);
            card.addView(f, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

            if (!hasMain) {
                // 只有脚注：脚注后面也要补 0.5f，跟上方对称，
                // 否则脚注贴底、中间空一大片（实测「消息」「在一起」
                // 两张卡中间空 60%）。
                card.addView(new View(getContext()), new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, 0, 0.5f));
            }
        } else {
            // 没有脚注：下方补 0.5f，跟上方对称
            card.addView(new View(getContext()), new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, 0, 0.5f));
        }
    }

    @NonNull
    private LinearLayout.LayoutParams rowLp(float topGap) {
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(CARD_H));
        lp.topMargin = dp(topGap);
        return lp;
    }

    /** 两列布局。 */
    @NonNull
    private View twoColumns(@NonNull View left, @NonNull View right) {
        LinearLayout row = new LinearLayout(getContext());
        row.setOrientation(LinearLayout.HORIZONTAL);
        LinearLayout.LayoutParams leftLp = new LinearLayout.LayoutParams(
                0, dp(CARD_H), 1f);
        row.addView(left, leftLp);
        LinearLayout.LayoutParams rightLp = new LinearLayout.LayoutParams(
                0, dp(CARD_H), 1f);
        rightLp.leftMargin = dp(COL_GAP);
        row.addView(right, rightLp);
        return row;
    }

    /**
     * 全宽大卡：标签 + 大数字。
     *
     * <p>设计稿里大卡只有两段：标签 18dp + 间距 7dp + 数字 61dp，
     * 加上下内边距 16dp 正好 118dp。再加一行脚注会溢出被裁掉。
     */
    @NonNull
    private View bigCard(@NonNull String id, @NonNull String label, @NonNull String big,
                         @Nullable String sub) {
        LinearLayout card = cardBase(id, "cardAccent");
        card.setPadding(dp(CARD_PAD), dp(CARD_PAD), dp(CARD_PAD), dp(CARD_PAD));

        TextView l = label(label, "cardLabel");
        card.addView(l, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(LABEL_H)));

        // 标签在上、数字和副标题在下，中间留白。设计稿是上下分布。
        View spacer = new View(getContext());
        card.addView(spacer, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

        TextView b = new TextView(getContext());
        b.setText(big);
        b.setTextSize(TypedValue.COMPLEX_UNIT_SP, BIG_SP);
        b.setTypeface(OxFonts.medium(getContext()));
        b.setIncludeFontPadding(false);
        b.setTag("cardBig");
        card.addView(b, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(BIG_H)));

        // 第三行副标题（「天 · 从 2026-03-14 起」）。
        if (sub != null) {
            TextView s2 = label(sub, "cardSub");
            s2.setTag("cardSub");
            card.addView(s2, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, dp(15)));
        }

        return card;
    }

    /** 小卡：标签 + 正文 + 脚注。 */
    @NonNull
    private View smallCard(@NonNull String id, @NonNull String label, @Nullable String body,
                           @Nullable String big, @Nullable String foot, boolean accentLabel) {
        LinearLayout card = cardBase(id, accentLabel ? "cardWarm" : "cardSurface");
        card.setPadding(dp(CARD_PAD), dp(CARD_PAD), dp(CARD_PAD), dp(CARD_PAD));

        TextView l = label(label, accentLabel ? "cardLabelAccent" : "cardLabel");
        card.addView(l, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(LABEL_H)));

        // 正文或大数字
        if (big != null) {
            TextView b = new TextView(getContext());
            b.setText(big);
            b.setTextSize(TypedValue.COMPLEX_UNIT_SP, 26);
            b.setTypeface(OxFonts.medium(getContext()));
            b.setIncludeFontPadding(false);
            b.setTag("cardBig");
            LinearLayout.LayoutParams bLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f);
            bLp.topMargin = dp(6);
            card.addView(b, bLp);
        } else if (body != null) {
            TextView b = new TextView(getContext());
            b.setText(body);
            b.setTextSize(TypedValue.COMPLEX_UNIT_SP, BODY_SP);
            b.setTypeface(OxFonts.regular(getContext()));
            b.setIncludeFontPadding(false);
            b.setLineSpacing(0, BODY_LINE_MULT);
            b.setTag("cardBody");
            LinearLayout.LayoutParams bLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f);
            bLp.topMargin = dp(8);
            card.addView(b, bLp);
        } else {
            card.addView(new View(getContext()), new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));
        }

        if (foot != null) {
            TextView f = new TextView(getContext());
            f.setText(foot);
            f.setTextSize(TypedValue.COMPLEX_UNIT_SP, FOOT_SP);
            f.setTypeface(OxFonts.regular(getContext()));
            f.setIncludeFontPadding(false);
            f.setTag("cardFoot");
            card.addView(f, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, dp(FOOT_H)));
        }

        return card;
    }

    /** 「最近在听」全宽卡：标签 + 圆形图标 + 标题 + 时间。 */
    @NonNull
    private View listeningCard() {
        LinearLayout card = cardBase("listening", "cardSurface");
        card.setPadding(dp(CARD_PAD), dp(CARD_PAD), dp(CARD_PAD), dp(CARD_PAD));

        TextView l = label("\u6700\u8fd1\u5728\u542c", "cardLabel");
        card.addView(l, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(LABEL_H)));

        LinearLayout row = new LinearLayout(getContext());
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout.LayoutParams rowLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f);
        rowLp.topMargin = dp(8);

        FrameLayout disc = new FrameLayout(getContext());
        disc.setTag("disc");
        ImageView wave = new ImageView(getContext());
        wave.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        wave.setImageDrawable(new OxIconDrawable(OxIcons.get("music")));
        wave.setTag("discIcon");
        disc.addView(wave, new FrameLayout.LayoutParams(
                dp(18), dp(18), Gravity.CENTER));
        LinearLayout.LayoutParams discLp = new LinearLayout.LayoutParams(dp(34), dp(34));
        discLp.rightMargin = dp(12);
        row.addView(disc, discLp);

        LinearLayout col = new LinearLayout(getContext());
        col.setOrientation(LinearLayout.VERTICAL);
        col.setGravity(Gravity.CENTER_VERTICAL);

        TextView name = new TextView(getContext());
        name.setText("Serene Station");
        name.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        name.setTypeface(OxFonts.medium(getContext()));
        name.setIncludeFontPadding(false);
        name.setTag("cardBody");
        col.addView(name, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        TextView time = new TextView(getContext());
        time.setText("32 \u5206\u949f\u524d");
        time.setTextSize(TypedValue.COMPLEX_UNIT_SP, FOOT_SP);
        time.setTypeface(OxFonts.regular(getContext()));
        time.setIncludeFontPadding(false);
        time.setTag("cardFoot");
        LinearLayout.LayoutParams timeLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        timeLp.topMargin = dp(3);
        col.addView(time, timeLp);

        row.addView(col, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        card.addView(row, rowLp);

        return card;
    }

    /** 照片卡：上面图片占位，下面时间。 */
    @NonNull
    private View photoCard(@NonNull String id, @NonNull String foot) {
        LinearLayout card = cardBase(id, "cardSurface");
        card.setPadding(0, 0, 0, 0);

        View photo = new View(getContext());
        photo.setTag("photoPlaceholder");
        card.addView(photo, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

        TextView f = new TextView(getContext());
        f.setText(foot);
        f.setTextSize(TypedValue.COMPLEX_UNIT_SP, LABEL_SP);
        f.setTypeface(OxFonts.regular(getContext()));
        f.setIncludeFontPadding(false);
        f.setGravity(Gravity.CENTER_VERTICAL);
        f.setPadding(dp(CARD_PAD), 0, dp(CARD_PAD), 0);
        f.setTag("cardFoot");
        card.addView(f, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(34)));

        return card;
    }

    /** 卡片外壳：可点、有 tag。 */
    @NonNull
    private LinearLayout cardBase(@NonNull String id, @NonNull String style) {
        LinearLayout card = new LinearLayout(getContext());
        card.setOrientation(LinearLayout.VERTICAL);
        card.setClickable(true);
        card.setFocusable(true);
        card.setTag("card:" + id);
        card.setTag(R.id.ox_component,style);
        card.setOnClickListener(v -> {
            if (onCard != null) onCard.onCard(id);
        });
        // 按下反馈：缩到 0.97 再弹回。
        org.telegram.ox.ui.motion.OxMotion.press(card);
        return card;
    }

    /**
     * 给卡片叠上编辑态的控件。
     *
     * <p>左上角减号隐藏卡片，右下角圆点弹尺寸选择器。
     * 两个角标平时隐藏，进编辑态才淡入。
     */
    @NonNull
    private View withEditOverlay(@NonNull View card, @NonNull OxCardData d) {
        FrameLayout wrap = new FrameLayout(getContext());
        wrap.setTag("wrap:" + d.id);

        // 已隐藏的卡片画一圈虚线，明确表达「这是被移除的，点加号恢复」。
        if (d.hidden) {
            android.graphics.drawable.GradientDrawable dash =
                    new android.graphics.drawable.GradientDrawable();
            dash.setShape(android.graphics.drawable.GradientDrawable.RECTANGLE);
            dash.setCornerRadius(dp(CARD_RADIUS));
            dash.setColor(0x00000000);
            dash.setStroke(dp(1.5f), 0xFF9AA39B, dp(5), dp(4));
            wrap.setBackground(dash);
        }
        // 不裁切：卡片自己就是圆角，wrap 再裁一次会在右侧产生白边凹口。
        wrap.addView(card, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        // 左上角：减号，点它隐藏卡片
        FrameLayout hide = new FrameLayout(getContext());
        hide.setTag("hide:" + d.id);
        hide.setClickable(true);
        hide.setContentDescription("移除卡片："+d.label);
        hide.setFocusable(true);
        hide.setVisibility(GONE);

        FrameLayout hideVisual=new FrameLayout(getContext());hideVisual.setDuplicateParentStateEnabled(true);
        hideVisual.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        hide.addView(hideVisual,new FrameLayout.LayoutParams(dp(24),dp(24),Gravity.CENTER));

        TextView minus = new TextView(getContext());
        // 已隐藏的卡片显示加号，点它恢复；正常卡片显示减号，点它隐藏。
        minus.setText(d.hidden ? "+" : "\u2212");
        minus.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        minus.setTypeface(OxFonts.medium(getContext()));
        minus.setIncludeFontPadding(false);
        minus.setGravity(Gravity.CENTER);
        minus.setTextColor(0xFFFFFFFF);
        hideVisual.addView(minus, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        org.telegram.ox.ui.shell.OxAction.apply(hideVisual,org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);

        FrameLayout.LayoutParams hLp = new FrameLayout.LayoutParams(
                dp(48), dp(48), Gravity.START | Gravity.TOP);
        hLp.leftMargin = 0;
        hLp.topMargin = 0;
        wrap.addView(hide, hLp);
        editToggles.add(hide);

        hide.setOnClickListener(v -> {
            if(savingLayout)return;
            // 已隐藏的卡片，点减号是恢复；正常卡片，点减号是隐藏。
            d.hidden = true;
            rebuildCards();
        });

        // 标签避让减号的 padding 不在这里设。
        // 这里设的话非编辑态也会右移，标签会永久偏移。
        // 改到 setEditing 里统一控制。

        // 右下角：圆点，点它弹尺寸选择器
        FrameLayout sizeBtn = new FrameLayout(getContext());
        sizeBtn.setTag("size:" + d.id);
        sizeBtn.setClickable(true);
        sizeBtn.setContentDescription("调整卡片尺寸");
        sizeBtn.setFocusable(true);
        sizeBtn.setVisibility(GONE);

        FrameLayout sizeVisual=new FrameLayout(getContext());sizeVisual.setDuplicateParentStateEnabled(true);
        sizeVisual.setImportantForAccessibility(View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        sizeBtn.addView(sizeVisual,new FrameLayout.LayoutParams(dp(24),dp(24),Gravity.CENTER));

        ImageView frameIcon = new ImageView(getContext());
        frameIcon.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        frameIcon.setImageDrawable(new OxIconDrawable(OxIcons.get("resize")));
        frameIcon.setTag("sizeIcon");
        sizeVisual.addView(frameIcon, new FrameLayout.LayoutParams(
                dp(12), dp(12), Gravity.CENTER));
        org.telegram.ox.ui.shell.OxAction.apply(sizeVisual,org.telegram.ox.ui.shell.OxAction.Role.PRIMARY);

        FrameLayout.LayoutParams sLp = new FrameLayout.LayoutParams(
                dp(48), dp(48), Gravity.END | Gravity.BOTTOM);
        sLp.rightMargin = 0;
        sLp.bottomMargin = 0;
        wrap.addView(sizeBtn, sLp);
        editHandles.add(sizeBtn);

        sizeBtn.setOnClickListener(v -> openSizePicker(d));

        // 长按进编辑态
        card.setOnLongClickListener(v -> {
            if (!editing) setEditing(true);
            return true;
        });

        // 卡片点击跳转（编辑态下不跳）
        card.setOnClickListener(v -> {
            if (editing) return;
            if (onCard != null) onCard.onCard(d.kind());
        });
        OxMotion.press(card);

        return wrap;
    }

    /** 弹尺寸选择器。选完改尺寸、存本地、重建。 */
    private void openSizePicker(@NonNull OxCardData d) {
        if(savingLayout)return;
        android.app.Activity a = activityOf();
        if (a == null) return;
        OxCardSizePicker.show(a, d.size, size -> {
            if (size == d.size) return;
            d.size = size;
            rebuildCards();
        });
    }

    /** 找宿主 Activity。 */
    @Nullable
    private android.app.Activity activityOf() {
        android.content.Context c = getContext();
        while (c instanceof android.content.ContextWrapper) {
            if (c instanceof android.app.Activity) return (android.app.Activity) c;
            c = ((android.content.ContextWrapper) c).getBaseContext();
        }
        return null;
    }

    /** Rebuild after a draft mutation. Disk is read only when the page is first created. */
    private void rebuildCards(){
        stopJiggle();cards.removeAllViews();buildCards();applyStyle();
        if(editing){for(View t:editToggles)t.setVisibility(VISIBLE);for(View h:editHandles)h.setVisibility(VISIBLE);
            applyEditingPadding(true);
            for(OxCardData d:cardData){View wrap=cardViews.get(d.id);if(wrap!=null)attachDrag(wrap,d);}}
        setCardsClickable(!editing);
    }

    /** 编辑态下标签避让减号：右移 33dp。退出时还原。 */
    private void applyEditingPadding(boolean on) {
        for (OxCardData d : cardData) {
            View wrap = cardViews.get(d.id);
            if (wrap == null) continue;
            int pad = on ? dp(44) : 0;
            for (View v : findAll(wrap, d.accentLabel ? "cardLabelAccent" : "cardLabel")) {
                v.setPadding(pad, 0, 0, 0);
            }
        }
    }

    /** Editing and drag keep native live surfaces; no cached bitmap or idle jiggle loop. */
    private void stopJiggle() {
        for(View wrap:cardViews.values()){wrap.setRotation(0);wrap.setLayerType(View.LAYER_TYPE_NONE,null);}
    }

    @Override public void onWindowFocusChanged(boolean focused){
        super.onWindowFocusChanged(focused);if(!focused && dragId!=null)cancelDrag(true);
    }
    /**
     * attach 之后重新校正效果层。
     *
     * <p>构建期 {@code isShown()} 还是 false，{@code attachWallpaperLayer} 会把
     * 层设成 GONE、{@code setRunning(false)}。attach 之后才知道真的可见，
     * 这时再校正一次——否则用户开了效果什么也看不到（LB04 踩过同一个坑）。
     */
    @Override
    protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        org.telegram.ox.OxIdentityEvents.addListener(identityListener);
        post(this::refreshEffectLayers);
    }

    /** 按当前可见性重新设置每个效果层的可见性和运行状态。 */
    private void refreshEffectLayers() {
        refreshEffectLayer("char_rain", EFFECT_TAG_RAIN);
        refreshEffectLayer("fish_school", EFFECT_TAG_FISH);
        refreshEffectLayer("rib_fluid", EFFECT_TAG_RIB);
        refreshEffectLayer("ink_spread", EFFECT_TAG_INK);
        refreshEffectLayer("dot_ripple", EFFECT_TAG_RIPPLE);
        refreshEffectLayer("liquid_object", EFFECT_TAG_LIQUID);
        refreshEffectLayer("ox_particles", EFFECT_TAG_PARTICLES);
        refreshEffectLayer("ox_line", EFFECT_TAG_LINE);
        refreshEffectLayer("soft_menu", EFFECT_TAG_SOFTMENU);
    }

    private void refreshEffectLayer(@NonNull String effectId, @NonNull String tag) {
        android.view.View layer = findViewWithTag(tag);
        if (layer == null) return;
        boolean on = org.telegram.ox.ui.shell.OxEffect.shouldDraw(effectId, isShown());
        layer.setVisibility(on ? android.view.View.VISIBLE : android.view.View.GONE);
        if (layer instanceof org.telegram.ox.ui.shell.OxOxParticlesView) {
            org.telegram.ox.ui.shell.OxOxParticlesView particles =
                    (org.telegram.ox.ui.shell.OxOxParticlesView) layer;
            particles.setRunning(on);
            org.telegram.ox.ui.shell.OxEffect.setFrozen(layer,
                    org.telegram.ox.OxMode.isReducedMotion());
        } else if (layer instanceof org.telegram.ox.ui.shell.OxCharRainView) {
            ((org.telegram.ox.ui.shell.OxCharRainView) layer).setRunning(on);
        } else if (layer instanceof org.telegram.ox.ui.shell.OxFishSchoolView) {
            ((org.telegram.ox.ui.shell.OxFishSchoolView) layer).setRunning(on);
        } else if (layer instanceof org.telegram.ox.ui.shell.OxRibFluidView) {
            ((org.telegram.ox.ui.shell.OxRibFluidView) layer).setRunning(on);
        } else if (layer instanceof org.telegram.ox.ui.shell.OxInkSpreadView) {
            ((org.telegram.ox.ui.shell.OxInkSpreadView) layer).setRunning(on);
        } else if (layer instanceof org.telegram.ox.ui.shell.OxDotRippleView) {
            ((org.telegram.ox.ui.shell.OxDotRippleView) layer).setRunning(on);
        } else if (layer instanceof org.telegram.ox.ui.shell.OxLiquidObjectView) {
            ((org.telegram.ox.ui.shell.OxLiquidObjectView) layer).setRunning(on);
        } else if (layer instanceof org.telegram.ox.ui.shell.OxLineSenseView) {
            ((org.telegram.ox.ui.shell.OxLineSenseView) layer).setRunning(on);
        }
    }

    @Override
    protected void onDetachedFromWindow() {
        // 页面销毁时停掉动画，不然动画持有 View 引用，泄漏。
        cancelDrag(true);stopJiggle();if(editExpansion!=null)editExpansion.cancel();
        // LB50：释放效果层持有的大数组。
        //
        // 粒子层各持 4 个 float[80]，看着不大，但首页会被反复创建销毁；
        // 不释放的话每次重建都留一份等 GC。只释放数组，不销毁 View。
        releaseEffectLayers();
        org.telegram.ox.OxIdentityEvents.removeListener(identityListener);
        super.onDetachedFromWindow();
    }

    /** 释放所有已挂效果层的数组资源。 */
    private void releaseEffectLayers() {
        String[] tags = {EFFECT_TAG_RAIN, EFFECT_TAG_FISH, EFFECT_TAG_RIB,
                EFFECT_TAG_INK, EFFECT_TAG_RIPPLE, EFFECT_TAG_LIQUID,
                EFFECT_TAG_PARTICLES, EFFECT_TAG_LINE, EFFECT_TAG_SOFTMENU,
                EFFECT_TAG_INKSWITCH};
        for (String tag : tags) {
            android.view.View layer = findViewWithTag(tag);
            if (layer != null) org.telegram.ox.ui.shell.OxEffect.release(layer);
        }
    }

    // Drag uses live native content above a stable grid; no bitmap ghost or mid-gesture rebuild.
    @NonNull private final FrameLayout dragOverlay;
    @NonNull private final FrameLayout dragGhost;
    @Nullable private String dragId;
    private float dragDownX,dragDownY,dragCurX,dragCurY,dragLeft,dragTop;
    private boolean dragActive;
    private final OxDragCollision dragCollision=new OxDragCollision();
    private final OxDragAutoScroll dragAutoScroll=new OxDragAutoScroll();
    private android.view.VelocityTracker dragVelocity;
    private long lastDragFrame;
    private int dragGeneration;
    private float dragVx,dragVy;
    private void trackDragVelocity(android.view.MotionEvent event){
        if(dragVelocity==null)return;
        android.view.MotionEvent raw=android.view.MotionEvent.obtain(event);raw.offsetLocation(event.getRawX()-event.getX(),event.getRawY()-event.getY());dragVelocity.addMovement(raw);raw.recycle();
        dragVelocity.computeCurrentVelocity(1000,dp(4000));dragVx=dragVelocity.getXVelocity();dragVy=dragVelocity.getYVelocity();
    }
    private void recycleDragVelocity(){if(dragVelocity!=null){dragVelocity.recycle();dragVelocity=null;}dragVx=dragVy=0;}
    private final Runnable dragFrame=new Runnable(){public void run(){
        if(!dragActive)return;
        int[] area=new int[2];cardScroll.getLocationOnScreen(area);
        if(!isShown() || !hasWindowFocus()){cancelDrag(true);return;}
        long now=android.os.SystemClock.uptimeMillis();
        int dy=dragAutoScroll.step(dragCurY,area[1],area[1]+cardScroll.getHeight(),dp(64),dp(720),now);
        if(dy!=0){int before=cardScroll.getScrollY();cardScroll.scrollBy(0,dy);int actual=cardScroll.getScrollY()-before;dragCollision.scroll(actual);if(actual!=dy)dragAutoScroll.reachedBoundary();}
        float dt=Math.min(.05f,Math.max(.001f,(now-lastDragFrame)/1000f));lastDragFrame=now;
        float decay=(float)Math.exp(-dt*12);dragVx*=decay;dragVy*=decay;
        float vx=Math.max(-1,Math.min(1,dragVx/dp(2000))),vy=Math.max(-1,Math.min(1,dragVy/dp(2000)));
        float settle=1-(float)Math.exp(-dt*20);
        float sx=OxMotion.reduced()?1:DRAG_GHOST_SCALE+Math.abs(vx)*.025f-Math.abs(vy)*.012f;
        float sy=OxMotion.reduced()?1:DRAG_GHOST_SCALE+Math.abs(vy)*.025f-Math.abs(vx)*.012f;
        dragGhost.setScaleX(dragGhost.getScaleX()+(sx-dragGhost.getScaleX())*settle);
        dragGhost.setScaleY(dragGhost.getScaleY()+(sy-dragGhost.getScaleY())*settle);
        float angle=OxMotion.reduced()?0:vx*1.6f;dragGhost.setRotation(dragGhost.getRotation()+(angle-dragGhost.getRotation())*settle);
        updateDragTarget();postOnAnimation(this);
    }};
    private void attachDrag(View wrap,OxCardData data){
        View card=((ViewGroup)wrap).getChildAt(0);if(card==null)return;
        card.setTag(R.id.ox_drag_card_id,data.id);card.setOnTouchListener(dragListener);
    }
    /**
     * E-03：长按 400ms 才进拖拽，普通滑动是滚动。
     *
     * <p>原来 ACTION_MOVE 里只要位移超过 8dp 就 liftGhost()，等于「手指一动
     * 就拖」，用户想滚列表结果把卡片拖走了。竞品（Chatbox 消息菜单、RikkaHub
     * 抽屉）都是长按才进拖拽态。
     *
     * <p>现在的判定：
     * <ul>
     *   <li>按下后起一个 400ms 定时器，到点且手指没抬起 → 进拖拽</li>
     *   <li>400ms 内位移超过 touchSlop → 取消定时器，把事件让给父容器滚动</li>
     *   <li>已进拖拽 → 跟手移动</li>
     * </ul>
     */
    private final Runnable longPressDrag = new Runnable() {
        @Override public void run() {
            if (dragId == null) return;
            if (Math.hypot(dragCurX - dragDownX, dragCurY - dragDownY) > dp(DRAG_SLOP)) return;
            liftGhost();
        }
    };

    private final View.OnTouchListener dragListener=(v,event)->{
        if(!editing)return false;
        if(savingLayout)return true;
        switch(event.getActionMasked()){
            case android.view.MotionEvent.ACTION_DOWN:
                if(dragId!=null)cancelDrag(false);
                recycleDragVelocity();dragVelocity=android.view.VelocityTracker.obtain();trackDragVelocity(event);dragCollision.reset();dragGeneration++;
                dragId=(String)v.getTag(R.id.ox_drag_card_id);dragDownX=dragCurX=event.getRawX();
                dragDownY=dragCurY=event.getRawY();dragBefore=snapshot();
                // E-03：先不抢事件，让父容器有机会滚动。长按到点才进拖拽。
                v.getParent().requestDisallowInterceptTouchEvent(false);
                v.postDelayed(longPressDrag, DRAG_LONG_PRESS_MS);
                return true;
            case android.view.MotionEvent.ACTION_MOVE: {
                dragCurX=event.getRawX();dragCurY=event.getRawY();
                trackDragVelocity(event);
                if(dragActive){
                    moveDragGhost();
                    return true;
                }
                // 还没进拖拽：位移超过 slop 就说明用户在滚，取消长按。
                if(Math.hypot(dragCurX-dragDownX,dragCurY-dragDownY)>dp(DRAG_SLOP)){
                    v.removeCallbacks(longPressDrag);
                    v.getParent().requestDisallowInterceptTouchEvent(false);
                }
                return true;
            }
            case android.view.MotionEvent.ACTION_UP:
                v.removeCallbacks(longPressDrag);
                v.getParent().requestDisallowInterceptTouchEvent(false);
                if(dragActive) dropGhost();
                else { dragId=null; dragBefore=null; }
                return true;
            case android.view.MotionEvent.ACTION_POINTER_DOWN:
            case android.view.MotionEvent.ACTION_CANCEL:
                v.removeCallbacks(longPressDrag);
                v.getParent().requestDisallowInterceptTouchEvent(false);
                if(dragActive) cancelDrag(true);
                else { dragId=null; dragBefore=null; }
                return true;
            default:return true;
        }
    };
    private void invalidateMovingMaterial(){
        org.telegram.ox.ui.shell.OxMaterialScene scene=org.telegram.ox.ui.shell.OxMaterialScene.find(this);
        if(scene!=null)scene.invalidateBackdrop();
    }
    /**
     * E-05：拖拽时只重绘拖拽层，不重绘整个场景。
     *
     * <p>实测数据（1.0.34，emulator-5554）：
     * <pre>
     * translate=0.007ms  invalidate=0.005ms   ← 拖拽逻辑本身 0.012ms
     * interval=115ms                          ← 但帧间隔 115ms（8.7fps）
     * </pre>
     *
     * <p>拖拽代码只占预算的 0.07%，瓶颈在渲染管线：原来这里调
     * {@code scene.invalidate()}，会让 {@code OxMaterialScene} 整场景重绘，
     * 每帧重新采样背景 + 算模糊。改成只 invalidate {@code dragOverlay}
     * （拖拽层是独立的 FrameLayout，不参与场景合成）。
     *
     * <p>背景由 {@link #setBackdropFrozen} 冻结，两者配合：背景不动、
     * 拖拽层单独重绘。
     */
    private void invalidateDragLens(){
        // 只重绘拖拽层。dragOverlay 是独立 FrameLayout，invalidate 它
        // 不会触发 OxMaterialScene 的 dispatchDraw。
        if (dragOverlay != null) dragOverlay.invalidate();
    }
    /** E-05：拖拽帧耗时统计。用于 dumpsys gfxinfo 之外的第二重验证。 */
    private long dragFrameCount, dragFrameTotalNs, dragFrameMaxNs;
    private long dragLastNs;

    private void moveDragGhost(){
        long t0 = android.os.SystemClock.elapsedRealtimeNanos();
        dragGhost.setTranslationX(dragCurX-dragDownX);dragGhost.setTranslationY(dragCurY-dragDownY);
        invalidateDragLens();
        long dt = android.os.SystemClock.elapsedRealtimeNanos() - t0;
        dragFrameCount++;
        dragFrameTotalNs += dt;
        if (dt > dragFrameMaxNs) dragFrameMaxNs = dt;
        // 每 30 帧打一次，避免刷屏。
        if (dragFrameCount % 30 == 0) {
            android.util.Log.i("OxDragPerf", "frames=" + dragFrameCount
                    + " avg=" + (dragFrameTotalNs / dragFrameCount / 1_000_000f) + "ms"
                    + " max=" + (dragFrameMaxNs / 1_000_000f) + "ms");
        }
    }

    /**
     * E-05：自动化拖拽性能测试。
     *
     * <p>为什么需要这个：{@code adb shell input} 注入的手势无法触发 400ms
     * 长按定时器——它注入的是瞬时事件序列，不是真实触摸流。实测
     * {@code input swipe} / {@code input draganddrop} / {@code sendevent}
     * 三条路都走不通（sendevent 在模拟器上读不到 virtio 输入设备）。
     *
     * <p>所以直接在 app 内驱动：模拟 liftGhost → 60 帧 moveDragGhost →
     * dropGhost，用 Choreographer 对齐真实帧节奏，测每帧耗时。
     *
     * <p>只在 debug 构建里可用（调用方检查 BuildConfig.DEBUG）。
     */
    void runDragPerfBenchmark() {
        if (!editing) return;
        // E-05：先跑 30 帧纯 Choreographer 空循环，测这台设备的基线帧间隔。
        // 如果空循环也是 110ms，说明是环境限流，不是 app 的问题。
        final int[] base = {0};
        final long[] baseLast = {android.os.SystemClock.elapsedRealtimeNanos()};
        final android.view.Choreographer baseCb = android.view.Choreographer.getInstance();
        final android.view.Choreographer.FrameCallback[] baseLoop =
                new android.view.Choreographer.FrameCallback[1];
        baseLoop[0] = new android.view.Choreographer.FrameCallback() {
            @Override public void doFrame(long frameTimeNanos) {
                long now = android.os.SystemClock.elapsedRealtimeNanos();
                long iv = now - baseLast[0];
                baseLast[0] = now;
                base[0]++;
                if (base[0] % 10 == 0) {
                    android.util.Log.i("OxDragPerf", "BASELINE frame=" + base[0]
                            + " interval=" + (iv / 1_000_000f) + "ms");
                }
                if (base[0] < 30) baseCb.postFrameCallback(baseLoop[0]);
                else startDragBenchmark();
            }
        };
        baseCb.postFrameCallback(baseLoop[0]);
    }

    private void startDragBenchmark() {
        resetDragPerf();
        // 找一个卡片当拖拽目标。
        String target = null;
        for (String id : cardViews.keySet()) { target = id; break; }
        if (target == null) {
            android.util.Log.i("OxDragPerf", "no card to drag");
            return;
        }
        dragId = target;
        dragDownX = dragCurX = getWidth() / 2f;
        dragDownY = dragCurY = getHeight() / 4f;
        dragBefore = snapshot();
        liftGhost();
        if (!dragActive) {
            android.util.Log.i("OxDragPerf", "liftGhost failed");
            return;
        }
        final String id = target;
        final int[] frame = {0};
        final long[] lastNs = {android.os.SystemClock.elapsedRealtimeNanos()};
        final android.view.Choreographer cb = android.view.Choreographer.getInstance();
        final android.view.Choreographer.FrameCallback[] loop = new android.view.Choreographer.FrameCallback[1];
        loop[0] = new android.view.Choreographer.FrameCallback() {
            @Override public void doFrame(long frameTimeNanos) {
                long now = android.os.SystemClock.elapsedRealtimeNanos();
                long interval = now - lastNs[0];
                lastNs[0] = now;
                dragCurY = dragDownY + frame[0] * 12f;
                dragGhost.setTranslationX(dragCurX - dragDownX);
                dragGhost.setTranslationY(dragCurY - dragDownY);
                // 走一遍真实的挤压判定，让基准跑的是「拖拽 + 落位」整条路径，
                // 而不是只平移一张图。
                updateDragTarget();
                invalidateDragLens();
                frame[0]++;
                if (frame[0] % 30 == 0) {
                    android.util.Log.i("OxDragPerf", "frame=" + frame[0]
                            + " interval=" + (interval / 1_000_000f) + "ms"
                            + " " + dragPerfSummary());
                }
                if (frame[0] < 60) {
                    cb.postFrameCallback(loop[0]);
                } else {
                    dropGhost();
                    android.util.Log.i("OxDragPerf", "DONE " + dragPerfSummary());
                }
            }
        };
        cb.postFrameCallback(loop[0]);
    }

    /**
     * E-05 调试钩子：用真实拖拽管线跑一次「跨槽位」拖放。
     *
     * <p>为什么需要：adb 注入的 swipe/draganddrop 进不了本视图的 400ms 长按判定，
     * 只能在设备上验证「长按松手」这一半。这个方法复用 liftGhost → updateDragTarget
     * → dropGhost 的同一条路径（含挤压交换、落盘、撤销条），仅 debug 构建可触发。
     */
    void runDragSwapForTest(@Nullable String fromId) {
        if (!editing || dragActive) return;
        OxCardData from = fromId == null ? null : findCard(fromId);
        if (from == null) {
            for (OxCardData d : cardData) {
                if (!d.hidden) { from = d; break; }
            }
        }
        if (from == null) return;
        OxCardData target = null;
        int idx = cardData.indexOf(from);
        for (int i = idx + 1; i < cardData.size(); i++) {
            OxCardData d = cardData.get(i);
            if (!d.hidden && !d.id.equals(from.id)) { target = d; break; }
        }
        if (target == null) {
            for (OxCardData d : cardData) {
                if (!d.hidden && !d.id.equals(from.id)) { target = d; break; }
            }
        }
        if (target == null) return;
        View fromView = cardViews.get(from.id), targetView = cardViews.get(target.id);
        if (fromView == null || targetView == null) return;
        int[] at = new int[2];
        cards.getLocationOnScreen(at);
        final float fromX = at[0] + fromView.getLeft() + fromView.getWidth() / 2f;
        final float fromY = at[1] + fromView.getTop() + fromView.getHeight() / 2f;
        final float toX = at[0] + targetView.getLeft() + targetView.getWidth() / 2f;
        final float toY = at[1] + targetView.getTop() + targetView.getHeight() / 2f;
        dragId = from.id;
        dragDownX = dragCurX = fromX;
        dragDownY = dragCurY = fromY;
        dragBefore = snapshot();
        liftGhost();
        if (!dragActive) { dragId = null; return; }
        final int[] step = {0};
        final Runnable[] loop = new Runnable[1];
        loop[0] = () -> {
            step[0]++;
            float t = Math.min(1f, step[0] / 4f);
            dragCurX = fromX + (toX - fromX) * t;
            dragCurY = fromY + (toY - fromY) * t;
            dragGhost.setTranslationX(dragCurX - dragDownX);
            dragGhost.setTranslationY(dragCurY - dragDownY);
            updateDragTarget();
            invalidateDragLens();
            if (step[0] < 9) postDelayed(loop[0], 100);
            else dropGhost();
        };
        postDelayed(loop[0], 100);
    }

    /** E-05：重置统计。 */
    void resetDragPerf() {
        dragFrameCount = 0; dragFrameTotalNs = 0; dragFrameMaxNs = 0;
    }

    /** E-05：读统计。 */
    @NonNull String dragPerfSummary() {
        if (dragFrameCount == 0) return "no frames";
        return "frames=" + dragFrameCount
                + " avg=" + (dragFrameTotalNs / dragFrameCount / 1_000_000f) + "ms"
                + " max=" + (dragFrameMaxNs / 1_000_000f) + "ms";
    }
    private void liftGhost(){
        View original=cardViews.get(dragId);if(original==null)return;
        // E-05：拖拽开始冻结背景，避免每帧重算整张壁纸模糊。
        setBackdropFrozen(true);
        OxCardData data=null;for(OxCardData d:cardData)if(d.id.equals(dragId))data=d;if(data==null)return;
        int[] at=new int[2],overlay=new int[2];original.getLocationOnScreen(at);dragOverlay.getLocationOnScreen(overlay);
        dragLeft=at[0];dragTop=at[1];
        dragGhost.removeAllViews();View live=buildCardFor(data);dragGhost.addView(live,new FrameLayout.LayoutParams(-1,-1));
        boolean dark=SkinEngine.isDark();int fg=org.telegram.ox.ui.shell.OxMaterial.foreground(dark),surface=org.telegram.ox.ui.shell.OxMaterial.surface(dark);
        styleRow(live,surface,surface,surface,fg);styleTree(live,surface,surface,surface,fg,fg,
                org.telegram.ox.ui.shell.OxMaterial.muted(dark),fg,surface,fg);
        FrameLayout.LayoutParams lp=new FrameLayout.LayoutParams(original.getWidth(),original.getHeight());
        lp.leftMargin=at[0]-overlay[0];lp.topMargin=at[1]-overlay[1];dragGhost.setLayoutParams(lp);
        dragGhost.setTranslationX(dragCurX-dragDownX);dragGhost.setTranslationY(dragCurY-dragDownY);
        dragGhost.setAlpha(1);dragGhost.setScaleX(OxMotion.reduced()?1:DRAG_GHOST_SCALE);dragGhost.setScaleY(OxMotion.reduced()?1:DRAG_GHOST_SCALE);dragGhost.setRotation(0);lastDragFrame=android.os.SystemClock.uptimeMillis();
        // E-05：拖拽期间给 ghost 开硬件层。
        //
        // 拖拽时只改 translationX/Y（渲染属性，不改布局），但默认每次
        // invalidate 都会重绘整个子树（卡片里几十个 View）。开硬件层后
        // 子树被缓存成一张纹理，每帧只做纹理平移——这是 Android 上
        // 「移动复杂视图」的标准做法。
        //
        // 松手时在 dropGhost / cancelDrag 里关掉，避免常驻占显存。
        dragGhost.setLayerType(View.LAYER_TYPE_HARDWARE, null);
        dragAutoScroll.reset(lastDragFrame);
        org.telegram.ox.ui.shell.OxMaterial.apply(live,org.telegram.ox.ui.shell.OxMaterial.resolve(
                org.telegram.ox.ui.shell.OxMaterial.Layer.LIFTED,org.telegram.ox.OxMode.getMaterialStudy(),CARD_RADIUS),surface,0);
        int[] scrollAt=new int[2];cardScroll.getLocationOnScreen(scrollAt);
        dragOverlay.setClipBounds(new android.graphics.Rect(0,scrollAt[1]-overlay[1],getWidth(),getHeight()-dp(12)));
        cards.setDragged(dragId);original.setAlpha(0);dragActive=true;dragOverlay.setVisibility(VISIBLE);dragOverlay.bringToFront();
        headerBar.bringToFront();
        org.telegram.ox.ui.shell.OxMaterialScene scene=org.telegram.ox.ui.shell.OxMaterialScene.find(this);
        if(scene!=null)scene.setMovingOverlay(dragOverlay);
        org.telegram.ox.ui.motion.OxHaptic.play(this, org.telegram.ox.ui.motion.OxHaptic.Kind.DRAG_START);postOnAnimation(dragFrame);
    }
    private void updateDragTarget(){
        float x=dragLeft+dragCurX-dragDownX+dragGhost.getWidth()/2f;
        float y=dragTop+dragCurY-dragDownY+dragGhost.getHeight()/2f;
        int[] gridAt=new int[2];cards.getLocationOnScreen(gridAt);String hit=null;float distance=Float.MAX_VALUE;
        android.graphics.RectF hitBounds=new android.graphics.RectF();
        // E-06：挤压判定用格坐标（OxCardSqueeze），不用像素。
        //
        // 原来用「拖拽中心是否落在目标卡片内」判定——小卡片拖到大卡片上
        // 容易命中，大卡片拖到小卡片上很难命中，形成单向挤压。
        // 现在用格坐标算重叠，双向对称。
        OxCardSqueeze.Slot draggedSlot = draggedSlotOf();
        for(OxCardData data:cardData){
            if(data.hidden||data.id.equals(dragId))continue;
            View v=cardViews.get(data.id);if(v==null)continue;
            float left=gridAt[0]+v.getX(),top=gridAt[1]+v.getY();
            // 目标卡片在网格里的槽位
            OxCardSqueeze.Slot targetSlot = slotOf(data, v, gridAt);
            if(targetSlot==null)continue;
            // 用格坐标判定能不能挤
            boolean canSqueeze = draggedSlot != null
                    && OxCardSqueeze.shouldSqueeze(draggedSlot, targetSlot);
            if(!canSqueeze)continue;
            float score=(float)(Math.pow((x-left-v.getWidth()/2f)/v.getWidth(),2)+Math.pow((y-top-v.getHeight()/2f)/v.getHeight(),2));
            if(score<distance){distance=score;hit=data.id;hitBounds.set(left,top,left+v.getWidth(),top+v.getHeight());}
        }
        long now=android.os.SystemClock.uptimeMillis();
        if(dragCollision.ready(hit,x,y,now)){
            dragCollision.swapped(hitBounds.left,hitBounds.top,hitBounds.right,hitBounds.bottom,now);
            swapSlots(dragId,hit);org.telegram.ox.ui.motion.OxHaptic.play(this, org.telegram.ox.ui.motion.OxHaptic.Kind.STEP);
        }
    }
    /**
     * E-06：拖拽卡片当前的格坐标。
     *
     * <p>用拖拽 ghost 的中心点反推它在网格里的列/行。
     * 网格是 2 列，格宽 = cards 宽度 / 2。
     */
    @Nullable private OxCardSqueeze.Slot draggedSlotOf(){
        if(dragGhost==null||cards==null)return null;
        OxCardData data=findCard(dragId);
        if(data==null)return null;
        int[] gridAt=new int[2];cards.getLocationOnScreen(gridAt);
        float cellW=cards.getWidth()/2f;
        if(cellW<=0)return null;
        float cx=dragLeft+dragCurX-dragDownX+dragGhost.getWidth()/2f;
        float cy=dragTop+dragCurY-dragDownY+dragGhost.getHeight()/2f;
        int col=Math.round((cx-gridAt[0]-dragGhost.getWidth()/2f)/cellW);
        int row=Math.round((cy-gridAt[1]-dragGhost.getHeight()/2f)/cellW);
        return new OxCardSqueeze.Slot(col,row,data.size.cols,data.size.rows);
    }

    /**
     * E-06：某张卡片在网格里的格坐标。
     */
    @Nullable private OxCardSqueeze.Slot slotOf(OxCardData data,View v,int[] gridAt){
        if(v.getWidth()<=0)return null;
        float cellW=cards.getWidth()/2f;
        if(cellW<=0)return null;
        int col=Math.round(v.getX()/cellW);
        int row=Math.round(v.getY()/cellW);
        return new OxCardSqueeze.Slot(col,row,data.size.cols,data.size.rows);
    }

    /** 按 id 找卡片数据。 */
    @Nullable private OxCardData findCard(String id){
        for(OxCardData d:cardData){if(d.id.equals(id))return d;}
        return null;
    }

    private void swapSlots(String from,String to){
        int a=-1,b=-1;for(int i=0;i<cardData.size();i++){if(cardData.get(i).id.equals(from))a=i;if(cardData.get(i).id.equals(to))b=i;}
        if(a<0||b<0)return;
        final java.util.Map<View,float[]> before=new java.util.HashMap<>();
        for(View v:cardViews.values())before.put(v,new float[]{v.getX(),v.getY()});
        final int generation=dragGeneration;
        java.util.Collections.swap(cardData,a,b);cards.setOrder(cardData);
        cards.getViewTreeObserver().addOnPreDrawListener(new android.view.ViewTreeObserver.OnPreDrawListener(){public boolean onPreDraw(){
            cards.getViewTreeObserver().removeOnPreDrawListener(this);
            if(generation!=dragGeneration)return true;
            for(java.util.Map.Entry<View,float[]> entry:before.entrySet()){
                View v=entry.getKey();v.animate().cancel();v.setTranslationX(entry.getValue()[0]-v.getLeft());v.setTranslationY(entry.getValue()[1]-v.getTop());
                v.animate().translationX(0).translationY(0).setDuration(OxMotion.duration("fast")).setInterpolator(new android.view.animation.DecelerateInterpolator())
                        .setUpdateListener(a->invalidateMovingMaterial()).withEndAction(()->v.animate().setUpdateListener(null)).start();
            }return true;
        }});
    }
    /** E-05：冻结/解冻背景。scene 找不到时静默跳过。 */
    private void setBackdropFrozen(boolean frozen){
        org.telegram.ox.ui.shell.OxMaterialScene scene=
                org.telegram.ox.ui.shell.OxMaterialScene.find(this);
        if(scene!=null)scene.setBackdropFrozen(frozen);
    }

    private void dropGhost(){
        setBackdropFrozen(false);
        // E-05：关掉硬件层，别常驻占显存。
        dragGhost.setLayerType(View.LAYER_TYPE_NONE, null);
        recycleDragVelocity();
        if(!dragActive){dragId=null;return;}
        removeCallbacks(dragFrame);dragActive=false;
        final int generation=dragGeneration;
        if(cards.isLayoutRequested()){
            cards.getViewTreeObserver().addOnPreDrawListener(new android.view.ViewTreeObserver.OnPreDrawListener(){public boolean onPreDraw(){
                cards.getViewTreeObserver().removeOnPreDrawListener(this);if(generation==dragGeneration)animateDrop();return true;
            }});
        }else animateDrop();
    }
    private void animateDrop(){
        View target=cardViews.get(dragId);if(target==null){cancelDrag(false);return;}
        int[] at=new int[2],overlay=new int[2];cards.getLocationOnScreen(at);at[0]+=target.getLeft();at[1]+=target.getTop();dragOverlay.getLocationOnScreen(overlay);
        FrameLayout.LayoutParams lp=(FrameLayout.LayoutParams)dragGhost.getLayoutParams();
        dragGhost.animate().translationX(at[0]-overlay[0]-lp.leftMargin).translationY(at[1]-overlay[1]-lp.topMargin)
                .scaleX(1).scaleY(1).rotation(0).setDuration(OxMotion.duration("fast")).setUpdateListener(a->invalidateDragLens()).withEndAction(()->{
                    dragGhost.animate().setUpdateListener(null);
                    target.setAlpha(1);cards.setDragged(null);dragOverlay.setVisibility(GONE);dragGhost.removeAllViews();dragGhost.setElevation(0);dragId=null;
                    // LB42：拖完就存顺序。
                    //
                    // 原来只有「编辑模式点保存」才写盘——用户拖完卡片直接
                    // 退出，顺序就丢了。拖拽是真实操作，落盘要跟着走。
                    persistOrder();
                    // M3.3：落盘不等于不可逆——给一次撤销机会，恢复拖拽前的槽位。
                    final List<OxCardStore.Entry> before = dragBefore;
                    dragBefore = null;
                    if (before != null) offerOrderUndo(before);
                    org.telegram.ox.ui.shell.OxMaterialScene scene=org.telegram.ox.ui.shell.OxMaterialScene.find(this);
                    if(scene!=null)scene.setMovingOverlay(null);
                }).start();
        org.telegram.ox.ui.motion.OxHaptic.play(this, org.telegram.ox.ui.motion.OxHaptic.Kind.DRAG_END);
    }
    /**
     * M3.3：拖拽落位后的撤销条。
     *
     * <p>拖动会即时交换槽位并落盘；给 4 秒「撤销」，恢复拖拽开始时的完整快照
     * （顺序 + 尺寸 + 隐藏状态），并同步落盘，避免"界面回去了、下次启动又变回来"。
     */
    private void offerOrderUndo(@NonNull final List<OxCardStore.Entry> before) {
        final android.app.Activity activity = activityOf();
        if (activity == null || activity.isFinishing()) return;
        final List<OxCardStore.Entry> snapshot = new ArrayList<>(before);
        org.telegram.ox.ui.component.OxDialog.snackbar(activity, "顺序已更新", "撤销", () -> {
            restoreSnapshot(snapshot);
            rebuildCards();
            persistOrder();
        });
    }

    /**
     * 把当前卡片顺序写盘（LB42）。
     *
     * <p>和 {@link #saveEditing()} 的区别：那个是编辑模式的显式保存（带
     * 按钮状态、toast），这个是拖拽结束后的静默落盘——用户拖完就完事，
     * 不该还要点一次保存。
     */
    private void persistOrder() {
        List<OxCardStore.Entry> entries = snapshot();
        Context app = getContext().getApplicationContext();
        layoutWriter.execute(() -> OxCardStore.save(app, entries));
    }

    private void cancelDrag(boolean restore){
        recycleDragVelocity();dragCollision.reset();dragGeneration++;
        removeCallbacks(dragFrame);dragGhost.animate().cancel();dragGhost.animate().setUpdateListener(null);dragActive=false;
        org.telegram.ox.ui.shell.OxMaterialScene scene=org.telegram.ox.ui.shell.OxMaterialScene.find(this);
        if(scene!=null){
            scene.setMovingOverlay(null);
            // E-05：取消拖拽也要解冻，否则背景一直停在上一帧。
            scene.setBackdropFrozen(false);
        }
        // E-05：取消拖拽也要关硬件层。
        dragGhost.setLayerType(View.LAYER_TYPE_NONE, null);
        dragOverlay.setVisibility(GONE);dragGhost.removeAllViews();dragGhost.setElevation(0);cards.setDragged(null);
        for(View v:cardViews.values()){v.animate().cancel();v.animate().setUpdateListener(null);v.setAlpha(1);v.setTranslationX(0);v.setTranslationY(0);}
        if(restore&&dragId!=null){restoreSnapshot(dragBefore);cards.setOrder(cardData);}
        dragId=null;
    }

    @NonNull
    private TextView label(@NonNull String text, @NonNull String tag) {
        TextView t = new TextView(getContext());
        t.setText(text);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, LABEL_SP);
        t.setTypeface(OxFonts.regular(getContext()));
        t.setIncludeFontPadding(false);
        t.setTag(tag);
        return t;
    }

    private void applyStyle() {
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            applyModernStyle();
            return;
        }
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int bg = page.color("background", 0xFFF6F2E9);
        int fg = page.color("foreground", 0xFF0A251F);
        int muted = page.color("muted", 0xFF666D60);
        int surface = page.color("surface", 0xFFFFFCF3);
        int sunken = page.color("surfaceSunken", 0xFFF1EEE5);
        int warm = page.color("accentSoft", 0xFFF6F0DC);
        int accent = page.color("accent", 0xFFC8EF6A);
        int accentOn = page.color("accentOn", 0xFF0A251F);
        int accentText = page.color("accentText", 0xFF567500);
        int ink = page.color("accentInk", 0xFF0A251F);

        // ── 背景 ──
        //
        // 材质开启时用壁纸，否则纯色。
        // Liquid Glass 的前提是底下有东西可透，纯色背景下玻璃出不来。
        boolean modernBg = org.telegram.ox.OxMode.isModernMaterialEnabled();
        if (modernBg) {
            // 壁纸要铺满整个窗口，包括状态栏和手势条区域。
            //
            // 原来只设在 root 上，但 root 在 wrap 里、受 wrap 的 inset
            // padding 限制，状态栏和底部露出的是窗口底色（纯黑）。
            // 截图实测：webui 状态栏 #18191C，实机 #000201。
            //
            // 这里同时设到 root 和它的外层 parent，让壁纸铺满。
            float dim = org.telegram.ox.ui.skin.SkinEngine.isDark() ? 0.42f : 0.86f;
            // 只设外层，root 保持透明。
            //
            // 两层都设会叠两遍壁纸，亮度翻倍（实测卡片间从 #404033 变成 #595E4D）。
            android.view.ViewParent vp = root.getParent();
            android.view.View outer = vp instanceof android.view.View ? (android.view.View) vp : root;
            boolean ok = org.telegram.ox.ui.shell.OxWallpaper.apply(
                    outer, org.telegram.ox.ui.shell.OxWallpaper.Builtin.RAIN, dim);
            if (ok) {
                root.setBackground(null);
            } else {
                root.setBackgroundColor(bg);
            }
        } else {
            root.setBackgroundColor(bg);
            android.view.ViewParent vp = root.getParent();
            if (vp instanceof android.view.View) {
                ((android.view.View) vp).setBackgroundColor(bg);
            }
        }
        // 可选特效层：叠在壁纸/背景之上、内容之下。
        //
        // 原来这行只在「壁纸开启」分支里——壁纸关着时所有效果层都不建，
        // 用户开了 ox_particles 也什么都看不到。效果不依赖壁纸，两个分支
        // 都要挂。
        android.view.ViewParent outerParent = root.getParent();
        android.view.View effectHost = outerParent instanceof android.view.View
                ? (android.view.View) outerParent : root;
        attachEffectLayer(effectHost);
        // 标题和顶栏图标：材质开启时压在壁纸上，按壁纸亮度选色。
        //
        // 深色雨天壁纸下用深色字，标题「家」几乎看不见（实测）。
        // 这里按壁纸中部亮度判断：偏暗用浅字，偏亮用深字。
        int topFg = fg;
        if (modernBg) {
            float wallDim = org.telegram.ox.ui.skin.SkinEngine.isDark() ? 0.42f : 0.86f;
            int wallSample = org.telegram.ox.ui.shell.OxWallpaper.sampleMid();
            int dimmed = Contrast.blend(wallSample, 0xFF000000, 1f - wallDim);
            topFg = Contrast.onColor(dimmed, 7.0, fg, bg, ink, 0xFFFFFFFF, 0xFF000000);
        }
        titleView.setTextColor(topFg);
        // 更多按钮现在是 FrameLayout 包着 ImageView，取里面的图标上色。
        moreIcon.setColorFilter(topFg);
        searchIcon.setColorFilter(topFg);
        doneButton.setTextColor(modernBg ? topFg : accentText);

        // Reading protection belongs to the title lens, not a full-width strip.
        headerBar.setBackground(null);
        titleView.setBackground(null);
        agentCapsule.setVisibility(editing ? GONE : VISIBLE);
        if (modernBg) {
            org.telegram.ox.ui.shell.OxAction.apply(agentCapsule,
                    org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);
        } else {
            GradientDrawable capBg = new GradientDrawable();
            capBg.setShape(GradientDrawable.RECTANGLE);
            capBg.setColor(surface);
            capBg.setCornerRadius(dp(18));
            capBg.setStroke(Math.max(1, dp(1)), page.color("borderColor", 0xFFDAD9CD));
            agentCapsule.setBackground(capBg);
            agentCapsule.setTextColor(fg);
        }

        // 卡片底色按 contentDescription 里的样式名
        for (int i = 0; i < cards.getChildCount(); i++) {
            styleRow(cards.getChildAt(i), surface, sunken, warm, accent);
        }

        // 一次遍历完成所有上色。
        // 原来按 tag 分别 findAll 八次，每次都递归整棵树，
        // 15 张卡 × 8 次 = 120 次递归，切换皮肤时明显卡顿。
        styleTree(cards, surface, sunken, warm, accent,
                fg, muted, accentText, bg, ink);

        // 编辑按钮
        // 尺寸手柄里的图标。原来没上色，深色下是黑的看不见。
        for (View v : findAll(cards, "sizeIcon")) {
            if (v instanceof ImageView) ((ImageView) v).setColorFilter(muted);
        }

        // 编辑按钮：深色底 + 白字。
        //
        // 原来是 accent 底 + accentOn 字，但按钮浮在 accent 卡片上，
        // 绿底绿按钮完全看不见（实测截图里按钮跟卡片融为一体）。
        // 改成深色底，跟任何卡片底色都能分开。
        GradientDrawable editDraw = new GradientDrawable();
        editDraw.setShape(GradientDrawable.RECTANGLE);
        editDraw.setColor(fg);
        editDraw.setCornerRadius(dp(EDIT_RADIUS));
        editButton.setBackground(editDraw);
        View editLabel = editButton.findViewWithTag("editLabel");
        if (editLabel != null) ((TextView) editLabel).setTextColor(bg);
        View editIcon = editButton.findViewWithTag("editIcon");
        if (editIcon != null) ((ImageView) editIcon).setColorFilter(bg);
    }

    private void applyModernStyle() {
        boolean dark = SkinEngine.isDark();
        int fg = org.telegram.ox.ui.shell.OxMaterial.foreground(dark);
        int muted = org.telegram.ox.ui.shell.OxMaterial.muted(dark);
        int surface = org.telegram.ox.ui.shell.OxMaterial.surface(dark);
        root.setBackground(null);
        setBackground(null);
        headerBar.setBackground(null);
        titleView.setTextColor(fg);
        moreIcon.setColorFilter(fg);
        searchIcon.setColorFilter(fg);
        doneButton.setTextColor(fg);
        org.telegram.ox.ui.shell.OxMaterial.Spec control = org.telegram.ox.ui.shell.OxMaterial.resolve(
                org.telegram.ox.ui.shell.OxMaterial.Layer.CONTROL,
                org.telegram.ox.OxMode.getMaterialStudy(), 22);
        org.telegram.ox.ui.shell.OxMaterial.apply(moreButton, control, surface, 0);
        // E-07：titleView 不套材质。
        //
        // 原来这里有 apply(titleView, control, ...)——那是「家」字外面
        // 那个圆圈的真正来源（不是上面 applyStyle 里那处 CONTAINER，
        // 那处已经删了，但 applyStyle 末尾还有这一处 CONTROL）。
        titleView.setBackground(null);
        org.telegram.ox.ui.shell.OxMaterial.apply(editButton, control, surface, 0);
        org.telegram.ox.ui.shell.OxAction.apply(editButton,org.telegram.ox.ui.shell.OxAction.Role.PRIMARY);
        editButton.setMinimumWidth(dp(EDIT_W));
        org.telegram.ox.ui.shell.OxAction.apply(doneButton,org.telegram.ox.ui.shell.OxAction.Role.PRIMARY);
        doneButton.setMinWidth((int)Math.ceil(doneButton.getPaint().measureText("保存中"))+dp(36));
        org.telegram.ox.ui.shell.OxAction.apply(addButton,org.telegram.ox.ui.shell.OxAction.Role.PRIMARY);
        addButton.setMinWidth(dp(44));addButton.setPadding(0,0,0,0);
        org.telegram.ox.ui.shell.OxAction.apply(editActions,org.telegram.ox.ui.shell.OxAction.Role.PRIMARY);
        // Closely related actions share one lens; inner controls keep their own hit targets and ink.
        addButton.setBackground(null);doneButton.setBackground(null);
        for (int i = 0; i < cards.getChildCount(); i++) {
            styleRow(cards.getChildAt(i), surface, surface, surface, 0xFFC8EF6A);
        }
        styleTree(cards, surface, surface, surface, 0xFFC8EF6A,
                fg, muted, dark ? 0xFFC7E99A : 0xFF4E6D2C,
                org.telegram.ox.ui.shell.OxMaterial.background(dark), fg);
        for (View v : findAll(cards, "sizeIcon")) {
            if (v instanceof ImageView) ((ImageView) v).setColorFilter(muted);
        }
        applyWallpaperToOuter();
    }

    /** 给一行（可能是单卡或两列）上色。 */
    /**
     * 给一行里的卡片上色。
     *
     * <p>卡片外面现在包了一层编辑浮层，所以不能只看一层。这里递归往下找，
     * 遇到带 card: 标签的就上色，遇到容器就继续往里走。
     */
    /**
     * 一次遍历给整棵树上色。
     *
     * <p>按 tag 分发：标签、正文、数字、脚注、唱片、占位图各走各的分支。
     * 比按 tag 分别 findAll 快得多，后者每个 tag 都要递归一遍整棵树。
     */
    private void styleTree(@Nullable View v, int surface, int sunken, int warm, int accent,
                           int fg, int muted, int accentText, int bg, int ink) {
        styleTree(v, surface, sunken, warm, accent, fg, muted, accentText, bg, ink, false);
    }

    /**
     * 一次遍历给整棵树上色。
     *
     * @param onAccent 这张卡是不是强调色底。是的话文字用 accentOn，
     *                 不然深色模式下白字压在亮绿底上看不清。
     */
    private void styleTree(@Nullable View v, int surface, int sunken, int warm, int accent,
                           int fg, int muted, int accentText, int bg, int ink,
                           boolean onAccent) {
        if (v == null) return;
        Object tag = v.getTag();
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            if (v instanceof TextView && tag instanceof String) {
                String textTag = (String) tag;
                if (textTag.startsWith("cardLabel") || "cardFoot".equals(textTag)) {
                    ((TextView) v).setTextColor(muted);
                } else if ("cardBody".equals(textTag) || "cardBig".equals(textTag)) {
                    ((TextView) v).setTextColor(fg);
                }
            }
            if (v instanceof ViewGroup) {
                ViewGroup group = (ViewGroup) v;
                for (int i = 0; i < group.getChildCount(); i++) {
                    styleTree(group.getChildAt(i), surface, sunken, warm, accent,
                            fg, muted, accentText, bg, ink, false);
                }
            }
            return;
        }

        // 自己是不是强调色卡片？是的话把 onAccent 置真，
        // 一路传给所有子 View。原来只在递归子级时判，自己这层漏了。
        if (tag instanceof String && ((String) tag).startsWith("card:")) {
            CharSequence cs = (CharSequence)v.getTag(R.id.ox_component);
            onAccent = "cardAccent".contentEquals(cs);
        }

        // 这张卡的底色和配好的前景色。
        //
        // 材质开启时卡片是半透明的，实际底色 = 卡片色 × alpha + 壁纸色 × (1-alpha)。
        // 不这么算的话，深色壁纸上会算出「深色卡片配深色字」，
        // 标签完全看不见（实测「记忆」「设定文件」等全部消失）。
        int cardBg = onAccent ? accent : surface;
        if (!onAccent && org.telegram.ox.OxMode.isModernMaterialEnabled()) {
            org.telegram.ox.ui.shell.OxMaterial.Study study =
                    org.telegram.ox.OxMode.getMaterialStudy();
            org.telegram.ox.ui.shell.OxMaterial.Spec spec =
                    org.telegram.ox.ui.shell.OxMaterial.resolve(
                            org.telegram.ox.ui.shell.OxMaterial.Layer.CONTENT, study, -1);
            // 壁纸在深色下压到 42%，浅色 86%
            float wallDim = org.telegram.ox.ui.skin.SkinEngine.isDark() ? 0.42f : 0.86f;
            // 按卡片自己的位置采样壁纸（B02）。
            //
            // 原来所有卡片都用壁纸「最亮区」的采样。壁纸明暗不均时，
            // 左侧卡片（比如改成 1×2 的记忆卡）实际背景比那个最亮值
            // 暗得多，算出来的卡片底色偏亮，视觉上卡片比背景还暗，
            // 看起来像「1×2 异常偏色」（实测记忆 1×2 亮度 0.024，
            // 同类 1×1 卡在 0.065-0.100）。
            //
            // 改成按卡片在屏幕上的实际位置取壁纸色。拿不到位置时
            // （还没布局完）退回最亮区采样。
            int wallSample;
            int[] loc = new int[2];
            v.getLocationOnScreen(loc);
            android.util.DisplayMetrics dm = v.getResources().getDisplayMetrics();
            if (loc[0] > 0 || loc[1] > 0) {
                float fx = dm.widthPixels > 0 ? (float) loc[0] / dm.widthPixels : 0.5f;
                float fy = dm.heightPixels > 0 ? (float) loc[1] / dm.heightPixels : 0.5f;
                wallSample = org.telegram.ox.ui.shell.OxWallpaper.sampleAt(fx, fy);
            } else {
                wallSample = org.telegram.ox.ui.shell.OxWallpaper.sampleBright();
            }
            int dimmed = Contrast.blend(wallSample, 0xFF000000, 1f - wallDim);
            cardBg = Contrast.blend(cardBg, dimmed, 1f - spec.alpha);
        }
        int cardFg = Contrast.onColor(cardBg, fg, bg, ink);

        if (tag instanceof String) {
            String t = (String) tag;
            switch (t) {
                // 卡片文字按底色自适应。
                // 原来写死 onAccent ? bg : xxx，日间亮绿卡配米白字只有 1.17:1，
                // 完全看不清。改成用 Contrast 按实际底色算合格前景色。
                case "cardLabel":
                case "cardLabelAccent":
                    // 标签用最高对比度。
                    //
                    // 半透明卡压在雨天壁纸上，斑驳纹理吃掉对比度。
                    // 这里用 onColor 按 7:1 门槛重算，而不是复用 cardFg
                    // （cardFg 是按 4.5:1 算的，壁纸纹理下不够）。
                    ((TextView) v).setTextColor(
                            onAccent ? cardFg
                                    : Contrast.onColor(cardBg, 7.0, fg, bg, ink,
                                            0xFF000000, 0xFFFFFFFF));
                    break;
                case "cardBody":
                case "cardBig":
                    ((TextView) v).setTextColor(cardFg);
                    break;
                case "cardFoot":
                    // 脚注也不 blend，理由同标签
                    ((TextView) v).setTextColor(cardFg);
                    break;
                case "disc": {
                    GradientDrawable d = new GradientDrawable();
                    d.setShape(GradientDrawable.OVAL);
                    d.setColor(ink);
                    v.setBackground(d);
                    break;
                }
                case "discIcon":
                    ((ImageView) v).setColorFilter(bg);
                    break;
                case "photoPlaceholder": {
                    GradientDrawable d = new GradientDrawable();
                    d.setShape(GradientDrawable.RECTANGLE);
                    d.setColor(sunken);
                    d.setCornerRadii(new float[]{
                            dp(CARD_RADIUS), dp(CARD_RADIUS), dp(CARD_RADIUS), dp(CARD_RADIUS),
                            0, 0, 0, 0});
                    v.setBackground(d);
                    break;
                }
                default:
                    break;
            }
        }

        if (v instanceof android.view.ViewGroup) {
            android.view.ViewGroup g = (android.view.ViewGroup) v;
            for (int i = 0; i < g.getChildCount(); i++) {
                View child = g.getChildAt(i);
                if (child != null) {
                    // 子 View 继承父卡片的底色状态
                    boolean childOnAccent = onAccent;
                    Object ct = child.getTag();
                    if (ct instanceof String && ((String) ct).startsWith("card:")) {
                        CharSequence cs = (CharSequence)child.getTag(R.id.ox_component);
                        childOnAccent = "cardAccent".contentEquals(cs);
                    }
                    styleTree(child, surface, sunken, warm, accent,
                            fg, muted, accentText, bg, ink, childOnAccent);
                }
            }
        }
    }

    private void styleRow(@Nullable View row, int surface, int sunken, int warm, int accent) {
        if (row == null) return;
        Object tag = row.getTag();
        if (tag instanceof String && ((String) tag).startsWith("card:")) {
            styleCard(row, surface, sunken, warm, accent);
            return;
        }
        if (row instanceof android.view.ViewGroup) {
            android.view.ViewGroup g = (android.view.ViewGroup) row;
            for (int i = 0; i < g.getChildCount(); i++) {
                View child = g.getChildAt(i);
                if (child != null) styleRow(child, surface, sunken, warm, accent);
            }
        }
    }

    /**
     * 给卡片上色。
     *
     * <p>深色模式下卡片底色和页面底色只差 1-3 个色阶（对比度 1.02），
     * 边界完全看不出来，视觉上像是卡片边距变小了。
     * 按 Material Design 3 的做法，深色下用描边代替阴影划分层级：
     * 卡片加 1dp border 描边，边界就出来了。
     *
     * <p>浅色下底色差 1.09 已经够用，不加描边，保持干净。
     */
    private void styleCard(@NonNull View card, int surface, int sunken, int warm, int accent) {
        Object tag = card.getTag();
        if (!(tag instanceof String) || !((String) tag).startsWith("card:")) return;
        CharSequence style = (CharSequence)card.getTag(R.id.ox_component);
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            boolean dark = SkinEngine.isDark();
            int tint = org.telegram.ox.ui.shell.OxMaterial.surface(dark);
            if ("cardAccent".contentEquals(style)) {
                tint = Contrast.blend(tint, 0xFFC8EF6A, dark ? .12f : .06f);
            }
            org.telegram.ox.ui.shell.OxMaterial.apply(card,
                    org.telegram.ox.ui.shell.OxMaterial.resolve(
                            org.telegram.ox.ui.shell.OxMaterial.Layer.CONTENT,
                            org.telegram.ox.OxMode.getMaterialStudy(), CARD_RADIUS), tint, 0);
            return;
        }
        int color = surface;
        boolean isAccent = "cardAccent".contentEquals(style);
        if (isAccent) {
            color = accent;
        } else if ("cardWarm".contentEquals(style)) {
            color = warm;
        } else if ("cardSunken".contentEquals(style)) {
            color = sunken;
        }
        // ── 材质 ──
        //
        // 卡片是内容层（Layer.CONTENT），用 STANDARD 材质：
        // 轻模糊 + 低不透明度，不折射。这是 Apple Liquid Glass 的分层规则
        // —— 内容层不施加玻璃折射，只有控件层和浮层才用玻璃。
        //
        // 强调色卡（消息 / 在一起）保持不透明，因为它们是视觉焦点，
        // 半透明会让强调色失效。
        boolean modern = org.telegram.ox.OxMode.isModernMaterialEnabled();

        // 强调卡：webui 里是 rgba(60,67,55,0.1)，淡淡一层着色，
        // 不是满饱和的绿。实机原来直接用 accent 铺满，
        // 截图采样是 #C8EF6A，跟 webui 的 #111214 差了一个数量级。
        if (modern && isAccent) {
            org.telegram.ox.ui.shell.OxMaterial.Study study =
                    org.telegram.ox.OxMode.getMaterialStudy();
            // webui 强调卡 alpha 0.1–0.2（B 版最高）
            float accentAlpha = study == org.telegram.ox.ui.shell.OxMaterial.Study.C ? 0.14f : 0.20f;
            int tinted = Contrast.blend(surface, accent, accentAlpha);
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.RECTANGLE);
            d.setColor((tinted & 0x00FFFFFF) | 0x33F00000);
            d.setCornerRadius(dp(CARD_RADIUS));
            ResolvedStyle page = org.telegram.ox.ui.skin.SkinEngine.resolve(
                    "page", null, org.telegram.ox.ui.skin.SkinEngine.STATE_DEFAULT, null);
            int border = page.color("borderColor", 0xFF2D2E2B);
            d.setStroke(dp(1f), (border & 0x00FFFFFF) | 0x3D000000);
            card.setBackground(d);
            return;
        }

        if (modern && !isAccent) {
            org.telegram.ox.ui.shell.OxMaterial.Study study =
                    org.telegram.ox.OxMode.getMaterialStudy();
            org.telegram.ox.ui.shell.OxMaterial.Spec spec =
                    org.telegram.ox.ui.shell.OxMaterial.resolve(
                            org.telegram.ox.ui.shell.OxMaterial.Layer.CONTENT,
                            study, dp(CARD_RADIUS));
            ResolvedStyle page = org.telegram.ox.ui.skin.SkinEngine.resolve(
                    "page", null, org.telegram.ox.ui.skin.SkinEngine.STATE_DEFAULT, null);
            int border = page.color("borderColor", 0xFF2D2E2B);
            org.telegram.ox.ui.shell.OxMaterial.apply(card, spec, color, border);
            return;
        }

        // 实色路径：保持原来的逻辑
        GradientDrawable d = new GradientDrawable();
        d.setShape(GradientDrawable.RECTANGLE);
        d.setColor(color);
        d.setCornerRadius(dp(CARD_RADIUS));

        // 深色下加描边。强调色卡本身够亮，不用描。
        if (org.telegram.ox.ui.skin.SkinEngine.isDark() && !isAccent) {
            ResolvedStyle page = org.telegram.ox.ui.skin.SkinEngine.resolve(
                    "page", null, org.telegram.ox.ui.skin.SkinEngine.STATE_DEFAULT, null);
            int border = page.color("borderColor", 0xFF2D2E2B);
            // 1dp 在深色下只有 1.51:1，太淡。1.5dp 配 border 色能到 2:1 左右，
            // 再深就抢戏了。
            d.setStroke(dp(CARD_STROKE), border);
        }

        card.setBackground(d);
    }

    /** 递归找所有带指定 tag 的 View。 */
    @NonNull
    private static java.util.List<View> findAll(@NonNull View rootView, @NonNull String tag) {
        java.util.List<View> out = new java.util.ArrayList<>();
        collect(rootView, tag, out);
        return out;
    }

    private static void collect(@Nullable View v, @NonNull String tag,
                                @NonNull java.util.List<View> out) {
        // 必须判空：ViewGroup.getChildAt 在子 View 被移除的瞬间
        // 可能返回 null（拖动重建时就会遇到）。
        if (v == null) return;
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
     * 挂可选特效层。
     *
     * <p>特效层是壁纸之上的独立 View，永远在内容之下：它只画装饰，
     * 不参与布局、不接收触摸、不影响正文。开关关着时整层 GONE。
     */
    private void attachEffectLayer(@NonNull android.view.View outer) {
        if (!(outer instanceof android.view.ViewGroup)) return;
        android.view.ViewGroup group = (android.view.ViewGroup) outer;
        // 已有就复用，避免每次 applyStyle 叠一层。
        OxCharRainView rain = group.findViewWithTag(EFFECT_TAG_RAIN) instanceof OxCharRainView
                ? (OxCharRainView) group.findViewWithTag(EFFECT_TAG_RAIN) : null;
        if (rain == null) {
            rain = new OxCharRainView(getContext());
            rain.setTag(EFFECT_TAG_RAIN);
            rain.setClickable(false);
            rain.setFocusable(false);
            rain.setImportantForAccessibility(android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            group.addView(rain, new android.view.ViewGroup.LayoutParams(
                    android.view.ViewGroup.LayoutParams.MATCH_PARENT,
                    android.view.ViewGroup.LayoutParams.MATCH_PARENT));
        }
        boolean on = org.telegram.ox.ui.shell.OxEffect.shouldDraw("char_rain", isShown());
        rain.setVisibility(on ? android.view.View.VISIBLE : android.view.View.GONE);
        rain.setRunning(on);

        // 其余壁纸类效果（LeiBox）。
        //
        // 这些 View 早就写好了，但从来没有页面实例化它们——用户开了效果
        // 什么都不显示。这里按 char_rain 同一套模式接上：复用/新建、
        // 不接收触摸、不参与无障碍、开关关着时 GONE。
        attachWallpaperLayer(group,
                "fish_school", EFFECT_TAG_FISH,
                () -> new org.telegram.ox.ui.shell.OxFishSchoolView(getContext()),
                v -> ((org.telegram.ox.ui.shell.OxFishSchoolView) v).setRunning(
                        org.telegram.ox.ui.shell.OxEffect.shouldDraw("fish_school", isShown())));
        attachWallpaperLayer(group,
                "rib_fluid", EFFECT_TAG_RIB,
                () -> new org.telegram.ox.ui.shell.OxRibFluidView(getContext()),
                v -> ((org.telegram.ox.ui.shell.OxRibFluidView) v).setRunning(
                        org.telegram.ox.ui.shell.OxEffect.shouldDraw("rib_fluid", isShown())));
        attachWallpaperLayer(group,
                "ink_spread", EFFECT_TAG_INK,
                () -> new org.telegram.ox.ui.shell.OxInkSpreadView(getContext()),
                v -> ((org.telegram.ox.ui.shell.OxInkSpreadView) v).setRunning(
                        org.telegram.ox.ui.shell.OxEffect.shouldDraw("ink_spread", isShown())));
        attachWallpaperLayer(group,
                "dot_ripple", EFFECT_TAG_RIPPLE,
                () -> new org.telegram.ox.ui.shell.OxDotRippleView(getContext()),
                v -> ((org.telegram.ox.ui.shell.OxDotRippleView) v).setRunning(
                        org.telegram.ox.ui.shell.OxEffect.shouldDraw("dot_ripple", isShown())));
        attachWallpaperLayer(group,
                "liquid_object", EFFECT_TAG_LIQUID,
                () -> new org.telegram.ox.ui.shell.OxLiquidObjectView(getContext()),
                v -> ((org.telegram.ox.ui.shell.OxLiquidObjectView) v).setRunning(
                        org.telegram.ox.ui.shell.OxEffect.shouldDraw("liquid_object", isShown())));
        // ox_particles 用 OxOxParticlesView（LB50 的 Ox 标记聚散），
        // 不是 OxParticleFieldView——后者是通用粒子场，语义不同。
        attachWallpaperLayer(group,
                "ox_particles", EFFECT_TAG_PARTICLES,
                () -> new org.telegram.ox.ui.shell.OxOxParticlesView(getContext()),
                v -> ((org.telegram.ox.ui.shell.OxOxParticlesView) v).setRunning(
                        org.telegram.ox.ui.shell.OxEffect.shouldDraw("ox_particles", isShown())));
        attachWallpaperLayer(group,
                "ox_line", EFFECT_TAG_LINE,
                () -> new org.telegram.ox.ui.shell.OxLineSenseView(getContext()),
                v -> ((org.telegram.ox.ui.shell.OxLineSenseView) v).setRunning(
                        org.telegram.ox.ui.shell.OxEffect.shouldDraw("ox_line", isShown())));
        // soft_menu 不挂在壁纸层容器里。
        //
        // 那个容器的注释写得很清楚：「永远在内容之下，不接收触摸」——
        // 它是给装饰用的。菜单是交互控件，挂进去就永远被卡片盖住
        // （实测点更多后菜单 VISIBLE 但屏幕上什么都没有）。改挂到最外层
        // FrameLayout，见 attachSoftMenuLayer()。
        // OxInkSwitchView 是 ink_spread 的「切换流程」版本（触点位置、
        // 连续重选接续、解码失败回退），跟 OxInkSpreadView 共用扩散画法。
        // 两者都开时只留一层，避免叠成一片糊。
        attachWallpaperLayer(group,
                "ink_spread", EFFECT_TAG_INKSWITCH,
                () -> new org.telegram.ox.ui.shell.OxInkSwitchView(getContext()),
                v -> { /* 切换流程由交互驱动 */ });
    }

    /**
     * 按统一规则挂一层壁纸特效（LeiBox）。
     *
     * <p>四件事必须一致，否则会出问题：
     * <ul>
     *   <li>复用已有层——每次 applyStyle 都 new 会叠出几十层</li>
     *   <li>不接收触摸——特效是装饰，不能挡住卡片点击</li>
     *   <li>不进无障碍树——读屏不该念装饰层</li>
     *   <li>开关关着时 GONE——不画也不占资源</li>
     * </ul>
     */
    private void attachWallpaperLayer(@NonNull android.view.ViewGroup group,
                                      @NonNull String effectId,
                                      @NonNull String tag,
                                      @NonNull java.util.function.Supplier<android.view.View> factory,
                                      @NonNull java.util.function.Consumer<android.view.View> apply) {
        android.view.View layer = group.findViewWithTag(tag);
        if (layer == null) {
            layer = factory.get();
            layer.setTag(tag);
            layer.setClickable(false);
            layer.setFocusable(false);
            layer.setImportantForAccessibility(android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            group.addView(layer, new android.view.ViewGroup.LayoutParams(
                    android.view.ViewGroup.LayoutParams.MATCH_PARENT,
                    android.view.ViewGroup.LayoutParams.MATCH_PARENT));
        }
        boolean on = org.telegram.ox.ui.shell.OxEffect.shouldDraw(effectId, isShown());
        layer.setVisibility(on ? android.view.View.VISIBLE : android.view.View.GONE);
        apply.accept(layer);

        // 静帧：减动效开着就停在最后一帧，不推进。
        //
        // LB09/LB18/LB27/LB50 都要求「静帧版本」——减动效用户看到的是
        // 一张静止的画面，不是空白，也不是照常动。
        org.telegram.ox.ui.shell.OxEffect.setFrozen(layer,
                org.telegram.ox.OxMode.isReducedMotion());

    }

    /**
     * 把触点转给效果层。
     *
     * <p>不能在装饰层上挂 OnTouchListener：装饰层在内容之下，触摸事件先被
     * 卡片消费，装饰层根本收不到（实测 rippleAt 零调用）。在 View 的
     * dispatchTouchEvent 里转发，这里能看到所有事件，且返回 false 不影响
     * 正常分发。
     */
    @Override
    public boolean dispatchTouchEvent(@NonNull android.view.MotionEvent event) {
        forwardTouchToEffects(event);
        return super.dispatchTouchEvent(event);
    }

    private void forwardTouchToEffects(@NonNull android.view.MotionEvent event) {
        float x = event.getX(), y = event.getY();
        boolean lifting = event.getActionMasked() == android.view.MotionEvent.ACTION_UP
                || event.getActionMasked() == android.view.MotionEvent.ACTION_CANCEL;
        String[] tags = {EFFECT_TAG_PARTICLES, EFFECT_TAG_FISH, EFFECT_TAG_RIPPLE,
                EFFECT_TAG_LINE, EFFECT_TAG_RAIN, EFFECT_TAG_LIQUID};
        for (String tag : tags) {
            android.view.View layer = findViewWithTag(tag);
            if (layer == null || layer.getVisibility() != android.view.View.VISIBLE) continue;
            org.telegram.ox.ui.shell.OxEffect.touch(layer, lifting ? -1 : x, lifting ? -1 : y);
        }
    }

    /** 特效层标签，避免重复添加。 */
    private static final String EFFECT_TAG_RAIN = "ox.effect.char_rain";
    private static final String EFFECT_TAG_FISH = "ox.effect.fish_school";
    private static final String EFFECT_TAG_RIB = "ox.effect.rib_fluid";
    private static final String EFFECT_TAG_INK = "ox.effect.ink_spread";
    private static final String EFFECT_TAG_RIPPLE = "ox.effect.dot_ripple";
    private static final String EFFECT_TAG_LIQUID = "ox.effect.liquid_object";
    private static final String EFFECT_TAG_PARTICLES = "ox.effect.ox_particles";
    private static final String EFFECT_TAG_LINE = "ox.effect.ox_line";
    private static final String EFFECT_TAG_SOFTMENU = "ox.effect.soft_menu";

    /**
     * 显示柔光快捷菜单（LB24 / LB25）。
     *
     * <p>锚点是「更多」按钮的中心。菜单自己处理边缘避让（靠右往左、
     * 靠底往上）和交错展开（每项晚 40ms）。
     *
     * <p>效果没开时返回 false，调用方回退到普通网格菜单——这是 LB24
     * 要求的「普通网格回退」。
     */
    public boolean showSoftMenu(@NonNull String[] labels, float anchorX, float anchorY,
                                @Nullable org.telegram.ox.ui.shell.OxSoftMenuView.OnPick onPick) {
        if (!org.telegram.ox.ui.shell.OxEffect.enabled("soft_menu")
                && !org.telegram.ox.ui.shell.OxEffect.enabled("stagger_menu")) {
            return false;
        }
        // 按需创建，不常驻。
        //
        // 常驻一个全屏 MATCH_PARENT 的层挂最上层，即使 GONE 也会让
        // 「更多」按钮点不动（实测 showMoreMenu 完全没被调用）。
        // 菜单只在打开时存在，关掉就移除——不占资源也不挡触摸。
        android.view.View existing = findViewWithTag(EFFECT_TAG_SOFTMENU);
        org.telegram.ox.ui.shell.OxSoftMenuView menu;
        if (existing instanceof org.telegram.ox.ui.shell.OxSoftMenuView) {
            menu = (org.telegram.ox.ui.shell.OxSoftMenuView) existing;
        } else {
            menu = new org.telegram.ox.ui.shell.OxSoftMenuView(getContext());
            menu.setTag(EFFECT_TAG_SOFTMENU);
            menu.setClickable(true);
            menu.setFocusable(true);
            addView(menu, new FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT));
        }
        menu.setLabels(labels);
        menu.setOnPick(onPick);
        menu.setRunning(true);
        menu.setVisibility(android.view.View.VISIBLE);
        menu.bringToFront();
        menu.show(anchorX, anchorY);
        return true;
    }

    /** 收起柔光菜单（LB25 立即可取消）。 */
    public void cancelSoftMenu() {
        android.view.View layer = findViewWithTag(EFFECT_TAG_SOFTMENU);
        if (layer instanceof org.telegram.ox.ui.shell.OxSoftMenuView) {
            org.telegram.ox.ui.shell.OxSoftMenuView menu =
                    (org.telegram.ox.ui.shell.OxSoftMenuView) layer;
            menu.cancel();
            // 收起就移除——不常驻，不挡触摸。
            removeView(menu);
        }
    }
    private static final String EFFECT_TAG_INKSWITCH = "ox.effect.ink_switch";
}
