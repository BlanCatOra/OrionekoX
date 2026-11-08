package org.telegram.ox.ui.skineditor;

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
 * 皮肤编辑器。按设计稿 D1 定稿 5-1。
 *
 * <p>自上而下：顶栏 52dp（返回 + 标题 + 保存）/ 预览卡 128dp /
 * 预设网格（3 列 12 个）/ 微调入口 70dp / 当前微调卡。
 *
 * <p>预设卡片是「色块 + 名字」两段：上面 56dp 是那套皮肤的底色，
 * 下面 27dp 是名字。选中的那格加一圈强调色描边。
 */
public class OxSkinEditorView extends FrameLayout {

    // ---------- 规格（dp / sp）----------

    /** 状态栏高度。系统绘制。 */
    private static final float STATUS_BAR_H = 48f;
    /** 手势条高度。 */
    private static final float GESTURE_BAR_H = 24f;

    /** 顶栏高度。 */
    private static final float HEADER_H = 52f;
    /** 顶栏图标按钮尺寸。 */
    private static final float HEADER_BTN = 40f;
    /** 顶栏左右内边距。 */
    private static final float HEADER_PAD_H = 8f;
    /** 顶栏标题字号。 */
    private static final float HEADER_SP = 16f;
    /** 保存按钮字号。 */
    private static final float SAVE_SP = 13f;

    /** 内容区左右内边距。 */
    private static final float PAD_H = 16f;

    /** 预览卡高度。 */
    private static final float PREVIEW_H = 128f;
    /** 预览卡圆角。 */
    private static final float PREVIEW_RADIUS = 14f;
    /** 预览卡内边距。 */
    private static final float PREVIEW_PAD = 14f;
    /** 预览卡顶部间距。 */
    private static final float PREVIEW_GAP = 14f;
    /** 预览头像尺寸。 */
    private static final float PREVIEW_AVATAR = 26f;
    /** 预览头像字号。 */
    private static final float PREVIEW_AVATAR_SP = 10f;
    /** 预览文字字号。 */
    private static final float PREVIEW_SP = 13f;
    /** 预览行高。 */
    private static final float PREVIEW_LINE_H = 26f;
    /** 预览行间距。 */
    private static final float PREVIEW_LINE_GAP = 8f;
    /** 预览按钮高度。 */
    private static final float PREVIEW_BTN_H = 30f;
    /** 预览按钮圆角。 */
    private static final float PREVIEW_BTN_RADIUS = 15f;
    /** 预览按钮字号。 */
    private static final float PREVIEW_BTN_SP = 12f;
    /** 预览按钮内边距。 */
    private static final float PREVIEW_BTN_PAD_H = 16f;

    /** 预设区标题字号。 */
    private static final float SECTION_SP = 11f;
    /** 预设区标题行高。 */
    private static final float SECTION_H = 24f;
    /** 预设区顶部间距。 */
    private static final float SECTION_GAP = 14f;

    /** 预设格子宽度。 */
    private static final float CELL_W = 114.7f;
    /** 预设格子高度。 */
    private static final float CELL_H = 85f;
    /** 预设格子圆角。 */
    private static final float CELL_RADIUS = 10f;
    /** 预设格子之间的间距。 */
    private static final float CELL_GAP = 10f;
    /** 预设色块高度。 */
    private static final float CELL_SWATCH_H = 56f;
    /** 预设名字行高。 */
    private static final float CELL_NAME_H = 27f;
    /** 预设名字字号。 */
    private static final float CELL_NAME_SP = 10f;
    /** 预设行间距。 */
    private static final float CELL_ROW_GAP = 12f;

    /** 微调入口高度。 */
    private static final float TUNE_H = 70f;
    /** 微调入口圆角。 */
    private static final float TUNE_RADIUS = 16f;
    /** 微调入口顶部间距。 */
    private static final float TUNE_GAP = 16f;
    /** 微调图标尺寸。 */
    private static final float TUNE_ICON = 38f;
    /** 微调图标圆角。 */
    private static final float TUNE_ICON_RADIUS = 19f;
    /** 微调图标内图形尺寸。 */
    private static final float TUNE_GLYPH = 18f;
    /** 微调图标到文字的间距。 */
    private static final float TUNE_ICON_GAP = 12f;
    /** 微调文字字号。 */
    private static final float TUNE_SP = 15f;
    /** 微调箭头尺寸。 */
    private static final float TUNE_ARROW = 15f;

    /** 当前微调卡圆角。 */
    private static final float CUR_RADIUS = 16f;
    /** 当前微调卡顶部间距。 */
    private static final float CUR_GAP = 14f;
    /** 当前微调卡内边距。 */
    private static final float CUR_PAD = 16f;
    /** 当前微调标题字号。 */
    private static final float CUR_TITLE_SP = 16f;
    /** 当前微调项数字号。 */
    private static final float CUR_COUNT_SP = 13f;
    /** 按钮高度。 */
    private static final float BTN_H = 42f;
    /** 按钮圆角。 */
    private static final float BTN_RADIUS = 12f;
    /** 按钮字号。 */
    private static final float BTN_SP = 14f;
    /** 按钮之间的间距。 */
    private static final float BTN_GAP = 10f;
    /** 文件名行高。 */
    private static final float FILE_H = 14f;
    /** 文件名字号。 */
    private static final float FILE_SP = 11f;

    /**
     * 18 套预设：名字 + 色块用的底色。
     *
     * <p><b>为什么是 18 套</b>：{@code assets/oxskin/all-skins.json} 里就是 18 套
     * （9 个色系 × 浅/深）。原来这张表只有 12 套，而且 6 个「深」色系里只列了
     * 3 个（青墨深 / 暖纸深 / 夜色深），另外 3 个（鼠尾草深 / 工作台深 / 奶油深）
     * 和最后 3 个（方格纸深 / 阅读深 / 墨蓝深）在 UI 上根本选不到 ——
     * 用户装了 18 套，能点到的只有 12 套。
     *
     * <p><b>色块颜色也全是错的</b>：原来那 12 个 HEX 是凭印象填的，
     * 跟 {@code all-skins.json} 里每套的 {@code tokens.color.bg} 对不上
     * （比如「暖纸」写的 F7F0E4，实际是 F8FAF6；「墨蓝」写的浅灰 E9EDF3，
     * 实际是深色 0E1418）。色块是用户判断这套皮肤长什么样的唯一依据，
     * 填错了等于给错信息。下面 18 个值全部从 all-skins.json 逐条取回。
     */
    @NonNull
    private static final String[][] PRESETS = {
            // 9 套浅色
            {"\u9752\u58a8",       "F6F2E9"},  // qingmo-light   青墨·骨纸荧光·浅
            {"\u6696\u7eb8",       "F8FAF6"},  // nuanzhi-light  暖纸·陶土橙·浅
            {"\u9f20\u5c3e\u8349", "F3F1E6"},  // shuwei-light   鼠尾草·静室·浅
            {"\u591c\u8272",       "0B0C0B"},  // yesek-light    夜色·荧光·浅（本身是深色底）
            {"\u5de5\u4f5c\u53f0", "EFEDE4"},  // gongzuotai-light 工作台·朱红·浅
            {"\u5976\u6cb9",       "F8FAE6"},  // naiyou-light   奶油·深青·浅
            {"\u65b9\u683c\u7eb8", "F2F4F2"},  // fangge-light   方格纸·蓝·浅
            {"\u9605\u8bfb",       "FBF9F1"},  // yuedu-light    阅读·高对比·浅
            {"\u58a8\u84dd",       "0E1418"},  // molan-light    墨蓝·夜航·浅（本身是深色底）
            // 9 套深色
            {"\u9752\u58a8\u6df1", "010302"},  // qingmo-dark
            {"\u6696\u7eb8\u6df1", "020201"},  // nuanzhi-dark
            {"\u9f20\u5c3e\u8349\u6df1", "030303"},  // shuwei-dark
            {"\u591c\u8272\u6df1", "0B0C0B"},  // yesek-dark
            {"\u5de5\u4f5c\u53f0\u6df1", "020202"},  // gongzuotai-dark
            {"\u5976\u6cb9\u6df1", "000303"},  // naiyou-dark
            {"\u65b9\u683c\u7eb8\u6df1", "010202"},  // fangge-dark
            {"\u9605\u8bfb\u6df1", "010101"},  // yuedu-dark
            {"\u58a8\u84dd\u6df1", "0E1418"},  // molan-dark
    };

    /** 返回回调。 */
    public interface OnBack {
        void onBack();
    }

    /** 保存回调。 */
    public interface OnSave {
        void onSave();
    }

    /** 预设选中回调。 */
    public interface OnPreset {
        void onPreset(@NonNull String name);
    }

    /** 微调入口回调。 */
    public interface OnTune {
        void onTune();
    }

    /** 备份回调。 */
    public interface OnBackup {
        void onBackup();
    }

    /** 还原回调。 */
    public interface OnRestore {
        void onRestore();
    }

    @Nullable private OnBack onBack;
    @Nullable private OnSave onSave;
    @Nullable private OnPreset onPreset;
    @Nullable private OnTune onTune;
    @Nullable private OnBackup onBackup;
    @Nullable private OnRestore onRestore;

    @NonNull private final LinearLayout root;
    @NonNull private final LinearLayout presetGrid;
    @NonNull private final LinearLayout previewCard;
    @NonNull private final LinearLayout tuneRow;
    @NonNull private final LinearLayout currentCard;
    @NonNull private final TextView titleView;
    @NonNull private final TextView saveView;
    @NonNull private final TextView sectionView;
    @NonNull private final TextView tuneLabel;
    @NonNull private final TextView curTitle;
    @NonNull private final TextView curCount;
    @NonNull private final TextView backupBtn;
    @NonNull private final TextView restoreBtn;
    @NonNull private final TextView fileName;

    private int selected = 0;

    public OxSkinEditorView(@NonNull Context context) {
        super(context);

        root = new LinearLayout(context);
        root.setOrientation(LinearLayout.VERTICAL);
        // 状态栏由 Activity 的 window 处理，这里不再占位
        root.setPadding(0, 0, 0, 0);

        // ---------- 顶栏 ----------
        FrameLayout header = new FrameLayout(context);
        header.setPadding(dp(HEADER_PAD_H), 0, dp(HEADER_PAD_H), 0);

        ImageView back = new ImageView(context);
        back.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        back.setImageDrawable(new OxIconDrawable(OxIcons.get("back")));
        back.setTag("back");
        // 去掉系统给可点击 ImageView 的默认灰底
        back.setBackground(null);
        header.addView(back, new LinearLayout.LayoutParams(dp(HEADER_BTN), dp(HEADER_BTN)));

        titleView = new TextView(context);
        titleView.setText("\u76ae\u80a4\u7f16\u8f91\u5668");
        titleView.setTextSize(TypedValue.COMPLEX_UNIT_SP, HEADER_SP);
        titleView.setTypeface(OxFonts.medium(context));
        titleView.setIncludeFontPadding(false);
        titleView.setGravity(Gravity.CENTER);titleView.setSingleLine(true);
        titleView.setEllipsize(android.text.TextUtils.TruncateAt.END);
        FrameLayout.LayoutParams titleLp=new FrameLayout.LayoutParams(-1,-2,Gravity.CENTER);
        titleLp.leftMargin=dp(84);titleLp.rightMargin=dp(84);header.addView(titleView,titleLp);

        saveView = new TextView(context);
        saveView.setText("\u4fdd\u5b58");
        saveView.setTextSize(TypedValue.COMPLEX_UNIT_SP, SAVE_SP);
        saveView.setTypeface(OxFonts.medium(context));
        saveView.setIncludeFontPadding(false);
        saveView.setGravity(Gravity.CENTER);
        saveView.setPadding(dp(12), 0, dp(12), 0);
        saveView.setClickable(true);
        saveView.setContentDescription("保存");
        saveView.setFocusable(true);
        saveView.setTag("save");
        header.addView(saveView,new FrameLayout.LayoutParams(-2,dp(HEADER_BTN),Gravity.END|Gravity.CENTER_VERTICAL));

        root.addView(header, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(HEADER_H)));

        // ---------- 滚动区 ----------
        ScrollView scroll = new ScrollView(context);
        scroll.setFillViewport(true);
        LinearLayout content = new LinearLayout(context);
        content.setOrientation(LinearLayout.VERTICAL);

        // 预览卡
        LinearLayout previewWrap = new LinearLayout(context);
        previewWrap.setOrientation(LinearLayout.VERTICAL);
        previewWrap.setPadding(dp(PAD_H), dp(PREVIEW_GAP), dp(PAD_H), 0);

        previewCard = new LinearLayout(context);
        previewCard.setOrientation(LinearLayout.VERTICAL);
        previewCard.setPadding(dp(PREVIEW_PAD), dp(PREVIEW_PAD),
                dp(PREVIEW_PAD), dp(PREVIEW_PAD));
        previewCard.setTag("preview");

        // 第一行：头像 + 「这是预览，点元素选中。」
        previewCard.addView(previewLine("", "\u8fd9\u662f\u9884\u89c8\uff0c\u70b9\u5143\u7d20\u9009\u4e2d\u3002",
                false));
        // 第二行：「好，我把圆角调到 23。」+ 头像
        previewCard.addView(previewLine("\u6211", "\u597d\uff0c\u6211\u628a\u5706\u89d2\u8c03\u5230 23\u3002",
                true));
        // 第三行：两个按钮
        LinearLayout btnRow = new LinearLayout(context);
        btnRow.setOrientation(LinearLayout.HORIZONTAL);
        btnRow.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout.LayoutParams btnRowLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(PREVIEW_BTN_H));
        btnRowLp.topMargin = dp(PREVIEW_LINE_GAP);

        TextView enter = new TextView(context);
        enter.setText("\u8fdb\u5165\u4e3b\u9875");
        enter.setTextSize(TypedValue.COMPLEX_UNIT_SP, PREVIEW_BTN_SP);
        enter.setTypeface(OxFonts.medium(context));
        enter.setIncludeFontPadding(false);
        enter.setGravity(Gravity.CENTER);
        enter.setPadding(dp(PREVIEW_BTN_PAD_H), 0, dp(PREVIEW_BTN_PAD_H), 0);
        enter.setTag("previewPrimary");
        btnRow.addView(enter, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, dp(PREVIEW_BTN_H)));

        TextView settings = new TextView(context);
        settings.setText("\u8bbe\u7f6e");
        settings.setTextSize(TypedValue.COMPLEX_UNIT_SP, PREVIEW_BTN_SP);
        settings.setTypeface(OxFonts.regular(context));
        settings.setIncludeFontPadding(false);
        settings.setGravity(Gravity.CENTER);
        settings.setPadding(dp(PREVIEW_BTN_PAD_H), 0, dp(PREVIEW_BTN_PAD_H), 0);
        settings.setTag("previewSecondary");
        LinearLayout.LayoutParams setLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, dp(PREVIEW_BTN_H));
        setLp.leftMargin = dp(8);
        btnRow.addView(settings, setLp);

        previewCard.addView(btnRow, btnRowLp);

        previewWrap.addView(previewCard, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(PREVIEW_H)));
        content.addView(previewWrap, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 预设区
        LinearLayout presetWrap = new LinearLayout(context);
        presetWrap.setOrientation(LinearLayout.VERTICAL);
        presetWrap.setPadding(dp(PAD_H), dp(SECTION_GAP), dp(PAD_H), 0);

        sectionView = new TextView(context);
        sectionView.setText("\u9884\u8bbe");
        sectionView.setTextSize(TypedValue.COMPLEX_UNIT_SP, SECTION_SP);
        sectionView.setTypeface(OxFonts.medium(context));
        sectionView.setIncludeFontPadding(false);
        presetWrap.addView(sectionView, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(SECTION_H)));

        presetGrid = new LinearLayout(context);
        presetGrid.setOrientation(LinearLayout.VERTICAL);
        buildPresetGrid();
        presetWrap.addView(presetGrid, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        content.addView(presetWrap, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 微调入口
        LinearLayout tuneWrap = new LinearLayout(context);
        tuneWrap.setOrientation(LinearLayout.VERTICAL);
        tuneWrap.setPadding(dp(PAD_H), dp(TUNE_GAP), dp(PAD_H), 0);

        tuneRow = new LinearLayout(context);
        tuneRow.setOrientation(LinearLayout.HORIZONTAL);
        tuneRow.setGravity(Gravity.CENTER_VERTICAL);
        tuneRow.setPadding(dp(PAD_H), 0, dp(PAD_H), 0);
        tuneRow.setClickable(true);
        tuneRow.setContentDescription("列表项");
        tuneRow.setFocusable(true);
        tuneRow.setTag("tune");

        FrameLayout tuneIcon = new FrameLayout(context);
        tuneIcon.setTag("tuneIcon");
        ImageView glyph = new ImageView(context);
        glyph.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        glyph.setImageDrawable(new OxIconDrawable(OxIcons.get("radius")));
        glyph.setTag("tuneGlyph");
        tuneIcon.addView(glyph, new FrameLayout.LayoutParams(
                dp(TUNE_GLYPH), dp(TUNE_GLYPH), Gravity.CENTER));
        LinearLayout.LayoutParams iconLp = new LinearLayout.LayoutParams(
                dp(TUNE_ICON), dp(TUNE_ICON));
        iconLp.rightMargin = dp(TUNE_ICON_GAP);
        tuneRow.addView(tuneIcon, iconLp);

        tuneLabel = new TextView(context);
        tuneLabel.setText("\u5fae\u8c03");
        tuneLabel.setTextSize(TypedValue.COMPLEX_UNIT_SP, TUNE_SP);
        tuneLabel.setTypeface(OxFonts.medium(context));
        tuneLabel.setIncludeFontPadding(false);
        tuneRow.addView(tuneLabel, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        ImageView arrow = new ImageView(context);
        arrow.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        arrow.setImageDrawable(new OxIconDrawable(OxIcons.get("chevron")));
        arrow.setTag("tuneArrow");
        tuneRow.addView(arrow, new LinearLayout.LayoutParams(
                dp(TUNE_ARROW), dp(TUNE_ARROW)));

        tuneWrap.addView(tuneRow, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(TUNE_H)));
        content.addView(tuneWrap, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 当前微调卡
        LinearLayout curWrap = new LinearLayout(context);
        curWrap.setOrientation(LinearLayout.VERTICAL);
        curWrap.setPadding(dp(PAD_H), dp(CUR_GAP), dp(PAD_H), 0);

        currentCard = new LinearLayout(context);
        currentCard.setOrientation(LinearLayout.VERTICAL);
        currentCard.setPadding(dp(CUR_PAD), dp(CUR_PAD), dp(CUR_PAD), dp(CUR_PAD));
        currentCard.setTag("current");

        // 标题行
        LinearLayout curHead = new LinearLayout(context);
        curHead.setOrientation(LinearLayout.HORIZONTAL);
        curHead.setGravity(Gravity.CENTER_VERTICAL);

        curTitle = new TextView(context);
        curTitle.setText("\u5f53\u524d\u5fae\u8c03");
        curTitle.setTextSize(TypedValue.COMPLEX_UNIT_SP, CUR_TITLE_SP);
        curTitle.setTypeface(OxFonts.medium(context));
        curTitle.setIncludeFontPadding(false);
        curHead.addView(curTitle, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        curCount = new TextView(context);
        curCount.setTextSize(TypedValue.COMPLEX_UNIT_SP, CUR_COUNT_SP);
        curCount.setTypeface(OxFonts.regular(context));
        curCount.setIncludeFontPadding(false);
        curHead.addView(curCount, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        currentCard.addView(curHead, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(22)));

        // 两个按钮
        LinearLayout curBtns = new LinearLayout(context);
        curBtns.setOrientation(LinearLayout.HORIZONTAL);
        LinearLayout.LayoutParams btnsLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(BTN_H));
        btnsLp.topMargin = dp(12);

        backupBtn = new TextView(context);
        backupBtn.setText("\u2193  \u5907\u4efd");
        backupBtn.setTextSize(TypedValue.COMPLEX_UNIT_SP, BTN_SP);
        backupBtn.setTypeface(OxFonts.medium(context));
        backupBtn.setIncludeFontPadding(false);
        backupBtn.setGravity(Gravity.CENTER);
        backupBtn.setClickable(true);
        backupBtn.setContentDescription("返回");
        backupBtn.setFocusable(true);
        backupBtn.setTag("backup");
        curBtns.addView(backupBtn, new LinearLayout.LayoutParams(
                0, dp(BTN_H), 1f));

        restoreBtn = new TextView(context);
        restoreBtn.setText("\u21ba  \u8fd8\u539f");
        restoreBtn.setTextSize(TypedValue.COMPLEX_UNIT_SP, BTN_SP);
        restoreBtn.setTypeface(OxFonts.regular(context));
        restoreBtn.setIncludeFontPadding(false);
        restoreBtn.setGravity(Gravity.CENTER);
        restoreBtn.setClickable(true);
        restoreBtn.setContentDescription("还原到默认");
        restoreBtn.setFocusable(true);
        restoreBtn.setTag("restore");
        LinearLayout.LayoutParams restoreLp = new LinearLayout.LayoutParams(
                0, dp(BTN_H), 1f);
        restoreLp.leftMargin = dp(BTN_GAP);
        curBtns.addView(restoreBtn, restoreLp);

        currentCard.addView(curBtns, btnsLp);

        // 文件名
        fileName = new TextView(context);
        fileName.setTextSize(TypedValue.COMPLEX_UNIT_SP, FILE_SP);
        fileName.setTypeface(OxFonts.mono());
        fileName.setIncludeFontPadding(false);
        LinearLayout.LayoutParams fileLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(FILE_H));
        fileLp.topMargin = dp(11);
        currentCard.addView(fileName, fileLp);

        curWrap.addView(currentCard, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        content.addView(curWrap, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        scroll.addView(content, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        root.addView(scroll, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

        // 手势条占位
        root.addView(new View(context), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(GESTURE_BAR_H)));

        addView(root, new LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        // 事件
        back.setOnClickListener(v -> {
            if (onBack != null) onBack.onBack();
        });
        org.telegram.ox.ui.motion.OxMotion.press(back);
        saveView.setOnClickListener(v -> {
            if (onSave != null) onSave.onSave();
        });
        org.telegram.ox.ui.motion.OxMotion.press(saveView);
        tuneRow.setOnClickListener(v -> {
            if (onTune != null) onTune.onTune();
        });
        org.telegram.ox.ui.motion.OxMotion.press(tuneRow);
        backupBtn.setOnClickListener(v -> {
            if (onBackup != null) onBackup.onBackup();
        });
        org.telegram.ox.ui.motion.OxMotion.press(backupBtn);
        restoreBtn.setOnClickListener(v -> {
            if (onRestore != null) onRestore.onRestore();
        });
        org.telegram.ox.ui.motion.OxMotion.press(restoreBtn);

        setCurrent(12, "2026-11-02-0143.oxtheme");
        applyStyle();
    }

    // ---------- 对外 ----------

    public void setOnBack(@Nullable OnBack l) {
        this.onBack = l;
    }

    public void setOnSave(@Nullable OnSave l) {
        this.onSave = l;
    }

    public void setOnPreset(@Nullable OnPreset l) {
        this.onPreset = l;
    }

    public void setOnTune(@Nullable OnTune l) {
        this.onTune = l;
    }

    public void setOnBackup(@Nullable OnBackup l) {
        this.onBackup = l;
    }

    public void setOnRestore(@Nullable OnRestore l) {
        this.onRestore = l;
    }

    /** 设置当前微调项数和备份文件名。 */
    public void setCurrent(int count, @NonNull String file) {
        curCount.setText(count + " \u9879");
        fileName.setText(file);
    }

    /** 选中某套预设。 */
    public void selectPreset(int index) {
        if (index < 0 || index >= PRESETS.length) return;
        selected = index;
        refreshPresetSelection();
        if (onPreset != null) onPreset.onPreset(PRESETS[index][0]);
    }

    public void onSkinChanged() {
        applyStyle();
    }

    // ---------- 内部 ----------

    /** 一行预览：头像 + 文字。out 为 true 时头像在右。 */
    @NonNull
    private View previewLine(@NonNull String avatar, @NonNull String text, boolean out) {
        LinearLayout row = new LinearLayout(getContext());
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);

        TextView av = new TextView(getContext());
        av.setText(avatar);
        av.setTextSize(TypedValue.COMPLEX_UNIT_SP, PREVIEW_AVATAR_SP);
        av.setTypeface(OxFonts.regular(getContext()));
        av.setIncludeFontPadding(false);
        av.setGravity(Gravity.CENTER);
        av.setTag(out ? "previewAvatarOut" : "previewAvatarIn");

        TextView tv = new TextView(getContext());
        tv.setText(text);
        tv.setTextSize(TypedValue.COMPLEX_UNIT_SP, PREVIEW_SP);
        tv.setTypeface(OxFonts.regular(getContext()));
        tv.setIncludeFontPadding(false);
        tv.setTag(out ? "previewTextOut" : "previewTextIn");

        if (out) {
            row.addView(tv, new LinearLayout.LayoutParams(
                    0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
            LinearLayout.LayoutParams avLp = new LinearLayout.LayoutParams(
                    dp(PREVIEW_AVATAR), dp(PREVIEW_AVATAR));
            avLp.leftMargin = dp(9);
            row.addView(av, avLp);
        } else {
            LinearLayout.LayoutParams avLp = new LinearLayout.LayoutParams(
                    dp(PREVIEW_AVATAR), dp(PREVIEW_AVATAR));
            avLp.rightMargin = dp(9);
            row.addView(av, avLp);
            row.addView(tv, new LinearLayout.LayoutParams(
                    0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        }

        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(PREVIEW_LINE_H));
        if (!out) lp.bottomMargin = dp(PREVIEW_LINE_GAP);
        row.setLayoutParams(lp);
        return row;
    }

    /** 建 12 个预设格子，3 列。 */
    private void buildPresetGrid() {
        // 行数按预设数算：3 列，向上取整。原来写死 4 行 = 12 格，
        // 加到 18 套之后第 13–18 个会被静默丢弃（buildPresetGrid 只建 12 个格子，
        // 而 refreshPresetSelection 会 findViewWithTag 找 preset:12..17，找不到就跳过）。
        final int rows = (PRESETS.length + 2) / 3;
        for (int r = 0; r < rows; r++) {
            LinearLayout row = new LinearLayout(getContext());
            row.setOrientation(LinearLayout.HORIZONTAL);
            LinearLayout.LayoutParams rowLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, dp(CELL_H));
            if (r > 0) rowLp.topMargin = dp(CELL_ROW_GAP);

            for (int c = 0; c < 3; c++) {
                int idx = r * 3 + c;
                LinearLayout cell = new LinearLayout(getContext());
                cell.setOrientation(LinearLayout.VERTICAL);
                cell.setTag("preset:" + idx);
                cell.setClickable(true);
                cell.setContentDescription("单元格");
                cell.setFocusable(true);
                final int fi = idx;
                cell.setOnClickListener(v -> selectPreset(fi));
                org.telegram.ox.ui.motion.OxMotion.press(cell);

                // 色块
                View swatch = new View(getContext());
                swatch.setTag("swatch:" + idx);
                cell.addView(swatch, new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, dp(CELL_SWATCH_H)));

                // 名字
                TextView name = new TextView(getContext());
                name.setText(PRESETS[idx][0]);
                name.setTextSize(TypedValue.COMPLEX_UNIT_SP, CELL_NAME_SP);
                name.setTypeface(OxFonts.regular(getContext()));
                name.setIncludeFontPadding(false);
                name.setGravity(Gravity.CENTER);
                name.setTag("presetName:" + idx);
                cell.addView(name, new LinearLayout.LayoutParams(
                        ViewGroup.LayoutParams.MATCH_PARENT, dp(CELL_NAME_H)));

                LinearLayout.LayoutParams cellLp = new LinearLayout.LayoutParams(
                        0, dp(CELL_H), 1f);
                if (c > 0) cellLp.leftMargin = dp(CELL_GAP);
                row.addView(cell, cellLp);
            }
            presetGrid.addView(row, rowLp);
        }
    }

    /** 刷新预设选中态。 */
    private void refreshPresetSelection() {
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int accent = page.color("accent", 0xFFC8EF6A);
        int surface = page.color("surface", 0xFFFFFCF3);

        for (int i = 0; i < PRESETS.length; i++) {
            View cell = presetGrid.findViewWithTag("preset:" + i);
            if (cell == null) continue;
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.RECTANGLE);
            d.setColor(surface);
            d.setCornerRadius(dp(CELL_RADIUS));
            if (i == selected) {
                d.setStroke(dp(2), accent);
            } else {
                d.setStroke(dp(1), 0x14000000);
            }
            cell.setBackground(d);
        }
    }

    private void applyStyle() {
        // 微调入口的图标。原来没上色，深色下是黑的看不见。
        View tuneGlyph = findViewWithTag("tuneGlyph");
        if (tuneGlyph instanceof ImageView) {
            ((ImageView) tuneGlyph).setColorFilter(
                    SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null)
                            .color("muted", 0xFF666D60));
        }
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int bg = page.color("background", 0xFFF6F2E9);
        int fg = page.color("foreground", 0xFF0A251F);
        int muted = page.color("muted", 0xFF666D60);
        int surface = page.color("surface", 0xFFFFFCF3);
        int warm = page.color("accentSoft", 0xFFF6F0DC);
        int accent = page.color("accent", 0xFFC8EF6A);
        int accentOn = page.color("accentOn", 0xFF0A251F);
        int accentText = page.color("accentText", 0xFF567500);
        int border = page.color("borderColor", 0xFFDAD9CD);

        root.setBackgroundColor(bg);
        titleView.setTextColor(fg);
        saveView.setTextColor(accentText);

        View back = root.findViewWithTag("back");
        if (back != null) ((ImageView) back).setColorFilter(fg);

        // 预览卡
        GradientDrawable pvDraw = new GradientDrawable();
        pvDraw.setShape(GradientDrawable.RECTANGLE);
        pvDraw.setColor(bg);
        pvDraw.setCornerRadius(dp(PREVIEW_RADIUS));
        pvDraw.setStroke(dp(1), border);
        previewCard.setBackground(pvDraw);

        // 预览头像和文字
        for (String tag : new String[]{"previewAvatarIn", "previewAvatarOut"}) {
            View v = previewCard.findViewWithTag(tag);
            if (v == null) continue;
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.OVAL);
            d.setColor(tag.endsWith("Out") ? warm : surface);
            d.setStroke(dp(1), border);
            v.setBackground(d);
            ((TextView) v).setTextColor(tag.endsWith("Out") ? accentText : muted);
        }
        for (String tag : new String[]{"previewTextIn", "previewTextOut"}) {
            View v = previewCard.findViewWithTag(tag);
            if (v != null) ((TextView) v).setTextColor(fg);
        }

        // 预览按钮
        View pvPrimary = previewCard.findViewWithTag("previewPrimary");
        if (pvPrimary != null) {
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.RECTANGLE);
            d.setColor(accent);
            d.setCornerRadius(dp(PREVIEW_BTN_RADIUS));
            pvPrimary.setBackground(d);
            ((TextView) pvPrimary).setTextColor(accentOn);
        }
        View pvSecondary = previewCard.findViewWithTag("previewSecondary");
        if (pvSecondary != null) {
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.RECTANGLE);
            d.setColor(surface);
            d.setCornerRadius(dp(PREVIEW_BTN_RADIUS));
            d.setStroke(dp(1), border);
            pvSecondary.setBackground(d);
            ((TextView) pvSecondary).setTextColor(fg);
        }

        // 预设区标题
        sectionView.setTextColor(muted);

        // 预设色块
        for (int i = 0; i < PRESETS.length; i++) {
            View swatch = presetGrid.findViewWithTag("swatch:" + i);
            if (swatch == null) continue;
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.RECTANGLE);
            d.setColor(parseColor(PRESETS[i][1]));
            d.setCornerRadii(new float[]{
                    dp(CELL_RADIUS), dp(CELL_RADIUS), dp(CELL_RADIUS), dp(CELL_RADIUS),
                    0, 0, 0, 0});
            swatch.setBackground(d);

            View name = presetGrid.findViewWithTag("presetName:" + i);
            if (name != null) ((TextView) name).setTextColor(fg);
        }
        refreshPresetSelection();

        // 微调入口
        GradientDrawable tuneDraw = new GradientDrawable();
        tuneDraw.setShape(GradientDrawable.RECTANGLE);
        tuneDraw.setColor(surface);
        tuneDraw.setCornerRadius(dp(TUNE_RADIUS));
        tuneRow.setBackground(tuneDraw);

        View tuneIcon = tuneRow.findViewWithTag("tuneIcon");
        if (tuneIcon != null) {
            GradientDrawable d = new GradientDrawable();
            d.setShape(GradientDrawable.OVAL);
            d.setColor(warm);
            tuneIcon.setBackground(d);
        }
        tuneLabel.setTextColor(fg);
        View tuneArrow = tuneRow.findViewWithTag("tuneArrow");
        if (tuneArrow != null) ((ImageView) tuneArrow).setColorFilter(muted);

        // 当前微调卡
        GradientDrawable curDraw = new GradientDrawable();
        curDraw.setShape(GradientDrawable.RECTANGLE);
        curDraw.setColor(surface);
        curDraw.setCornerRadius(dp(CUR_RADIUS));
        currentCard.setBackground(curDraw);

        curTitle.setTextColor(fg);
        curCount.setTextColor(muted);

        GradientDrawable backupDraw = new GradientDrawable();
        backupDraw.setShape(GradientDrawable.RECTANGLE);
        backupDraw.setColor(accent);
        backupDraw.setCornerRadius(dp(BTN_RADIUS));
        backupBtn.setBackground(backupDraw);
        backupBtn.setTextColor(accentOn);

        GradientDrawable restoreDraw = new GradientDrawable();
        restoreDraw.setShape(GradientDrawable.RECTANGLE);
        restoreDraw.setColor(0xFFE8E5DC);
        restoreDraw.setCornerRadius(dp(BTN_RADIUS));
        restoreBtn.setBackground(restoreDraw);
        restoreBtn.setTextColor(fg);

        fileName.setTextColor(muted);
    }

    /** 把 "F6F2E9" 这样的十六进制字符串转成颜色。 */
    private static int parseColor(@NonNull String hex) {
        try {
            return (int) Long.parseLong("FF" + hex, 16);
        } catch (NumberFormatException e) {
            return 0xFFF6F2E9;
        }
    }

    private int dp(float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics()));
    }
}
