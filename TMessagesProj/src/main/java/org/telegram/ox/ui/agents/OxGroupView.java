package org.telegram.ox.ui.agents;

import android.content.Context;
import android.graphics.drawable.GradientDrawable;
import android.util.TypedValue;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.ui.component.OxButton;
import org.telegram.ox.ui.skin.ResolvedStyle;
import org.telegram.ox.ui.skin.SkinEngine;

import java.util.ArrayList;
import java.util.List;

public class OxGroupView extends FrameLayout {

    /** 一个成员。 */
    public static final class Member {
        public final String id;
        public final String name;
        public final boolean isAgent;

        public Member(@NonNull String id, @NonNull String name, boolean isAgent) {
            this.id = id;
            this.name = name;
            this.isAgent = isAgent;
        }
    }

    /** 回调。 */
    public interface OnAction {
        void onAction(@NonNull String action, @Nullable Member member);
    }

    @NonNull private final ScrollView scroll;
    @NonNull private final LinearLayout content;
    @NonNull private final List<Member> members = new ArrayList<>();

    @Nullable private OnAction listener;
    @NonNull private String groupName = "本地群";
    @Nullable private String lastAgentReply;

    public OxGroupView(@NonNull Context context) {
        super(context);

        scroll = new ScrollView(context);
        content = new LinearLayout(context);
        content.setOrientation(LinearLayout.VERTICAL);
        content.setPadding(0, 0, 0, dp(32));
        scroll.addView(content, new ViewGroup.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        addView(scroll, new LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.MATCH_PARENT));

        rebuild();
    }

    public void setOnAction(@Nullable OnAction l) {
        listener = l;
    }

    public void setGroupName(@NonNull String name) {
        groupName = name;
        rebuild();
    }

    public void setMembers(@NonNull List<Member> list) {
        members.clear();
        members.addAll(list);
        rebuild();
    }

    /** 加一个 Agent 成员。 */
    public void addAgent(@NonNull String id, @NonNull String name) {
        members.add(new Member(id, name, true));
        rebuild();
    }

    /** 记录 Agent 回复，证明它真的在群里说话了。 */
    public void setLastAgentReply(@Nullable String reply) {
        lastAgentReply = reply;
        rebuild();
    }

    public void onSkinChanged() {
        rebuild();
    }

    // ---------- 重建 ----------

    private void rebuild() {
        content.removeAllViews();

        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        setBackgroundColor(page.color("background", 0xFFFFFFFF));

        content.addView(header());
        content.addView(memberList());
        content.addView(addAgentButton());
        content.addView(agentReplyBlock());
    }

    @NonNull
    private View header() {
        LinearLayout wrap = new LinearLayout(getContext());
        wrap.setOrientation(LinearLayout.VERTICAL);
        wrap.setPadding(dp(16), dp(16), dp(16), dp(8));

        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int text = page.color("foreground", 0xFF000000);
        int secondary = page.color("secondary", 0xFF888888);

        TextView title = new TextView(getContext());
        title.setText(groupName);
        title.setTextSize(TypedValue.COMPLEX_UNIT_SP, 20);
        title.setTextColor(text);
        wrap.addView(title);

        TextView sub = new TextView(getContext());
        sub.setText(members.size() + " 个成员");
        sub.setTextSize(TypedValue.COMPLEX_UNIT_SP, 12);
        sub.setTextColor(secondary);
        sub.setPadding(0, dp(4), 0, 0);
        wrap.addView(sub);

        return wrap;
    }

    @NonNull
    private View memberList() {
        LinearLayout col = new LinearLayout(getContext());
        col.setOrientation(LinearLayout.VERTICAL);
        col.setPadding(dp(16), 0, dp(16), 0);

        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int text = page.color("foreground", 0xFF000000);
        int secondary = page.color("secondary", 0xFF888888);

        for (Member m : members) {
            LinearLayout row = new LinearLayout(getContext());
            row.setOrientation(LinearLayout.HORIZONTAL);
            row.setGravity(Gravity.CENTER_VERTICAL);
            row.setPadding(0, dp(10), 0, dp(10));
            row.setMinimumHeight(dp(56));
            row.setClickable(true);
            // F-09：群组行。
            row.setContentDescription("\u7fa4\u7ec4");
            row.setTag(org.telegram.ox.R.id.ox_component, "member." + m.id);

            // 头像
            TextView avatar = new TextView(getContext());
            avatar.setText(m.name.isEmpty() ? "?" : m.name.substring(0, 1));
            avatar.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
            avatar.setGravity(Gravity.CENTER);
            ResolvedStyle av = SkinEngine.resolve("avatar", null, SkinEngine.STATE_DEFAULT, null);
            GradientDrawable ad = new GradientDrawable();
            ad.setShape(GradientDrawable.OVAL);
            ad.setColor(av.color("background", 0xFFEEEEEE));
            avatar.setBackground(ad);
            avatar.setTextColor(av.color("foreground", 0xFF000000));
            LinearLayout.LayoutParams avLp = new LinearLayout.LayoutParams(dp(36), dp(36));
            avLp.rightMargin = dp(12);
            row.addView(avatar, avLp);

            // 名字 + 类型
            LinearLayout colText = new LinearLayout(getContext());
            colText.setOrientation(LinearLayout.VERTICAL);

            TextView name = new TextView(getContext());
            name.setText(m.name);
            name.setTextSize(TypedValue.COMPLEX_UNIT_SP, 15);
            name.setTextColor(text);
            colText.addView(name);

            TextView kind = new TextView(getContext());
            kind.setText(m.isAgent ? "Agent" : "用户");
            kind.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11);
            kind.setTextColor(secondary);
            colText.addView(kind);

            row.addView(colText, new LinearLayout.LayoutParams(
                    0, ViewGroup.LayoutParams.WRAP_CONTENT, 1f));

            final Member fm = m;
            row.setOnClickListener(v -> {
                if (listener != null) listener.onAction("member", fm);
            });
            org.telegram.ox.ui.motion.OxMotion.press(row);

            col.addView(row);

            View div = new View(getContext());
            div.setBackgroundColor(page.color("divider", 0xFFEEEEEE));
            col.addView(div, new LinearLayout.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT, dp(1)));
        }

        return col;
    }

    @NonNull
    private View addAgentButton() {
        OxButton btn = new OxButton(getContext(), OxButton.ID_SECONDARY);
        btn.setText("拉 Agent 进群");
        LinearLayout wrap = new LinearLayout(getContext());
        wrap.setPadding(dp(16), dp(16), dp(16), dp(8));
        wrap.addView(btn.view(), new LinearLayout.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT, ViewGroup.LayoutParams.WRAP_CONTENT));
        btn.view().setOnClickListener(v -> {
            if (listener != null) listener.onAction("addAgent", null);
        });
        org.telegram.ox.ui.motion.OxMotion.press(btn.view());
        return wrap;
    }

    /** Agent 回复区：证明它真的在群里说话。 */
    @NonNull
    private View agentReplyBlock() {
        LinearLayout wrap = new LinearLayout(getContext());
        wrap.setOrientation(LinearLayout.VERTICAL);
        wrap.setPadding(dp(16), dp(8), dp(16), dp(16));

        ResolvedStyle page = SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null);
        int secondary = page.color("secondary", 0xFF888888);

        TextView label = new TextView(getContext());
        label.setText("群内 Agent 回复");
        label.setTextSize(TypedValue.COMPLEX_UNIT_SP, 11);
        label.setTextColor(secondary);
        wrap.addView(label);

        TextView reply = new TextView(getContext());
        reply.setText(lastAgentReply == null ? "（还没有 Agent 在群里说过话）" : lastAgentReply);
        reply.setTextSize(TypedValue.COMPLEX_UNIT_SP, 14);
        reply.setTextColor(page.color("foreground", 0xFF000000));
        reply.setPadding(0, dp(6), 0, 0);
        wrap.addView(reply);

        return wrap;
    }

    private int dp(float v) {
        return Math.round(TypedValue.applyDimension(
                TypedValue.COMPLEX_UNIT_DIP, v, getResources().getDisplayMetrics()));
    }
}
