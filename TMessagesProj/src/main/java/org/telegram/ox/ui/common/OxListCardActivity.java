package org.telegram.ox.ui.common;

import android.app.Activity;
import android.content.Context;
import android.content.Intent;
import android.os.Bundle;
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

import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.shell.OxInsets;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.util.ArrayList;
import java.util.List;

/**
 * 列表型卡片页。承载待办 / 便签 / 日记 / 纪念日 / 这周 五张卡片。
 *
 * <p>数据存本地 JSON，每张卡片一个文件。支持新增、编辑、删除、勾选完成。
 *
 * <pre>
 * adb shell am start -n &lt;pkg&gt;/org.telegram.ox.ui.common.OxListCardActivity \
 *     --es kind todo
 * </pre>
 */
public class OxListCardActivity extends org.telegram.ox.ui.shell.OxMaterialActivity {

    public static final String EXTRA_KIND = "kind";

    public static final String KIND_TODO = "todo";
    public static final String KIND_NOTES = "notes";
    public static final String KIND_DIARY = "diary";
    public static final String KIND_ANNIVERSARY = "anniversary";
    public static final String KIND_WEEK = "week";
    /** 记录：生活时间线。 */
    public static final String KIND_RECORD = "record";
    /** 信件：长文编辑，复用列表页。 */
    public static final String KIND_LETTER = "letter";

    private static final float HEADER_H = 52f;
    private static final float HEADER_PAD_H = 8f;
    private static final float HEADER_BTN = 44f;
    private static final float TITLE_SP = 17f;

    private static final float CARD_RADIUS = 16f;
    private static final float GROUP_MARGIN_H = 16f;
    private static final float ROW_PAD_H = 16f;
    private static final float ROW_MIN_H = 48f;
    private static final float ROW_SP = 14.5f;
    private static final float ROW_SUB_SP = 12.5f;

    @NonNull
    private String kind = KIND_TODO;

    @NonNull
    private LinearLayout content;

    /** 条目：标题 + 副标题 + 是否完成。 */
    /**
     * 一条生活记录。
     *
     * <p>各模块共用一个结构，但字段按模块语义使用：
     * <ul>
     *   <li>便签：title 正文、sub 摘要、color 颜色、pinned 置顶、archived 归档</li>
     *   <li>记录：title 标题、sub 正文、at 发生时间、tags 标签</li>
     *   <li>纪念日：title 名称、at 目标日期、repeat 重复规则</li>
     *   <li>这周：title 目标、at 计划日、done 完成</li>
     *   <li>信件：title 标题、sub 正文、status 草稿/待寄/已寄、at 定时送达</li>
     *   <li>日记：title 标题、sub 正文、at 创建时间、edited 编辑时间</li>
     * </ul>
     *
     * <p>不用「一个模块一个类」是因为它们都是「一条带时间的有序文本」，
     * 拆开会让存储、排序、搜索各写一遍。字段语义由 kind 决定。
     */
    private static final class Item {
        String id = "";
        String title = "";
        String sub = "";
        boolean done = false;
        /** 发生/计划/目标时间，毫秒；0 表示未设置。 */
        long at = 0;
        /** 创建时间，毫秒。 */
        long created = 0;
        /** 最后编辑时间，毫秒。 */
        long edited = 0;
        /** 便签颜色索引；其他模块忽略。 */
        int color = 0;
        /** 便签置顶。 */
        boolean pinned = false;
        /** 便签归档。 */
        boolean archived = false;
        /** 标签，逗号分隔。 */
        String tags = "";
        /** 信件状态：draft / queued / sent / received。 */
        String status = "";
        /** 重复规则：none / daily / weekly / monthly / yearly。 */
        String repeat = "none";
        /**
         * 附件路径列表，逗号分隔（L03）。
         *
         * <p>存的是应用私有目录下的绝对路径——外部 URI 是临时的，
         * 重启后读不到。空串表示没有附件。
         */
        String attachments = "";
        /**
         * 文字选区颜色标记（LB22）。
         *
         * <p>格式：{@code start:end:color} 用逗号分隔，例如
         * {@code 0:5:-3585,12:20:-16711681}。存偏移和颜色值，不存
         * Spannable——Spannable 不能序列化，重启就丢。
         *
         * <p>空串表示没有上色。
         */
        String spans = "";

        JSONObject toJson() {
            try {
                JSONObject o = new JSONObject()
                        .put("id", id)
                        .put("t", title)
                        .put("s", sub)
                        .put("d", done)
                        .put("at", at)
                        .put("c", created)
                        .put("e", edited)
                        .put("col", color)
                        .put("p", pinned)
                        .put("ar", archived);
                if (!tags.isEmpty()) o.put("tg", tags);
                if (!status.isEmpty()) o.put("st", status);
                if (!"none".equals(repeat)) o.put("rp", repeat);
                if (!attachments.isEmpty()) o.put("att", attachments);
                if (!spans.isEmpty()) o.put("sp", spans);
                return o;
            } catch (Exception e) {
                return new JSONObject();
            }
        }

        static Item fromJson(@NonNull JSONObject o) {
            Item i = new Item();
            i.id = o.optString("id", "");
            i.title = o.optString("t", "");
            i.sub = o.optString("s", "");
            i.done = o.optBoolean("d", false);
            i.at = o.optLong("at", 0);
            i.created = o.optLong("c", 0);
            i.edited = o.optLong("e", 0);
            i.color = o.optInt("col", 0);
            i.pinned = o.optBoolean("p", false);
            i.archived = o.optBoolean("ar", false);
            i.tags = o.optString("tg", "");
            i.status = o.optString("st", "");
            i.repeat = o.optString("rp", "none");
            i.attachments = o.optString("att", "");
            i.spans = o.optString("sp", "");
            return i;
        }

        /** 稳定 ID：没有就按创建时间生成，不随改名变化。 */
        @NonNull
        String stableId() {
            if (id == null || id.isEmpty()) {
                id = "i" + (created > 0 ? created : System.currentTimeMillis())
                        + Integer.toHexString(title.hashCode() & 0xFFFF);
            }
            return id;
        }
    }

    /**
     * 便签颜色档位。
     *
     * <p>六档对应长按菜单里的六个名字。索引 0 是「默认」，用皮肤 surface，
     * 其余用固定的浅色——便签是纸，纸的颜色不跟皮肤变。
     */
    private static final int[] NOTE_COLORS = {
            0,            // 默认：用皮肤 surface
            0xFFFFF6DC,   // 米黄
            0xFFE8F5E0,   // 浅绿
            0xFFE3F0FA,   // 浅蓝
            0xFFFBE8EF,   // 浅粉
            0xFFEDEDED,   // 浅灰
    };

    @NonNull
    private final List<Item> items = new ArrayList<>();
    /** 当前搜索关键词，空串表示不过滤（L03）。 */
    @NonNull private String query = "";
    /** 附件选择的请求码（L03）。 */
    private static final int REQ_ATTACH = 0x0A11;
    /** 附件选择待回填的目标（L03）。 */
    @Nullable private Item pendingAttachItem;
    @Nullable private String[] pendingAttachHolder;
    @Nullable private TextView pendingAttachLabel;

    @Override
    protected void onCreate(@Nullable Bundle b) {
        super.onCreate(b);
        loadSkinIfNeeded();

        String k = getIntent() == null ? null : getIntent().getStringExtra(EXTRA_KIND);
        if (k != null && !k.isEmpty()) kind = k;

        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);

        root.addView(buildHeader(), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, dp(HEADER_H)));

        ScrollView scroll = new ScrollView(this);
        scroll.setFillViewport(true);
        content = new LinearLayout(this);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(0, dp(20), 0, dp(112));
        scroll.addView(content, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        root.addView(scroll, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, 0, 1f));

        FrameLayout wrap = new FrameLayout(this);
        // 列表页的可选特效层（LeiBox）。
        //
        // 挂在 wrap 的 index 0（root 之下）：装饰在卡片背后，不挡点击、
        // 不进无障碍树、开关关着时 GONE。列表正文和卡片必须始终清晰。
        attachListEffect(wrap, "fold_open", "ox.effect.fold_open",
                () -> new org.telegram.ox.ui.shell.OxFoldOpenView(this));
        attachListEffect(wrap, "mist_transition", "ox.effect.mist_transition",
                () -> new org.telegram.ox.ui.shell.OxMistTransitionView(this));
        attachListEffect(wrap, "orbit_dots", "ox.effect.orbit_dots",
                () -> new org.telegram.ox.ui.shell.OxOrbitDotsView(this));
        attachListEffect(wrap, "selection_bloom", "ox.effect.selection_bloom",
                () -> new org.telegram.ox.ui.shell.OxSelectionBloomView(this));
        attachListEffect(wrap, "floating_palette", "ox.effect.floating_palette",
                () -> new org.telegram.ox.ui.shell.OxSelectionPaletteView(this));
        wrap.addView(root, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        // 右下角加号
        wrap.addView(buildFab(), new FrameLayout.LayoutParams(
                dp(56), dp(56), Gravity.END | Gravity.BOTTOM) {{
            rightMargin = dp(20);
            bottomMargin = dp(24);
        }});

        setContentView(wrap);
        listHost = wrap;
        OxInsets.edgeToEdge(this);
        OxInsets.applyTop(wrap);
        OxMotion.fadeSlideInX(wrap, OxMotion.PAGE_ENTER_DX);
        OxMotion.applyPageTransition(this);

        load();
        render();
        applyBarColors();
    }

    @NonNull
    private View buildHeader() {
        LinearLayout header = new LinearLayout(this);
        header.setOrientation(LinearLayout.HORIZONTAL);
        header.setGravity(Gravity.CENTER_VERTICAL);
        header.setPadding(dp(HEADER_PAD_H), 0, dp(HEADER_PAD_H), 0);

        ImageView back = new ImageView(this);
        back.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        back.setImageDrawable(new OxIconDrawable(OxIcons.get("back")));
        back.setTag("back");
        back.setBackground(null);
        back.setOnClickListener(v -> finish());
        OxMotion.press(back);
        header.addView(back, new LinearLayout.LayoutParams(dp(HEADER_BTN), dp(HEADER_BTN)));

        TextView title = new TextView(this);
        title.setText(titleOf(kind));
        title.setTextSize(TypedValue.COMPLEX_UNIT_SP, TITLE_SP);
        title.setTypeface(OxFonts.medium(this));
        title.setIncludeFontPadding(false);
        title.setGravity(Gravity.CENTER);
        title.setTag("title");
        header.addView(title, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        // 搜索按钮（L03）。
        //
        // 原来这里是空占位——列表页没有任何检索入口，记录攒多了只能
        // 一条条往下翻。L03 要求「可检索的生活时间线」。
        ImageView search = new ImageView(this);
        search.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        search.setImageDrawable(new OxIconDrawable(OxIcons.get("search")));
        search.setTag("search");
        search.setBackground(null);
        search.setContentDescription("搜索");
        search.setOnClickListener(v -> showSearch());
        OxMotion.press(search);
        header.addView(search, new LinearLayout.LayoutParams(dp(HEADER_BTN), dp(HEADER_BTN)));

        return header;
    }

    @NonNull
    private View buildFab() {
        FrameLayout fab = new FrameLayout(this);
        fab.setTag("fab");
        android.graphics.drawable.GradientDrawable bg =
                new android.graphics.drawable.GradientDrawable();
        bg.setShape(android.graphics.drawable.GradientDrawable.OVAL);
        bg.setColor(0xFFC8EF6A);
        fab.setBackground(bg);
        fab.setClickable(true);
        fab.setContentDescription("新建");
        fab.setFocusable(true);

        ImageView plus = new ImageView(this);
        plus.setScaleType(ImageView.ScaleType.CENTER_INSIDE);
        plus.setImageDrawable(new OxIconDrawable(OxIcons.get("plus")));
        plus.setTag("fabIcon");
        fab.addView(plus, new FrameLayout.LayoutParams(dp(22), dp(22), Gravity.CENTER));

        fab.setOnClickListener(v -> addItem());
        OxMotion.press(fab);
        return fab;
    }

    @NonNull
    private static String titleOf(@NonNull String kind) {
        switch (kind) {
            case KIND_NOTES: return "\u4fbf\u7b7e";
            case KIND_DIARY: return "\u65e5\u8bb0";
            case KIND_ANNIVERSARY: return "\u7eaa\u5ff5\u65e5";
            case KIND_WEEK: return "\u8fd9\u5468";
            case KIND_RECORD: return "\u8bb0\u5f55";
            case KIND_LETTER: return "\u4fe1\u4ef6";
            default: return "\u5f85\u529e";
        }
    }

    // ══════════════════════════════════════════════════════
    // 数据
    // ══════════════════════════════════════════════════════

    @NonNull
    private File dataFile() {
        return new File(getFilesDir(), "oxcards/" + kind + ".json");
    }

    private void load() {
        items.clear();
        File f = dataFile();
        if (!f.exists()) return;
        try {
            byte[] buf = new byte[(int) f.length()];
            FileInputStream in = new FileInputStream(f);
            int off = 0;
            while (off < buf.length) {
                int r = in.read(buf, off, buf.length - off);
                if (r < 0) break;
                off += r;
            }
            in.close();
            JSONArray arr = new JSONArray(new String(buf, 0, off, "UTF-8"));
            for (int i = 0; i < arr.length(); i++) {
                JSONObject o = arr.optJSONObject(i);
                if (o != null) items.add(Item.fromJson(o));
            }
        } catch (Throwable t) {
        org.telegram.ox.OxLog.ignorable("OxListCardActivity", "关闭资源失败不影响主流程", t);
        }
    }

    /**
     * 保存。
     *
     * <p>走后台线程：写文件不该阻塞 UI。
     * 先在主线程把 items 拍成 JSON 字符串（快），再把写盘丢后台。
     */
    private void save() {
        final JSONArray arr = new JSONArray();
        for (Item i : items) arr.put(i.toJson());
        final String json = arr.toString();
        final File f = dataFile();

        org.telegram.ox.OxIo.runAsync(() -> {
            File dir = f.getParentFile();
            if (dir != null && !dir.exists()) dir.mkdirs();
            FileOutputStream out = new FileOutputStream(f);
            out.write(json.getBytes("UTF-8"));
            out.close();
            return null;
        }, ignored -> {
            // 写失败时 OxIo 已经记了日志，这里只在必要时提示
        });
    }

    // ══════════════════════════════════════════════════════
    // 渲染
    // ══════════════════════════════════════════════════════

    /**
     * 请 Agent 回信（L04）。
     *
     * <p>把信件正文作为草稿带到聊天页——用户在那边确认后发出，Agent 的
     * 回复就是回信。不在这里直接调 Agent：那要管流式、工具轮次、取消，
     * 等于把聊天页的整套逻辑搬过来，两份实现迟早走偏。
     *
     * <p>没有可用的 Agent 时明确说，不静默失败。
     */
    /**
     * L04 / S08 / Q9=A：真实异步请求 Agent 生成书信回信并原子写入 letter.json 收件箱（received），
     * 支持取消、明确未配置提示与失败重试。
     */
    private static boolean hasUsableReplyBackend(@NonNull org.telegram.ox.OxAgent a) {
        if (!org.telegram.ox.OxHarnessAdapter.isLocalApi(a)) return true;
        String url = a.effectiveBaseUrl();
        if (url.isEmpty()) return false;
        if (url.startsWith("http://127.") || url.startsWith("http://localhost")
                || url.startsWith("http://192.168.") || url.startsWith("http://10.")) {
            return true;
        }
        return !a.effectiveApiKey().isEmpty();
    }

    private void askAgentToReply(@NonNull Item item) {
        org.telegram.ox.OxAgent pick = org.telegram.ox.OxAgentStore.resolveActiveAgent();
        if (pick == null || !hasUsableReplyBackend(pick)) {
            java.util.List<org.telegram.ox.OxAgent> agents = org.telegram.ox.OxAgentStore.listAgents();
            for (org.telegram.ox.OxAgent a : agents) {
                if (a != null && !a.archived && hasUsableReplyBackend(a)) {
                    pick = a;
                    break;
                }
            }
        }
        if (pick == null) {
            org.telegram.ox.ui.component.OxDialog.alert(this, "无法请求回信",
                    "当前没有可用的 Agent。请先在首页或设置中创建并配置 Agent。");
            return;
        }
        if (!hasUsableReplyBackend(pick)) {
            org.telegram.ox.ui.component.OxDialog.alert(this, "Agent 尚未配置模型凭据",
                    "当前选中的「" + (pick.name == null ? pick.id : pick.name)
                            + "」尚未配置可用的 API Key，无法生成真实回信。\n\n请先在设置或 Agent 配置中填写 Base URL 与 API Key。");
            return;
        }

        final org.telegram.ox.OxAgent agent = pick;
        final String agentLabel = (agent.name == null || agent.name.trim().isEmpty())
                ? agent.id : agent.name.trim();
        final String letterTitle = item.title == null ? "" : item.title.trim();
        final String letterBody = (item.sub == null || item.sub.trim().isEmpty())
                ? letterTitle : item.sub.trim();

        org.json.JSONArray msgs = new org.json.JSONArray();
        try {
            String sys = org.telegram.ox.OxPersonaModule.compose(agent.agentsMd, agent.persona);
            if (!sys.isEmpty()) {
                msgs.put(new org.json.JSONObject().put("role", "system").put("content", sys));
            }
            msgs.put(new org.json.JSONObject().put("role", "user").put("content",
                    "你收到了用户寄来的一封应用内信件。\n标题："
                            + (letterTitle.isEmpty() ? "（无标题）" : letterTitle)
                            + "\n正文：\n" + letterBody
                            + "\n\n请直接写一封真诚、自然的回信正文（不要输出多余解释）："));
        } catch (Throwable t) {
            org.telegram.ox.ui.component.OxDialog.toast(this, "构造信件请求失败");
            return;
        }

        TextView statusTv = new TextView(this);
        statusTv.setText("正在等待「" + agentLabel + "」写回信…");
        statusTv.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14f);
        statusTv.setTextColor(org.telegram.ox.ui.component.OxDialog.cardForeground(this));

        final org.telegram.ox.OxModelHub.Call[] callRef = new org.telegram.ox.OxModelHub.Call[1];
        final java.util.concurrent.atomic.AtomicBoolean done = new java.util.concurrent.atomic.AtomicBoolean(false);
        final android.app.Dialog[] dlgRef = new android.app.Dialog[1];

        dlgRef[0] = org.telegram.ox.ui.component.OxDialog.formDialogValidated(
                this,
                "请求 Agent 回信",
                statusTv,
                "取消请求",
                () -> {
                    done.set(true);
                    if (callRef[0] != null) callRef[0].cancel();
                    return true;
                },
                () -> {
                    done.set(true);
                    if (callRef[0] != null) callRef[0].cancel();
                });

        callRef[0] = org.telegram.ox.OxModelHub.completeRound(agent, msgs, false,
                new org.telegram.ox.OxModelHub.RoundCallback() {
                    @Override public void onDelta(String text) {}
                    @Override public void onRound(org.telegram.ox.OxModelHub.Round round) {
                        if (!done.compareAndSet(false, true)) return;
                        String replyText = round.content == null ? "" : round.content.trim();
                        String savedId = replyText.isEmpty() ? ""
                                : org.telegram.ox.OxLetterBox.appendReceivedReply(
                                        agentLabel, letterTitle, replyText);
                        runOnUiThread(() -> {
                            if (isFinishing() || isDestroyed()) return;
                            if (dlgRef[0] != null && dlgRef[0].isShowing()) dlgRef[0].dismiss();
                            if (savedId.isEmpty()) {
                                org.telegram.ox.ui.component.OxDialog.confirm(
                                        OxListCardActivity.this,
                                        "回信未完成",
                                        replyText.isEmpty() ? "模型返回了空内容，未写入收件箱。" : "回信写入磁盘失败，原信件已保留。",
                                        "重试",
                                        () -> askAgentToReply(item));
                                return;
                            }
                            if ("draft".equals(item.status)) {
                                item.status = "sent";
                                item.edited = System.currentTimeMillis();
                                save();
                            }
                            load();
                            render();
                            org.telegram.ox.ui.component.OxDialog.toast(
                                    OxListCardActivity.this, "已收到来自「" + agentLabel + "」的回信");
                        });
                    }
                    @Override public void onError(String message) {
                        if (!done.compareAndSet(false, true)) return;
                        runOnUiThread(() -> {
                            if (isFinishing() || isDestroyed()) return;
                            if (dlgRef[0] != null && dlgRef[0].isShowing()) dlgRef[0].dismiss();
                            org.telegram.ox.ui.component.OxDialog.confirm(
                                    OxListCardActivity.this,
                                    "请求回信失败",
                                    message == null || message.isEmpty() ? "网络或模型服务返回错误" : message,
                                    "重试",
                                    () -> askAgentToReply(item));
                        });
                    }
                });
    }

    /**
     * 周概览卡（L02）。
     *
     * <p>四块内容：
     * <ul>
     *   <li>本周目标——本周计划里未完成的项数</li>
     *   <li>按天安排——本周每天各几项（周一…周日）</li>
     *   <li>完成进度——已完成 / 总数，带百分比</li>
     *   <li>回顾——上周完成了几项（基于真实记录，不是编的）</li>
     * </ul>
     */
    @NonNull
    private View buildWeekOverview() {
        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        card.setPadding(dp(18), dp(16), dp(18), dp(16));
        android.graphics.drawable.GradientDrawable bg =
                new android.graphics.drawable.GradientDrawable();
        bg.setShape(android.graphics.drawable.GradientDrawable.RECTANGLE);
        bg.setColor(color("surface", 0xFFFFFDF7));
        bg.setCornerRadius(dp(CARD_RADIUS));
        card.setBackground(bg);
        card.setTag("ox.content.week");

        // 本周的起止（周一 00:00 到周日 23:59:59）。
        java.util.Calendar weekStart = java.util.Calendar.getInstance();
        weekStart.set(java.util.Calendar.HOUR_OF_DAY, 0);
        weekStart.set(java.util.Calendar.MINUTE, 0);
        weekStart.set(java.util.Calendar.SECOND, 0);
        weekStart.set(java.util.Calendar.MILLISECOND, 0);
        int dow = weekStart.get(java.util.Calendar.DAY_OF_WEEK);
        int back = (dow == java.util.Calendar.SUNDAY) ? 6 : dow - java.util.Calendar.MONDAY;
        weekStart.add(java.util.Calendar.DAY_OF_MONTH, -back);
        long startMs = weekStart.getTimeInMillis();
        long endMs = startMs + 7L * 24 * 60 * 60 * 1000;

        int total = 0, done = 0, pending = 0;
        int[] perDay = new int[7];
        for (Item it : items) {
            if (it.at < startMs || it.at >= endMs) continue;
            total++;
            if (it.done) done++; else pending++;
            java.util.Calendar c = java.util.Calendar.getInstance();
            c.setTimeInMillis(it.at);
            int d = c.get(java.util.Calendar.DAY_OF_WEEK);
            int idx = (d == java.util.Calendar.SUNDAY) ? 6 : d - java.util.Calendar.MONDAY;
            perDay[idx]++;
        }

        // 上周完成数（回顾）。
        long lastStart = startMs - 7L * 24 * 60 * 60 * 1000;
        int lastDone = 0, lastTotal = 0;
        for (Item it : items) {
            if (it.at < lastStart || it.at >= startMs) continue;
            lastTotal++;
            if (it.done) lastDone++;
        }

        // 标题行：本周 + 日期范围。
        TextView head = new TextView(this);
        java.text.SimpleDateFormat md = new java.text.SimpleDateFormat("M月d日",
                java.util.Locale.getDefault());
        head.setText("本周 · " + md.format(new java.util.Date(startMs))
                + " – " + md.format(new java.util.Date(endMs - 1)));
        head.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
        head.setTypeface(OxFonts.medium(this));
        head.setIncludeFontPadding(false);
        head.setTextColor(color("foreground", 0xFF0A251F));
        card.addView(head, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 完成进度：进度条 + 数字。
        LinearLayout progressRow = new LinearLayout(this);
        progressRow.setOrientation(LinearLayout.HORIZONTAL);
        progressRow.setGravity(Gravity.CENTER_VERTICAL);
        LinearLayout.LayoutParams prLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        prLp.topMargin = dp(12);

        android.widget.ProgressBar bar = new android.widget.ProgressBar(this, null,
                android.R.attr.progressBarStyleHorizontal);
        bar.setMax(Math.max(1, total));
        bar.setProgress(done);
        bar.setProgressTintList(android.content.res.ColorStateList.valueOf(
                color("accent", 0xFFC8EF6A)));
        bar.setProgressBackgroundTintList(android.content.res.ColorStateList.valueOf(
                SkinEngine.isDark() ? 0xFF3A3D42 : 0xFFE2E5E8));
        progressRow.addView(bar, new LinearLayout.LayoutParams(0,
                dp(8), 1f));

        TextView pct = new TextView(this);
        int percent = total == 0 ? 0 : Math.round(done * 100f / total);
        pct.setText(total == 0 ? "本周还没有安排" : done + "/" + total + " · " + percent + "%");
        pct.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13);
        pct.setTypeface(OxFonts.regular(this));
        pct.setIncludeFontPadding(false);
        pct.setTextColor(color("muted", 0xFF666D60));
        LinearLayout.LayoutParams pctLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.WRAP_CONTENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        pctLp.leftMargin = dp(10);
        progressRow.addView(pct, pctLp);
        card.addView(progressRow, prLp);

        // 按天安排：七个格子，写周一到周日各几项。
        LinearLayout days = new LinearLayout(this);
        days.setOrientation(LinearLayout.HORIZONTAL);
        LinearLayout.LayoutParams daysLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        daysLp.topMargin = dp(14);
        String[] labels = {"一", "二", "三", "四", "五", "六", "日"};
        for (int i = 0; i < 7; i++) {
            LinearLayout cell = new LinearLayout(this);
            cell.setOrientation(LinearLayout.VERTICAL);
            cell.setGravity(Gravity.CENTER);
            TextView d = new TextView(this);
            d.setText(labels[i]);
            d.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11);
            d.setTypeface(OxFonts.regular(this));
            d.setIncludeFontPadding(false);
            d.setTextColor(color("muted", 0xFF666D60));
            d.setGravity(Gravity.CENTER);
            cell.addView(d, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
            TextView n = new TextView(this);
            n.setText(perDay[i] == 0 ? "—" : String.valueOf(perDay[i]));
            n.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
            n.setTypeface(OxFonts.medium(this));
            n.setIncludeFontPadding(false);
            n.setTextColor(perDay[i] == 0
                    ? color("muted", 0xFF666D60) : color("foreground", 0xFF0A251F));
            n.setGravity(Gravity.CENTER);
            LinearLayout.LayoutParams nLp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            nLp.topMargin = dp(4);
            cell.addView(n, nLp);
            days.addView(cell, new LinearLayout.LayoutParams(0,
                    ViewGroup.LayoutParams.WRAP_CONTENT, 1f));
        }
        card.addView(days, daysLp);

        // 回顾：上周完成了几项。
        TextView review = new TextView(this);
        if (lastTotal == 0) {
            review.setText("上周没有记录。");
        } else {
            review.setText("上周完成 " + lastDone + " / " + lastTotal + " 项。");
        }
        review.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);
        review.setTypeface(OxFonts.regular(this));
        review.setIncludeFontPadding(false);
        review.setTextColor(color("muted", 0xFF666D60));
        LinearLayout.LayoutParams reviewLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        reviewLp.topMargin = dp(14);
        card.addView(review, reviewLp);

        LinearLayout.LayoutParams cardLp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        cardLp.leftMargin = dp(ROW_PAD_H);
        cardLp.rightMargin = dp(ROW_PAD_H);
        cardLp.bottomMargin = dp(14);
        card.setLayoutParams(cardLp);
        return card;
    }

    /**
     * 弹搜索框（L03）。
     *
     * <p>空词等于清除过滤。搜标题、正文、标签三处，不区分大小写。
     */
    private void showSearch() {
        org.telegram.ox.ui.component.OxDialog.prompt(this, "搜索", query, "搜索", text -> {
            query = text == null ? "" : text.trim();
            render();
        });
    }

    private void render() {
        content.removeAllViews();

        // 定时送达（L04）。
        //
        // 信件原来只有「改状态」手动切换——用户设了送达时间，到点了
        // 也不会自己寄出，得手动点。这里在每次渲染前检查一遍：状态是
        // queued 且 at 已过，就自动转 sent。
        //
        // 放在 render 开头而不是定时器里：列表页不是常驻的，用定时器
        // 会漏掉「应用没开时到点」的情况；渲染时补算反而不会漏。
        if (KIND_LETTER.equals(kind)) {
            long now = System.currentTimeMillis();
            boolean changed = false;
            for (Item it : items) {
                if ("queued".equals(it.status) && it.at > 0 && it.at <= now) {
                    it.status = "sent";
                    it.edited = now;
                    changed = true;
                }
            }
            if (changed) {
                sortItems();
                save();
            }
        }

        // 「这周」的周概览（L02）。
        //
        // 原来 KIND_WEEK 只是 KIND_TODO 的别名——同一个列表、同一套交互，
        // 没有周目标、没有按天安排、没有完成进度、没有回顾。「这周」和
        // 「待办」长得一模一样，用户不知道为什么要有两个。
        //
        // 这里加一块概览卡：本周目标（未完成项）、按天分布、完成进度、
        // 以及基于真实记录的回顾（上周完成了几项）。
        if (KIND_WEEK.equals(kind)) {
            content.addView(buildWeekOverview(), new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        }

        // 按搜索词过滤（L03）。空词不过滤。
        final List<Item> shown = new ArrayList<>();
        if (query.isEmpty()) {
            shown.addAll(items);
        } else {
            String q = query.toLowerCase(java.util.Locale.getDefault());
            for (Item it : items) {
                if (it.title != null && it.title.toLowerCase(java.util.Locale.getDefault()).contains(q)) {
                    shown.add(it);
                } else if (it.sub != null && it.sub.toLowerCase(java.util.Locale.getDefault()).contains(q)) {
                    shown.add(it);
                } else if (it.tags != null && it.tags.toLowerCase(java.util.Locale.getDefault()).contains(q)) {
                    shown.add(it);
                }
            }
        }

        if (shown.isEmpty() && !query.isEmpty()) {
            TextView none = new TextView(this);
            none.setText("没有匹配「" + query + "」的内容。");
            none.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
            none.setTypeface(OxFonts.regular(this));
            none.setIncludeFontPadding(false);
            none.setGravity(Gravity.CENTER);
            none.setTextColor(color("muted", 0xFF666D60));
            none.setPadding(0, dp(80), 0, 0);
            content.addView(none, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
            return;
        }

        if (items.isEmpty()) {
            TextView empty = new TextView(this);
            empty.setText("\u8fd8\u6ca1\u6709\u5185\u5bb9\u3002\u70b9\u53f3\u4e0b\u89d2\u7684 + \u6dfb\u52a0\u3002");
            empty.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
            empty.setTypeface(OxFonts.regular(this));
            empty.setIncludeFontPadding(false);
            empty.setGravity(Gravity.CENTER);
            empty.setTextColor(color("muted", 0xFF666D60));
            empty.setPadding(0, dp(80), 0, 0);
            content.addView(empty, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
            return;
        }

        LinearLayout card = new LinearLayout(this);
        card.setOrientation(LinearLayout.VERTICAL);
        android.graphics.drawable.GradientDrawable bg =
                new android.graphics.drawable.GradientDrawable();
        bg.setShape(android.graphics.drawable.GradientDrawable.RECTANGLE);
        // 便签且选了颜色时，卡片底色用便签色；否则用皮肤 surface。
        int cardColor = color("surface", 0xFFFFFDF7);
        if (KIND_NOTES.equals(kind) && shown.size() == 1
                && shown.get(0).color > 0 && shown.get(0).color < NOTE_COLORS.length) {
            cardColor = NOTE_COLORS[shown.get(0).color];
        }
        bg.setColor(cardColor);
        bg.setCornerRadius(dp(CARD_RADIUS));
        card.setBackground(bg);
        // 便签色：卡片底色换成便签色。
        //
        // 必须打 ox.content.* 标记：OxMaterialStyler 遍历视图树时会把
        // 中性色背景替换成材质层，浅绿 #E8F5E0 正好被判成中性色，
        // 颜色就被吃掉了（实测像素从 (232,245,224) 变成 (85,86,88)）。
        if (KIND_NOTES.equals(kind) && shown.size() == 1
                && shown.get(0).color > 0 && shown.get(0).color < NOTE_COLORS.length) {
            // 用 GradientDrawable 而不是 setBackgroundColor：后者会把
            // 圆角一起丢掉，卡片变成直角（实测）。
            android.graphics.drawable.GradientDrawable paper =
                    new android.graphics.drawable.GradientDrawable();
            paper.setShape(android.graphics.drawable.GradientDrawable.RECTANGLE);
            paper.setColor(NOTE_COLORS[shown.get(0).color]);
            paper.setCornerRadius(dp(CARD_RADIUS));
            card.setBackground(paper);
            // 打标记：OxMaterialStyler 会把中性色背景换成材质层，
            // 用户选的便签色不能被它改掉。
            card.setTag("ox.content.note");
        }

        for (int i = 0; i < shown.size(); i++) {
            if (i > 0) card.addView(divider());
            Item row = shown.get(i);
            // 索引必须是 items 里的原始位置，不是过滤后的位置。
            // 搜索状态下用过滤索引会让 editItem/删除命中错误的条目。
            final int idx = items.indexOf(row);
            // 显式 MATCH_PARENT：不传 LayoutParams 时 LinearLayout 用
            // WRAP_CONTENT，而内部 col 是 weight=1（宽 0），行宽会算成 0，
            // 背景色就画不出来。
            card.addView(buildRow(row, idx),
                    new LinearLayout.LayoutParams(
                            ViewGroup.LayoutParams.MATCH_PARENT,
                            ViewGroup.LayoutParams.WRAP_CONTENT));
        }

        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        lp.leftMargin = dp(GROUP_MARGIN_H);
        lp.rightMargin = dp(GROUP_MARGIN_H);
        content.addView(card, lp);
    }

    @NonNull
    private View buildRow(@NonNull Item item, int idx) {
        LinearLayout row = new LinearLayout(this);
        row.setOrientation(LinearLayout.HORIZONTAL);
        row.setGravity(Gravity.CENTER_VERTICAL);
        row.setPadding(dp(ROW_PAD_H), dp(12), dp(ROW_PAD_H), dp(12));
        row.setMinimumHeight(dp(ROW_MIN_H));
        row.setClickable(true);
        // 长按菜单要显式开启：setClickable 不会自动打开长按。
        row.setLongClickable(true);
        // F-09：列表行。
        row.setContentDescription("\u5217\u8868\u884c");
        row.setFocusable(true);

        // 勾选圈（只有待办显示）
        if (KIND_TODO.equals(kind)) {
            FrameLayout box = new FrameLayout(this);
            android.graphics.drawable.GradientDrawable bb =
                    new android.graphics.drawable.GradientDrawable();
            bb.setShape(android.graphics.drawable.GradientDrawable.OVAL);
            if (item.done) {
                bb.setColor(0xFFC8EF6A);
            } else {
                bb.setColor(0x00000000);
                bb.setStroke(dp(1.5f), color("muted", 0xFF666D60));
            }
            box.setBackground(bb);
            box.setClickable(true);
            box.setContentDescription("勾选框");
            box.setOnClickListener(v -> {
                item.done = !item.done;
                item.edited = System.currentTimeMillis();
                // 勾选后要重排：已完成的必须置后（K04）。
                // 原来只 save + render，顺序不变，已完成的还留在原位。
                sortItems();
                save();
                render();
            });
            LinearLayout.LayoutParams blp = new LinearLayout.LayoutParams(dp(20), dp(20));
            blp.rightMargin = dp(12);
            row.addView(box, blp);
        }

        LinearLayout col = new LinearLayout(this);
        col.setOrientation(LinearLayout.VERTICAL);

        // 便签选了浅色纸底时，文字必须换成深色。
        //
        // 皮肤 foreground 在深色主题下是白的，压在 #E8F5E0 上几乎看不见
        // （实测：白字在浅绿底上对比度约 1.1:1）。纸是浅色，字就得是深色，
        // 这跟皮肤深浅无关。
        boolean lightPaper = KIND_NOTES.equals(kind) && item.color > 0
                && item.color < NOTE_COLORS.length;
        int titleInk = lightPaper ? 0xFF1A1C19 : color("foreground", 0xFF0A251F);
        int metaInk = lightPaper ? 0xFF3F5A28 : color("accentText", 0xFF567500);
        int subInk = lightPaper ? 0xFF4A5147 : color("muted", 0xFF666D60);

        TextView t = new TextView(this);
        t.setText(item.title);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, ROW_SP);
        t.setTypeface(OxFonts.regular(this));
        t.setIncludeFontPadding(false);
        t.setTextColor(titleInk);
        if (item.done) {
            t.setPaintFlags(t.getPaintFlags() | android.graphics.Paint.STRIKE_THRU_TEXT_FLAG);
            t.setAlpha(0.5f);
        }
        col.addView(t, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 模块专属副标题：纪念日给倒计时、记录给时间、信件给状态。
        // 这些不是装饰——用户扫一眼列表就要知道「还有几天」「什么时候」。
        String meta = moduleMeta(item);
        if (!meta.isEmpty()) {
            TextView m = new TextView(this);
            m.setText(meta);
            m.setTextSize(TypedValue.COMPLEX_UNIT_SP, ROW_SUB_SP);
            m.setTypeface(OxFonts.medium(this));
            m.setIncludeFontPadding(false);
            m.setTextColor(metaInk);
            LinearLayout.LayoutParams mlp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            mlp.topMargin = dp(3);
            col.addView(m, mlp);
        }

        if (!item.sub.isEmpty()) {
            TextView s = new TextView(this);
            s.setText(item.sub);
            s.setTextSize(TypedValue.COMPLEX_UNIT_SP, ROW_SUB_SP);
            s.setTypeface(OxFonts.regular(this));
            s.setIncludeFontPadding(false);
            s.setTextColor(subInk);
            LinearLayout.LayoutParams slp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            slp.topMargin = dp(3);
            col.addView(s, slp);
        }

        row.addView(col, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        // 点行编辑，长按给模块专属操作
        row.setOnClickListener(v -> {
            // LB32：信件可选折纸展开。
            //
            // 只在信件上播，而且只播一次——用户点开是为了读信，不是为了
            // 看动画。播完照常进编辑器；中途点跳过就立刻进。
            if (KIND_LETTER.equals(kind)) playFoldOpen();
            editItem(idx);
        });
        row.setOnLongClickListener(v -> {
            showItemActions(item, idx);
            return true;
        });
        OxMotion.press(row);

        return row;
    }

    /**
     * 模块专属的一行元信息。
     *
     * <p>只显示真实计算出来的东西：倒计时按当前时间算，不写死；没有
     * 日期就不显示，不编一个「今天」。
     */
    @NonNull
    private String moduleMeta(@NonNull Item item) {
        if (KIND_ANNIVERSARY.equals(kind)) {
            if (item.at <= 0) return "";
            long days = daysFromToday(item.at);
            String base = formatDate(item.at);
            if (days > 0) return base + " · 还有 " + days + " 天";
            if (days == 0) return base + " · 就是今天";
            return base + " · 已过 " + (-days) + " 天";
        }
        if (KIND_DIARY.equals(kind)) {
            // 日记要作者、创建/编辑时间、字数（K02）。
            // 作者目前只有本地用户一种，写「我」；将来接多作者时改这里。
            StringBuilder sb = new StringBuilder("我");
            if (item.at > 0) sb.append(" · ").append(formatDate(item.at));
            if (item.edited > 0 && item.edited != item.created) {
                sb.append(" · 编辑于 ").append(formatDateTime(item.edited));
            }
            int chars = item.sub == null ? 0 : item.sub.replaceAll("\\s", "").length();
            sb.append(" · ").append(chars).append(" 字");
            return sb.toString();
        }
        if (KIND_RECORD.equals(kind)) {
            // 记录副标题带上附件数（L03）——时间线上一眼看到哪条有配图。
            String base = formatDate(item.at);
            if (item.attachments != null && !item.attachments.trim().isEmpty()) {
                int n = 0;
                for (String part : item.attachments.split(",")) {
                    if (!part.trim().isEmpty()) n++;
                }
                if (n > 0) return base + " · " + n + " 个附件";
            }
            return base;
        }
        if (KIND_LETTER.equals(kind)) {
            String label = letterStatusLabel(item.status);
            if (item.at > 0) return label + " · " + formatDate(item.at);
            return label;
        }
        if (KIND_TODO.equals(kind) || KIND_WEEK.equals(kind)) {
            if (item.at <= 0) return "";
            // 待办带时间（K03）：设了 15:30 就显示 15:30，不是只显示日期。
            // 整点 00:00 的只显示日期——那是「只设了哪天」的常见情况，
            // 补个 00:00 反而啰嗦。
            java.util.Calendar c = java.util.Calendar.getInstance();
            c.setTimeInMillis(item.at);
            boolean midnight = c.get(java.util.Calendar.HOUR_OF_DAY) == 0
                    && c.get(java.util.Calendar.MINUTE) == 0;
            return midnight ? formatDate(item.at) : formatDateTime(item.at);
        }
        if (KIND_NOTES.equals(kind)) {
            if (item.pinned) return "置顶";
            if (item.archived) return "已归档";
            return "";
        }
        return "";
    }

    /** 目标日期距今天几天；正数是未来。 */
    private static long daysFromToday(long target) {
        java.util.Calendar today = java.util.Calendar.getInstance();
        today.set(java.util.Calendar.HOUR_OF_DAY, 0);
        today.set(java.util.Calendar.MINUTE, 0);
        today.set(java.util.Calendar.SECOND, 0);
        today.set(java.util.Calendar.MILLISECOND, 0);
        java.util.Calendar t = java.util.Calendar.getInstance();
        t.setTimeInMillis(target);
        t.set(java.util.Calendar.HOUR_OF_DAY, 0);
        t.set(java.util.Calendar.MINUTE, 0);
        t.set(java.util.Calendar.SECOND, 0);
        t.set(java.util.Calendar.MILLISECOND, 0);
        long diff = t.getTimeInMillis() - today.getTimeInMillis();
        return Math.round(diff / 86400000.0);
    }

    /** 日期 + 时分。日记的编辑时间要精确到分钟。 */
    @NonNull
    private static String formatDateTime(long at) {
        return new java.text.SimpleDateFormat("yyyy-MM-dd HH:mm", java.util.Locale.getDefault())
                .format(new java.util.Date(at));
    }

    @NonNull
    private static String formatDate(long at) {
        return new java.text.SimpleDateFormat("yyyy-MM-dd", java.util.Locale.getDefault())
                .format(new java.util.Date(at));
    }

    @NonNull
    private static String letterStatusLabel(@NonNull String status) {
        switch (status) {
            case "draft": return "草稿";
            case "queued": return "待寄";
            case "sent": return "已寄";
            case "received": return "已收到";
            default: return "";
        }
    }

    /**
     * 长按操作菜单。
     *
     * <p>不同模块的操作不一样：便签要置顶/颜色/归档，纪念日要改日期/重复，
     * 信件要改状态。给同一套「删除」会漏掉各模块真正的业务动作。
     */
    private void showItemActions(@NonNull Item item, int idx) {
        java.util.List<String> labels = new java.util.ArrayList<>();
        java.util.List<Runnable> actions = new java.util.ArrayList<>();

        if (KIND_NOTES.equals(kind)) {
            labels.add(item.pinned ? "取消置顶" : "置顶");
            actions.add(() -> {
                item.pinned = !item.pinned;
                item.edited = System.currentTimeMillis();
                sortItems();
                save();
                render();
            });
            labels.add("换颜色");
            actions.add(() -> pickNoteColor(item));
            labels.add(item.archived ? "取消归档" : "归档");
            actions.add(() -> {
                item.archived = !item.archived;
                item.edited = System.currentTimeMillis();
                sortItems();
                save();
                render();
            });
        } else if (KIND_ANNIVERSARY.equals(kind)) {
            labels.add("改日期");
            actions.add(() -> pickDate(item));
            labels.add("改重复");
            actions.add(() -> pickRepeat(item));
        } else if (KIND_LETTER.equals(kind)) {
            labels.add("改状态");
            actions.add(() -> pickLetterStatus(item));
            // 请 Agent 回信（L04）。
            //
            // 信件原来只有「改状态」手动切换——没有 Agent 回信这条路。
            // 这里把信件正文作为草稿带到聊天页，用户在那边发出去，
            // Agent 的回复就是回信。不在列表页直接调 Agent：那要管
            // 流式、工具轮次、取消，等于把聊天页的整套逻辑搬过来。
            labels.add("请 Agent 回信");
            actions.add(() -> askAgentToReply(item));
        } else if (KIND_RECORD.equals(kind) || KIND_DIARY.equals(kind)
                || KIND_TODO.equals(kind) || KIND_WEEK.equals(kind)) {
            labels.add("改时间");
            actions.add(() -> pickDate(item));
        }

        labels.add("删除");
        actions.add(() -> OxDialog.confirm(this, "删除",
                "删除「" + item.title + "」？",
                "删除", () -> {
                    items.remove(idx);
                    save();
                    render();
                }, true));

        String[] items = labels.toArray(new String[0]);
        OxDialog.list(this, items, which -> {
            if (which >= 0 && which < actions.size()) actions.get(which).run();
        });
    }

    /** 便签颜色：六档，跟随皮肤强调色的深浅变体。 */
    private void pickNoteColor(@NonNull Item item) {
        String[] names = {"默认", "米黄", "浅绿", "浅蓝", "浅粉", "浅灰"};
        OxDialog.list(this, names, which -> {
            item.color = Math.max(0, which);
            item.edited = System.currentTimeMillis();
            save();
            render();
        });
    }

    /**
     * 改日期：先选日期，再选时间。
     *
     * <p>K03 要求「待办可设计划日期 / 时间」。原来只弹日期选择器，
     * 时间被写死成 00:00——用户想设「下午三点」做不到，只能设到天。
     * 现在日期选完接着弹时间选择器，两步都走完才写回。
     *
     * <p>取消时间选择时保留原时间（只改日期），不把用户已经选好的日期丢掉。
     */
    private void pickDate(@NonNull Item item) {
        java.util.Calendar c = java.util.Calendar.getInstance();
        if (item.at > 0) c.setTimeInMillis(item.at);
        final int oldHour = c.get(java.util.Calendar.HOUR_OF_DAY);
        final int oldMinute = c.get(java.util.Calendar.MINUTE);
        new android.app.DatePickerDialog(this, (view, year, month, day) -> {
            new android.app.TimePickerDialog(this, (tv, hour, minute) -> {
                java.util.Calendar picked = java.util.Calendar.getInstance();
                picked.set(year, month, day, hour, minute, 0);
                picked.set(java.util.Calendar.MILLISECOND, 0);
                item.at = picked.getTimeInMillis();
                item.edited = System.currentTimeMillis();
                sortItems();
                save();
                render();
            }, oldHour, oldMinute, true).show();
        }, c.get(java.util.Calendar.YEAR), c.get(java.util.Calendar.MONTH),
                c.get(java.util.Calendar.DAY_OF_MONTH)).show();
    }

    /** 改重复规则。 */
    private void pickRepeat(@NonNull Item item) {
        String[] keys = {"none", "daily", "weekly", "monthly", "yearly"};
        String[] names = {"不重复", "每天", "每周", "每月", "每年"};
        int current = 0;
        for (int i = 0; i < keys.length; i++) if (keys[i].equals(item.repeat)) current = i;
        OxDialog.list(this, names, which -> {
            if (which < 0 || which >= keys.length) return;
            item.repeat = keys[which];
            item.edited = System.currentTimeMillis();
            save();
            render();
        });
    }

    /** 改信件状态。 */
    private void pickLetterStatus(@NonNull Item item) {
        String[] keys = {"draft", "queued", "sent", "received"};
        String[] names = {"草稿", "待寄", "已寄", "已收到"};
        OxDialog.list(this, names, which -> {
            if (which < 0 || which >= keys.length) return;
            item.status = keys[which];
            item.edited = System.currentTimeMillis();
            sortItems();
            save();
            render();
        });
    }

    @NonNull
    private View divider() {
        View v = new View(this);
        v.setBackgroundColor(color("borderColor", 0xFFDAD9CD));
        LinearLayout.LayoutParams lp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, Math.max(1, dp(0.5f)));
        lp.leftMargin = dp(ROW_PAD_H);
        lp.rightMargin = dp(ROW_PAD_H);
        v.setLayoutParams(lp);
        return v;
    }

    // ══════════════════════════════════════════════════════
    // 增删改
    // ══════════════════════════════════════════════════════

    /**
     * 新建一条。
     *
     * <p>按模块语义填字段，不是所有模块都只写一个标题：
     * 便签要颜色、记录要发生时间、纪念日要日期和重复、信件要状态。
     */
    private void addItem() {
        // 日记和记录要标题 + 正文，走双字段；其余模块一行字就够。
        if (KIND_DIARY.equals(kind) || KIND_RECORD.equals(kind)) {
            Item fresh = new Item();
            fresh.created = System.currentTimeMillis();
            fresh.edited = fresh.created;
            fresh.at = fresh.created;
            fresh.stableId();
            // 只有真的保存了才进列表。先加再弹窗会在用户取消时留下空条目
            // （实测：列表里多出一行只有日期的空日记）。
            editWithBody(fresh, () -> {
                items.add(0, fresh);
                sortItems();
                save();
                render();
            });
            return;
        }
        OxDialog.prompt(this, "新建", "", text -> {
            if (text == null || text.trim().isEmpty()) return;
            Item i = new Item();
            i.title = text.trim();
            i.created = System.currentTimeMillis();
            i.edited = i.created;
            // 各模块的默认值：不填就是「现在」，用户可以再改。
            if (KIND_RECORD.equals(kind) || KIND_DIARY.equals(kind)) {
                i.at = i.created;
            } else if (KIND_ANNIVERSARY.equals(kind)) {
                i.at = i.created;
                i.repeat = "yearly";
            } else if (KIND_LETTER.equals(kind)) {
                i.status = "draft";
            }
            i.stableId();
            items.add(0, i);
            sortItems();
            save();
            render();
        });
    }

    /**
     * 编辑一条。
     *
     * <p>日记和记录有正文，必须给两个字段——只有一个标题的「日记」不是日记。
     * 其余模块只有一行文字，用单字段对话框就够。
     */
    /**
     * 播一次折纸展开（LB32）。
     *
     * <p>层是临时的：加进去、播完移除。不常驻——列表页滚动频繁，多一层
     * 全屏 View 白耗性能。
     */
    /** 列表页根容器；折纸展开层挂这里。 */
    @Nullable private FrameLayout listHost;

    private void playFoldOpen() {
        if (isFinishing() || isDestroyed()) return;
        if (!org.telegram.ox.ui.shell.OxEffect.shouldDraw("fold_open", true)) return;
        if (listHost == null) return;
        android.view.ViewGroup host = listHost;
        final org.telegram.ox.ui.shell.OxFoldOpenView fold =
                new org.telegram.ox.ui.shell.OxFoldOpenView(this);
        fold.setClickable(false);
        fold.setFocusable(false);
        fold.setImportantForAccessibility(
                android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO);
        host.addView(fold, new android.view.ViewGroup.LayoutParams(
                android.view.ViewGroup.LayoutParams.MATCH_PARENT,
                android.view.ViewGroup.LayoutParams.MATCH_PARENT));
        // 信件用撕封形态（LB10），拍立得用折纸（LB32）。
        fold.setTear(true);
        fold.setRunning(true);
        fold.play();
        fold.postDelayed(() -> {
            fold.skip();
            fold.setRunning(false);
            host.removeView(fold);
        }, 950);
    }

    /**
     * 把 span 列表编码成 {@code start:end:color} 逗号串（LB22）。
     *
     * <p>纯字符串运算，不碰 Spannable——Android 的 Spannable 在 JVM 单测里
     * 是 stub，一碰就挂。这样这段逻辑可以用单测钉死。
     */
    @NonNull
    static String encodeSpanTriples(@NonNull int[][] triples) {
        StringBuilder out = new StringBuilder();
        for (int[] t : triples) {
            if (t == null || t.length != 3) continue;
            if (t[1] <= t[0]) continue;
            if (out.length() > 0) out.append(',');
            out.append(t[0]).append(':').append(t[1]).append(':').append(t[2]);
        }
        return out.toString();
    }

    /**
     * 把 {@code start:end:color} 串解析成三元组（LB22）。
     *
     * <p>坏数据、越界偏移都跳过——正文可能被改短过，旧偏移不能硬套。
     * 返回的每个元素都是 {start, end, color}。
     */
    @NonNull
    static java.util.List<int[]> decodeSpanTriples(@Nullable String encoded, int textLength) {
        java.util.List<int[]> out = new java.util.ArrayList<>();
        if (encoded == null || encoded.isEmpty()) return out;
        for (String part : encoded.split(",")) {
            String[] bits = part.split(":");
            if (bits.length != 3) continue;
            try {
                int start = Integer.parseInt(bits[0]);
                int end = Integer.parseInt(bits[1]);
                int color = Integer.parseInt(bits[2]);
                if (start < 0 || end <= start || end > textLength) continue;
                out.add(new int[]{start, end, color});
            } catch (NumberFormatException ignored) {
                // 坏数据跳过，不让一条脏记录毁掉整段正文。
            }
        }
        return out;
    }

    /** 从文本里取出颜色 span，编码成串。 */
    @NonNull
    private static String encodeSpans(@Nullable CharSequence text) {
        if (!(text instanceof android.text.Spanned)) return "";
        android.text.Spanned sp = (android.text.Spanned) text;
        android.text.style.ForegroundColorSpan[] spans =
                sp.getSpans(0, sp.length(), android.text.style.ForegroundColorSpan.class);
        int[][] triples = new int[spans.length][];
        for (int i = 0; i < spans.length; i++) {
            triples[i] = new int[]{sp.getSpanStart(spans[i]), sp.getSpanEnd(spans[i]),
                    spans[i].getForegroundColor()};
        }
        return encodeSpanTriples(triples);
    }

    /** 把串还原成文本上的颜色 span。 */
    private static void decodeSpans(@Nullable CharSequence text, @Nullable String encoded) {
        if (!(text instanceof android.text.Spannable)) return;
        android.text.Spannable sp = (android.text.Spannable) text;
        for (int[] t : decodeSpanTriples(encoded, sp.length())) {
            sp.setSpan(new android.text.style.ForegroundColorSpan(t[2]),
                    t[0], t[1], android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
        }
    }

    private void editItem(int idx) {
        if (idx < 0 || idx >= items.size()) return;
        Item item = items.get(idx);
        if (KIND_DIARY.equals(kind) || KIND_RECORD.equals(kind)) {
            editWithBody(item, null);
            return;
        }
        OxDialog.prompt(this, "编辑", item.title, text -> {
            if (text == null) return;
            item.title = text.trim();
            item.edited = System.currentTimeMillis();
            save();
            render();
        });
    }

    /**
     * 标题 + 正文双字段编辑。
     *
     * <p>正文是多行输入框，高度按内容长；标题单行。保存时两个字段一起写，
     * 编辑时间同步更新。
     */
    private void editWithBody(@NonNull Item item, @Nullable Runnable onSaved) {
        LinearLayout box = new LinearLayout(this);
        box.setOrientation(LinearLayout.VERTICAL);
        int pad = dp(16);

        TextView titleLabel = new TextView(this);
        titleLabel.setText("标题");
        titleLabel.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f);
        titleLabel.setTypeface(OxFonts.medium(this));
        titleLabel.setIncludeFontPadding(false);
        titleLabel.setTextColor(color("muted", 0xFF666D60));
        box.addView(titleLabel, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        final android.widget.EditText titleField = new android.widget.EditText(this);
        titleField.setSingleLine(true);
        titleField.setText(item.title);
        titleField.setTextSize(TypedValue.COMPLEX_UNIT_SP, 16f);
        titleField.setTypeface(OxFonts.regular(this));
        titleField.setTextColor(org.telegram.ox.ui.component.OxDialog.cardForeground(this));
        titleField.setHint("给这一天起个名字");
        titleField.setHintTextColor(color("muted", 0xFF666D60));
        titleField.setPadding(0, dp(6), 0, dp(6));
        box.addView(titleField, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        TextView bodyLabel = new TextView(this);
        bodyLabel.setText("正文");
        bodyLabel.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f);
        bodyLabel.setTypeface(OxFonts.medium(this));
        bodyLabel.setIncludeFontPadding(false);
        bodyLabel.setTextColor(color("muted", 0xFF666D60));
        LinearLayout.LayoutParams blp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        blp.topMargin = dp(14);
        box.addView(bodyLabel, blp);

        final OxSelectionEditText bodyField = new OxSelectionEditText(this);
        bodyField.setSingleLine(false);
        bodyField.setGravity(Gravity.TOP | Gravity.START);
        bodyField.setInputType(android.text.InputType.TYPE_CLASS_TEXT
                | android.text.InputType.TYPE_TEXT_FLAG_MULTI_LINE);
        bodyField.setMinLines(4);
        // LB19：选区花朵反馈接真实文本选区。
        //
        // LB19：选区花朵反馈接真实文本选区。
        //
        // TextView.OnSelectionChangedListener 不是公开 API，所以用自定义
        // 子类重写 onSelectionChanged（protected，可以重写）。只读选区
        // 位置画花，不碰 EditText 自己的选区、复制、手柄——原生行为全保留。
        // 花朵层放进编辑框自己这一层，不是列表页。
        //
        // 原来挂在 listHost 上——编辑器是 Dialog，盖在列表页上面，花朵
        // 画在 Dialog 底下，用户看不到（实测截图里只有原生选区高亮）。
        // 现在用 FrameLayout 把正文和花朵叠在一起，花朵在正文之上。
        final org.telegram.ox.ui.shell.OxSelectionBloomView[] bloomHolder = {null};
        // 调色器引用要在 listener 之前声明——listener 里要用。
        final org.telegram.ox.ui.shell.OxSelectionPaletteView[] paletteHolder = {null};
        bodyField.setSelectionListener((int selStart, int selEnd) -> {
            // 花朵和调色器各自独立。
            //
            // 原来这里首行是 if (bloomHolder[0] == null) return——花朵开关
            // 关着时整段跳过，调色器的 showAt 永远执行不到（实测只有选区
            // 高亮，没有调色器）。两个效果互不依赖，谁开着谁工作。
            org.telegram.ox.ui.shell.OxSelectionBloomView bloom = bloomHolder[0];
            org.telegram.ox.ui.shell.OxSelectionPaletteView palette = paletteHolder[0];
            if (bloom == null && palette == null) return;

            if (selStart == selEnd) {
                if (bloom != null) bloom.clearSelection();
                if (palette != null) palette.hide();
                return;
            }
            android.text.Layout layout = bodyField.getLayout();
            if (layout == null) return;
            int start = Math.min(selStart, selEnd), end = Math.max(selStart, selEnd);
            int startLine = layout.getLineForOffset(start);
            int endLine = layout.getLineForOffset(end);
            float left = layout.getPrimaryHorizontal(start);
            float right = layout.getPrimaryHorizontal(end);
            float top = layout.getLineTop(startLine);
            float bottom = layout.getLineBottom(endLine);
            if (right < left) { float swap = left; left = right; right = swap; }
            if (bloom != null) bloom.setSelection(left, top, right, bottom);
            // 调色器浮在选区上方（锚点是选区左上角）。
            if (palette != null) {
                // 锚点钳制在正文区内，不让调色器跑出边界。
                android.view.ViewParent parent = palette.getParent();
                android.view.View host = parent instanceof android.view.View
                        ? (android.view.View) parent : bodyField;
                int hostW = host.getWidth(), hostH = host.getHeight();
                int pw = palette.getMeasuredWidth(), ph = palette.getMeasuredHeight();
                float px = Math.max(0, Math.min(left, hostW - pw));
                // 上方放不下就放选区下方——不然会盖住正文。
                float above = top - ph - dp(4);
                float py = above >= 0 ? above : bottom + dp(4);
                // 钳制在宿主范围内：超出会被父容器裁掉（实测只剩一条细线）。
                py = Math.max(0, Math.min(py, hostH - ph));
                // 用 margin 定位，不用 setX/setY。
                //
                // setX/setY 只改绘制偏移，布局位置还在原处——View 变 GONE
                // 时父容器按布局位置清，绘制偏移那块区域没人擦，于是留下
                // 一条青色残影（实测反复出现）。margin 改的是布局位置，
                // 绘制和清除用同一套坐标，不会有残影。
                android.view.ViewGroup.LayoutParams raw = palette.getLayoutParams();
                if (raw instanceof android.view.ViewGroup.MarginLayoutParams) {
                    android.view.ViewGroup.MarginLayoutParams mlp =
                            (android.view.ViewGroup.MarginLayoutParams) raw;
                    mlp.leftMargin = Math.round(px);
                    mlp.topMargin = Math.round(py);
                    palette.setLayoutParams(mlp);
                }
                palette.showAt(px, py);
            }
        });
        bodyField.setMaxLines(10);
        bodyField.setText(item.sub);
        // LB22：恢复上次存的选区颜色。
        decodeSpans(bodyField.getText(), item.spans);
        bodyField.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14.5f);
        bodyField.setTypeface(OxFonts.regular(this));
        // 用对话框卡片的正文色，不是页面 foreground。
        //
        // 编辑器是 OxDialog.form 的卡片（浅色 raised），而 color("foreground")
        // 走 SkinEngine 的页面色（深色主题下是 ffe7ecef 浅灰白）——两者撞色，
        // 正文几乎看不见（实测截图里正文是白底白字）。
        bodyField.setTextColor(org.telegram.ox.ui.component.OxDialog.cardForeground(this));
        bodyField.setHint("写点什么");
        bodyField.setHintTextColor(color("muted", 0xFF666D60));
        bodyField.setPadding(0, dp(6), 0, dp(6));
        // 正文 + 花朵叠一层。
        //
        // 花朵要跟着选区走，必须和正文在同一个坐标系里。FrameLayout 让
        // 两者叠在一起：正文在下、花朵在上，花朵不接触摸（setClickable
        // false），原生选区、复制、手柄全部照旧。
        android.widget.FrameLayout bodyStack = new android.widget.FrameLayout(this);
        bodyStack.addView(bodyField, new android.widget.FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        if (org.telegram.ox.ui.shell.OxEffect.shouldDraw("selection_bloom", true)) {
            org.telegram.ox.ui.shell.OxSelectionBloomView bloom =
                    new org.telegram.ox.ui.shell.OxSelectionBloomView(this);
            bloom.setClickable(false);
            bloom.setFocusable(false);
            bloom.setImportantForAccessibility(
                    android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            bloom.setRunning(true);
            bodyStack.addView(bloom, new android.widget.FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));
            bloomHolder[0] = bloom;
        }
        // LB22：选区浮动调色器。
        //
        // 和花朵同一层：选区出现时浮在选区上方，选色后给选中文字上色。
        // 调色器不接触摸背景（只有色块本身可点），不挡输入。
        // 用 enabled() 不用 shouldDraw()：后者还看减动效和 isShown()，
        // 而调色器是功能（选区上色），不是动效装饰——减动效用户也要能上色。
        if (org.telegram.ox.ui.shell.OxEffect.enabled("floating_palette")) {
            org.telegram.ox.ui.shell.OxSelectionPaletteView palette =
                    new org.telegram.ox.ui.shell.OxSelectionPaletteView(this);
            palette.setImportantForAccessibility(
                    android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            // WRAP_CONTENT：让 onMeasure 的调色器尺寸生效，再用 setX/setY
            // 定位。MATCH_PARENT 会把它撑满正文区，画在框内又被裁。
            bodyStack.addView(palette, new android.widget.FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.WRAP_CONTENT,
                    ViewGroup.LayoutParams.WRAP_CONTENT));
            paletteHolder[0] = palette;
            palette.setOnColor(color -> {
                int start = Math.min(bodyField.getSelectionStart(), bodyField.getSelectionEnd());
                int end = Math.max(bodyField.getSelectionStart(), bodyField.getSelectionEnd());
                if (start < 0 || end <= start) return;
                android.text.Editable text = bodyField.getText();
                if (text == null) return;
                // 先清掉这段已有的颜色 span，避免叠加。
                android.text.style.ForegroundColorSpan[] old =
                        text.getSpans(start, end, android.text.style.ForegroundColorSpan.class);
                for (android.text.style.ForegroundColorSpan span : old) text.removeSpan(span);
                text.setSpan(new android.text.style.ForegroundColorSpan(color),
                        start, end, android.text.Spanned.SPAN_EXCLUSIVE_EXCLUSIVE);
                // 设完 span 要让 EditText 重绘，否则颜色不显示。
                bodyField.invalidate();
                palette.hide();
            });
        }
        box.addView(bodyStack, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        // 附件（L03）。
        //
        // L03 要求「记录形成可检索的生活时间线，有发生时间、正文与附件」。
        // 原来只有标题和正文，没有附件——记录只能写字，配不了图。
        //
        // 附件存应用私有目录：外部 URI 是临时的，重启后读不到。
        TextView attachLabel = new TextView(this);
        attachLabel.setText("附件");
        attachLabel.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11.5f);
        attachLabel.setTypeface(OxFonts.medium(this));
        attachLabel.setIncludeFontPadding(false);
        attachLabel.setTextColor(color("muted", 0xFF666D60));
        LinearLayout.LayoutParams alp = new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
        alp.topMargin = dp(14);
        box.addView(attachLabel, alp);

        final TextView attachList = new TextView(this);
        attachList.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f);
        attachList.setTypeface(OxFonts.regular(this));
        attachList.setIncludeFontPadding(false);
        attachList.setTextColor(color("muted", 0xFF666D60));
        attachList.setPadding(0, dp(6), 0, dp(6));
        final String[] attachHolder = {item.attachments};
        attachList.setText(describeAttachments(attachHolder[0]));
        box.addView(attachList, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        TextView addAttach = new TextView(this);
        addAttach.setText("添加图片");
        addAttach.setTextSize(TypedValue.COMPLEX_UNIT_SP, 13f);
        addAttach.setTypeface(OxFonts.medium(this));
        addAttach.setIncludeFontPadding(false);
        addAttach.setTextColor(color("accent", 0xFF1F7A4C));
        addAttach.setPadding(0, dp(6), 0, dp(6));
        addAttach.setClickable(true);
        addAttach.setFocusable(true);
        addAttach.setContentDescription("添加图片附件");
        addAttach.setOnClickListener(v -> pickAttachment(item, attachHolder, attachList));
        box.addView(addAttach, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        box.setPadding(pad, dp(4), pad, 0);

        OxDialog.form(this, "编辑", box, "保存", () -> {
            String t = titleField.getText().toString().trim();
            String b = bodyField.getText().toString();
            // 标题空但正文有内容时，用正文首行当标题——不让用户白写。
            if (t.isEmpty() && !b.trim().isEmpty()) {
                String first = b.trim().split("\n", 2)[0];
                t = first.length() > 24 ? first.substring(0, 24) : first;
            }
            item.title = t;
            item.sub = b;
            item.attachments = attachHolder[0];
            // LB22：把选区颜色 span 存成可序列化的偏移+颜色串。
            // Spannable 本身不能序列化，重启就丢——所以存偏移。
            item.spans = encodeSpans(bodyField.getText());
            item.edited = System.currentTimeMillis();
            save();
            render();
            if (onSaved != null) onSaved.run();
        });
    }

    /**
     * 把流复制到文件（L03）。
     *
     * <p>抽成静态方法是为了能单测——原来这段逻辑嵌在 onActivityResult 里，
     * 只能靠真机选图验证，而模拟器的文件选择器导航不可靠。
     */
    static void copyToFile(@NonNull java.io.InputStream in, @NonNull java.io.File out)
            throws java.io.IOException {
        try (java.io.FileOutputStream fos = new java.io.FileOutputStream(out)) {
            byte[] buf = new byte[8192];
            int n;
            while ((n = in.read(buf)) > 0) fos.write(buf, 0, n);
            fos.flush();
        }
    }

    /**
     * 把新附件路径拼到已有列表后面（L03）。
     *
     * <p>空列表直接返回新路径，不产生前导逗号——前导逗号会让
     * describeAttachments 数出多余的空项。
     */
    @NonNull
    static String appendAttachment(@Nullable String current, @NonNull String path) {
        if (current == null || current.trim().isEmpty()) return path;
        return current + "," + path;
    }

    /**
     * 附件描述文字（L03）。空表示没有附件。
     *
     * <p>X-05：改成包私有 static，让测试直接调真实实现——
     * 原来测试复制了一份计数逻辑自己测，重构出问题测不出来。
     */
    @NonNull
    static String describeAttachments(@NonNull String raw) {
        if (raw == null || raw.trim().isEmpty()) return "还没有附件。";
        int n = 0;
        for (String part : raw.split(",")) {
            if (!part.trim().isEmpty()) n++;
        }
        return n == 0 ? "还没有附件。" : n + " 个附件";
    }

    /** 选图片作为附件（L03）。 */
    private void pickAttachment(@NonNull Item item, @NonNull String[] holder,
                                @NonNull TextView label) {
        try {
            android.content.Intent i = new android.content.Intent(
                    android.content.Intent.ACTION_OPEN_DOCUMENT);
            i.addCategory(android.content.Intent.CATEGORY_OPENABLE);
            i.setType("image/*");
            startActivityForResult(i, REQ_ATTACH);
            pendingAttachItem = item;
            pendingAttachHolder = holder;
            pendingAttachLabel = label;
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxListCard", "打开相册失败", t);
            org.telegram.ox.ui.component.OxDialog.toast(this, "打不开相册");
        }
    }

    /** 附件选择结果：复制到私有目录再记路径。 */
    @Override
    protected void onActivityResult(int req, int res, @Nullable android.content.Intent data) {
        super.onActivityResult(req, res, data);
        if (req != REQ_ATTACH) return;
        if (res != RESULT_OK || data == null || data.getData() == null) return;
        if (pendingAttachHolder == null) return;
        android.net.Uri uri = data.getData();
        try {
            java.io.File dir = new java.io.File(getFilesDir(), "oxattach");
            if (!dir.exists() && !dir.mkdirs()) {
                org.telegram.ox.ui.component.OxDialog.toast(this, "建不了附件目录");
                return;
            }
            String name = "a" + System.currentTimeMillis() + ".jpg";
            java.io.File out = new java.io.File(dir, name);
            java.io.InputStream in = getContentResolver().openInputStream(uri);
            if (in == null) {
                org.telegram.ox.ui.component.OxDialog.toast(this, "读不到这张图");
                return;
            }
            try {
                copyToFile(in, out);
            } finally {
                try { in.close(); } catch (Throwable ignored) { }
            }
            pendingAttachHolder[0] = appendAttachment(pendingAttachHolder[0], out.getAbsolutePath());
            if (pendingAttachLabel != null) {
                pendingAttachLabel.setText(describeAttachments(pendingAttachHolder[0]));
            }
            org.telegram.ox.ui.component.OxDialog.toast(this, "已添加附件");
        } catch (Throwable t) {
            org.telegram.ox.OxLog.w("OxListCard", "保存附件失败", t);
            org.telegram.ox.ui.component.OxDialog.toast(this, "保存失败：" + t.getMessage());
        }
    }

    /**
     * 排序规则按模块分：
     * <ul>
     *   <li>便签：置顶优先，然后按编辑时间倒序；归档的排最后</li>
     *   <li>记录/日记：按发生时间倒序</li>
     *   <li>纪念日：按目标日期升序（最近的在前）</li>
     *   <li>待办/这周：未完成在前，然后按计划时间</li>
     *   <li>信件：草稿在前，然后按送达时间</li>
     * </ul>
     *
     * <p>排序必须稳定：同一批数据每次渲染顺序一致，否则用户会觉得列表在跳。
     */
    private void sortItems() {
        java.util.Collections.sort(items, (a, b) -> {
            if (KIND_NOTES.equals(kind)) {
                if (a.archived != b.archived) return a.archived ? 1 : -1;
                if (a.pinned != b.pinned) return a.pinned ? -1 : 1;
                return Long.compare(b.edited > 0 ? b.edited : b.created,
                        a.edited > 0 ? a.edited : a.created);
            }
            if (KIND_RECORD.equals(kind) || KIND_DIARY.equals(kind)) {
                return Long.compare(b.at, a.at);
            }
            if (KIND_ANNIVERSARY.equals(kind)) {
                return Long.compare(a.at, b.at);
            }
            if (KIND_LETTER.equals(kind)) {
                int ra = "draft".equals(a.status) ? 0 : 1;
                int rb = "draft".equals(b.status) ? 0 : 1;
                if (ra != rb) return ra - rb;
                return Long.compare(a.at, b.at);
            }
            // 待办 / 这周
            if (a.done != b.done) return a.done ? 1 : -1;
            return Long.compare(a.at, b.at);
        });
    }

    // ══════════════════════════════════════════════════════
    // 杂项
    // ══════════════════════════════════════════════════════

    private int color(@NonNull String key, int fallback) {
        try {
            ResolvedStyle page = SkinEngine.resolve("page", null,
                    SkinEngine.STATE_DEFAULT, null);
            return page.color(key, fallback);
        } catch (Throwable t) {
            return fallback;
        }
    }

    private int dp(float v) {
        return Math.round(v * getResources().getDisplayMetrics().density);
    }

    private void applyBarColors() {
        int bg = color("background", 0xFFF6F2E9);
        getWindow().setStatusBarColor(bg);
        getWindow().setNavigationBarColor(bg);
        getWindow().getDecorView().setBackgroundColor(bg);
        if (android.os.Build.VERSION.SDK_INT < 30) return;
        try {
            android.view.WindowInsetsController c = getWindow().getInsetsController();
            if (c == null) return;
            int mask = android.view.WindowInsetsController.APPEARANCE_LIGHT_STATUS_BARS
                    | android.view.WindowInsetsController.APPEARANCE_LIGHT_NAVIGATION_BARS;
            boolean dark;
            try {
                dark = SkinEngine.isDark();
            } catch (Throwable t) {
                dark = false;
            }
            c.setSystemBarsAppearance(dark ? 0 : mask, mask);
        } catch (Throwable t) {
        org.telegram.ox.OxLog.ignorable("OxListCardActivity", "低版本系统不支持该 API", t);
        }
    }

    private void loadSkinIfNeeded() {
        try {
            org.telegram.ox.ui.skin.SkinStore store =
                    new org.telegram.ox.ui.skin.SkinStore(getFilesDir());
            org.telegram.ox.ui.skin.SkinDocument saved =
                    store.loadCurrent(org.telegram.ox.ui.skin.SkinDocument.TARGET_OXUI);
            if (saved != null) {
                SkinEngine.setDocument(saved, saved.tokens, saved.isDark());
                return;
            }
        } catch (Throwable t) {
        org.telegram.ox.OxLog.w("OxListCardActivity", "操作失败", t);
        }
        if (SkinEngine.document() != null) return;
        try {
            java.io.InputStream in = getAssets().open("oxskin/all-skins.json");
            byte[] buf = new byte[in.available()];
            int read = in.read(buf);
            in.close();
            JSONObject all = new JSONObject(new String(buf, 0, read, "UTF-8"));
            JSONObject first = all.optJSONObject("qingmo-light");
            if (first != null) {
                org.telegram.ox.ui.skin.SkinDocument doc =
                        org.telegram.ox.ui.skin.SkinDocument.fromJson(first);
                SkinEngine.setDocument(doc, doc.tokens, doc.isDark());
            }
        } catch (Exception t) {
        org.telegram.ox.OxLog.e("OxListCardActivity", "解析 JSON 失败", t);
        }
    }

    @NonNull
    public static Intent intentFor(@NonNull Context ctx, @NonNull String kind) {
        Intent i = new Intent(ctx, OxListCardActivity.class);
        i.putExtra(EXTRA_KIND, kind);
        return i;
    }

    /**
     * 挂一层列表页特效（LeiBox）。
     *
     * <p>跟其他页面同一套规则：复用、不接收触摸、不进无障碍树、
     * 开关关着时 GONE。列表页额外一条：特效只做背景，卡片和正文必须
     * 始终清晰可读、可点。
     */
    private void attachListEffect(@NonNull android.view.ViewGroup wrap,
                                  @NonNull String effectId,
                                  @NonNull String tag,
                                  @NonNull java.util.function.Supplier<android.view.View> factory) {
        android.view.View layer = wrap.findViewWithTag(tag);
        if (layer == null) {
            layer = factory.get();
            layer.setTag(tag);
            layer.setClickable(false);
            layer.setFocusable(false);
            layer.setImportantForAccessibility(android.view.View.IMPORTANT_FOR_ACCESSIBILITY_NO);
            wrap.addView(layer, 0, new FrameLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT));
        }
        // Activity 没有 isShown()，用「页面还活着」判断可见性。
        boolean visible = !isFinishing() && !isDestroyed();
        boolean on = org.telegram.ox.ui.shell.OxEffect.shouldDraw(effectId, visible);
        layer.setVisibility(on ? android.view.View.VISIBLE : android.view.View.GONE);
    }
}
