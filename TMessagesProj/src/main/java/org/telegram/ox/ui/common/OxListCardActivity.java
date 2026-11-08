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
    private static final class Item {
        String title = "";
        String sub = "";
        boolean done = false;

        JSONObject toJson() {
            try {
                return new JSONObject().put("t", title).put("s", sub).put("d", done);
            } catch (Exception e) {
                return new JSONObject();
            }
        }

        static Item fromJson(@NonNull JSONObject o) {
            Item i = new Item();
            i.title = o.optString("t", "");
            i.sub = o.optString("s", "");
            i.done = o.optBoolean("d", false);
            return i;
        }
    }

    @NonNull
    private final List<Item> items = new ArrayList<>();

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
        wrap.addView(root, new FrameLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        // 右下角加号
        wrap.addView(buildFab(), new FrameLayout.LayoutParams(
                dp(56), dp(56), Gravity.END | Gravity.BOTTOM) {{
            rightMargin = dp(20);
            bottomMargin = dp(24);
        }});

        setContentView(wrap);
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

        View spacer = new View(this);
        header.addView(spacer, new LinearLayout.LayoutParams(dp(HEADER_BTN), dp(HEADER_BTN)));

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

    private void render() {
        content.removeAllViews();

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
        bg.setColor(color("surface", 0xFFFFFDF7));
        bg.setCornerRadius(dp(CARD_RADIUS));
        card.setBackground(bg);

        for (int i = 0; i < items.size(); i++) {
            if (i > 0) card.addView(divider());
            final int idx = i;
            card.addView(buildRow(items.get(i), idx));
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
        row.setContentDescription("列表项");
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
                save();
                render();
            });
            LinearLayout.LayoutParams blp = new LinearLayout.LayoutParams(dp(20), dp(20));
            blp.rightMargin = dp(12);
            row.addView(box, blp);
        }

        LinearLayout col = new LinearLayout(this);
        col.setOrientation(LinearLayout.VERTICAL);

        TextView t = new TextView(this);
        t.setText(item.title);
        t.setTextSize(TypedValue.COMPLEX_UNIT_SP, ROW_SP);
        t.setTypeface(OxFonts.regular(this));
        t.setIncludeFontPadding(false);
        t.setTextColor(color("foreground", 0xFF0A251F));
        if (item.done) {
            t.setPaintFlags(t.getPaintFlags() | android.graphics.Paint.STRIKE_THRU_TEXT_FLAG);
            t.setAlpha(0.5f);
        }
        col.addView(t, new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));

        if (!item.sub.isEmpty()) {
            TextView s = new TextView(this);
            s.setText(item.sub);
            s.setTextSize(TypedValue.COMPLEX_UNIT_SP, ROW_SUB_SP);
            s.setTypeface(OxFonts.regular(this));
            s.setIncludeFontPadding(false);
            s.setTextColor(color("muted", 0xFF666D60));
            LinearLayout.LayoutParams slp = new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT);
            slp.topMargin = dp(3);
            col.addView(s, slp);
        }

        row.addView(col, new LinearLayout.LayoutParams(
                0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        // 点行编辑，长按删除
        row.setOnClickListener(v -> editItem(idx));
        row.setOnLongClickListener(v -> {
            OxDialog.confirm(this, "\u5220\u9664",
                    "\u5220\u9664\u300c" + item.title + "\u300d\uff1f",
                    "\u5220\u9664", () -> {
                        items.remove(idx);
                        save();
                        render();
                    }, true);
            return true;
        });
        OxMotion.press(row);

        return row;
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

    private void addItem() {
        OxDialog.prompt(this, "\u65b0\u5efa", "", text -> {
            if (text == null || text.trim().isEmpty()) return;
            Item i = new Item();
            i.title = text.trim();
            items.add(0, i);
            save();
            render();
        });
    }

    private void editItem(int idx) {
        if (idx < 0 || idx >= items.size()) return;
        Item item = items.get(idx);
        OxDialog.prompt(this, "\u7f16\u8f91", item.title, text -> {
            if (text == null) return;
            item.title = text.trim();
            save();
            render();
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
}
