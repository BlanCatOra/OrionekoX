package org.telegram.ox.ui.chat;

import org.telegram.ox.ui.component.OxInput;
import android.content.Context;
import android.graphics.drawable.GradientDrawable;
import android.text.Editable;
import android.text.TextWatcher;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.EditText;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

import java.util.ArrayList;
import java.util.List;

/**
 * 会话内搜索：输入框 + 上下跳 + 命中数。
 *
 * <p>搜索是纯文本包含匹配，不区分大小写。命中位置通过回调交给列表滚动。
 */
public class OxChatSearch extends LinearLayout {

    /** 搜索回调。 */
    public interface OnSearch {
        /** 结果变了。 */
        void onResults(@NonNull List<Integer> positions, @NonNull String query);
        /** 跳到某个命中。 */
        void onJump(int position, int index, int total);
    }

    @NonNull private final EditText input;
    @NonNull private final TextView counter;
    @NonNull private final ImageView prev;
    @NonNull private final ImageView next;
    @NonNull private final ImageView close;

    @Nullable private OnSearch listener;
    @NonNull private final List<Integer> hits = new ArrayList<>();
    private int currentHit = -1;
    @NonNull private String query = "";

    public OxChatSearch(@NonNull Context context) {
        super(context);
        setOrientation(HORIZONTAL);
        setGravity(Gravity.CENTER_VERTICAL);
        setPadding(dp(12), dp(8), dp(12), dp(8));
        setVisibility(GONE);

        // 搜索图标
        ImageView icon = new ImageView(context);
        icon.setImageDrawable(tinted("search", 0xFF888888));
        LinearLayout.LayoutParams iconLp = new LinearLayout.LayoutParams(dp(20), dp(20));
        iconLp.rightMargin = dp(8);
        addView(icon, iconLp);

        // 输入框
        input = OxInput.raw(context);
        input.setHint("搜索消息…");
        input.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        input.setBackground(null);
        input.setSingleLine(true);
        input.setPadding(0, dp(4), 0, dp(4));
        addView(input, new LinearLayout.LayoutParams(0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

        // 命中数
        counter = new TextView(context);
        counter.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);
        counter.setPadding(dp(8), 0, dp(8), 0);
        addView(counter);

        // 上一个
        prev = new ImageView(context);
        prev.setPadding(dp(6), dp(6), dp(6), dp(6));
        prev.setMinimumWidth(dp(40));
        prev.setMinimumHeight(dp(40));
        addView(prev, new LinearLayout.LayoutParams(dp(36), dp(36)));

        // 下一个
        next = new ImageView(context);
        next.setPadding(dp(6), dp(6), dp(6), dp(6));
        next.setMinimumWidth(dp(40));
        next.setMinimumHeight(dp(40));
        addView(next, new LinearLayout.LayoutParams(dp(36), dp(36)));

        // 关闭
        close = new ImageView(context);
        close.setPadding(dp(6), dp(6), dp(6), dp(6));
        close.setMinimumWidth(dp(40));
        close.setMinimumHeight(dp(40));
        addView(close, new LinearLayout.LayoutParams(dp(36), dp(36)));

        // 事件
        input.addTextChangedListener(new TextWatcher() {
            @Override public void beforeTextChanged(CharSequence s, int a, int b, int c) {}
            @Override public void onTextChanged(CharSequence s, int a, int b, int c) {}
            @Override public void afterTextChanged(Editable s) {
                query = s.toString();
                if (listener != null) listener.onResults(hits, query);
            }
        });

        prev.setOnClickListener(v -> jump(-1));
        org.telegram.ox.ui.motion.OxMotion.press(prev);
        next.setOnClickListener(v -> jump(1));
        org.telegram.ox.ui.motion.OxMotion.press(next);
        close.setOnClickListener(v -> hide());
        org.telegram.ox.ui.motion.OxMotion.press(close);

        applyStyle();
    }

    public void setOnSearch(@Nullable OnSearch l) {
        listener = l;
    }

    /** 显示搜索栏。淡入 + 从上方 8dp 滑下。 */
    public void show() {
        org.telegram.ox.ui.motion.OxMotion.fadeSlideIn(this, -8f);
        input.requestFocus();
    }

    /** 隐藏并清空。淡出 + 往上 8dp。 */
    public void hide() {
        org.telegram.ox.ui.motion.OxMotion.fadeSlideOut(this, -8f);
        input.setText("");
        hits.clear();
        currentHit = -1;
        counter.setText("");
        if (listener != null) listener.onResults(hits, "");
    }

    public boolean isShowing() {
        return getVisibility() == VISIBLE;
    }

    @NonNull
    public String query() {
        return query;
    }

    /** 设置命中结果。 */
    public void setHits(@NonNull List<Integer> positions) {
        hits.clear();
        hits.addAll(positions);
        currentHit = hits.isEmpty() ? -1 : 0;
        updateCounter();
        if (currentHit >= 0 && listener != null) {
            listener.onJump(hits.get(currentHit), currentHit, hits.size());
        }
    }

    private void jump(int delta) {
        if (hits.isEmpty()) return;
        currentHit = (currentHit + delta + hits.size()) % hits.size();
        updateCounter();
        if (listener != null) {
            listener.onJump(hits.get(currentHit), currentHit, hits.size());
        }
    }

    private void updateCounter() {
        if (hits.isEmpty()) {
            counter.setText(query.isEmpty() ? "" : "0");
        } else {
            counter.setText((currentHit + 1) + "/" + hits.size());
        }
        prev.setImageDrawable(tinted("chevron-down", hits.isEmpty() ? 0xFFCCCCCC : 0xFF000000));
        next.setImageDrawable(tinted("chevron-down", hits.isEmpty() ? 0xFFCCCCCC : 0xFF000000));
    }

    private void applyStyle() {
        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int bg = page.color("surfaceRaised", 0xFFFFFFFF);
        int text = page.color("foreground", 0xFF000000);
        int secondary = page.color("secondary", 0xFF888888);
        int border = page.color("border", 0xFFEEEEEE);

        GradientDrawable d = new GradientDrawable();
        d.setShape(GradientDrawable.RECTANGLE);
        d.setColor(bg);
        d.setCornerRadius(dp(org.telegram.ox.ui.shell.OxDimens.R_CARD));
        d.setStroke(dp(1), border);
        setBackground(d);

        input.setTextColor(text);
        input.setHintTextColor(secondary);
        counter.setTextColor(secondary);

        close.setImageDrawable(tinted("close", secondary));
        updateCounter();
    }

    /** 纯文本搜索。 */
    @NonNull
    public static List<Integer> find(@NonNull List<ChatMessage> messages,
                                     @NonNull String query) {
        List<Integer> out = new ArrayList<>();
        if (query.isEmpty()) return out;
        String q = query.toLowerCase();
        for (int i = 0; i < messages.size(); i++) {
            String text = messages.get(i).text().toLowerCase();
            if (text.contains(q)) out.add(i);
        }
        return out;
    }

    @NonNull
    private OxIconDrawable tinted(@NonNull String name, int color) {
        OxIconDrawable d = new OxIconDrawable(OxIcons.get(name));
        d.tint(color);
        return d;
    }

    private int dp(float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics()));
    }
}
