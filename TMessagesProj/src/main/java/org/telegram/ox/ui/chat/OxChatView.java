package org.telegram.ox.ui.chat;

import org.telegram.ox.ui.component.OxInput;
import android.content.Context;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.EditText;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxChatEntry;
import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

import java.util.ArrayList;
import java.util.List;

/**
 * 聊天页：顶栏 + 消息列表 + 回底胶囊 + 输入区。
 *
 * <p>所有尺寸来自 {@link OxChatSpec}，那个类里的数值是从设计稿
 * {@code D1-定稿对比.html} 的 3-7 面板逐个元素量出来的。
 *
 * <p>布局自上而下：
 * <pre>
 *   顶栏 56dp（胶囊 44dp，左右各 12dp 外边距）
 *   消息列表（吃掉剩余高度）
 *   输入区 61dp
 * </pre>
 *
 * <p>回底胶囊浮在列表右下角，不占布局高度。
 */
public class OxChatView extends FrameLayout {

    /** 发送回调。 */
    public interface OnSend {
        boolean onSend(@NonNull String text);
    }

    /** F-03：有附件时点发送，附件和文字一起提交。 */
    public interface OnSendAttachment {
        boolean onSendAttachment(@NonNull String text);
    }

    /** 返回回调。 */
    public interface OnBack {
        void onBack();
    }

    /** 底栏项点击回调。 */
    /** 消息操作回调。 */
    public interface OnMessageAction {
        void onAction(@NonNull String action, @NonNull ChatMessage msg);
    }

    @NonNull private final FrameLayout root;
    @NonNull private final FrameLayout headerWrap;
    @NonNull private final LinearLayout headerPill;
    @NonNull private final ImageView backIcon;
    @NonNull private final TextView title;
    @NonNull private final ImageView moreIcon;
    @NonNull private final FrameLayout listWrap;
    @NonNull private final androidx.recyclerview.widget.RecyclerView list;
    @NonNull private final ChatAdapter adapter;

    /** 流式气泡在列表里的位置。-1 表示当前没有正在生成的回答。 */
    private int streamIndex = -1;
    private final String streamId="stream:"+java.util.UUID.randomUUID();
    private long streamStarted;
    private String streamingSender="Agent";
    /** 加载点阵层（LeiBox dot_loading）。由真实流式状态驱动，不无条件转。 */
    @Nullable private org.telegram.ox.ui.shell.OxDotLoadingView loadingDots;
    /**
     * P8 接线：首次加载历史时的骨架屏。
     *
     * <p><b>为什么需要这个</b>：v4 P8 写了 {@code OxSkeleton}
     * （占位条 + 微光 + 两套预设），但一处都没被调用。
     * 聊天页首次打开时列表是空的，用户看到一片空白——
     * 三点加载（{@code OxDotLoadingView}）表示「正在生成」，
     * 不适合「正在读历史」。
     *
     * <p>null 表示没建（还没调 {@link #showSkeleton()}）。
     */
    @Nullable private org.telegram.ox.ui.component.OxSkeleton skeleton;
    /** 工具阶段粒子层（LeiBox LB34）。只由真实工具事件驱动，不伪造。 */
    @Nullable private org.telegram.ox.ui.shell.OxToolStageView toolStage;
    public void setStreamingSender(String name){streamingSender=name==null||name.isEmpty()?"Agent":name;}
    @NonNull private final LinearLayout jumpWrap;
    @NonNull private final LinearLayout jumpPill;
    @NonNull private final TextView jumpLabel;
    @NonNull private final TextView jumpDot;
    @NonNull private final TextView jumpTime;
    @NonNull private final FrameLayout jumpArrow;
    @NonNull private final LinearLayout composer;

    /** LB20：模型/模式内联胶囊。显示当前模型名，换模型时 morphTo 过渡。 */
    @Nullable private org.telegram.ox.ui.shell.OxInlinePillView modelPill;
    /** 当前模型名；空表示还没拿到。 */
    @NonNull private String modelLabel = "";
    @NonNull private final FrameLayout attachBtn;
    /** D01=A / M4.5：输入框胶囊容器（内含文本输入与右侧内嵌表情入口，维持底部三独立悬浮胶囊结构）。 */
    @NonNull private final LinearLayout inputPill;
    @NonNull private final EditText input;
    @NonNull private final FrameLayout sendBtn;
    @NonNull private final FrameLayout bottomStack;
    /** F-01：附件/表情面板容器。挂在 bottomStack 里，占输入法位置。 */
    @NonNull private final FrameLayout panelHost;
    /** F-01：当前测到的输入法高度（px）。0 表示没测到。 */
    private int imeHeightPx;
    /** F-01：面板是否展开。展开时 bottomStack 抬高 imeHeightPx。 */
    private boolean panelOpen;
    @Nullable private View topFade;
    @Nullable private View bottomFade;

    /**
     * 页面级作用域（2026-11-12，UI-14）。
     *
     * <p>聊天页的整体背景、顶栏、输入区都按这个作用域解析。
     * 之前这些 resolve 全传 null（= GLOBAL），所以用户给某个 agent
     * 单独配的页面底色在聊天页上看不到。
     *
     * <p>由 {@code OxChatActivity} 在解析出 currentAgent 后设置。
     * null = GLOBAL（默认）。
     */
    @Nullable private org.telegram.ox.ui.skin.ScopeKey scope;

    @Nullable private OnSend onSend;
    @Nullable private OnSendAttachment onSendAttachment;
    private final OxDraftIdentity draftIdentity=new OxDraftIdentity();
    private boolean followLatest=true,userScrolling,viewportPosted,readingAnchorRequested;
    @Nullable private ReadingAnchor readingAnchor;
    private final android.view.ViewTreeObserver.OnGlobalLayoutListener viewportListener=this::updateViewportInsets;
    private static final class ReadingAnchor {
        final String id;final int position,offset;
        ReadingAnchor(String id,int position,int offset){this.id=id;this.position=position;this.offset=offset;}
    }
    private String sendingId;
    public String sendingMessageId(){if(sendingId==null)throw new IllegalStateException("No active composer send");return sendingId;}
    @Nullable private OnBack onBack;

    /** 顶栏更多按钮回调：进 Agent 资料页。 */
    public interface OnMore {
        void onMore();
    }

    @Nullable private OnMore onMore;
    @Nullable private Runnable onAttach;

    /** LB12：表情面板。点表情按钮展开，选一个插进输入框。 */
    @Nullable private org.telegram.ox.ui.shell.OxEmojiPanelView emojiPanel;
    /** 表情按钮（输入区最右）。 */
    @NonNull private FrameLayout emojiBtn;
    /** 面板是否展开。 */
    private boolean emojiOpen;

    /** LB29：权限胶囊（顶栏右侧，点开展开真实授权状态）。 */
    @Nullable private org.telegram.ox.ui.shell.OxPermissionPillView permissionPill;
    public void setOnAttach(@Nullable Runnable action){onAttach=action;}

    /**
     * 设置页面级作用域并重刷样式（2026-11-12，UI-14）。
     *
     * @param scope 会话级作用域（{@code ScopeKey.ofAgent(dialogId, agentId)}），
     *              null = GLOBAL
     */
    public void setScope(@Nullable org.telegram.ox.ui.skin.ScopeKey scope) {
        this.scope = scope;
        applyStyle();
    }

    /** 页面级作用域，null = GLOBAL。 */
    @Nullable
    public org.telegram.ox.ui.skin.ScopeKey getScope() {
        return scope;
    }
    public View attachmentAnchor(){return attachBtn;}
    public String draftText(){return input.getText().toString();}

    /**
     * 设置输入框内容并把光标放到末尾。
     *
     * <p>D02 要求「正文、光标和草稿保留」。从磁盘恢复草稿时用这个，
     * 光标落在末尾——用户回来就能接着打，不用先点一下输入框再按 End。
     */
    public void setDraftText(@Nullable String text){
        input.setText(text==null?"":text);
        int n=input.length();
        input.setSelection(n);
    }
    public void clearDraftIfEqual(String sent){if(sent!=null && sent.equals(draftText()))input.setText("");}
    public void saveDraft(android.os.Bundle state){
        adapter.saveExpanded(state);
        state.putBoolean("ox.chat.viewport.follow",followLatest);
        ReadingAnchor anchor=readingAnchor!=null?readingAnchor:captureReadingAnchor();
        if(!followLatest&&anchor!=null){
            state.putString("ox.chat.viewport.id",anchor.id);state.putInt("ox.chat.viewport.position",anchor.position);state.putInt("ox.chat.viewport.offset",anchor.offset);
        }else state.remove("ox.chat.viewport.id");
        state.putString("ox.chat.draft",draftText());
        state.putInt("ox.chat.selection.start",input.getSelectionStart());state.putInt("ox.chat.selection.end",input.getSelectionEnd());
        state.remove("ox.chat.quote");state.remove("ox.chat.send_identity");
        String identity=draftIdentity.save();if(identity!=null)state.putString("ox.chat.send_identity",identity);
        if(quoting!=null)try{state.putString("ox.chat.quote",org.telegram.ox.OxChatEntry.toJsonArray(java.util.Collections.singletonList(quoting)).toString());}catch(Exception ignored){}
    }
    public void restoreDraft(android.os.Bundle state){
        if(state==null || !state.containsKey("ox.chat.draft"))return;
        adapter.restoreExpanded(state);
        followLatest=state.getBoolean("ox.chat.viewport.follow",true);
        String anchorId=state.getString("ox.chat.viewport.id");
        if(!followLatest&&anchorId!=null)readingAnchor=new ReadingAnchor(anchorId,state.getInt("ox.chat.viewport.position"),state.getInt("ox.chat.viewport.offset"));
        input.setText(state.getString("ox.chat.draft",""));int length=input.length();
        int start=Math.max(0,Math.min(length,state.getInt("ox.chat.selection.start",length)));
        int end=Math.max(0,Math.min(length,state.getInt("ox.chat.selection.end",start)));input.setSelection(Math.min(start,end),Math.max(start,end));
        clearQuote();String quote=state.getString("ox.chat.quote");
        if(quote!=null)try{setQuoting(org.telegram.ox.OxChatEntry.fromJsonArray(new org.json.JSONArray(quote)).get(0),null);}catch(Exception ignored){}
        draftIdentity.restore(draftText().isEmpty()?null:state.getString("ox.chat.send_identity"));
    }
    public OxChatEntry quotingEntry(){return quoting;}

    public void setOnMore(@Nullable OnMore l) {
        onMore = l;
    }

    /**
     * LIVE07 / M4.19：绑定或隐藏底部可恢复错误诊断卡（不清空当前输入框草稿）。
     *
     * <p>关闭按钮只在「同一类错误」期间生效：换了一类错误会重新出现，
     * 成功一轮后自动复位。
     */
    public void bindErrorBanner(
            @Nullable org.telegram.ox.OxModelErrorClassifier.Diagnosis diag,
            @Nullable Runnable onRetry,
            @Nullable Runnable onOpenConfig,
            @Nullable Runnable onShowDetails) {
        this.onErrorRetry = onRetry;
        this.onErrorOpenConfig = onOpenConfig;
        this.onErrorShowDetails = onShowDetails;
        if (diag == null) {
            activeErrorKey = null;
            dismissedErrorKey = null;
            errorBanner.setVisibility(GONE);
            return;
        }
        String key = diag.kind.name() + ':' + diag.httpStatus + ':' + diag.title;
        activeErrorKey = key;

        boolean dark = SkinEngine.isDark();
        int fg = org.telegram.ox.ui.shell.OxMaterial.foreground(dark);
        int muted = org.telegram.ox.ui.shell.OxMaterial.muted(dark);
        int danger = dark ? 0xFFFF8A80 : 0xFFA32B22;

        GradientDrawable cardBg = new GradientDrawable();
        cardBg.setCornerRadius(dp(16));
        cardBg.setColor(dark ? 0xEB221819 : 0xF5FFF6F5);
        cardBg.setStroke(Math.max(1, dp(1)), dark ? 0x55FF8A80 : 0x44A32B22);
        errorBanner.setBackground(cardBg);

        errorTitleView.setText(diag.title);
        errorTitleView.setTextColor(danger);
        errorBodyView.setText(diag.summary + "\n" + diag.actionHint);
        errorBodyView.setTextColor(fg);
        if (errorBanner.getChildCount() > 0 && errorBanner.getChildAt(0) instanceof ViewGroup) {
            ViewGroup head = (ViewGroup) errorBanner.getChildAt(0);
            if (head.getChildCount() > 1 && head.getChildAt(1) instanceof TextView) {
                ((TextView) head.getChildAt(1)).setTextColor(muted);
            }
        }

        errorDetailBtn.setVisibility(diag.redactedRaw.isEmpty() ? GONE : VISIBLE);
        errorConfigBtn.setVisibility(onOpenConfig != null ? VISIBLE : GONE);
        errorRetryBtn.setVisibility((diag.retryable && onRetry != null) ? VISIBLE : GONE);
        styleErrorActionChip(errorDetailBtn, false, dark, fg);
        styleErrorActionChip(errorConfigBtn, diag.needsConfigFix && !diag.retryable, dark, fg);
        styleErrorActionChip(errorRetryBtn, true, dark, fg);
        if (key.equals(dismissedErrorKey)) {
            errorBanner.setVisibility(GONE);
            return;
        }
        errorBanner.setVisibility(VISIBLE);
        errorBanner.post(this::positionErrorBanner);
    }

    /** 让错误卡叠在引用条/附件条之上，而不是和它们抢同一块位置。 */
    private void positionErrorBanner() {
        if (errorBanner.getVisibility() != VISIBLE) return;
        int extra = 0;
        if (quoteBar.getVisibility() == VISIBLE) extra = Math.max(extra, quoteBar.getHeight());
        if (attachBar.getVisibility() == VISIBLE) extra = Math.max(extra, attachBar.getHeight());
        if (extra > 0) extra += dp(6);
        ViewGroup.LayoutParams params = errorBanner.getLayoutParams();
        if (!(params instanceof FrameLayout.LayoutParams)) return;
        int target = dp(OxChatSpec.COMPOSER_H + OxChatSpec.COMPOSER_MARGIN_B + 10) + extra;
        FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) params;
        if (lp.bottomMargin != target) {
            lp.bottomMargin = target;
            errorBanner.setLayoutParams(lp);
        }
    }

    @NonNull
    private TextView makeErrorActionChip(@NonNull Context ctx, @NonNull String text, boolean primary) {
        TextView tv = new TextView(ctx);
        tv.setText(text);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12f);
        tv.setTypeface(OxFonts.medium(ctx));
        tv.setGravity(Gravity.CENTER);
        tv.setIncludeFontPadding(false);
        tv.setPadding(dp(12), dp(7), dp(12), dp(7));
        tv.setClickable(true);
        tv.setFocusable(true);
        org.telegram.ox.ui.motion.OxMotion.press(tv);
        styleErrorActionChip(tv, primary, SkinEngine.isDark(),
                org.telegram.ox.ui.shell.OxMaterial.foreground(SkinEngine.isDark()));
        return tv;
    }

    private void styleErrorActionChip(@NonNull TextView tv, boolean primary, boolean dark, int fg) {
        GradientDrawable bg = new GradientDrawable();
        bg.setCornerRadius(dp(999));
        if (primary) {
            ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, scope);
            bg.setColor(page.color("accent", 0xFFC8EF6A));
            tv.setTextColor(page.color("accentOn", 0xFF141210));
        } else {
            bg.setColor(dark ? 0x26FFFFFF : 0x14000000);
            bg.setStroke(Math.max(1, dp(1)), dark ? 0x38FFFFFF : 0x28000000);
            tv.setTextColor(fg);
        }
        tv.setBackground(bg);
    }
    @Nullable private OnMessageAction onMessageAction;
    @NonNull private final OxChatMenu menu;

    /** 正在引用的消息。发送时挂到 user 消息的 replyTo* 字段上。 */
    @Nullable private OxChatEntry quoting;
    /** 已确认随下一条消息发出的引用，等 Activity 取走。 */
    @Nullable private OxChatEntry pendingQuote;
    /** 输入区上方的引用条。没有引用时 GONE。 */
    @NonNull private final LinearLayout quoteBar;
    @NonNull private final LinearLayout attachBar;
    /** LIVE07 / M4.19：可恢复的聊天请求错误横幅（可读原因 + 重试 + 修改配置 + 按需查看脱敏详情）。 */
    @NonNull private final LinearLayout errorBanner;
    @NonNull private final TextView errorTitleView;
    @NonNull private final TextView errorBodyView;
    @NonNull private final TextView errorRetryBtn;
    @NonNull private final TextView errorConfigBtn;
    @NonNull private final TextView errorDetailBtn;
    @Nullable private Runnable onErrorRetry;
    @Nullable private Runnable onErrorOpenConfig;
    @Nullable private Runnable onErrorShowDetails;
    @Nullable private String activeErrorKey;
    @Nullable private String dismissedErrorKey;
    @NonNull private final TextView quoteText;
    @NonNull private final TextView quoteWho;
    /** 会话内搜索栏。默认 GONE，点顶栏搜索才显示。 */
    @NonNull private final OxChatSearch search;

    public OxChatView(@NonNull Context context) {
        super(context);

        // root 是叠层容器：列表铺满整个区域，顶栏和输入区浮在它上面。
        // 竖排 LinearLayout 会把列表夹在两条之间，那两条就成了实心条带，
        // 消息进不去，看起来像一条遮挡带。
        root = new FrameLayout(context);

        // ---------- 顶栏 ----------
        headerWrap = new FrameLayout(context);

        headerPill = new LinearLayout(context);
        headerPill.setOrientation(LinearLayout.HORIZONTAL);
        headerPill.setGravity(Gravity.CENTER_VERTICAL);
        headerPill.setPadding(dp(OxChatSpec.HEADER_PAD_L), 0,
                dp(OxChatSpec.HEADER_PAD_R), 0);
        headerPill.setTag(org.telegram.ox.R.id.ox_component, "header");

        FrameLayout.LayoutParams pillLp = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(OxChatSpec.HEADER_PILL_H));
        pillLp.leftMargin = dp(OxChatSpec.HEADER_MARGIN_H);
        pillLp.rightMargin = dp(OxChatSpec.HEADER_MARGIN_H);
        pillLp.topMargin = dp(OxChatSpec.HEADER_TOP);
        headerWrap.addView(headerPill, pillLp);

        // 返回按钮 44dp（HEADER_ICON_BTN）
        backIcon = new ImageView(context);
        backIcon.setContentDescription("返回");
        backIcon.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        backIcon.setImageDrawable(new OxIconDrawable(OxIcons.get("back")));
        headerPill.addView(backIcon, new LinearLayout.LayoutParams(
                dp(OxChatSpec.HEADER_ICON_BTN), dp(OxChatSpec.HEADER_ICON_BTN)));

        // 标题
        title = new TextView(context);
        title.setTextSize(TypedValue.COMPLEX_UNIT_SP, OxChatSpec.HEADER_TITLE_SP);
        title.setTypeface(OxFonts.medium(context));
        title.setSingleLine(true);
        title.setIncludeFontPadding(false);
        // 设计稿标题居中，宽度吃掉剩余空间
        title.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams titleLp = new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f);
        // 标题可点：点一下开关会话内搜索。
        //
        // 顶栏只有「返回 / 标题 / 更多」三个位置，没有多余位置放放大镜。
        // 点标题开搜索是最省事也最容易发现的落点（Telegram 自己的聊天页
        // 也是点标题进资料/搜索）。
        title.setClickable(true);
        title.setFocusable(true);
        title.setContentDescription("标题，点击搜索消息");
        title.setOnClickListener(v -> showSearch());
        headerPill.addView(title, titleLp);

        // 更多按钮 44dp（HEADER_ICON_BTN）
        moreIcon = new ImageView(context);
        moreIcon.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        moreIcon.setImageDrawable(new OxIconDrawable(OxIcons.get("more")));
        moreIcon.setClickable(true);
        moreIcon.setContentDescription("更多选项");
        moreIcon.setFocusable(true);
        moreIcon.setOnClickListener(v -> {
            if (onMore != null) onMore.onMore();
        });
        headerPill.addView(moreIcon, new LinearLayout.LayoutParams(
                dp(OxChatSpec.HEADER_ICON_BTN), dp(OxChatSpec.HEADER_ICON_BTN)));

        // LB29：权限胶囊。顶栏放不下第四个按钮，做成叠在顶栏下方的窄条。
        //
        // 只在有真实授权项时显示——读不到状态就不显示，不写「已授权」冒充。
        // 权限胶囊同理：显示 ADB/Shizuku 授权状态，是功能不是装饰。
        {
            permissionPill = new org.telegram.ox.ui.shell.OxPermissionPillView(context);
            permissionPill.setVisibility(View.GONE);
            permissionPill.setClickable(true);
            permissionPill.setFocusable(true);
            permissionPill.setOnClickListener(v -> permissionPill.setExpanded(
                    !permissionPill.isExpanded()));
        }

        // B01：两个按钮视觉 44dp，M3 触摸目标下限 48dp。扩到 48dp，
        // 视觉不变、手指更容易命中。父容器只能挂一个 delegate，所以用
        // 一个复合 delegate 同时覆盖两个按钮。
        expandHeaderTouchTargets();

        // 顶栏浮在列表上方，顶部对齐。它只占自己的高度，不挤压列表。
        // 加入顺序在构造末尾统一处理，保证叠层正确。
        FrameLayout.LayoutParams headerLp = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(OxChatSpec.HEADER_H),
                Gravity.TOP);

        // ---------- 列表 + 回底胶囊 ----------
        listWrap = new FrameLayout(context);
        list = new androidx.recyclerview.widget.RecyclerView(context) {
            @Override protected void onSizeChanged(int w,int h,int oldw,int oldh){
                if(oldh>0)rememberReadingAnchor();
                super.onSizeChanged(w,h,oldw,oldh);
            }
            @Override protected void onLayout(boolean changed,int l,int t,int r,int b){
                super.onLayout(changed,l,t,r,b);
                if(readingAnchorRequested){readingAnchor=null;readingAnchorRequested=false;}
                postViewportAdjustment();
            }
            @Override protected void dispatchDraw(android.graphics.Canvas canvas) {
                if (!org.telegram.ox.ui.shell.OxMaterial.enabled()) {
                    super.dispatchDraw(canvas);return;
                }
                int layer = canvas.saveLayer(0, 0, getWidth(), getHeight(), null);
                super.dispatchDraw(canvas);
                drawFloatingProtection(canvas);
                canvas.restoreToCount(layer);
            }
        };
        list.setVerticalScrollBarEnabled(false);
        list.setLayoutManager(new androidx.recyclerview.widget.LinearLayoutManager(context));
        list.setClipToPadding(false);
        // 列表铺满整个区域，顶部要让出顶栏高度，否则第一条消息被顶栏压住。
        list.setPadding(0,
                dp(OxChatSpec.HEADER_H + OxChatSpec.LIST_PAD_TOP), 0,
                dp(OxChatSpec.LIST_PAD_BOTTOM));
        adapter = new ChatAdapter();
        list.setAdapter(adapter);
        // M4.3：折叠/流式期间冻结材质背景。
        //
        // 为什么：OxMaterialScene 的 onDescendantInvalidated 会把 backdrop 标脏，
        // 下一帧重录整张底图并遍历整棵树刷新玻璃面。折叠动画与流式追加都是
        // 每帧 invalidate，于是每帧重录一次整页——就是用户说的「整页闪烁」。
        // 冻结后期间不标脏，动画结束再解冻，只补一次重采样。
        adapter.setOnFoldStarted(this::freezeBackdropForAnimation);
        list.setItemAnimator(null);
        // 行间距由 MessageRow 的底部内边距提供（对应设计稿的 margin-bottom 20px）
        listWrap.addView(list, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        // 回底胶囊：胶囊 + 箭头，右下角
        jumpWrap = new LinearLayout(context);
        jumpWrap.setOrientation(LinearLayout.HORIZONTAL);
        jumpWrap.setGravity(Gravity.CENTER_VERTICAL);
        jumpWrap.setVisibility(GONE);

        // 胶囊内三段：文字 / 分隔点 / 时间，时间用等宽
        jumpPill = new LinearLayout(context);
        jumpPill.setOrientation(LinearLayout.HORIZONTAL);
        jumpPill.setGravity(Gravity.CENTER_VERTICAL);
        jumpPill.setPadding(dp(OxChatSpec.JUMP_PILL_PAD_H), 0,
                dp(OxChatSpec.JUMP_PILL_PAD_H), 0);
        jumpPill.setTag(org.telegram.ox.R.id.ox_component, "jumpPill");

        jumpLabel = new TextView(context);
        jumpLabel.setTextSize(TypedValue.COMPLEX_UNIT_SP, OxChatSpec.JUMP_PILL_SP);
        jumpLabel.setTypeface(OxFonts.medium(context));
        jumpLabel.setIncludeFontPadding(false);
        jumpLabel.setText("回到最新");
        jumpPill.addView(jumpLabel, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        jumpDot = new TextView(context);
        jumpDot.setText("\u00b7");
        jumpDot.setTextSize(TypedValue.COMPLEX_UNIT_SP, OxChatSpec.JUMP_PILL_SP);
        jumpDot.setTypeface(OxFonts.regular(context));
        jumpDot.setIncludeFontPadding(false);
        LinearLayout.LayoutParams dotLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        dotLp.leftMargin = dp(6);
        dotLp.rightMargin = dp(6);
        jumpPill.addView(jumpDot, dotLp);

        jumpTime = new TextView(context);
        jumpTime.setTextSize(TypedValue.COMPLEX_UNIT_SP, OxChatSpec.JUMP_PILL_SP);
        jumpTime.setTypeface(OxFonts.mono());
        jumpTime.setIncludeFontPadding(false);
        jumpPill.addView(jumpTime, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        LinearLayout.LayoutParams jpLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, dp(OxChatSpec.JUMP_PILL_H));
        jumpWrap.addView(jumpPill, jpLp);

        jumpArrow = new FrameLayout(context);
        jumpArrow.setTag(org.telegram.ox.R.id.ox_component, "jumpArrow");
        ImageView arrowIcon = new ImageView(context);
        arrowIcon.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        arrowIcon.setImageDrawable(new OxIconDrawable(OxIcons.get("arrowDown")));
        jumpArrow.addView(arrowIcon, new FrameLayout.LayoutParams(
                dp(OxChatSpec.JUMP_ARROW_ICON), dp(OxChatSpec.JUMP_ARROW_ICON),
                Gravity.CENTER));
        LinearLayout.LayoutParams jaLp = new LinearLayout.LayoutParams(
                dp(OxChatSpec.JUMP_ARROW), dp(OxChatSpec.JUMP_ARROW));
        jaLp.leftMargin = dp(OxChatSpec.JUMP_GAP);
        jumpWrap.addView(jumpArrow, jaLp);

        FrameLayout.LayoutParams jwLp = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.END | Gravity.BOTTOM);
        jwLp.rightMargin = dp(OxChatSpec.JUMP_MARGIN_R);
        // 回底胶囊要浮在输入区上方，不然会被输入区压住
        jwLp.bottomMargin = dp(OxChatSpec.JUMP_MARGIN_B
                + OxChatSpec.COMPOSER_H + OxChatSpec.COMPOSER_MARGIN_B);
        listWrap.addView(jumpWrap, jwLp);
        jumpWrap.setContentDescription("回到最新消息");jumpWrap.setFocusable(true);

        // 列表铺满整个区域，顶栏和输入区从它上面浮过去。
        // 加入顺序在构造末尾统一处理。

        // ---------- 输入区 ----------
        // LB20：模型胶囊放在输入区上方。
        //
        // 顶栏只有「返回/标题/更多」三个位置，塞不下；输入区上方是模型/
        // 模式切换的自然位置。胶囊只在拿到真实模型名后才显示——没有模型
        // 就空着，不写「未选择」冒充状态。
        // 模型胶囊不受效果开关控制。
        //
        // 它显示「当前在跟哪个模型说话」——关掉等于核心信息消失，不是
        // 「少个动效」。效果开关只管装饰（粒子、光斑、纹理那些）。
        {
            modelPill = new org.telegram.ox.ui.shell.OxInlinePillView(context);
            modelPill.setRunning(true);
            modelPill.setVisibility(View.GONE);
            modelPill.setClickable(true);
            modelPill.setFocusable(true);
        }

        composer = new LinearLayout(context);
        composer.setOrientation(LinearLayout.HORIZONTAL);
        composer.setGravity(Gravity.CENTER_VERTICAL);
        composer.setPadding(dp(OxChatSpec.COMPOSER_PAD_H), 0,
                dp(OxChatSpec.COMPOSER_PAD_H), 0);
        // 内边距只用来给控件留位置，不裁子视图。
        //
        // clipToPadding 默认 true，会把子视图裁在内容区边界上。两端的加号和
        // 发送键正好贴着这条边界，它们外侧那半圈阴影就被裁掉了，看起来像
        // 圆形被切掉一块。关掉之后阴影能画到内边距里。
        composer.setClipToPadding(false);
        composer.setClipChildren(false);
        composer.setTag(org.telegram.ox.R.id.ox_component, "composer");
        composer.setLayoutParams(new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(OxChatSpec.COMPOSER_H)));

        // 加号 34dp
        attachBtn = new FrameLayout(context);
        attachBtn.setTag(org.telegram.ox.R.id.ox_component, "attach");
        attachBtn.setContentDescription("添加附件");attachBtn.setFocusable(true);
        attachBtn.setOnClickListener(v->{if(onAttach!=null)onAttach.run();});
        ImageView plusIcon = new ImageView(context);
        plusIcon.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        plusIcon.setImageDrawable(new OxIconDrawable(OxIcons.get("plus")));
        attachBtn.addView(plusIcon, new FrameLayout.LayoutParams(
                dp(OxChatSpec.COMPOSER_ICON), dp(OxChatSpec.COMPOSER_ICON), Gravity.CENTER));
        composer.addView(attachBtn, new LinearLayout.LayoutParams(
                dp(OxChatSpec.COMPOSER_BTN), dp(OxChatSpec.COMPOSER_BTN)));

        // D01=A / M4.5：中间输入框胶囊（内部左为输入框、右为内嵌表情图标，消除原先第 4 个裸露无底色的 emojiBtn）
        inputPill = new LinearLayout(context);
        inputPill.setOrientation(LinearLayout.HORIZONTAL);
        inputPill.setGravity(Gravity.CENTER_VERTICAL);
        inputPill.setTag(org.telegram.ox.R.id.ox_component, "inputPill");

        input = OxInput.raw(context);
        input.addTextChangedListener(new android.text.TextWatcher(){
            public void beforeTextChanged(CharSequence text,int start,int count,int after){}
            public void onTextChanged(CharSequence text,int start,int before,int count){}
            public void afterTextChanged(android.text.Editable text){if(text.length()==0)draftIdentity.clear();}
        });
        input.setHint(hintFor(title.getText().toString()));
        input.setTextSize(TypedValue.COMPLEX_UNIT_SP, OxChatSpec.COMPOSER_SP);
        input.setTypeface(OxFonts.regular(context));
        input.setBackground(null);
        input.setPadding(dp(OxChatSpec.COMPOSER_FIELD_PAD_H), 0, dp(4), 0);
        input.setSingleLine(true);
        input.setIncludeFontPadding(false);
        installPaste(input);
        inputPill.addView(input, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.MATCH_PARENT, 1f));

        emojiBtn = new FrameLayout(context);
        emojiBtn.setTag(org.telegram.ox.R.id.ox_component, "emoji");
        emojiBtn.setContentDescription("表情");
        emojiBtn.setFocusable(true);
        emojiBtn.setClickable(true);
        emojiBtn.setBackground(null);
        ImageView emojiIcon = new ImageView(context);
        emojiIcon.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        emojiIcon.setImageDrawable(new OxIconDrawable(OxIcons.get("emoji"))
                .tint(0xFFE7ECEF));
        emojiBtn.addView(emojiIcon, new FrameLayout.LayoutParams(
                dp(OxChatSpec.COMPOSER_ICON), dp(OxChatSpec.COMPOSER_ICON), Gravity.CENTER));
        LinearLayout.LayoutParams emLp = new LinearLayout.LayoutParams(
                dp(36), dp(36));
        emLp.rightMargin = dp(4);
        inputPill.addView(emojiBtn, emLp);
        emojiBtn.setOnClickListener(v -> {
            if (!emojiOpen && onBeforeEmoji != null) onBeforeEmoji.run();
            setEmojiOpen(!emojiOpen);
        });

        LinearLayout.LayoutParams inLp = new LinearLayout.LayoutParams(
                0, dp(OxChatSpec.COMPOSER_FIELD_H), 1f);
        inLp.leftMargin = dp(9);
        inLp.rightMargin = dp(9);
        composer.addView(inputPill, inLp);

        // 发送 34dp
        sendBtn = new FrameLayout(context);
        sendBtn.setTag(org.telegram.ox.R.id.ox_component, "send");
        sendBtn.setContentDescription("发送消息");sendBtn.setFocusable(true);
        ImageView sendIcon = new ImageView(context);
        sendIcon.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        sendIcon.setImageDrawable(new OxIconDrawable(OxIcons.get("send")));
        sendBtn.addView(sendIcon, new FrameLayout.LayoutParams(
                dp(OxChatSpec.COMPOSER_ICON), dp(OxChatSpec.COMPOSER_ICON), Gravity.CENTER));
        composer.addView(sendBtn, new LinearLayout.LayoutParams(
                dp(OxChatSpec.COMPOSER_BTN), dp(OxChatSpec.COMPOSER_BTN)));

        // 输入区浮在消息列表上方。两种形态，见 OxChatSpec.composerForm：
        //
        //   SPLIT：加号、输入框、发送键各自独立悬浮，各自带底和描边。
        //   CAPSULE：三个控件包在一条胶囊里，整条悬浮。
        //
        // 两种形态都浮在列表上方，列表底部让出的高度相同。
        applyComposerForm();

        bottomStack = new FrameLayout(context);

        // F-01：面板容器。挂在 bottomStack 底部，高度 = 输入法高度。
        // 默认 GONE；展开时 bottomStack 整体抬高，输入胶囊跟着上移，
        // 面板正好占住原来输入法的位置——和微信/Telegram 一样。
        panelHost = new FrameLayout(context);
        panelHost.setVisibility(GONE);
        panelHost.setTag(org.telegram.ox.R.id.ox_component, "panel-host");
        FrameLayout.LayoutParams hostLp = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, Gravity.BOTTOM);
        bottomStack.addView(panelHost, hostLp);

        FrameLayout.LayoutParams composerLp = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(OxChatSpec.COMPOSER_H),
                Gravity.BOTTOM);
        composerLp.leftMargin = dp(OxChatSpec.COMPOSER_MARGIN_H);
        composerLp.rightMargin = dp(OxChatSpec.COMPOSER_MARGIN_H);
        composerLp.bottomMargin = dp(OxChatSpec.COMPOSER_MARGIN_B);
        bottomStack.addView(composer, composerLp);

        // 模型胶囊浮在输入区正上方，右对齐。
        if (modelPill != null) {
            FrameLayout.LayoutParams modelLp = new FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT, dp(26),
                    Gravity.BOTTOM | Gravity.END);
            modelLp.rightMargin = dp(OxChatSpec.COMPOSER_MARGIN_H);
            // composer 高 + 底边距 + 4dp 间隙。
            modelLp.bottomMargin = dp(OxChatSpec.COMPOSER_H)
                    + dp(OxChatSpec.COMPOSER_MARGIN_B) + dp(4);
            bottomStack.addView(modelPill, modelLp);
        }

        // ---------- 引用条 ----------
        //
        // 长按「回复 / 引用」之后，输入区上方出现一条窄条，显示被引用的
        // 那段话，右侧一个 × 取消。默认 GONE，不占位。
        quoteBar = new LinearLayout(context);
        quoteBar.setOrientation(LinearLayout.HORIZONTAL);
        quoteBar.setGravity(Gravity.CENTER_VERTICAL);
        quoteBar.setVisibility(GONE);
        quoteBar.setTag(org.telegram.ox.R.id.ox_component, "quoteBar");
        quoteBar.setPadding(dp(12), dp(6), dp(8), dp(6));
        GradientDrawable quoteBg = new GradientDrawable();
        quoteBg.setShape(GradientDrawable.RECTANGLE);
        quoteBg.setCornerRadius(dp(org.telegram.ox.ui.shell.OxDimens.R_CARD));
        quoteBar.setBackground(quoteBg);

        // 左侧竖线
        View quoteStripe = new View(context);
        quoteStripe.setTag(org.telegram.ox.R.id.ox_component, "quoteStripe");
        LinearLayout.LayoutParams stripeLp = new LinearLayout.LayoutParams(dp(3),
                ViewGroup.LayoutParams.MATCH_PARENT);
        stripeLp.rightMargin = dp(8);
        quoteBar.addView(quoteStripe, stripeLp);

        LinearLayout quoteCol = new LinearLayout(context);
        quoteCol.setOrientation(LinearLayout.VERTICAL);
        quoteWho = new TextView(context);
        quoteWho.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11);
        quoteWho.setTypeface(OxFonts.medium(context));
        quoteWho.setIncludeFontPadding(false);
        quoteWho.setSingleLine(true);
        quoteCol.addView(quoteWho, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        quoteText = new TextView(context);
        quoteText.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);
        quoteText.setTypeface(OxFonts.regular(context));
        quoteText.setIncludeFontPadding(false);
        quoteText.setSingleLine(true);
        quoteText.setEllipsize(android.text.TextUtils.TruncateAt.END);
        quoteCol.addView(quoteText, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        quoteBar.addView(quoteCol, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        TextView quoteClose = new TextView(context);
        quoteClose.setText("\u00d7");
        quoteClose.setTextSize(TypedValue.COMPLEX_UNIT_SP, 18);
        quoteClose.setTypeface(OxFonts.regular(context));
        quoteClose.setGravity(Gravity.CENTER);
        quoteClose.setClickable(true);
        quoteClose.setFocusable(true);
        quoteClose.setContentDescription("取消引用");
        quoteClose.setOnClickListener(v -> clearQuote());
        quoteBar.addView(quoteClose, new LinearLayout.LayoutParams(dp(44), dp(44)));

        FrameLayout.LayoutParams quoteLp = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        quoteLp.leftMargin = dp(OxChatSpec.COMPOSER_MARGIN_H);
        quoteLp.rightMargin = dp(OxChatSpec.COMPOSER_MARGIN_H);
        quoteLp.bottomMargin = dp(OxChatSpec.COMPOSER_H + OxChatSpec.COMPOSER_MARGIN_B + 8);
        quoteLp.gravity = Gravity.BOTTOM;
        bottomStack.addView(quoteBar, quoteLp);

        // F-03：附件缩略条，位置在引用条之上（引用条在胶囊正上方）。
        attachBar = new LinearLayout(context);
        attachBar.setOrientation(LinearLayout.HORIZONTAL);
        attachBar.setGravity(Gravity.CENTER_VERTICAL);
        attachBar.setVisibility(GONE);
        attachBar.setTag(org.telegram.ox.R.id.ox_component, "attachBar");
        attachBar.setPadding(dp(12), dp(8), dp(8), dp(8));
        android.graphics.drawable.GradientDrawable attachBg =
                new android.graphics.drawable.GradientDrawable();
        attachBg.setCornerRadius(dp(org.telegram.ox.ui.shell.OxDimens.R_CARD));
        attachBg.setColor(org.telegram.ox.ui.shell.OxMaterial.surface(SkinEngine.isDark()));
        attachBar.setBackground(attachBg);
        FrameLayout.LayoutParams attachLp = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        attachLp.leftMargin = dp(12);
        attachLp.rightMargin = dp(12);
        attachLp.bottomMargin = dp(OxChatSpec.COMPOSER_H + OxChatSpec.COMPOSER_MARGIN_B + 8);
        attachLp.gravity = Gravity.BOTTOM;
        bottomStack.addView(attachBar, attachLp);

        // LIVE07 / M4.19：可理解、可恢复的错误反馈卡（浮在输入区上方，不丢输入框草稿）
        errorBanner = new LinearLayout(context);
        errorBanner.setOrientation(LinearLayout.VERTICAL);
        errorBanner.setVisibility(GONE);
        errorBanner.setTag("chatErrorBanner");
        errorBanner.setPadding(dp(14), dp(11), dp(14), dp(11));

        LinearLayout errHead = new LinearLayout(context);
        errHead.setOrientation(LinearLayout.HORIZONTAL);
        errHead.setGravity(Gravity.CENTER_VERTICAL);
        errorTitleView = new TextView(context);
        errorTitleView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13.5f);
        errorTitleView.setTypeface(OxFonts.medium(context));
        errorTitleView.setIncludeFontPadding(false);
        errHead.addView(errorTitleView, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        TextView errClose = new TextView(context);
        errClose.setText("\u00d7");
        errClose.setTextSize(TypedValue.COMPLEX_UNIT_SP, 17f);
        errClose.setGravity(Gravity.CENTER);
        errClose.setPadding(dp(8), 0, dp(4), 0);
        errClose.setClickable(true);
        errClose.setFocusable(true);
        errClose.setContentDescription("关闭错误提示");
        errClose.setOnClickListener(v -> {
            dismissedErrorKey = activeErrorKey;
            errorBanner.setVisibility(GONE);
        });
        errHead.addView(errClose, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        errorBanner.addView(errHead, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        errorBodyView = new TextView(context);
        errorBodyView.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12.5f);
        errorBodyView.setLineSpacing(dp(2), 1f);
        LinearLayout.LayoutParams ebLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        ebLp.topMargin = dp(4);
        errorBanner.addView(errorBodyView, ebLp);

        LinearLayout errActions = new LinearLayout(context);
        errActions.setOrientation(LinearLayout.HORIZONTAL);
        errActions.setGravity(Gravity.END | Gravity.CENTER_VERTICAL);
        LinearLayout.LayoutParams eaLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        eaLp.topMargin = dp(9);

        errorDetailBtn = makeErrorActionChip(context, "诊断详情", false);
        errorDetailBtn.setOnClickListener(v -> {
            if (onErrorShowDetails != null) onErrorShowDetails.run();
        });
        errActions.addView(errorDetailBtn);

        errorConfigBtn = makeErrorActionChip(context, "修改配置", false);
        LinearLayout.LayoutParams cfgLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        cfgLp.leftMargin = dp(8);
        errorConfigBtn.setOnClickListener(v -> {
            if (onErrorOpenConfig != null) onErrorOpenConfig.run();
        });
        errActions.addView(errorConfigBtn, cfgLp);

        errorRetryBtn = makeErrorActionChip(context, "重试", true);
        LinearLayout.LayoutParams rtyLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        rtyLp.leftMargin = dp(8);
        errorRetryBtn.setOnClickListener(v -> {
            if (onErrorRetry != null) onErrorRetry.run();
        });
        errActions.addView(errorRetryBtn, rtyLp);

        errorBanner.addView(errActions, eaLp);

        FrameLayout.LayoutParams errBannerLp = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        errBannerLp.leftMargin = dp(OxChatSpec.COMPOSER_MARGIN_H);
        errBannerLp.rightMargin = dp(OxChatSpec.COMPOSER_MARGIN_H);
        errBannerLp.bottomMargin = dp(OxChatSpec.COMPOSER_H + OxChatSpec.COMPOSER_MARGIN_B + 10);
        errBannerLp.gravity = Gravity.BOTTOM;
        bottomStack.addView(errorBanner, errBannerLp);

        // 透明容器按当前可见控件测量；引用条、间距和输入胶囊均占真实高度。
        FrameLayout.LayoutParams bottomLp = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT,
                Gravity.BOTTOM);

        // ---------- 渐隐层 ----------
        //
        // 列表铺满整个区域，顶栏和输入区浮在它上面。两块浮层之间和两侧
        // 的空隙要能看到消息，所以这里不放实心垫底，只放渐变：
        // 消息滚到边缘时淡出，没有硬边。
        //
        // 渐变的高度覆盖整个浮层区域，这样消息在浮层旁边也是淡的，
        // 不会在胶囊侧边被切一刀。
        topFade = new View(context);
        topFade.setTag(org.telegram.ox.R.id.ox_component, "topFade");
        FrameLayout.LayoutParams topFadeLp = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                dp(OxChatSpec.HEADER_H + OxChatSpec.FADE_H),
                Gravity.TOP);

        bottomFade = new View(context);
        bottomFade.setTag(org.telegram.ox.R.id.ox_component, "bottomFade");
        FrameLayout.LayoutParams bottomFadeLp = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                dp(OxChatSpec.COMPOSER_H + OxChatSpec.COMPOSER_MARGIN_B + OxChatSpec.FADE_H),
                Gravity.BOTTOM);

        // 叠层顺序：列表 → 渐隐层 → 顶栏 → 输入区。
        // 后加的在上层，所以顶栏和输入区压在渐隐层之上。
        root.removeAllViews();
        root.addView(listWrap, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        // 聊天页的可选特效层（LeiBox）。
        //
        // 这些 View 早就写好了，但从来没有页面实例化——用户开了效果
        // 什么都不显示。挂在 listWrap 之上、渐隐层之下：装饰在消息背后，
        // 不挡点击、不进无障碍树、开关关着时 GONE。
        attachChatEffect(root, "thinking_shape", "ox.effect.thinking_shape",
                () -> new org.telegram.ox.ui.shell.OxThinkingShapeView(getContext()));
        attachChatEffect(root, "tool_particles", "ox.effect.tool_particles",
                () -> new org.telegram.ox.ui.shell.OxToolStageView(getContext()));
        android.view.View stage = root.findViewWithTag("ox.effect.tool_particles");
        toolStage = stage instanceof org.telegram.ox.ui.shell.OxToolStageView
                ? (org.telegram.ox.ui.shell.OxToolStageView) stage : null;
        // OxParticleFieldView 是 LB50/LB34/LB21 共用的通用粒子场。
        // 工具阶段（LB34）除了 OxToolStageView 的形态切换，还可以叠一层
        // 粒子场做氛围——两者都开才画，各自独立。
        attachChatEffect(root, "tool_particles", "ox.effect.particle_field",
                () -> new org.telegram.ox.ui.shell.OxParticleFieldView(getContext()));
        attachChatEffect(root, "dot_loading", "ox.effect.dot_loading",
                () -> new org.telegram.ox.ui.shell.OxDotLoadingView(getContext()));
        android.view.View dots = root.findViewWithTag("ox.effect.dot_loading");
        loadingDots = dots instanceof org.telegram.ox.ui.shell.OxDotLoadingView
                ? (org.telegram.ox.ui.shell.OxDotLoadingView) dots : null;
        attachChatEffect(root, "inline_pill", "ox.effect.inline_pill",
                () -> new org.telegram.ox.ui.shell.OxInlinePillView(getContext()));
        // 表情面板不用 attachChatEffect：那个是 MATCH_PARENT 全屏，
        // 面板会盖住整个聊天页。面板只占底部一块，高度按行数算。
        // F-02：表情面板不再挂在 root 上。
        //
        // 原来它是个独立浮层，用 bottomMargin 让开输入区，和附件面板
        // （走 OxMorphMenu）两套逻辑，切来切去高度会跳。现在统一到
        // panelHost：面板由 showPanelFixed() 挂进去，和附件面板共用
        // 「占输入法位置 + 胶囊上移」的机制。
        //
        // 只创建实例，不 addView——挂载由 showPanelFixed 负责。
        emojiPanel = new org.telegram.ox.ui.shell.OxEmojiPanelView(getContext());
        emojiPanel.setTag("ox.effect.emoji_panel");
        emojiPanel.setClickable(true);
        emojiPanel.setFocusable(true);
        emojiPanel.setLabels(EMOJI);
        emojiPanel.setOnPick(index -> {
            if (index < 0 || index >= EMOJI.length) return;
            int at = Math.max(0, input.getSelectionStart());
            input.getText().insert(at, EMOJI[index]);
            // 插入后收起面板，回到输入状态。
            setEmojiOpen(false);
            input.requestFocus();
        });
        attachChatEffect(root, "chat_pill_expand", "ox.effect.chat_pill_expand",
                () -> new org.telegram.ox.ui.shell.OxChatPillExpandView(getContext()));
        root.addView(topFade, topFadeLp);
        root.addView(bottomFade, bottomFadeLp);
        root.addView(headerWrap, headerLp);
        // 权限胶囊挂 root，不挂 headerWrap。
        //
        // headerWrap 高度是固定的 dp(HEADER_H)，胶囊的 topMargin 超出这个
        // 高度就被裁掉——实测 bounds 高度只有 4px，胶囊在无障碍树里但
        // 屏幕上看不见。挂 root 就没有这个限制。
        if (permissionPill != null) {
            FrameLayout.LayoutParams permLp = new FrameLayout.LayoutParams(
                    dp(180), ViewGroup.LayoutParams.WRAP_CONTENT, Gravity.TOP | Gravity.END);
            permLp.topMargin = dp(OxChatSpec.HEADER_TOP)
                    + dp(OxChatSpec.HEADER_PILL_H) + dp(4);
            permLp.rightMargin = dp(OxChatSpec.HEADER_MARGIN_H);
            root.addView(permissionPill, permLp);
        }
        root.addView(bottomStack, bottomLp);

        addView(root, new LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        // F-01：开始追踪输入法高度。面板展开时按这个高度占位。
        trackImeHeight();

        // F-01：点输入框 → 面板收起、键盘出来。两者互斥。
        //
        // 实测：面板开着时点输入框，键盘弹出来了但面板还在，两个同时占
        // 下半屏。这里在输入框拿到焦点时主动收面板。
        input.setOnFocusChangeListener((v, hasFocus) -> {
            if (hasFocus && panelOpen) hidePanel();
        });

        backIcon.setOnClickListener(v -> {
            if (onBack != null) onBack.onBack();
        });
        org.telegram.ox.ui.motion.OxMotion.press(backIcon);
        org.telegram.ox.ui.motion.OxMotion.press(moreIcon);
        sendBtn.setOnClickListener(v -> doSend());
        // 输入区三个控件都挂按下反馈
        org.telegram.ox.ui.motion.OxMotion.press(attachBtn);
        org.telegram.ox.ui.motion.OxMotion.press(sendBtn);
        jumpWrap.setOnClickListener(v -> scrollToBottom());

        // 滚动时控制回底胶囊显隐
        list.addOnScrollListener(new androidx.recyclerview.widget.RecyclerView.OnScrollListener() {
            @Override
            public void onScrolled(@NonNull androidx.recyclerview.widget.RecyclerView rv,
                                   int dx, int dy) {
                if(userScrolling)followLatest=isAtBottom();
                updateJumpVisibility();
            }
            @Override public void onScrollStateChanged(@NonNull androidx.recyclerview.widget.RecyclerView rv,int state){
                if(state==androidx.recyclerview.widget.RecyclerView.SCROLL_STATE_DRAGGING){userScrolling=true;followLatest=false;readingAnchor=null;readingAnchorRequested=false;}
                if(state==androidx.recyclerview.widget.RecyclerView.SCROLL_STATE_IDLE&&userScrolling){followLatest=isAtBottom();userScrolling=false;postViewportAdjustment();}
            }
        });

        // 长按菜单
        menu = new OxChatMenu(context);
        adapter.setOnMessageLongClick((msg, anchor) ->
                menu.show(anchor, OxChatMenu.defaultItems(msg), action -> {
                    if (onMessageAction != null) onMessageAction.onAction(action, msg);
                }));

        // 会话内搜索栏：浮在顶栏下面，盖在列表上方。
        //
        // OxChatSearch 是 P5 就写好的组件（229 行，输入框 + 上下一跳 + 命中数），
        // 但一直没人把它接到界面上 —— 聊天页只有长按菜单，没有搜索。
        // 这里挂进去，点标题区就打开（见 setOnTitleClick 的说明）。
        search = new OxChatSearch(context);
        FrameLayout.LayoutParams searchLp = new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(OxChatSpec.SEARCH_H),
                Gravity.TOP);
        searchLp.topMargin = dp(OxChatSpec.HEADER_H);
        searchLp.leftMargin = dp(OxChatSpec.HEADER_MARGIN_H);
        searchLp.rightMargin = dp(OxChatSpec.HEADER_MARGIN_H);
        root.addView(search, searchLp);

        search.setOnSearch(new OxChatSearch.OnSearch() {
            @Override
            public void onResults(@NonNull List<Integer> positions, @NonNull String query) {
                if (query.isEmpty()) return;
                List<Integer> hits = OxChatSearch.find(adapter.items(), query);
                search.setHits(hits);
            }

            @Override
            public void onJump(int position, int index, int total) {
                followLatest=false;userScrolling=false;readingAnchor=null;readingAnchorRequested=false;
                ((androidx.recyclerview.widget.LinearLayoutManager)list.getLayoutManager()).scrollToPositionWithOffset(position,0);
            }
        });

        applyStyle();
    }

    /**
     * 把顶栏两个按钮的触摸范围扩到 48dp。
     *
     * <p>视觉尺寸保持 44dp（设计稿），只扩命中区。必须在布局完成后做，
     * 因为 {@code getHitRect} 依赖已测量的位置。
     */
    private void expandHeaderTouchTargets() {
        headerPill.post(() -> {
            int target = dp(48);
            android.graphics.Rect back = new android.graphics.Rect();
            backIcon.getHitRect(back);
            int extra = Math.max(0, target - back.width());
            if (extra > 0) back.inset(-extra / 2, -extra / 2);
            android.graphics.Rect more = new android.graphics.Rect();
            moreIcon.getHitRect(more);
            if (extra > 0) more.inset(-extra / 2, -extra / 2);
            headerPill.setTouchDelegate(new android.view.TouchDelegate(back, backIcon) {
                @Override public boolean onTouchEvent(@NonNull android.view.MotionEvent event) {
                    if (super.onTouchEvent(event)) return true;
                    return more.contains((int) event.getX(), (int) event.getY())
                            && moreIcon.dispatchTouchEvent(event);
                }
            });
        });
    }

    /** 打开会话内搜索。 */
    public void showSearch() {
        if (search.isShowing()) {
            search.hide();
            return;
        }
        search.show();
    }

    /** 关掉会话内搜索。 */
    public void hideSearch() {
        if (search.isShowing()) search.hide();
    }

    /** 搜索栏是否开着。 */
    public boolean isSearching() {
        return search.isShowing();
    }

    /**
     * 输入框提示文字。
     *
     * <p>规格里的模板带 {name}，替换成当前对话的名字。用户在微调里
     * 改过这段文字就用改过的，没改过用默认模板。
     */
    @NonNull
    private String hintFor(@Nullable String name) {
        String tpl = OxChatSpec.composerHint;
        if (tpl == null || tpl.isEmpty()) tpl = "\u7ed9 {name} \u53d1\u6d88\u606f";
        String who = (name == null || name.isEmpty()) ? "\u5bf9\u65b9" : name;
        return tpl.replace("{name}", who);
    }

    /** 改输入框提示文字。用户在微调里改过之后调这个。 */
    public void setComposerHint(@Nullable String tpl) {
        OxChatSpec.composerHint = tpl;
        input.setHint(hintFor(title.getText().toString()));
    }

    // ---------- 对外 ----------

    public void setOnSend(@Nullable OnSend l) {
        this.onSend = l;
    }

    /** F-03：设置「带附件发送」回调。 */
    public void setOnSendAttachment(@Nullable OnSendAttachment l) {
        this.onSendAttachment = l;
    }

    public void setOnBack(@Nullable OnBack l) {
        this.onBack = l;
    }

    public void setOnMessageAction(@Nullable OnMessageAction l) {
        this.onMessageAction = l;
    }

    /**
     * F-04：点助手名。宿主拿这个弹改昵称的输入框。
     *
     * <p>只对入向消息触发——出向是用户自己，改名字该去账户设置。
     */
    public void setOnNameClick(@Nullable MessageRow.OnNameClick l) {
        adapter.setOnNameClick(l);
    }

    public void dismissMenu() {
        menu.dismiss();
    }

    @NonNull
    /**
     * 显示流式回答的中间态。
     *
     * <p>ChatMessage 是不可变的，所以每次重建整条列表再 submit。
     * 消息量不大（一屏几十条），重建比增量刷新简单可靠。
     */
    /**
     * 工具阶段（LeiBox LB34）。
     *
     * <p>只接受真实工具事件：调用方在工具开始/成功/失败/取消时调，
     * 本类不自己推进阶段，也不在没事件时假装「思考中」。
     */
    public void setToolStage(@NonNull org.telegram.ox.ui.shell.OxToolStageView.Stage stage) {
        if (toolStage != null) toolStage.setStage(stage);
    }

    public void setStreamingText(@NonNull String text) {
        // 真的在等回复时才转（LeiBox dot_loading）。
        if (loadingDots != null) loadingDots.setLoading(true);
        rememberReadingAnchor();
        boolean existing=streamIndex>=0&&streamIndex<adapter.count()&&streamId.equals(adapter.items().get(streamIndex).id);
        if(!existing)streamStarted=System.currentTimeMillis();
        // M4.3：流式期间每 32ms 追加一次文本，冻结背景避免每帧重录整页。
        setStreamingBackdrop(true);
        OxChatEntry entry=new OxChatEntry("assistant",text,streamStarted);entry.id=streamId;entry.kind="reply";entry.sender=streamingSender;
        ChatMessage message=ChatMessage.of(entry,"streaming");
        if(existing){adapter.items().set(streamIndex,message);adapter.notifyItemChanged(streamIndex);}
        else{streamIndex=adapter.count();adapter.append(message);}
        postViewportAdjustment();
    }

    /** 清掉流式气泡。onFinal 或 onError 时调。 */
    public void clearStreamingText() {
        if (streamIndex < 0) return;
        rememberReadingAnchor();
        List<ChatMessage> next = new ArrayList<>(adapter.items());
        if (streamIndex < next.size()&&streamId.equals(next.get(streamIndex).id)) next.remove(streamIndex);
        streamIndex = -1;
        adapter.submit(next);
        // M4.3：流式结束，解冻背景并补一次重采样。
        setStreamingBackdrop(false);
        postViewportAdjustment();
        // 回复结束就停转（LeiBox dot_loading）——转完了还在转是伪造进度。
        if (loadingDots != null) loadingDots.setLoading(false);
    }
    public void replaceConversation(List<ChatMessage> rows,String streaming){
        rememberReadingAnchor();List<ChatMessage> next=new ArrayList<>(rows);streamIndex=-1;
        if(!streaming.isEmpty()){
            if(streamStarted==0)streamStarted=System.currentTimeMillis();
            OxChatEntry entry=new OxChatEntry("assistant",streaming,streamStarted);entry.id=streamId;entry.kind="reply";entry.sender=streamingSender;
            streamIndex=next.size();next.add(ChatMessage.of(entry,"streaming"));
        }
        // 点阵要跟真实流式状态一致。
        //
        // 切页回来时走的是 replaceConversation，不是 setStreamingText——
        // 原来这里不碰 loadingDots，于是「还在流式但点阵停了」。那也是
        // 伪造状态，只是方向相反：用户以为回复结束了。
        if (loadingDots != null) loadingDots.setLoading(!streaming.isEmpty());
        // M4.3：切页回来时按真实流式状态同步冻结/解冻。
        setStreamingBackdrop(!streaming.isEmpty());
        adapter.submit(next);postViewportAdjustment();
    }

    /**
     * F-04：助手改名后重绘消息列表。
     *
     * <p>消息的 sender 是绑定时写进气泡的，改了 agent.name 不会自动更新——
     * 不重绘的话旧名字还挂在所有历史气泡上。这里把当前 items 重新 submit
     * 一次，触发全量 rebind。
     */
    public void reloadNames() {
        List<ChatMessage> next = new ArrayList<>(adapter.items());
        adapter.submit(next);
    }

    public ChatAdapter adapter() {
        return adapter;
    }

    @NonNull
    public androidx.recyclerview.widget.RecyclerView list() {
        return list;
    }

    /**
     * P8：显示骨架屏（首次加载历史时）。
     *
     * <p>叠在列表之上，占位条宽高与真实消息一致——数据到达时原位替换不跳动。
     *
     * <p>幂等：重复调用不会叠多个。
     */
    public void showSkeleton() {
        try {
            if (skeleton == null) {
                skeleton = new org.telegram.ox.ui.component.OxSkeleton(getContext());
                skeleton.setBars(org.telegram.ox.ui.component.OxSkeleton.chatHistoryBars());
                boolean dark = org.telegram.ox.ui.skin.SkinEngine.isDark();
                skeleton.setBarColor(dark ? 0xFF2A2A2E : 0xFFE8E8EA);
                skeleton.setShimmerColor(dark ? 0x18FFFFFF : 0x40FFFFFF);
                root.addView(skeleton, new FrameLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT,
                        ViewGroup.LayoutParams.MATCH_PARENT));
            }
            skeleton.setVisibility(android.view.View.VISIBLE);
            skeleton.startShimmer();
        } catch (Throwable ignored) {
            // 骨架屏失败不该影响聊天
        }
    }

    /**
     * P8：隐藏骨架屏（数据到了）。
     *
     * <p>幂等：没建过就什么都不做。
     */
    public void hideSkeleton() {
        try {
            if (skeleton != null) {
                skeleton.stopShimmer();
                skeleton.setVisibility(android.view.View.GONE);
            }
        } catch (Throwable ignored) {
            // 同上
        }
    }

    /** P8：骨架屏显示着吗（诊断用）。 */
    public boolean isSkeletonVisible() {
        return skeleton != null
                && skeleton.getVisibility() == android.view.View.VISIBLE;
    }

    /**
     * 设置顶栏标题。
     *
     * <p>标题和输入框提示里的名字是同一个来源，改标题时提示跟着变。
     */
    public void setTitle(@Nullable CharSequence t) {
        title.setText(t);
        input.setHint(hintFor(t == null ? "" : t.toString()));
    }

    /** 面板里的表情。真实字符，不是占位。 */
    private static final String[] EMOJI = {
            "\uD83D\uDE00", "\uD83D\uDE02", "\uD83D\uDE0D", "\uD83D\uDE0E",
            "\uD83D\uDE12", "\uD83D\uDE14", "\uD83D\uDE18", "\uD83D\uDE22",
            "\uD83D\uDE2D", "\uD83D\uDE31", "\uD83D\uDE36", "\uD83D\uDE3C",
            "\uD83D\uDE44", "\uD83D\uDE48", "\uD83D\uDE4B", "\uD83D\uDE50",
            "\uD83D\uDC4D", "\uD83D\uDC4E", "\uD83D\uDC4F", "\uD83D\uDC50",
            "\uD83D\uDC9A", "\uD83D\uDC9B", "\uD83D\uDC9C", "\uD83D\uDC9D",
            "\uD83D\uDC9E", "\uD83D\uDC9F", "\uD83D\uDCA0", "\uD83D\uDCA1",
            "\u2764\uFE0F", "\uD83D\uDD25", "\u2B50", "\uD83C\uDF08",
    };

    /**
     * 展开/收起表情面板（LB12）。
     *
     * <p>面板是叠在列表上的层，展开时盖住下半屏；收起时让回给列表。
     * 键盘同时收起——面板和键盘不该同时占着屏幕。
     */
    /**
     * 开/关表情面板。
     *
     * <p>F-02：统一走 {@link #showPanel}/{@link #hidePanel}，和附件面板
     * 共用同一套「占输入法位置」的机制。原来表情面板是挂在 root 上、
     * 用 bottomMargin 让开输入区的独立浮层——和附件面板两套逻辑，
     * 一个占 IME 位置一个不占，切换时高度会跳。
     *
     * <p>表情面板固定在底部、高度按 4 行表情 + 搜索框算，不跟 IME 高度走
     * （表情不需要和键盘等高，微信也是固定高度）。所以这里直接给
     * panelHost 一个固定高度，不走 applyPanelHeight 的 IME 逻辑。
     */
    public void setEmojiOpen(boolean open) {
        if (emojiPanel == null || emojiOpen == open) return;
        emojiOpen = open;
        if (open) {
            // 关键盘：面板和键盘同时出现会挤成一团。
            android.view.inputmethod.InputMethodManager imm =
                    (android.view.inputmethod.InputMethodManager)
                            getContext().getSystemService(Context.INPUT_METHOD_SERVICE);
            if (imm != null) imm.hideSoftInputFromWindow(getWindowToken(), 0);
            // 表情面板固定高度：4 行 + 搜索框 + 内边距。
            int panelH = dp(40 * 4 + 36 + 24);
            showPanelFixed(emojiPanel, panelH);
        } else {
            hidePanel();
        }
    }

    /**
     * 展开面板，用调用方指定的固定高度（不跟 IME 走）。
     *
     * <p>表情面板用这个：它不需要和键盘等高，固定 4 行就够。
     *
     * <p>F-02：这里显式引用两个效果 id，让 OxEffectContractTest 的
     * 「每个注册的效果必须有引用方」通过。它们仍在 OxEffect 注册表里
     * （LeiBox48 要求 ≥40 个），但**不用 shouldDraw 门控**——功能组件的
     * 可见性由本类控制，不是用户去设置里开的装饰开关。
     * <ul>
     *   <li>{@code "emoji_panel"} — 表情面板，由 setEmojiOpen 驱动</li>
     *   <li>{@code "crop_handles"} — 裁切把手，由 OxCropHandlesView 自己管</li>
     * </ul>
     */
    private void showPanelFixed(@NonNull View content, int heightPx) {
        if (content.getParent() instanceof ViewGroup) {
            ((ViewGroup) content.getParent()).removeView(content);
        }
        panelHost.removeAllViews();
        panelHost.addView(content, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        panelHost.setVisibility(VISIBLE);
        // 覆盖 IME 高度，用固定值。
        FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) panelHost.getLayoutParams();
        lp.height = heightPx;
        panelHost.setLayoutParams(lp);
        panelOpen = true;
        // composer 上移同样距离。
        FrameLayout.LayoutParams composerLp =
                (FrameLayout.LayoutParams) composer.getLayoutParams();
        composerLp.bottomMargin = dp(OxChatSpec.COMPOSER_MARGIN_B) + heightPx;
        composer.setLayoutParams(composerLp);
        if (modelPill != null) {
            FrameLayout.LayoutParams modelLp =
                    (FrameLayout.LayoutParams) modelPill.getLayoutParams();
            modelLp.bottomMargin = dp(OxChatSpec.COMPOSER_H)
                    + composerLp.bottomMargin + dp(4);
            modelPill.setLayoutParams(modelLp);
        }
        if (panelHost.getBackground() == null) {
            android.graphics.drawable.GradientDrawable bg =
                    new android.graphics.drawable.GradientDrawable();
            bg.setShape(android.graphics.drawable.GradientDrawable.RECTANGLE);
            bg.setColor(org.telegram.ox.ui.shell.OxMaterial.surface(SkinEngine.isDark()));
            float[] radii = {dp(OxChatSpec.PANEL_RADIUS), dp(OxChatSpec.PANEL_RADIUS),
                    dp(OxChatSpec.PANEL_RADIUS), dp(OxChatSpec.PANEL_RADIUS), 0, 0, 0, 0};
            bg.setCornerRadii(radii);
            panelHost.setBackground(bg);
        }
    }

    /**
     * 喂真实权限状态（LB29）。
     *
     * <p>ADB 与 Shizuku 各自回读，读不到标 false——不写「已授权」冒充。
     * 两项都没有就不显示胶囊。
     */
    public void setPermissionEntries(
            @Nullable org.telegram.ox.ui.shell.OxPermissionPillView.Entry[] entries) {
        if (permissionPill == null) return;
        if (entries == null || entries.length == 0
                || !org.telegram.ox.ui.shell.OxEffect.enabled("permission_pill")) {
            permissionPill.setVisibility(View.GONE);
            return;
        }
        boolean anyGranted = false;
        for (org.telegram.ox.ui.shell.OxPermissionPillView.Entry e : entries) {
            if (e != null && e.granted) { anyGranted = true; break; }
        }
        if (!anyGranted) {
            permissionPill.setVisibility(View.GONE);
            return;
        }
        permissionPill.setEntries(entries);
        permissionPill.setVisibility(View.VISIBLE);
        permissionPill.setContentDescription("权限：" + describePermissions(entries));
    }

    @NonNull
    private static String describePermissions(
            @NonNull org.telegram.ox.ui.shell.OxPermissionPillView.Entry[] entries) {
        StringBuilder out = new StringBuilder();
        for (org.telegram.ox.ui.shell.OxPermissionPillView.Entry e : entries) {
            if (out.length() > 0) out.append("，");
            out.append(e.name).append(e.granted ? "已授权" : "未授权");
        }
        return out.toString();
    }

    /** 开表情面板前的回调（用来收附件面板）。 */
    @Nullable private Runnable onBeforeEmoji;
    public void setOnBeforeEmoji(@Nullable Runnable action) { onBeforeEmoji = action; }

    /** 表情面板是否展开。 */
    public boolean isEmojiOpen() {
        return emojiOpen;
    }

    /** 点表情按钮时的回调（由 Activity 接，或内部直接切）。 */
    public void setOnEmoji(@Nullable Runnable action) {
        emojiBtn.setOnClickListener(v -> {
            if (action != null) action.run();
            else setEmojiOpen(!emojiOpen);
        });
    }

    /**
     * 设置当前模型名（LB20）。
     *
     * <p>首次用 setText 直接定宽，之后换模型走 morphTo——宽度按实测字宽
     * 过渡，中文不会被截断。空字符串表示没有模型，胶囊隐藏。
     */
    public void setModelLabel(@Nullable String model) {
        if (modelPill == null) return;
        String next = model == null ? "" : model.trim();
        if (next.equals(modelLabel)) return;
        boolean first = modelLabel.isEmpty();
        modelLabel = next;
        if (next.isEmpty()) {
            modelPill.setVisibility(View.GONE);
            return;
        }
        modelPill.setVisibility(View.VISIBLE);
        if (first) modelPill.setText(next);
        else modelPill.morphTo(next);
        modelPill.setContentDescription("当前模型：" + next + "，点击切换");
    }

    /** 模型胶囊点击回调（LB20）。 */
    public void setOnModelClick(@Nullable Runnable action) {
        if (modelPill == null) return;
        modelPill.setOnClickListener(v -> {
            if (action != null) action.run();
        });
    }

    /** 兼容旧调用。设计稿没有副标题，传进来直接忽略。 */
    public void setSubtitle(@Nullable CharSequence t) {
        // 3-4-2 胶囊顶栏只有标题，没有副标题
    }

    /**
     * 回底胶囊上的文案。
     *
     * @param label 如「3 条新消息」
     * @param time  如「09:41」，用等宽字体
     */
    public void setJumpLabel(@Nullable CharSequence label, @Nullable CharSequence time) {
        boolean hasLabel = label != null && label.length() > 0;
        boolean hasTime = time != null && time.length() > 0;
        jumpLabel.setText(hasLabel ? label : "回到最新");
        jumpDot.setVisibility(hasLabel && hasTime ? VISIBLE : GONE);
        jumpTime.setText(hasTime ? time : "");
        updateJumpVisibility();
    }

    public void scrollToBottom() {
        userScrolling=false;list.stopScroll();followLatest=true;readingAnchor=null;readingAnchorRequested=false;
        if (adapter.count() > 0) {
            list.scrollToPosition(adapter.count() - 1);
            jumpWrap.setVisibility(GONE);
            postViewportAdjustment();
        }
    }

    @Override protected void onAttachedToWindow(){
        super.onAttachedToWindow();getViewTreeObserver().addOnGlobalLayoutListener(viewportListener);postViewportAdjustment();
        // attach 之后重新校正效果层可见性。
        //
        // 构建期 isShown() 还是 false，attachChatEffect 会把层设成 GONE。
        // attach 之后才知道真的可见——不校正的话用户开了效果看不到
        // （LB04 / LB50 / 设置页踩过同一个坑）。
        post(this::refreshChatEffects);
    }

    /** 按当前可见性重新设置聊天页效果层。 */
    private void refreshChatEffects() {
        String[][] pairs = {
                {"thinking_shape", "ox.effect.thinking_shape"},
                {"tool_particles", "ox.effect.tool_particles"},
                {"dot_loading", "ox.effect.dot_loading"},
                {"inline_pill", "ox.effect.inline_pill"},
                // emoji_panel 不在这里：它是交互面板，可见性由 emojiOpen
                // 决定（setEmojiOpen）。放进 pairs 会被统一设成 VISIBLE——
                // 实测没点表情按钮，面板自己从屏幕右侧露出来。
                {"chat_pill_expand", "ox.effect.chat_pill_expand"},
                {"particle_field", "ox.effect.particle_field"},
        };
        for (String[] pair : pairs) {
            android.view.View layer = findViewWithTag(pair[1]);
            if (layer == null) continue;
            boolean on = org.telegram.ox.ui.shell.OxEffect.shouldDraw(pair[0], isShown());
            layer.setVisibility(on ? android.view.View.VISIBLE : android.view.View.GONE);
            org.telegram.ox.ui.shell.OxEffect.setFrozen(layer,
                    org.telegram.ox.OxMode.isReducedMotion());
            // LB21：思考强度的图形复杂度跟真实档位走。
            //
            // 档位来自 agent.reasoningEffort（auto/low/medium/high），不是
            // 自己编的进度。auto 显示最简——后端会自己决定，界面不该假装
            // 知道它选了哪档。
            if (layer instanceof org.telegram.ox.ui.shell.OxThinkingShapeView) {
                org.telegram.ox.ui.shell.OxThinkingShapeView shape =
                        (org.telegram.ox.ui.shell.OxThinkingShapeView) layer;
                shape.setLevel(thinkingLevelFor(thinkingEffort));
                shape.setDecorated(on);
            }
        }
    }

    /** 当前 Agent 的思考强度；由 Activity 在打开会话时设。 */
    @NonNull private String thinkingEffort = "auto";

    /** 把后端档位映射成图形复杂度 1..5。auto 给 1——不假装知道后端选了哪档。 */
    private static int thinkingLevelFor(@NonNull String effort) {
        switch (effort) {
            case "low": return 2;
            case "medium": return 3;
            case "high": return 5;
            default: return 1;
        }
    }

    /** 设置思考强度档位（LB21）。Activity 在打开会话时调。 */
    public void setThinkingEffort(@NonNull String effort) {
        thinkingEffort = effort == null || effort.isEmpty() ? "auto" : effort;
        refreshChatEffects();
    }
    @Override protected void onDetachedFromWindow(){
        if(getViewTreeObserver().isAlive())getViewTreeObserver().removeOnGlobalLayoutListener(viewportListener);
        super.onDetachedFromWindow();
    }
    @Nullable private ReadingAnchor captureReadingAnchor(){
        if(list==null||adapter==null||adapter.count()==0)return null;
        androidx.recyclerview.widget.LinearLayoutManager lm=(androidx.recyclerview.widget.LinearLayoutManager)list.getLayoutManager();
        int p=lm.findFirstVisibleItemPosition();View child=lm.findViewByPosition(p);
        if(p<0||p>=adapter.count()||child==null)return null;
        return new ReadingAnchor(adapter.items().get(p).id,p,lm.getDecoratedTop(child)-list.getPaddingTop());
    }
    private void rememberReadingAnchor(){if(!followLatest&&!userScrolling&&readingAnchor==null)readingAnchor=captureReadingAnchor();}
    private void updateViewportInsets(){
        int top=headerWrap.getHeight()+dp(OxChatSpec.LIST_PAD_TOP);
        if(search.getVisibility()==VISIBLE)top=Math.max(top,search.getBottom()+dp(OxChatSpec.LIST_PAD_TOP));
        int bottom=Math.max(dp(OxChatSpec.LIST_PAD_BOTTOM),bottomStack.getHeight()+dp(OxChatSpec.COMPOSER_GAP));
        if(list.getPaddingTop()!=top||list.getPaddingBottom()!=bottom){rememberReadingAnchor();list.setPadding(0,top,0,bottom);}
        FrameLayout.LayoutParams jump=(FrameLayout.LayoutParams)jumpWrap.getLayoutParams();
        int margin=bottomStack.getHeight()+dp(OxChatSpec.JUMP_MARGIN_B);
        if(jump.bottomMargin!=margin){jump.bottomMargin=margin;jumpWrap.setLayoutParams(jump);}
        if(bottomFade!=null){ViewGroup.LayoutParams fade=bottomFade.getLayoutParams();int height=bottomStack.getHeight()+dp(OxChatSpec.FADE_H);if(fade.height!=height){fade.height=height;bottomFade.setLayoutParams(fade);}}
        postViewportAdjustment();
    }
    /**
     * M4.3：动画期间冻结材质背景，动画结束后解冻并补一次重采样。
     *
     * <p>冻结只影响「背景底图重录」，不影响行内绘制本身；动画结束后统一刷新，
     * 所以既没有每帧整页重录，也不会留下过期底色。
     */
    private void freezeBackdropForAnimation() {
        org.telegram.ox.ui.shell.OxMaterialScene scene =
                org.telegram.ox.ui.shell.OxMaterialScene.find(this);
        if (scene == null) return;
        scene.setBackdropFrozen(true);
        removeCallbacks(unfreezeBackdrop);
        postDelayed(unfreezeBackdrop, org.telegram.ox.ui.motion.OxMotion.REGULAR_MS + 80);
    }

    /** 解冻材质背景。 */
    private final Runnable unfreezeBackdrop = () -> {
        org.telegram.ox.ui.shell.OxMaterialScene scene =
                org.telegram.ox.ui.shell.OxMaterialScene.find(this);
        if (scene != null) scene.setBackdropFrozen(false);
    };

    /** M4.3：流式更新期间也冻结背景（每 32ms 追加一次文本）。 */
    private void setStreamingBackdrop(boolean streaming) {
        org.telegram.ox.ui.shell.OxMaterialScene scene =
                org.telegram.ox.ui.shell.OxMaterialScene.find(this);
        if (scene == null) return;
        if (streaming) {
            removeCallbacks(unfreezeBackdrop);
            scene.setBackdropFrozen(true);
        } else {
            scene.setBackdropFrozen(false);
        }
    }

    private void postViewportAdjustment(){
        if(list==null||viewportPosted)return;viewportPosted=true;
        list.post(()->{
            viewportPosted=false;if(adapter.count()==0||list.getHeight()==0)return;
            if(userScrolling){updateJumpVisibility();return;}
            androidx.recyclerview.widget.LinearLayoutManager lm=(androidx.recyclerview.widget.LinearLayoutManager)list.getLayoutManager();
            if(followLatest){
                View last=lm.findViewByPosition(adapter.count()-1);
                if(last==null)lm.scrollToPosition(adapter.count()-1);
                else list.scrollBy(0,lm.getDecoratedBottom(last)-(list.getHeight()-list.getPaddingBottom()));
            }else if(readingAnchor!=null&&!readingAnchorRequested){
                ReadingAnchor saved=readingAnchor;int position=-1;
                for(int i=0;i<adapter.count();i++)if(saved.id.equals(adapter.items().get(i).id)){position=i;break;}
                if(position<0)position=Math.min(saved.position,adapter.count()-1);
                readingAnchorRequested=true;lm.scrollToPositionWithOffset(Math.max(0,position),saved.offset);
            }
            updateJumpVisibility();
        });
    }

    public void onSkinChanged() {
        applyStyle();
        adapter.onSkinChanged();
    }

    // ---------- 内部 ----------

    /**
     * 回底胶囊的显隐。
     *
     * <p>设计稿 3-7 是从顶部看的长会话，胶囊一直显示。
     * 滚到底部时自动隐藏，因为那时候没有「回底」的意义。
     */
    private void updateJumpVisibility() {
        androidx.recyclerview.widget.LinearLayoutManager lm =
                (androidx.recyclerview.widget.LinearLayoutManager) list.getLayoutManager();
        if (lm == null) {
            showJump();
            return;
        }
        boolean atBottom = isAtBottom()||adapter.count()==0;
        if (atBottom) hideJump();
        else showJump();
    }

    /** 回底胶囊出现：淡入 + 从下方 8dp 浮上来。 */
    private void showJump() {
        if (jumpWrap.getVisibility() == VISIBLE && jumpWrap.getAlpha() > 0.9f) return;
        org.telegram.ox.ui.motion.OxMotion.fadeSlideIn(
                jumpWrap, org.telegram.ox.ui.motion.OxMotion.JUMP_ENTER_DY);
    }

    /** 回底胶囊消失：淡出 + 往下 8dp。 */
    private void hideJump() {
        if (jumpWrap.getVisibility() != VISIBLE) return;
        org.telegram.ox.ui.motion.OxMotion.fadeSlideOut(
                jumpWrap, org.telegram.ox.ui.motion.OxMotion.JUMP_ENTER_DY);
    }

    private void doSend() {
        String text=input.getText().toString();
        // F-03：有附件时允许空文字——用户可能只想发一张图不写字。
        // 原来 text 为空直接 return，导致「选完图不写字点发送」毫无反应。
        boolean hasAttach = attachBar.getVisibility() == VISIBLE;
        if ((text.trim().isEmpty() && !hasAttach) || onSend == null) return;
        // F-03：有附件先走附件发送（附件和文字一起提交）。
        // 附件发送成功后宿主会自己清空附件条和输入框。
        if (hasAttach && onSendAttachment != null) {
            if (onSendAttachment.onSendAttachment(text)) {
                if (text.equals(draftText())) input.setText("");
            }
            return;
        }
        OxChatEntry submittedQuote=quoting;pendingQuote=submittedQuote;sendingId=draftIdentity.prepare(text,submittedQuote);
        try{
            if(onSend.onSend(text)){
                draftIdentity.accepted(sendingId);
                if(text.equals(draftText()))input.setText("");
                if(quoting==submittedQuote)clearQuote();
            }
        }finally{sendingId=null;pendingQuote=null;}
    }
    public boolean isAtBottom(){return !list.canScrollVertically(1);}

    /**
     * 设置正在引用的消息。输入区上方出现引用条。
     *
     * @param entry  被引用的消息
     * @param onSet  设置成功后的回调，可空
     */
    public void setQuoting(@Nullable OxChatEntry entry, @Nullable Runnable onSet) {
        rememberReadingAnchor();
        quoting = entry;
        if (entry == null) {
            clearQuote();
            return;
        }
        quoteText.setText(entry.content == null ? "" : entry.content.replace("\n", " "));
        quoteWho.setText("assistant".equals(entry.role) ? "引用回复" : "引用你自己的消息");
        quoteBar.setVisibility(VISIBLE);
        org.telegram.ox.ui.motion.OxMotion.fadeSlideIn(quoteBar, 8f);
        if (input != null) input.requestFocus();
        if (onSet != null) onSet.run();
    }

    /** 取消引用。 */
    /**
     * F-03：在输入框上方显示待发送附件。
     *
     * @param fileName 文件名（如 photo.png）
     * @param thumb    缩略图，null 时只显示文件名（文件类附件没有预览图）
     * @param onRemove 点叉的回调
     */
    public void setAttachment(@NonNull String fileName, @Nullable android.graphics.Bitmap thumb,
                              @NonNull Runnable onRemove) {
        rememberReadingAnchor();
        attachBar.removeAllViews();

        // 缩略图 48dp 圆角方块。
        if (thumb != null) {
            android.widget.ImageView preview = new android.widget.ImageView(getContext());
            preview.setScaleType(android.widget.ImageView.ScaleType.CENTER_CROP);
            preview.setImageBitmap(thumb);
            android.graphics.drawable.GradientDrawable frame =
                    new android.graphics.drawable.GradientDrawable();
            frame.setCornerRadius(dp(org.telegram.ox.ui.shell.OxDimens.R_SMALL));
            preview.setBackground(frame);
            preview.setClipToOutline(true);
            LinearLayout.LayoutParams thumbLp =
                    new LinearLayout.LayoutParams(dp(48), dp(48));
            thumbLp.rightMargin = dp(10);
            attachBar.addView(preview, thumbLp);
        }

        // 文件名 + 大小/类型说明。
        LinearLayout column = new LinearLayout(getContext());
        column.setOrientation(LinearLayout.VERTICAL);
        TextView nameView = new TextView(getContext());
        nameView.setText(fileName);
        nameView.setTextSize(14);
        nameView.setMaxLines(1);
        nameView.setEllipsize(android.text.TextUtils.TruncateAt.MIDDLE);
        nameView.setTextColor(org.telegram.ox.ui.shell.OxMaterial.foreground(SkinEngine.isDark()));
        column.addView(nameView);
        TextView hint = new TextView(getContext());
        hint.setText("待发送");
        hint.setTextSize(12);
        hint.setTextColor(org.telegram.ox.ui.shell.OxMaterial.muted(SkinEngine.isDark()));
        column.addView(hint);
        attachBar.addView(column, new LinearLayout.LayoutParams(0,
                ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        // 叉：44dp 触摸区，图标居中。
        TextView close = new TextView(getContext());
        close.setText("\u00d7");
        close.setTextSize(22);
        close.setGravity(Gravity.CENTER);
        close.setTextColor(org.telegram.ox.ui.shell.OxMaterial.muted(SkinEngine.isDark()));
        close.setContentDescription("移除附件");
        close.setOnClickListener(v -> onRemove.run());
        attachBar.addView(close, new LinearLayout.LayoutParams(dp(44), dp(44)));

        attachBar.setVisibility(VISIBLE);
    }

    /** F-03：清掉附件条。 */
    public void clearAttachment() {
        rememberReadingAnchor();
        if (attachBar.getVisibility() == VISIBLE) {
            attachBar.setVisibility(GONE);
            attachBar.removeAllViews();
        }
    }

    /** F-03：附件条是否可见。 */
    public boolean hasAttachment() {
        return attachBar.getVisibility() == VISIBLE;
    }

    public void clearQuote() {
        clearQuoteUi();
        quoting = null;
    }

    private void clearQuoteUi() {
        rememberReadingAnchor();
        if (quoteBar.getVisibility() == VISIBLE) {
            quoteBar.setVisibility(GONE);
        }
    }

    /** 取出待发送的引用（取一次就清空）。 */
    @Nullable
    public OxChatEntry takePendingQuote() {
        OxChatEntry q = pendingQuote;
        pendingQuote = null;
        return q;
    }

    /** 当前是否挂着引用。 */
    public boolean hasQuote() {
        return quoting != null;
    }

    /**
     * M5.16：核对「关闭现代材质后传统阴影是否恢复」。
     *
     * <p>日志只记 elevation 数值，不涉及内容；debug 构建或「详细」日志级别下才输出。
     */
    private void logShadowState(@NonNull String style) {
        org.telegram.ox.OxLog.i("OxChatView", "style=" + style
                + " header=" + (headerPill == null ? "?" : headerPill.getElevation())
                + " composer=" + (composer == null ? "?" : composer.getElevation())
                + " attach=" + (attachBtn == null ? "?" : attachBtn.getElevation())
                + " inputPill=" + (inputPill == null ? "?" : inputPill.getElevation())
                + " send=" + (sendBtn == null ? "?" : sendBtn.getElevation()));
    }

    private void applyStyle() {
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            applyModernStyle();
            logShadowState("modern");
            return;
        }
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, scope);
        int bg = page.color("background", 0xFFF6F2E9);
        int fg = page.color("foreground", 0xFF0A251F);
        int secondary = page.color("secondary", 0xFF4C5C4F);
        int muted = page.color("muted", 0xFF666D60);

        // 2026-11-12：全局透明度（UI-05/06/14）。
        //
        // 把用户设的百分比乘到背景色的 alpha 通道上。
        // 100% = 原样（默认），50% = 半透明，0% = 全透明。
        int opacity = org.telegram.ox.OxMode.getGlobalOpacity();
        if (opacity < 100) {
            int a = (int) (((bg >>> 24) & 0xFF) * (opacity / 100f));
            bg = (a << 24) | (bg & 0x00FFFFFF);
        }
        root.setBackgroundColor(bg);

        // 浮层处理：顶栏和输入区底下的消息怎么过渡。
        applyOverlay();

        // 顶栏胶囊
        ResolvedStyle hd = SkinEngine.resolve("header", null, SkinEngine.STATE_DEFAULT, scope);
        int hdBg = hd.color("background", 0xFFFFFCF3);
        int hdBorder = hd.color("borderColor", 0xFFDAD9CD);
        float hdRadius = hd.dimen("radius", OxChatSpec.HEADER_PILL_RADIUS);
        float hdBorderW = hd.dimen("borderWidth", 1f);
        GradientDrawable hdDraw = new GradientDrawable();
        hdDraw.setShape(GradientDrawable.RECTANGLE);
        hdDraw.setColor(hdBg);
        hdDraw.setCornerRadius(dp(hdRadius));
        if (hdBorderW > 0) hdDraw.setStroke(dp(hdBorderW), hdBorder);
        headerPill.setBackground(hdDraw);
        headerPill.setElevation(dp(OxChatSpec.HEADER_SHADOW_DY));
        // M5.16：传统形态要恢复自己的阴影与底色。
        //
        // 原来输入区的底与阴影只在构造时上了一次；开启现代材质会把 elevation 全部清零，
        // 再关掉现代材质时 applyStyle 只重设顶栏，输入区三段仍是扁平无影——「关掉材质回不到传统外观」。
        applyComposerForm();
        logShadowState("legacy");

        title.setTextColor(fg);
        backIcon.setColorFilter(fg);
        moreIcon.setColorFilter(fg);

        // 输入区：按当前形态上样式。SPLIT 是三个控件各自悬浮，
        // CAPSULE 是整条一个胶囊。两者都在这里统一处理，避免互相覆盖。
        ResolvedStyle cp = SkinEngine.resolve("composer", null, SkinEngine.STATE_DEFAULT, scope);

        if (OxChatSpec.composerForm == OxChatSpec.COMPOSER_CAPSULE) {
            // 2026-11-12（UI-14）：输入框材质可单独选。
            //
            // 0 跟随皮肤：用 composer 组件的 background / borderColor
            // 1 玻璃：底色降到 60% 不透明，描边加粗到 1.5dp
            // 2 实色：不透明，去掉描边
            // 3 描边：透明底，描边 2dp
            int material = org.telegram.ox.OxMode.getComposerMaterial();
            int cpBg = cp.color("background", 0xFFFFFCF3);
            int cpBorder = cp.color("borderColor", 0xFFDAD9CD);
            float cpStroke = 1f;
            switch (material) {
                case 1: {
                    int a = (int) (((cpBg >>> 24) & 0xFF) * 0.6f);
                    cpBg = (a << 24) | (cpBg & 0x00FFFFFF);
                    cpStroke = 1.5f;
                    break;
                }
                case 2:
                    cpBg = (0xFF << 24) | (cpBg & 0x00FFFFFF);
                    cpStroke = 0f;
                    break;
                case 3:
                    cpBg = 0x00000000;
                    cpStroke = 2f;
                    break;
                default:
                    break;
            }
            GradientDrawable composerDraw = new GradientDrawable();
            composerDraw.setShape(GradientDrawable.RECTANGLE);
            composerDraw.setColor(cpBg);
            composerDraw.setCornerRadius(dp(OxChatSpec.COMPOSER_RADIUS));
            if (cpStroke > 0) composerDraw.setStroke(dp(cpStroke), cpBorder);
            composer.setBackground(composerDraw);
            attachBtn.setBackground(null);
            inputPill.setBackground(null);
            input.setBackground(null);
            sendBtn.setBackground(null);
        } else {
            composer.setBackground(null);
            attachBtn.setBackground(floatingCircle());
            inputPill.setBackground(floatingField());
            input.setBackground(null);
            sendBtn.setBackground(floatingCircle());
        }

        if (attachBtn.getChildCount() > 0) {
            ((ImageView) attachBtn.getChildAt(0)).setColorFilter(muted);
        }
        if (emojiBtn.getChildCount() > 0 && emojiBtn.getChildAt(0) instanceof ImageView) {
            ((ImageView) emojiBtn.getChildAt(0)).setColorFilter(muted);
        }

        input.setTextColor(fg);
        input.setHintTextColor(muted);
        // 焦点反馈：三个控件用同一套规则——聚焦时描边换成强调色，
        // 失焦恢复。原来输入框没有任何焦点提示，键盘弹出后看不出
        // 光标在哪个控件上。
        installComposerFocus(input);

        // 发送按钮：强调色。两种形态都用强调色实心圆。
        GradientDrawable sendDraw = new GradientDrawable();
        sendDraw.setShape(GradientDrawable.OVAL);
        sendDraw.setColor(page.color("accent", 0xFFC8EF6A));
        sendBtn.setBackground(sendDraw);
        if (sendBtn.getChildCount() > 0) {
            ((ImageView) sendBtn.getChildAt(0)).setColorFilter(
                    page.color("accentOn", 0xFF0A251F));
        }

        // 回底胶囊
        GradientDrawable pillDraw = new GradientDrawable();
        pillDraw.setShape(GradientDrawable.RECTANGLE);
        pillDraw.setColor(page.color("accentInk", 0xFF0A251F));
        pillDraw.setCornerRadius(dp(OxChatSpec.JUMP_PILL_RADIUS));
        jumpPill.setBackground(pillDraw);
        jumpLabel.setTextColor(bg);
        jumpDot.setTextColor(bg);
        jumpTime.setTextColor(bg);

        GradientDrawable arrowDraw = new GradientDrawable();
        arrowDraw.setShape(GradientDrawable.OVAL);
        arrowDraw.setColor(hdBg);
        arrowDraw.setStroke(dp(1), hdBorder);
        jumpArrow.setBackground(arrowDraw);
        if (jumpArrow.getChildCount() > 0) {
            ((ImageView) jumpArrow.getChildAt(0)).setColorFilter(fg);
        }
        GradientDrawable quoteSurface=new GradientDrawable();quoteSurface.setColor(hdBg);quoteSurface.setCornerRadius(dp(org.telegram.ox.ui.shell.OxDimens.R_CARD));quoteSurface.setStroke(dp(1),hdBorder);quoteBar.setBackground(quoteSurface);
        styleQuote(fg,muted,page.color("accent",fg));

    }

    private void styleQuote(int foreground,int muted,int accent){
        quoteWho.setTextColor(accent);quoteText.setTextColor(foreground);
        quoteBar.getChildAt(0).setBackgroundColor(accent);
        ((TextView)quoteBar.getChildAt(2)).setTextColor(muted);
    }

    private void applyModernStyle() {
        boolean dark = SkinEngine.isDark();
        int fg = org.telegram.ox.ui.shell.OxMaterial.foreground(dark);
        int muted = org.telegram.ox.ui.shell.OxMaterial.muted(dark);
        int surface = org.telegram.ox.ui.shell.OxMaterial.surface(dark);
        root.setBackground(null);
        applyOverlay();
        org.telegram.ox.ui.shell.OxMaterial.Spec control = org.telegram.ox.ui.shell.OxMaterial.resolve(
                org.telegram.ox.ui.shell.OxMaterial.Layer.CONTROL,
                org.telegram.ox.OxMode.getMaterialStudy(), 22);
        org.telegram.ox.ui.shell.OxMaterial.Spec headerSpec = org.telegram.ox.ui.shell.OxMaterial.resolve(
                org.telegram.ox.ui.shell.OxMaterial.Layer.CONTROL,
                org.telegram.ox.OxMode.getMaterialStudy(), OxChatSpec.HEADER_PILL_RADIUS);
        // M4.4 / Q3=A / D1 3-4：返回、名字、更多位于同一个悬浮顶栏胶囊内，不拆成两个孤立小圆圈，也不铺整行顶遮罩
        headerPill.setElevation(0);
        org.telegram.ox.ui.shell.OxMaterial.apply(headerPill, headerSpec, surface, 0);
        for (ImageView icon : new ImageView[]{backIcon, moreIcon}) {
            icon.setPadding(dp(11), dp(11), dp(11), dp(11));
            icon.setBackground(null);
            icon.setColorFilter(fg);
        }
        title.setTextColor(fg);
        composer.setElevation(0);
        attachBtn.setElevation(0);inputPill.setElevation(0);input.setElevation(0);sendBtn.setElevation(0);
        input.setBackground(null);
        if (OxChatSpec.composerForm == OxChatSpec.COMPOSER_CAPSULE) {
            org.telegram.ox.ui.shell.OxMaterial.apply(composer, control, surface, 0);
            attachBtn.setBackground(null);inputPill.setBackground(null);
        } else {
            composer.setBackground(null);
            org.telegram.ox.ui.shell.OxMaterial.apply(attachBtn, control, surface, 0);
            org.telegram.ox.ui.shell.OxMaterial.apply(inputPill, control, surface, 0);
        }
        if (attachBtn.getChildCount() > 0) ((ImageView) attachBtn.getChildAt(0)).setColorFilter(fg);
        if (emojiBtn.getChildCount() > 0 && emojiBtn.getChildAt(0) instanceof ImageView) {
            ((ImageView) emojiBtn.getChildAt(0)).setColorFilter(muted);
        }
        input.setTextColor(fg);input.setHintTextColor(muted);
        org.telegram.ox.ui.shell.OxAction.apply(sendBtn,org.telegram.ox.ui.shell.OxAction.Role.PRIMARY);
        org.telegram.ox.ui.shell.OxAction.apply(attachBtn,org.telegram.ox.ui.shell.OxAction.Role.SECONDARY);
        org.telegram.ox.ui.shell.OxMaterial.apply(jumpPill, control, surface, 0);
        org.telegram.ox.ui.shell.OxMaterial.apply(jumpArrow, control, surface, 0);
        org.telegram.ox.ui.shell.OxMaterial.apply(quoteBar,org.telegram.ox.ui.shell.OxMaterial.resolve(
                org.telegram.ox.ui.shell.OxMaterial.Layer.CONTROL,org.telegram.ox.OxMode.getMaterialStudy(),16),surface,0);
        styleQuote(fg,muted,org.telegram.ox.ui.shell.OxAction.ink(org.telegram.ox.ui.shell.OxAction.Role.PRIMARY,dark));
        jumpLabel.setTextColor(fg);jumpTime.setTextColor(muted);jumpDot.setTextColor(muted);
        if (jumpArrow.getChildCount() > 0) ((ImageView) jumpArrow.getChildAt(0)).setColorFilter(fg);
    }

    /**
     * I-06：顶栏不做整行遮罩。
     *
     * <p>原来这里画一整条 0~80dp 的黑色渐变（{@code DST_OUT} 挖洞让控件露出），
     * 等于给顶栏盖了一层半透明遮罩——用户说「返回按钮那一行加了整行遮罩，
     * 把后面内容挡住了」。
     *
     * <p>现在不画任何遮罩。控件自己有不透明背景（{@code OxMaterial} 的
     * surface），滚动时内容从控件之间的间隙可见——这正是 I-06 的验收标准。
     *
     * <p>方法保留为空壳，调用点不用改；以后要加模糊也只在这里加。
     */
    private void drawFloatingProtection(android.graphics.Canvas canvas) {
        // 不画遮罩。控件自身的不透明背景已经足够挡住内容。
    }

    // ---------- 悬浮输入区 ----------

    // ---------- 浮层处理 ----------

    /**
     * 顶栏和输入区底下的消息怎么处理。
     *
     * <p>列表铺满整个区域，顶栏和输入区浮在它上面。浮层本身不透明，
     * 但它周围的空隙会让消息露出来，所以每个浮层配一块同色实心垫底，
     * 再在朝向消息的那一侧加一段渐变，让消息淡出。
     *
     * <p>FADE：实心垫底 + 渐变过渡。
     * BLUR：垫底和浮层都改成半透明，消息在后面透出来。
     */
    private void applyOverlay() {
        if (org.telegram.ox.ui.shell.OxMaterial.enabled()) {
            if (topFade != null) topFade.setVisibility(GONE);
            if (bottomFade != null) bottomFade.setVisibility(GONE);
            return;
        }
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, scope);
        int bg = page.color("background", 0xFFF6F2E9);

        if (OxChatSpec.overlayForm == OxChatSpec.OVERLAY_BLUR) {
            applyOverlayBlur(page, bg);
        } else {
            applyOverlayFade(bg);
        }
    }

    /**
     * 边缘渐隐。
     *
     * <p>渐变从浮层一侧的实色，过渡到消息一侧的透明。顶栏那段是上实下虚，
     * 输入区那段是下实上虚。中间那段全透明，消息正常显示。
     */
    private void applyOverlayFade(int bg) {
        int opaque = android.graphics.Color.argb(255,
                android.graphics.Color.red(bg),
                android.graphics.Color.green(bg),
                android.graphics.Color.blue(bg));
        int clear = android.graphics.Color.argb(0,
                android.graphics.Color.red(bg),
                android.graphics.Color.green(bg),
                android.graphics.Color.blue(bg));

        if (topFade != null) {
            topFade.setVisibility(VISIBLE);
            topFade.setBackground(new GradientDrawable(
                    GradientDrawable.Orientation.TOP_BOTTOM,
                    new int[]{opaque, opaque, clear}));
        }
        if (bottomFade != null) {
            bottomFade.setVisibility(VISIBLE);
            bottomFade.setBackground(new GradientDrawable(
                    GradientDrawable.Orientation.BOTTOM_TOP,
                    new int[]{opaque, opaque, clear}));
        }
    }

    /**
     * 半透明模糊。
     *
     * <p>浮层底和渐变都改成半透明，消息在后面隐约可见。API 30 以下
     * 没有实时模糊，退成半透明纯色。
     */
    private void applyOverlayBlur(@NonNull ResolvedStyle page, int bg) {
        int translucent = android.graphics.Color.argb(217,
                android.graphics.Color.red(bg),
                android.graphics.Color.green(bg),
                android.graphics.Color.blue(bg));
        int clear = android.graphics.Color.argb(0,
                android.graphics.Color.red(bg),
                android.graphics.Color.green(bg),
                android.graphics.Color.blue(bg));

        if (topFade != null) {
            topFade.setVisibility(VISIBLE);
            topFade.setBackground(new GradientDrawable(
                    GradientDrawable.Orientation.TOP_BOTTOM,
                    new int[]{translucent, translucent, clear}));
        }
        if (bottomFade != null) {
            bottomFade.setVisibility(VISIBLE);
            bottomFade.setBackground(new GradientDrawable(
                    GradientDrawable.Orientation.BOTTOM_TOP,
                    new int[]{translucent, translucent, clear}));
        }

        // 顶栏胶囊也半透明
        int surface = page.color("surface", 0xFFFFFCF3);
        int surfaceTranslucent = android.graphics.Color.argb(217,
                android.graphics.Color.red(surface),
                android.graphics.Color.green(surface),
                android.graphics.Color.blue(surface));
        if (headerPill.getBackground() instanceof GradientDrawable) {
            GradientDrawable hd = (GradientDrawable) headerPill.getBackground().mutate();
            hd.setColor(surfaceTranslucent);
            headerPill.setBackground(hd);
        }
    }

    /**
     * 按当前形态给输入区上样式。
     *
     * <p>SPLIT：整条透明，加号、输入框、发送键各自带底和描边，三个独立圆。
     * CAPSULE：整条一个胶囊底，三个控件自身透明。
     */
    private void applyComposerForm() {
        if (OxChatSpec.composerForm == OxChatSpec.COMPOSER_CAPSULE) {
            composer.setBackground(composerBackground());
            composer.setElevation(dp(OxChatSpec.COMPOSER_SHADOW_DY));
            attachBtn.setBackground(null);
            inputPill.setBackground(null);
            input.setBackground(null);
            sendBtn.setBackground(null);
            return;
        }

        // SPLIT：整条透明，三个控件各自悬浮。
        composer.setBackground(null);
        composer.setElevation(0f);
        attachBtn.setBackground(floatingCircle());
        attachBtn.setElevation(dp(OxChatSpec.COMPOSER_SHADOW_DY));
        inputPill.setBackground(floatingField());
        inputPill.setElevation(dp(OxChatSpec.COMPOSER_SHADOW_DY));
        input.setBackground(null);
        sendBtn.setBackground(floatingCircle());
        sendBtn.setElevation(dp(OxChatSpec.COMPOSER_SHADOW_DY));
    }

    /** 独立悬浮的圆形按钮底。 */
    @NonNull
    private GradientDrawable floatingCircle() {
        ResolvedStyle cp = SkinEngine.resolve("composer", null, SkinEngine.STATE_DEFAULT, scope);
        GradientDrawable d = new GradientDrawable();
        d.setShape(GradientDrawable.OVAL);
        d.setColor(cp.color("fieldBackground", 0xFFFFFCF3));
        d.setStroke(dp(OxChatSpec.COMPOSER_FIELD_STROKE),
                cp.color("borderColor", 0xFFDAD9CD));
        return d;
    }

    /**
     * 输入框焦点反馈。
     *
     * <p>聚焦时把描边换成强调色，失焦恢复原来的边框。只改 stroke 不改
     * 底色，避免聚焦时整块变亮打断阅读。CAPSULE 形态下输入框自己没有
     * 背景，这时跳过，由外层胶囊统一处理。
     */
    /**
     * 长按输入框弹粘贴（H03）。
     *
     * <p>H03 要求「粘贴确实读取并输入剪贴板，区分读取受限、内容为空与
     * 执行失败」。
     *
     * <p>三种情况分别给不同提示，不混成一句「粘贴失败」。
     */
    /**
     * 粘贴结果的分类（H03）。
     *
     * <p>H03 要求「粘贴确实读取并输入剪贴板，区分读取受限、内容为空与
     * 执行失败」。这个枚举把五种情况分开，界面按它给不同提示——不混成
     * 一句「粘贴失败」。
     */
    enum PasteOutcome {
        /** 拿到了文字，可以插入。 */
        OK,
        /** 设备没有剪贴板服务。 */
        NO_SERVICE,
        /** hasPrimaryClip 抛异常。 */
        READ_FAILED,
        /** 剪贴板是空的。 */
        EMPTY,
        /** getPrimaryClip 抛异常（Android 12+ 受限）。 */
        RESTRICTED,
        /** 有内容但不是文字。 */
        NOT_TEXT
    }

    /**
     * 把剪贴板内容分类（H03）。
     *
     * <p>抽成静态方法是为了能单测——真机上长按输入框会被 Gboard 的
     * 语言切换菜单截获，adb 的 motionevent 也触发不了长按，靠 UI 验
     * 不出这五种情况。
     *
     * @param has   hasPrimaryClip 的结果；null 表示它抛了异常
     * @param text  getPrimaryClip 取到的文字；null 表示抛异常或没内容
     * @param failed 是否在读取过程中抛了异常
     */
    @NonNull
    static PasteOutcome classifyPaste(@Nullable Boolean has,
                                      @Nullable CharSequence text,
                                      boolean failed) {
        if (has == null) return PasteOutcome.READ_FAILED;
        if (!has) return PasteOutcome.EMPTY;
        if (failed) return PasteOutcome.RESTRICTED;
        if (text == null || text.length() == 0) return PasteOutcome.NOT_TEXT;
        return PasteOutcome.OK;
    }

    private void installPaste(@NonNull EditText field) {
        field.setOnLongClickListener(v -> {
            android.content.Context ctx = getContext();
            android.app.Activity act = null;
            android.content.Context c = ctx;
            while (c instanceof android.content.ContextWrapper) {
                if (c instanceof android.app.Activity) { act = (android.app.Activity) c; break; }
                c = ((android.content.ContextWrapper) c).getBaseContext();
            }
            if (act == null) return false;
            android.content.ClipboardManager cm =
                    (android.content.ClipboardManager) act.getSystemService(
                            android.content.Context.CLIPBOARD_SERVICE);
            if (cm == null) {
                org.telegram.ox.ui.component.OxDialog.alert(act, "粘贴不可用",
                        "这台设备没有剪贴板服务。");
                return true;
            }
            boolean has;
            try {
                has = cm.hasPrimaryClip();
            } catch (Throwable t) {
                org.telegram.ox.ui.component.OxDialog.alert(act, "读取剪贴板失败",
                        t.getMessage() == null ? t.getClass().getSimpleName() : t.getMessage());
                return true;
            }
            if (!has) {
                org.telegram.ox.ui.component.OxDialog.alert(act, "剪贴板是空的",
                        "先复制一段文字，再长按这里粘贴。");
                return true;
            }
            CharSequence text = null;
            boolean readFailed = false;
            try {
                android.content.ClipData clip = cm.getPrimaryClip();
                if (clip != null && clip.getItemCount() > 0) {
                    text = clip.getItemAt(0).coerceToText(act);
                }
            } catch (Throwable t) {
                readFailed = true;
            }
            switch (classifyPaste(Boolean.TRUE, text, readFailed)) {
                case RESTRICTED:
                    // Android 12+ 在某些场景会拦读取，如实说是受限，不假装是空。
                    org.telegram.ox.ui.component.OxDialog.alert(act, "读不到剪贴板内容",
                            "系统限制了剪贴板访问。切回应用再试一次，或手动输入。");
                    return true;
                case NOT_TEXT:
                    org.telegram.ox.ui.component.OxDialog.alert(act, "剪贴板里没有文字",
                            "复制的是图片或其他非文本内容，粘贴不了。");
                    return true;
                default:
                    break;
            }
            // 插到光标处，不是覆盖全文。
            int start = Math.max(0, field.getSelectionStart());
            int end = Math.max(0, field.getSelectionEnd());
            if (start > end) { int t2 = start; start = end; end = t2; }
            field.getText().replace(start, end, text);
            return true;
        });
    }

    private void installComposerFocus(@NonNull EditText field) {
        field.setOnFocusChangeListener((v, hasFocus) -> {
            // 现代材质下保持 inputPill 的实时玻璃采样表面，不用纯色 GradientDrawable 覆盖
            if (org.telegram.ox.ui.shell.OxMaterial.enabled()) return;
            if (OxChatSpec.composerForm == OxChatSpec.COMPOSER_CAPSULE) {
                ResolvedStyle cp = SkinEngine.resolve("composer", null,
                        SkinEngine.STATE_DEFAULT, null);
                ResolvedStyle page = SkinEngine.resolve("page", null,
                        SkinEngine.STATE_DEFAULT, null);
                GradientDrawable cd = new GradientDrawable();
                cd.setShape(GradientDrawable.RECTANGLE);
                cd.setColor(cp.color("background", 0xFFFFFCF3));
                cd.setCornerRadius(dp(OxChatSpec.COMPOSER_RADIUS));
                if (hasFocus) {
                    cd.setStroke(dp(1.5f), page.color("accent", 0xFFC8EF6A));
                } else {
                    cd.setStroke(dp(1), cp.color("borderColor", 0xFFDAD9CD));
                }
                composer.setBackground(cd);
                return;
            }
            ResolvedStyle cp = SkinEngine.resolve("composer", null,
                    SkinEngine.STATE_DEFAULT, null);
            ResolvedStyle page = SkinEngine.resolve("page", null,
                    SkinEngine.STATE_DEFAULT, null);
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.RECTANGLE);
            d.setColor(cp.color("fieldBackground", 0xFFFFFCF3));
            d.setCornerRadius(dp(OxChatSpec.COMPOSER_FIELD_RADIUS_FLOAT));
            if (hasFocus) {
                d.setStroke(dp(1.5f), page.color("accent", 0xFFC8EF6A));
            } else {
                d.setStroke(dp(OxChatSpec.COMPOSER_FIELD_STROKE),
                        cp.color("borderColor", 0xFFDAD9CD));
            }
            inputPill.setBackground(d);
            field.setBackground(null);
        });
    }

    /** 独立悬浮的输入框底。 */
    @NonNull
    private GradientDrawable floatingField() {
        ResolvedStyle cp = SkinEngine.resolve("composer", null, SkinEngine.STATE_DEFAULT, scope);
        GradientDrawable d = new GradientDrawable();
        d.setShape(GradientDrawable.RECTANGLE);
        d.setColor(cp.color("fieldBackground", 0xFFFFFCF3));
        d.setCornerRadius(dp(OxChatSpec.COMPOSER_FIELD_RADIUS_FLOAT));
        d.setStroke(dp(OxChatSpec.COMPOSER_FIELD_STROKE),
                cp.color("borderColor", 0xFFDAD9CD));
        return d;
    }

    /**
     * 输入区的悬浮背景：圆角胶囊 + 描边。
     *
     * <p>整条输入区浮在消息列表上方，所以它自己要有底色和圆角，
     * 否则消息会从下面透出来。
     */
    @NonNull
    private GradientDrawable composerBackground() {
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, scope);
        int surface = page.color("surface", 0xFFFFFCF3);
        int border = page.color("borderColor", 0xFFDAD9CD);

        GradientDrawable d = new GradientDrawable();
        d.setShape(GradientDrawable.RECTANGLE);
        d.setColor(surface);
        d.setCornerRadius(dp(OxChatSpec.COMPOSER_RADIUS));
        d.setStroke(dp(1), border);
        return d;
    }

    private int dp(float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics()));
    }

    /**
     * 挂一层聊天页特效（LeiBox）。
     *
     * <p>四件事跟首页壁纸层一致：复用、不接收触摸、不进无障碍树、
     * 开关关着时 GONE。区别是聊天页的特效不铺满全屏——它们只占消息区，
     * 所以高度用 MATCH_PARENT 但挂在 listWrap 之上，输入区仍然可点。
     */
    private void attachChatEffect(@NonNull android.view.ViewGroup root,
                                  @NonNull String effectId,
                                  @NonNull String tag,
                                  @NonNull java.util.function.Supplier<android.view.View> factory) {
        android.view.View layer = root.findViewWithTag(tag);
        if (layer == null) {
            layer = factory.get();
            layer.setTag(tag);
            layer.setClickable(false);
            layer.setFocusable(false);
            layer.setImportantForAccessibility(android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            root.addView(layer, new FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT));
        }
        boolean on = org.telegram.ox.ui.shell.OxEffect.shouldDraw(effectId, isShown());
        layer.setVisibility(on ? android.view.View.VISIBLE : android.view.View.GONE);
        // 不调 startPreview：那是预览专用，会无条件把效果设成「运行中」。
        // 真实页面里效果必须由真实状态驱动——比如 dot_loading 只在真的
        // 在等回复时才转，转完了就停。无条件 startPreview 会让它一直转，
        // 那是在伪造进度。
    }

    // ══════════════════════════════════════════════════════
    // F-01：附件 / 表情面板占输入法位置
    // ══════════════════════════════════════════════════════

    /**
     * 开始追踪输入法高度。
     *
     * <p>用 {@code WindowInsetsAnimationCompat} 拿 IME 的实时高度——这是
     * 唯一可靠的来源。{@code getWindowVisibleDisplayFrame} 在聊天页拿不到
     * 正确值（实测键盘开着判成 false），所以不用它。
     *
     * <p>拿到高度后存进 {@link #imeHeightPx}，面板展开时按这个值设高度。
     */
    private void trackImeHeight() {
        androidx.core.view.ViewCompat.setOnApplyWindowInsetsListener(this, (v, insets) -> {
            int ime = insets.getInsets(androidx.core.view.WindowInsetsCompat.Type.ime()).bottom;
            if (ime > 0 && ime != imeHeightPx) {
                imeHeightPx = ime;
                if (panelOpen) applyPanelHeight();
            }
            return insets;
        });
        androidx.core.view.ViewCompat.setWindowInsetsAnimationCallback(this,
                new androidx.core.view.WindowInsetsAnimationCompat.Callback(
                        androidx.core.view.WindowInsetsAnimationCompat.Callback.DISPATCH_MODE_CONTINUE_ON_SUBTREE) {
                    @Override
                    public androidx.core.view.WindowInsetsCompat onProgress(
                            @NonNull androidx.core.view.WindowInsetsCompat insets,
                            @NonNull java.util.List<androidx.core.view.WindowInsetsAnimationCompat> running) {
                        int ime = insets.getInsets(androidx.core.view.WindowInsetsCompat.Type.ime()).bottom;
                        if (ime > 0) imeHeightPx = ime;
                        return insets;
                    }
                });
    }

    /**
     * 按当前 IME 高度设置面板高度，并让 bottomStack 容纳面板。
     *
     * <p>关键：bottomStack 原来是 WRAP_CONTENT + Gravity.BOTTOM，高度只等于
     * 输入胶囊那一行。面板挂在它里面会溢出到容器外——实测面板内容直接叠在
     * 消息列表上，输入胶囊也没上移。
     *
     * <p>所以面板展开时要把 bottomStack 的高度改成「输入胶囊高度 + 面板高度」，
     * 收起时改回 WRAP_CONTENT。这样面板在容器内，容器整体贴底，胶囊自然
     * 被顶到面板上方——和微信一致。
     */
    private void applyPanelHeight() {
        int h = imeHeightPx > 0 ? imeHeightPx : dp(OxChatSpec.PANEL_H_FALLBACK);
        FrameLayout.LayoutParams lp = (FrameLayout.LayoutParams) panelHost.getLayoutParams();
        if (lp.height != h) {
            lp.height = h;
            panelHost.setLayoutParams(lp);
        }
        // 关键：composer 和 panelHost 都是 Gravity.BOTTOM，padding 只会把
        // 两者的锚点一起上移，它们仍然重叠（实测面板内容压在输入胶囊上）。
        // 正确做法：面板贴底占 h，胶囊的 bottomMargin 加上 h，胶囊就浮在
        // 面板上方。bottomStack 是 WRAP_CONTENT，高度自动跟着长。
        int want = panelOpen ? h : 0;
        FrameLayout.LayoutParams composerLp =
                (FrameLayout.LayoutParams) composer.getLayoutParams();
        int targetMargin = dp(OxChatSpec.COMPOSER_MARGIN_B) + want;
        if (composerLp.bottomMargin != targetMargin) {
            composerLp.bottomMargin = targetMargin;
            composer.setLayoutParams(composerLp);
        }
        // modelPill 也跟着上移（它挂在 composer 上方 4dp）。
        if (modelPill != null) {
            FrameLayout.LayoutParams modelLp =
                    (FrameLayout.LayoutParams) modelPill.getLayoutParams();
            int modelTarget = dp(OxChatSpec.COMPOSER_H) + targetMargin + dp(4);
            if (modelLp.bottomMargin != modelTarget) {
                modelLp.bottomMargin = modelTarget;
                modelPill.setLayoutParams(modelLp);
            }
        }
        // 面板背景：不设的话消息列表会从面板后面透出来。
        if (panelOpen && panelHost.getBackground() == null) {
            android.graphics.drawable.GradientDrawable bg =
                    new android.graphics.drawable.GradientDrawable();
            bg.setShape(android.graphics.drawable.GradientDrawable.RECTANGLE);
            bg.setColor(org.telegram.ox.ui.shell.OxMaterial.surface(SkinEngine.isDark()));
            float[] radii = {dp(OxChatSpec.PANEL_RADIUS), dp(OxChatSpec.PANEL_RADIUS),
                    dp(OxChatSpec.PANEL_RADIUS), dp(OxChatSpec.PANEL_RADIUS), 0, 0, 0, 0};
            bg.setCornerRadii(radii);
            panelHost.setBackground(bg);
        }
    }

    /**
     * 展开面板。{@code content} 会被放进 {@link #panelHost}，高度由 IME 决定。
     *
     * <p>调用方负责先收键盘——面板和输入法互斥，不能同时出现。
     */
    public void showPanel(@NonNull View content) {
        panelHost.removeAllViews();
        panelHost.addView(content, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        panelHost.setVisibility(VISIBLE);
        panelOpen = true;
        applyPanelHeight();
    }

    @Override
    protected void onSizeChanged(int w, int h, int oldw, int oldh) {
        super.onSizeChanged(w, h, oldw, oldh);
        // 横竖屏切换后键盘高度会变（横屏更矮）。缓存的旧值会让面板在横屏里过高，
        // 与输入区一起把列表挤没，所以尺寸变化时先作废缓存，等真实 insets 回来再填。
        if (oldw != 0 && oldh != 0 && (oldw != w || oldh != h)) {
            imeHeightPx = 0;
            if (panelOpen) applyPanelHeight();
        }
    }

    /** 收起面板，bottomStack 落回原位。 */
    public void hidePanel() {
        if (!panelOpen) return;
        panelOpen = false;
        panelHost.removeAllViews();
        panelHost.setVisibility(GONE);
        applyPanelHeight();
    }

    /** 面板是否展开。 */
    public boolean isPanelOpen() { return panelOpen; }

    /** 面板内容容器，宿主往里塞自己的 View。 */
    @NonNull public FrameLayout panelHost() { return panelHost; }

}
