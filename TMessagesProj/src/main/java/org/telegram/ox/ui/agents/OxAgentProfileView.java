package org.telegram.ox.ui.agents;

import android.content.Context;
import android.graphics.Typeface;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

/**
 * Agent 资料页。按设计稿 D1 定稿 7-1。
 *
 * <p>顶栏 48dp（返回 + 更多），下面是大头像 88dp、衬线名字 26sp、副标题 12sp。
 * 名字用衬线字体，这是设计稿的明确选择，和界面其他地方的 DM Sans 不同。
 */
public class OxAgentProfileView extends FrameLayout {

    // ---------- 规格（dp / sp）----------

    /** 状态栏高度。系统绘制。 */
    private static final float STATUS_BAR_H = 48f;
    /** 手势条高度。 */
    private static final float GESTURE_BAR_H = 24f;

    /** 顶栏高度。 */
    /**
     * 顶栏高度。
     *
     * <p>M04 的全局规则是 52dp（首页/记忆/文件/卡片/列表五处一致）。
     * 这里原来是 48dp，比别的页矮 4dp。
     */
    private static final float HEADER_H = 52f;
    /** 顶栏图标按钮尺寸。 */
    private static final float HEADER_BTN = 40f;
    /** 顶栏左右内边距。 */
    private static final float HEADER_PAD_H = 8f;
    /** 返回图标尺寸。 */
    private static final float BACK_ICON = 20f;
    /** 更多图标尺寸。 */
    private static final float MORE_ICON = 18f;

    /** 头像区高度。 */
    private static final float PROFILE_H = 194f;
    /** 头像区顶部内边距。 */
    private static final float PROFILE_PAD_TOP = 12f;
    /** 头像尺寸。 */
    private static final float AVATAR = 88f;
    /** 头像字号。 */
    private static final float AVATAR_SP = 29f;
    /** 头像到名字的间距。 */
    private static final float AVATAR_GAP = 14f;
    /** 名字字号。 */
    private static final float NAME_SP = 26f;
    /** 名字行高。 */
    private static final float NAME_H = 37f;
    /** 名字到副标题的间距。 */
    private static final float NAME_GAP = 5f;
    /** 副标题字号。 */
    private static final float SUB_SP = 12f;
    /** 副标题行高。 */
    private static final float SUB_H = 18f;

    /** 按钮行高度。 */
    private static final float BTN_ROW_H = 64f;
    /** 按钮行左右内边距。 */
    private static final float BTN_ROW_PAD_H = 20f;
    /** 按钮行顶部间距。 */
    private static final float BTN_ROW_TOP = 4f;
    /** 危险按钮高度。 */
    private static final float DANGER_H = 48f;
    /** 危险按钮宽度。 */
    private static final float DANGER_W = 204.8f;
    /** 描边按钮高度。 */
    private static final float OUTLINE_H = 48f;
    /** 描边按钮宽度。 */
    private static final float OUTLINE_W = 156.3f;
    /** 按钮圆角。 */
    private static final float BTN_RADIUS = org.telegram.ox.ui.shell.OxDimens.R_CARD;
    /** 按钮字号。 */
    private static final float BTN_SP = 15f;
    /** 两个按钮之间的间距。 */
    private static final float BTN_GAP = 10f;

    /** 设定文件入口高度。 */
    private static final float FILES_H = 54f;
    /** 设定文件入口圆角。 */
    private static final float FILES_RADIUS = org.telegram.ox.ui.shell.OxDimens.R_CARD;
    /** 设定文件入口左右外边距。 */
    private static final float FILES_MARGIN_H = 20f;
    /** 设定文件入口顶部间距。 */
    private static final float FILES_TOP = 20f;
    /** 设定文件入口内边距。 */
    private static final float FILES_PAD_H = 17f;
    /** 设定文件入口字号。 */
    private static final float FILES_SP = 15f;
    /** 设定文件数量字号。 */
    private static final float FILES_COUNT_SP = 13f;
    /** 设定文件箭头尺寸。 */
    private static final float FILES_ARROW = 15f;

    /** 返回回调。 */
    public interface OnBack {
        void onBack();
    }

    /** 更多回调。 */
    public interface OnMore {
        void onMore();
    }

    /** 加入黑名单回调。 */
    public interface OnBlock {
        void onBlock();
    }

    /** F-10：Provider 配置回调。 */
    public interface OnProvider {
        void onProvider();
    }

    /** F-06：头像点击回调。 */
    public interface OnAvatarClick {
        void onAvatarClick();
    }

    /** 编辑回调。 */
    public interface OnEdit {
        void onEdit();
    }

    /** 设定文件回调。 */
    public interface OnFiles {
        void onFiles();
    }

    @Nullable private OnBack onBack;
    @Nullable private OnMore onMore;
    @Nullable private OnBlock onBlock;
    @Nullable private OnEdit onEdit;
    /** F-06：头像点击回调。 */
    @Nullable private OnAvatarClick onAvatarClick;
    /** F-10：Provider 配置回调。 */
    @Nullable private OnProvider onProvider;
    @Nullable private OnFiles onFiles;

    @NonNull private final LinearLayout root;
    /** 头像容器：图片层 + 首字母层叠在一起（E01）。 */
    @NonNull private final android.widget.FrameLayout avatarView;
    /** 首字母层。没有自定义头像时显示。 */
    @NonNull private final TextView avatarInitial;
    /** 图片层。有自定义头像时显示。 */
    @NonNull private final android.widget.ImageView avatarImage;
    @NonNull private final TextView nameView;
    @NonNull private final TextView subView;
    /** F-08：危险按钮改成图标 + 文字。 */
    @NonNull private final LinearLayout dangerBtn;
    /** F-08：危险按钮里的文字。 */
    @NonNull private final TextView dangerLabel;
    /** F-08：危险按钮里的垃圾桶图标。 */
    @NonNull private final ImageView dangerIcon;
    @NonNull private final TextView outlineBtn;
    @NonNull private final LinearLayout filesRow;
    /** F-10：Provider 配置行。 */
    @NonNull private final LinearLayout providerRow;
    /** Provider 行的当前值（Provider 名 / 未配置）。 */
    @Nullable private TextView providerValue;
    @NonNull private final TextView filesLabel;
    @NonNull private final TextView filesCount;

    public OxAgentProfileView(@NonNull Context context) {
        super(context);

        root = new LinearLayout(context);
        root.setOrientation(LinearLayout.VERTICAL);
        // 状态栏由 Activity 的 window 处理，这里不再占位
        root.setPadding(0, 0, 0, 0);

        // ---------- 顶栏 ----------
        LinearLayout header = new LinearLayout(context);
        header.setOrientation(LinearLayout.HORIZONTAL);
        header.setGravity(Gravity.CENTER_VERTICAL);
        header.setPadding(dp(HEADER_PAD_H), 0, dp(HEADER_PAD_H), 0);

        ImageView back = new ImageView(context);
        back.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        back.setImageDrawable(new OxIconDrawable(OxIcons.get("back")));
        back.setTag(org.telegram.ox.R.id.ox_component, "back");
        // applyStyle 用 findViewWithTag("back") 找，这里补一个字符串 tag。
        // 只设 ox_component 那个 id tag 的话找不到，返回图标不会上色，
        // 深色模式下黑图标压在黑底上完全看不见。
        back.setTag("back");
        header.addView(back, new LinearLayout.LayoutParams(dp(HEADER_BTN), dp(HEADER_BTN)));

        View spacer = new View(context);
        header.addView(spacer, new LinearLayout.LayoutParams(0, 1, 1f));

        ImageView more = new ImageView(context);
        more.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        more.setImageDrawable(new OxIconDrawable(OxIcons.get("more")));
        more.setTag(org.telegram.ox.R.id.ox_component, "more");
        more.setTag("more");
        header.addView(more, new LinearLayout.LayoutParams(dp(HEADER_BTN), dp(HEADER_BTN)));

        root.addView(header, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(HEADER_H)));

        // ---------- 资料区 ----------
        LinearLayout profile = new LinearLayout(context);
        profile.setOrientation(LinearLayout.VERTICAL);
        profile.setGravity(Gravity.CENTER_HORIZONTAL);
        profile.setPadding(0, dp(PROFILE_PAD_TOP), 0, 0);

        // 大头像：图片层 + 首字母层（E01）。
        //
        // 原来是纯 TextView，只显示名字首字母——OxAgent.avatarPath 这个
        // 字段存在、导入导出也认它，但这里从不读，用户设了头像也看不见。
        // 改成 FrameLayout 叠两层：有图显示图，没图显示首字母。
        avatarView = new android.widget.FrameLayout(context);
        avatarView.setTag(org.telegram.ox.R.id.ox_component, "avatar");

        avatarInitial = new TextView(context);
        avatarInitial.setGravity(Gravity.CENTER);
        avatarInitial.setTextSize(TypedValue.COMPLEX_UNIT_SP, AVATAR_SP);
        avatarInitial.setTypeface(OxFonts.serif(context));
        avatarInitial.setIncludeFontPadding(false);
        // F-05：子 View 不能拦截触摸，否则点不到 avatarView。
        avatarInitial.setClickable(false);
        avatarInitial.setFocusable(false);
        avatarView.addView(avatarInitial, new android.widget.FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        avatarImage = new android.widget.ImageView(context);
        avatarImage.setScaleType(android.widget.ImageView.ScaleType.CENTER_CROP);
        avatarImage.setVisibility(android.view.View.GONE);
        // F-05：子 View 不能拦截触摸。
        avatarImage.setClickable(false);
        avatarImage.setFocusable(false);
        // F-06：头像独立点击区。点头像改头像，点「编辑」只改昵称。
        avatarView.setOnClickListener(v -> {
            if (onAvatarClick != null) onAvatarClick.onAvatarClick();
        });
        avatarView.addView(avatarImage, new android.widget.FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
        // E01：头像本身要可点——用户第一反应是点头像换头像，不是先找
        // 编辑按钮。点击走同一个编辑入口，不另开一套流程。
        avatarView.setClickable(true);
        avatarView.setFocusable(true);
        // F-05：头像点击走 onAvatarClick（四选项 sheet），不再调 onEdit。
        //
        // 这里原来又挂了一个 setOnClickListener 调 onEdit——把上面
        // 挂的头像监听覆盖掉了，所以点头像弹的是「修改昵称」。
        avatarView.setContentDescription("\u66f4\u6362\u5934\u50cf");
        org.telegram.ox.ui.motion.OxMotion.press(avatarView);
        profile.addView(avatarView, new LinearLayout.LayoutParams(dp(AVATAR), dp(AVATAR)));

        // 名字，衬线
        nameView = new TextView(context);
        nameView.setTextSize(TypedValue.COMPLEX_UNIT_SP, NAME_SP);
        nameView.setTypeface(OxFonts.serif(context));
        nameView.setIncludeFontPadding(false);
        nameView.setGravity(Gravity.CENTER);
        nameView.setMaxLines(2);nameView.setEllipsize(android.text.TextUtils.TruncateAt.END);
        LinearLayout.LayoutParams nameLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        nameLp.topMargin = dp(AVATAR_GAP);
        profile.addView(nameView, nameLp);

        // 副标题
        subView = new TextView(context);
        subView.setTextSize(TypedValue.COMPLEX_UNIT_SP, SUB_SP);
        subView.setTypeface(OxFonts.regular(context));
        subView.setIncludeFontPadding(false);
        subView.setGravity(Gravity.CENTER);
        LinearLayout.LayoutParams subLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        subLp.topMargin = dp(NAME_GAP);
        profile.addView(subView, subLp);

        profile.setMinimumHeight(dp(PROFILE_H));profile.setPadding(dp(20),dp(PROFILE_PAD_TOP),dp(20),dp(16));
        root.addView(profile, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // ---------- 按钮行 ----------
        LinearLayout btnRow = new LinearLayout(context);
        btnRow.setOrientation(LinearLayout.HORIZONTAL);
        btnRow.setGravity(Gravity.CENTER_VERTICAL);
        btnRow.setPadding(dp(BTN_ROW_PAD_H), dp(BTN_ROW_TOP), dp(BTN_ROW_PAD_H), 0);

        // M1.6：拉黑用「红圈斜杠」，删除才用垃圾桶。
        //
        // 之前这里挂的是垃圾桶图标，但功能是「拉黑」——图形语义直接指错，
        // 用户会以为按下就删除。两种破坏性操作必须用不同图形区分。
        dangerBtn = new LinearLayout(context);
        dangerBtn.setOrientation(LinearLayout.HORIZONTAL);
        dangerBtn.setGravity(Gravity.CENTER);
        dangerBtn.setClickable(true);
        dangerBtn.setContentDescription("加入黑名单");
        dangerBtn.setFocusable(true);
        dangerBtn.setTag("danger");

        dangerIcon = new ImageView(context);
        dangerIcon.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        dangerIcon.setImageDrawable(new OxIconDrawable(OxIcons.get("block")));
        dangerIcon.setTag("dangerIcon");
        LinearLayout.LayoutParams iconLp = new LinearLayout.LayoutParams(
                dp(18), dp(18));
        iconLp.rightMargin = dp(7);
        dangerBtn.addView(dangerIcon, iconLp);

        dangerLabel = new TextView(context);
        dangerLabel.setText("\u52a0\u5165\u9ed1\u540d\u5355");
        dangerLabel.setTextSize(TypedValue.COMPLEX_UNIT_SP, BTN_SP);
        dangerLabel.setTypeface(OxFonts.medium(context));
        dangerLabel.setIncludeFontPadding(false);
        dangerLabel.setGravity(Gravity.CENTER);
        dangerBtn.addView(dangerLabel, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        // 宽度按权重分，不用固定值：固定值加起来会超出屏幕宽度，
        // 编辑按钮被挤到屏幕外，左边露一个缺口。
        btnRow.addView(dangerBtn, new LinearLayout.LayoutParams(
                0, dp(DANGER_H), 1.4f));

        // 描边按钮：surface 底 + 描边
        outlineBtn = new TextView(context);
        // F-09：动作类用「动词 + 名词」，不用光秃秃的「编辑」。
        outlineBtn.setText("\u4fee\u6539\u6635\u79f0");
        outlineBtn.setTextSize(TypedValue.COMPLEX_UNIT_SP, BTN_SP);
        outlineBtn.setTypeface(OxFonts.medium(context));
        outlineBtn.setIncludeFontPadding(false);
        outlineBtn.setGravity(Gravity.CENTER);
        outlineBtn.setClickable(true);
        outlineBtn.setContentDescription("\u4fee\u6539\u6635\u79f0");
        outlineBtn.setFocusable(true);
        outlineBtn.setTag("outline");
        LinearLayout.LayoutParams outlineLp = new LinearLayout.LayoutParams(
                0, dp(OUTLINE_H), 1f);
        outlineLp.leftMargin = dp(BTN_GAP);
        btnRow.addView(outlineBtn, outlineLp);

        // F-08：测量用 dangerLabel（dangerBtn 现在是 LinearLayout，没有 getPaint）。
        // 图标 18dp + 间距 7dp 也算进去。
        float needed=dangerLabel.getPaint().measureText(dangerLabel.getText().toString())+dp(18+7)
                +outlineBtn.getPaint().measureText(outlineBtn.getText().toString())+dp(72+BTN_GAP);
        int available=getResources().getDisplayMetrics().widthPixels-dp(2*BTN_ROW_PAD_H);
        int height=Math.max(dp(DANGER_H),(int)Math.ceil(dangerLabel.getPaint().getFontMetrics().descent-dangerLabel.getPaint().getFontMetrics().ascent)+dp(16));
        if(needed>available){
            btnRow.setOrientation(LinearLayout.VERTICAL);
            dangerBtn.setLayoutParams(new LinearLayout.LayoutParams(-1,height));
            LinearLayout.LayoutParams second=new LinearLayout.LayoutParams(-1,height);second.topMargin=dp(BTN_GAP);outlineBtn.setLayoutParams(second);
        }else{
            dangerBtn.getLayoutParams().height=height;outlineBtn.getLayoutParams().height=height;
        }
        btnRow.setPadding(dp(BTN_ROW_PAD_H),dp(BTN_ROW_TOP),dp(BTN_ROW_PAD_H),dp(12));
        root.addView(btnRow, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // ---------- 设定文件入口 ----------
        LinearLayout filesWrap = new LinearLayout(context);
        filesWrap.setOrientation(LinearLayout.VERTICAL);
        filesWrap.setPadding(dp(FILES_MARGIN_H), dp(FILES_TOP), dp(FILES_MARGIN_H), 0);

        filesRow = new LinearLayout(context);
        filesRow.setOrientation(LinearLayout.HORIZONTAL);
        filesRow.setGravity(Gravity.CENTER_VERTICAL);
        filesRow.setPadding(dp(FILES_PAD_H), 0, dp(FILES_PAD_H), 0);
        filesRow.setClickable(true);
        filesRow.setContentDescription("\u8bbe\u5b9a\u6587\u4ef6");
        filesRow.setFocusable(true);
        filesRow.setTag("files");

        filesLabel = new TextView(context);
        filesLabel.setText("\u8bbe\u5b9a\u6587\u4ef6");
        filesLabel.setTextSize(TypedValue.COMPLEX_UNIT_SP, FILES_SP);
        filesLabel.setTypeface(OxFonts.medium(context));
        filesLabel.setIncludeFontPadding(false);
        filesRow.addView(filesLabel, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        filesCount = new TextView(context);
        filesCount.setTextSize(TypedValue.COMPLEX_UNIT_SP, FILES_COUNT_SP);
        filesCount.setTypeface(OxFonts.regular(context));
        filesCount.setIncludeFontPadding(false);
        LinearLayout.LayoutParams countLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        countLp.rightMargin = dp(13);
        filesRow.addView(filesCount, countLp);

        ImageView filesArrow = new ImageView(context);
        filesArrow.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        filesArrow.setImageDrawable(new OxIconDrawable(OxIcons.get("chevron")));
        filesArrow.setTag("filesArrow");
        filesRow.addView(filesArrow, new LinearLayout.LayoutParams(
                dp(FILES_ARROW), dp(FILES_ARROW)));

        // F-10：Provider 配置平铺在资料页，不再藏在「更多」里。
        providerRow = new LinearLayout(context);
        providerRow.setOrientation(LinearLayout.HORIZONTAL);
        providerRow.setGravity(Gravity.CENTER_VERTICAL);
        providerRow.setPadding(dp(FILES_PAD_H), 0, dp(FILES_PAD_H), 0);
        providerRow.setClickable(true);
        providerRow.setContentDescription("Provider 配置");
        providerRow.setFocusable(true);
        providerRow.setTag("provider");
        TextView providerLabel = new TextView(context);
        providerLabel.setText("Provider \u914d\u7f6e");
        providerLabel.setTextSize(TypedValue.COMPLEX_UNIT_SP, FILES_SP);
        providerLabel.setTypeface(OxFonts.medium(context));
        providerLabel.setIncludeFontPadding(false);
        providerRow.addView(providerLabel, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        // M4.13：Provider 与设定文件同层同族——都是「标题 + 当前值 + ›」。
        // 原来只有设定文件有当前值，Provider 只有标题，看着不像同一类入口。
        providerValue = new TextView(context);
        providerValue.setTextSize(TypedValue.COMPLEX_UNIT_SP, FILES_COUNT_SP);
        providerValue.setTypeface(OxFonts.regular(context));
        providerValue.setIncludeFontPadding(false);
        LinearLayout.LayoutParams providerValueLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        providerValueLp.rightMargin = dp(13);
        providerRow.addView(providerValue, providerValueLp);
        ImageView providerArrow = new ImageView(context);
        providerArrow.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        providerArrow.setImageDrawable(new OxIconDrawable(OxIcons.get("chevron")));
        providerArrow.setTag("providerArrow");
        providerRow.addView(providerArrow, new LinearLayout.LayoutParams(
                dp(FILES_ARROW), dp(FILES_ARROW)));
        LinearLayout filesCard = new LinearLayout(context);
        filesCard.setOrientation(LinearLayout.VERTICAL);
        filesCard.setTag("filesCard");
        filesCard.addView(providerRow, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(FILES_H)));

        // M4.13：同一张卡片内的两行之间要有分隔线，否则像两个独立卡片叠着。
        View filesDivider = new View(context);
        filesDivider.setTag("filesDivider");
        filesDivider.setBackgroundColor(SkinEngine.isDark() ? 0x22FFFFFF : 0x1A000000);
        LinearLayout.LayoutParams dividerLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, Math.max(1, dp(0.5f)));
        dividerLp.leftMargin = dp(FILES_PAD_H);
        dividerLp.rightMargin = dp(FILES_PAD_H);
        filesCard.addView(filesDivider, dividerLp);

        filesCard.addView(filesRow, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(FILES_H)));
        filesWrap.addView(filesCard, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        root.addView(filesWrap, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 剩余空间
        root.addView(new View(context), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

        // 手势条占位
        root.addView(new View(context), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(GESTURE_BAR_H)));

        addView(root, new LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        // 资料页的可选特效层（LeiBox）。
        //
        // 挂在最外层 FrameLayout 上、root 之上：装饰在内容背后，不挡点击、
        // 不进无障碍树、开关关着时 GONE。agent_cover 画大图封面氛围，
        // poster_zoom 画海报式缓缩放，meta_stack 画元数据叠放的装饰。
        attachProfileEffect("agent_cover", "ox.effect.agent_cover",
                () -> new org.telegram.ox.ui.shell.OxAgentCoverView(getContext()));
        attachProfileEffect("poster_zoom", "ox.effect.poster_zoom",
                () -> new org.telegram.ox.ui.shell.OxPosterZoomView(getContext()));
        // meta_stack 要画真实元数据，不是空装饰。
        //
        // 原来只创建不喂标签，用户开了看到一片空白。标签内容取自这个
        // Agent 的真实配置：接入方式、模型名、工具数、记忆条数。
        // meta_stack 不能用全屏层。
        //
        // 全屏层会把标签画在屏幕正中，但用户看到的位置取决于布局——绘制
        // 坐标和触摸坐标对不上，看得见点不到。这里单独挂一条固定高度的
        // 标签行，位置由布局决定，绘制和触摸都在同一坐标系里。
        android.view.View metaLayer = findViewWithTag("ox.effect.meta_stack");
        if (metaLayer == null) {
            metaLayer = new org.telegram.ox.ui.shell.OxMetaStackView(getContext());
            metaLayer.setTag("ox.effect.meta_stack");
            int rowHeight = Math.round(
                    org.telegram.ox.ui.shell.OxMetaStackView.HEIGHT_DP
                            * getResources().getDisplayMetrics().density);
            FrameLayout.LayoutParams metaLp = new FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, rowHeight);
            // 放在设定文件卡片下方，跟截图里看到的位置一致。
            metaLp.topMargin = Math.round(430 * getResources().getDisplayMetrics().density);
            addView(metaLayer, metaLp);
        }
        boolean metaOn = org.telegram.ox.ui.shell.OxEffect.shouldDraw("meta_stack", isShown());
        metaLayer.setVisibility(metaOn ? android.view.View.VISIBLE : android.view.View.GONE);
        if (metaLayer instanceof org.telegram.ox.ui.shell.OxMetaStackView) {
            metaTags = new java.util.ArrayList<>();
            ((org.telegram.ox.ui.shell.OxMetaStackView) metaLayer).setLabels(metaTags);
        }

        back.setOnClickListener(v -> {
            if (onBack != null) onBack.onBack();
        });
        more.setOnClickListener(v -> {
            if (onMore != null) onMore.onMore();
        });
        dangerBtn.setOnClickListener(v -> {
            if (onBlock != null) onBlock.onBlock();
        });
        outlineBtn.setOnClickListener(v -> {
            if (onEdit != null) onEdit.onEdit();
        });
        // 资料页所有可点元素挂按下反馈
        org.telegram.ox.ui.motion.OxMotion.press(back);
        org.telegram.ox.ui.motion.OxMotion.press(more);
        org.telegram.ox.ui.motion.OxMotion.press(dangerBtn);
        org.telegram.ox.ui.motion.OxMotion.press(outlineBtn);
        org.telegram.ox.ui.motion.OxMotion.press(filesRow);

        filesRow.setOnClickListener(v -> {
            if (onFiles != null) onFiles.onFiles();
        });
        providerRow.setOnClickListener(v -> {
            if (onProvider != null) onProvider.onProvider();
        });
        org.telegram.ox.ui.motion.OxMotion.press(providerRow);

        applyStyle();
    }

    // ---------- 对外 ----------

    public void setOnBack(@Nullable OnBack l) {
        this.onBack = l;
    }

    public void setOnMore(@Nullable OnMore l) {
        this.onMore = l;
    }

    private boolean blocked;
    public void setBlocked(boolean value){
        blocked=value;
        dangerLabel.setText(value?"移出黑名单":"加入黑名单");
        dangerBtn.setContentDescription(dangerLabel.getText());
        // 已拉黑时该按钮变成「移出」，是恢复动作，图标同步换成勾，不再是禁止符号。
        if (dangerIcon != null) {
            dangerIcon.setImageDrawable(new OxIconDrawable(
                    OxIcons.get(value ? "check" : "block")));
        }
        org.telegram.ox.ui.shell.OxAction.apply(dangerBtn,value?org.telegram.ox.ui.shell.OxAction.Role.PRIMARY:org.telegram.ox.ui.shell.OxAction.Role.DANGER);
    }

    public void setOnBlock(@Nullable OnBlock l) {
        this.onBlock = l;
    }

    public void setOnEdit(@Nullable OnEdit l) {
        this.onEdit = l;
    }

    /** F-06：头像独立点击区。 */
    /** F-10：Provider 配置入口。 */
    public void setOnProvider(@Nullable OnProvider l) {
        this.onProvider = l;
    }

    public void setOnAvatarClick(@Nullable OnAvatarClick l) {
        this.onAvatarClick = l;
        if (avatarView != null) {
            avatarView.setClickable(l != null);
            avatarView.setFocusable(l != null);
            avatarView.setContentDescription(l != null ? "\u4fee\u6539\u5934\u50cf" : null);
        }
    }

    public void setOnFiles(@Nullable OnFiles l) {
        this.onFiles = l;
    }

    /** 设定文件数量。 */
    public void setFileCount(int count) {
        filesCount.setText(count + " \u4e2a");
    }

    /**
     * M4.13：Provider 行的当前值。
     *
     * <p>与「设定文件」同层同族，都要显示当前状态，而不是只有一个标题。
     */
    public void setProviderValue(@Nullable String label) {
        if (providerValue == null) return;
        providerValue.setText(label == null || label.trim().isEmpty()
                ? "未配置" : label.trim());
    }

    /** 设置资料。 */
    public void setProfile(@NonNull String name, @NonNull String subtitle) {
        setProfile(name, subtitle, null);
    }

    /**
     * 设置资料，带自定义头像（E01）。
     *
     * @param avatarPath 头像图片路径，null 或空则显示名字首字母
     */
    public void setProfile(@NonNull String name, @NonNull String subtitle,
                          @Nullable String avatarPath) {
        String initial = name.isEmpty() ? "?" : name.substring(0, 1);
        avatarInitial.setText(initial);
        // 有图显示图，没图显示首字母。
        android.graphics.Bitmap bmp = org.telegram.ox.OxAvatar.load(avatarPath);
        if (bmp != null) {
            avatarImage.setImageBitmap(bmp);
            avatarImage.setVisibility(android.view.View.VISIBLE);
            avatarInitial.setVisibility(android.view.View.GONE);
        } else {
            avatarImage.setImageDrawable(null);
            avatarImage.setVisibility(android.view.View.GONE);
            avatarInitial.setVisibility(android.view.View.VISIBLE);
        }
        nameView.setText(name);
        // F-07：副标题为空时不显示。
        //
        // 原来「本地 Agent」这种只是重复标题（用户已经知道这是本地 Agent），
        // 按 F-07 的判断标准删掉。保留的副标题只有两类：开关的后果说明、
        // 硬限制（如「最多 5MB」）。
        if (subtitle == null || subtitle.isEmpty()) {
            subView.setVisibility(android.view.View.GONE);
        } else {
            subView.setVisibility(android.view.View.VISIBLE);
            subView.setText(subtitle);
        }

        // LB11 / LB17：封面和海报喂真实头像与文字。
        //
        // 两个层都是装饰，但内容必须是真的——用写死的占位图等于骗人。
        // 头像没有就传 null，层自己回退到首字母，不画假图。
        android.view.View cover = findViewWithTag("ox.effect.agent_cover");
        if (cover instanceof org.telegram.ox.ui.shell.OxAgentCoverView) {
            org.telegram.ox.ui.shell.OxAgentCoverView c =
                    (org.telegram.ox.ui.shell.OxAgentCoverView) cover;
            c.setAvatar(bmp);
        }
        android.view.View poster = findViewWithTag("ox.effect.poster_zoom");
        if (poster instanceof org.telegram.ox.ui.shell.OxPosterZoomView) {
            org.telegram.ox.ui.shell.OxPosterZoomView p =
                    (org.telegram.ox.ui.shell.OxPosterZoomView) poster;
            p.setImage(bmp);
            // 固定文字用名字——不随缩放变化，这是 LB17 的要求。
            p.setCaption(name);
        }
    }

    /**
     * 设置封面的模型/Provider 文字（LB11）。
     *
     * <p>由 Activity 传真实配置。空字符串表示「这一项没有」——层会跳过，
     * 不画占位。
     */
    public void setCoverInfo(@NonNull String name, @NonNull String model,
                             @NonNull String provider) {
        android.view.View cover = findViewWithTag("ox.effect.agent_cover");
        if (cover instanceof org.telegram.ox.ui.shell.OxAgentCoverView) {
            ((org.telegram.ox.ui.shell.OxAgentCoverView) cover)
                    .setInfo(name, model, provider);
        }
    }

    /**
     * 设置元数据标签（LB04）。
     *
     * <p>标签来自这个 Agent 的真实配置，不是占位文字。宿主在
     * {@code setProfile} 之后调，传进来什么就画什么。
     *
     * <p>读屏可读：整个叠放区挂一个 contentDescription，把全部标签念出来
     * ——单个小圆点对读屏没有意义。
     */
    public void setMetaTags(@NonNull java.util.List<String> tags) {
        if (metaTags == null) return;
        metaTags.clear();
        metaTags.addAll(tags);
        android.view.View layer = findViewWithTag("ox.effect.meta_stack");
        if (layer instanceof org.telegram.ox.ui.shell.OxMetaStackView) {
            org.telegram.ox.ui.shell.OxMetaStackView stack =
                    (org.telegram.ox.ui.shell.OxMetaStackView) layer;
            // 用 enabled 而不是 shouldDraw：setMetaTags 在 View 还没 attach 时
            // 就被调用，isShown() 那时是 false，shouldDraw 会把层设成 GONE，
            // 用户开了效果却看不到。可见性由 attachProfileEffect 在 attach 后
            // 的 onAttachedToWindow 里再按 shouldDraw 校正。
            if (org.telegram.ox.ui.shell.OxEffect.enabled("meta_stack")) {
                stack.setVisibility(android.view.View.VISIBLE);
            }
            stack.setLabels(metaTags);
            stack.setContentDescription(metaTags.isEmpty()
                    ? "没有元数据"
                    : "元数据：" + android.text.TextUtils.join("，", metaTags));
            // 叠放区本身要能被读屏找到，但它是装饰层——单独开一个可访问副本
            // 不如让宿主页的正文行承担。这里只保证标签内容可读。
            stack.setImportantForAccessibility(
                    android.view.View.IMPORTANT_FOR_ACCESSIBILITY_YES);
            stack.setClickable(true);
            stack.setFocusable(true);
        }
    }

    public void onSkinChanged() {
        applyStyle();
    }

    // ---------- 内部 ----------

    private void applyStyle() {
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int bg = page.color("background", 0xFFF6F2E9);
        int fg = page.color("foreground", 0xFF0A251F);
        int muted = page.color("muted", 0xFF666D60);
        int surface = page.color("surface", 0xFFFFFCF3);
        int border = page.color("borderColor", 0xFFDAD9CD);

        // 背景设在 FrameLayout 自己身上，root 保持透明。
        //
        // 原来 root.setBackgroundColor(bg) 是不透明背景，把 index 0 的
        // 封面/海报层完全盖住——实测开了效果什么都看不到。背景上移一层，
        // 层级变成「视图背景 → 封面 → 文字」，封面可见且文字仍在最上。
        setBackgroundColor(bg);
        root.setBackgroundColor(0x00000000);

        // 头像：圆形，surface 底 + 1dp 描边
        GradientDrawable avDraw = new GradientDrawable();
        avDraw.setShape(GradientDrawable.OVAL);
        avDraw.setColor(surface);
        avDraw.setStroke(dp(1), border);
        avatarView.setBackground(avDraw);
        avatarInitial.setTextColor(fg);

        nameView.setTextColor(fg);
        subView.setTextColor(muted);

        View back = root.findViewWithTag("back");
        if (back != null) ((ImageView) back).setColorFilter(fg);
        View more = root.findViewWithTag("more");
        if (more != null) ((ImageView) more).setColorFilter(fg);

        // 危险按钮：红底，文字用 onError。
        // 原来写死 0xFFFFFFFF，深色皮肤下 error 是浅粉，白字看不清。
        int danger = page.color("error", 0xFFA32B22);
        int onDanger = page.color("onError", 0xFFFFFFFF);
        GradientDrawable dangerDraw = new GradientDrawable();
        dangerDraw.setShape(GradientDrawable.RECTANGLE);
        dangerDraw.setColor(danger);
        dangerDraw.setCornerRadius(dp(BTN_RADIUS));
        dangerBtn.setBackground(dangerDraw);
        // F-08：文字和图标都用同一个前景色。
        dangerLabel.setTextColor(onDanger);
        dangerIcon.setColorFilter(onDanger);

        // 描边按钮：surface 底 + 描边。
        // 深色下 surface 和 background 只差几个色阶，描边加粗到 1.5dp 才看得出边界。
        GradientDrawable outlineDraw = new GradientDrawable();
        outlineDraw.setShape(GradientDrawable.RECTANGLE);
        outlineDraw.setColor(surface);
        outlineDraw.setCornerRadius(dp(BTN_RADIUS));
        outlineDraw.setStroke(dp(SkinEngine.isDark() ? 1.5f : 1f), border);
        outlineBtn.setBackground(outlineDraw);
        outlineBtn.setTextColor(fg);
        if(org.telegram.ox.ui.shell.OxMaterial.enabled()){
            org.telegram.ox.ui.shell.OxAction.apply(dangerBtn,blocked?org.telegram.ox.ui.shell.OxAction.Role.PRIMARY:org.telegram.ox.ui.shell.OxAction.Role.DANGER);
            org.telegram.ox.ui.shell.OxAction.apply(outlineBtn,org.telegram.ox.ui.shell.OxAction.Role.PRIMARY);
        }

        // 设定文件 + Provider 同一张卡片（M4.13：同层控件同族）
        GradientDrawable filesDraw = new GradientDrawable();
        filesDraw.setShape(GradientDrawable.RECTANGLE);
        filesDraw.setColor(surface);
        filesDraw.setCornerRadius(dp(FILES_RADIUS));
        filesRow.setBackground(null);
        View filesCardView = findViewWithTag("filesCard");
        if (filesCardView != null) filesCardView.setBackground(filesDraw);
        filesLabel.setTextColor(fg);
        filesCount.setTextColor(muted);
        if (providerValue != null) providerValue.setTextColor(muted);
        View filesArrow = filesRow.findViewWithTag("filesArrow");
        if (filesArrow != null) ((ImageView) filesArrow).setColorFilter(muted);
        View providerArrowView = providerRow.findViewWithTag("providerArrow");
        if (providerArrowView != null) ((ImageView) providerArrowView).setColorFilter(muted);
    }

    private int dp(float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics()));
    }

    /**
     * 挂一层资料页特效（LeiBox）。
     *
     * <p>跟其他页面同一套规则：复用、不接收触摸、不进无障碍树、
     * 开关关着时 GONE。资料页的头像和名字必须始终清晰——特效只做背景氛围。
     */
    /** meta_stack 的标签内容；setProfile 时按真实配置填。 */
    @Nullable
    private java.util.List<String> metaTags;

    /**
     * attach 之后按 shouldDraw 校正特效层可见性。
     *
     * <p>构建期 {@code isShown()} 还是 false，{@code attachProfileEffect} 会把
     * 层设成 GONE。attach 之后才知道真的可见，这时再校正一次——否则用户
     * 开了效果也看不到。
     */
    @Override
    protected void onAttachedToWindow() {
        super.onAttachedToWindow();
        correctEffectVisibility("ox.effect.agent_cover", "agent_cover");
        correctEffectVisibility("ox.effect.poster_zoom", "poster_zoom");
        // meta_stack 是固定高度的标签行，不是全屏装饰层，可见性在
        // setMetaTags 里按 enabled 处理；这里不重复校正。
    }

    private void correctEffectVisibility(@NonNull String tag, @NonNull String effectId) {
        android.view.View layer = findViewWithTag(tag);
        if (layer == null) return;
        boolean on = org.telegram.ox.ui.shell.OxEffect.shouldDraw(effectId, isShown());
        layer.setVisibility(on ? android.view.View.VISIBLE : android.view.View.GONE);
    }

    @NonNull
    private android.view.View attachProfileEffect(@NonNull String effectId,
                                     @NonNull String tag,
                                     @NonNull java.util.function.Supplier<android.view.View> factory) {
        android.view.View layer = findViewWithTag(tag);
        if (layer == null) {
            layer = factory.get();
            layer.setTag(tag);
            layer.setClickable(false);
            layer.setFocusable(false);
            layer.setImportantForAccessibility(android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            // WRAP_CONTENT 让 onMeasure 生效，但放回 index 0（内容之下）。
            //
            // 封面高度 = min(280dp, 宽*0.56) + 66dp，MATCH_PARENT 会让它
            // 撑满全屏、onMeasure 白写。但放最上层又会盖住资料页自己的
            // 名字——实测截图里「翻译助手」被渐暗层压到几乎看不见，
            // 违反 LB17「保留完整文字」。
            //
            // 正解：WRAP_CONTENT 定尺寸 + index 0 当背景。封面在内容之下，
            // 文字永远清晰；它自己的渐暗层只压自己的封面区，不影响上层。
            addView(layer, 0, new FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT));
        }
        boolean on = org.telegram.ox.ui.shell.OxEffect.shouldDraw(effectId, isShown());
        layer.setVisibility(on ? android.view.View.VISIBLE : android.view.View.GONE);
        return layer;
    }
}
