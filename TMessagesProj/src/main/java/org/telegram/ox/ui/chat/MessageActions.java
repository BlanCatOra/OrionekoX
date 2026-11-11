package org.telegram.ox.ui.chat;

import org.telegram.ox.ui.component.OxInput;
import android.app.AlertDialog;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.text.InputType;
import android.widget.EditText;
import android.widget.LinearLayout;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.telegram.ox.OxChatEntry;

import java.util.ArrayList;
import java.util.List;

/**
 * 消息操作：回复、复制、编辑、转发、删除。
 *
 * <p>每个操作都改 {@link OxChatEntry} 并回调，由调用方持久化。
 */
public final class MessageActions {

    /** 操作回调。 */
    public interface Callback {
        /** 消息被修改。 */
        void onChanged(@NonNull OxChatEntry entry);
        /** 消息被删除。 */
        void onDeleted(@NonNull String id);
        /** 要回复某条消息。 */
        void onReply(@NonNull OxChatEntry entry);
        /** 要转发某条消息。 */
        void onForward(@NonNull OxChatEntry entry);
    }

    private MessageActions() {
    }

    // ---------- 复制 ----------

    public static void copy(@NonNull Context context, @NonNull OxChatEntry entry) {
        ClipboardManager cm = (ClipboardManager)
                context.getSystemService(Context.CLIPBOARD_SERVICE);
        if (cm != null) {
            cm.setPrimaryClip(ClipData.newPlainText("message", entry.content));
        }
    }

    // ---------- 编辑 ----------

    /** 弹编辑框。 */
    public static void edit(@NonNull Context context, @NonNull OxChatEntry entry,
                            @NonNull Callback cb) {
        EditText input = OxInput.raw(context);
        input.setInputType(InputType.TYPE_CLASS_TEXT | InputType.TYPE_TEXT_FLAG_MULTI_LINE);
        input.setText(entry.content);
        input.setSelection(input.getText().length());
        input.setMinLines(3);
        input.setMaxLines(8);

        LinearLayout wrap = new LinearLayout(context);
        wrap.setPadding(dp(context, 20), dp(context, 8), dp(context, 20), 0);
        wrap.addView(input);

        if (!(context instanceof android.app.Activity)) return;
        org.telegram.ox.ui.component.OxDialog.editText(
                (android.app.Activity) context,
                "编辑消息", input, "保存",
                text -> {
                    String t = text.trim();
                    if (t.isEmpty() || t.equals(entry.content)) return;
                    entry.content = t;
                    entry.edited = true;
                    cb.onChanged(entry);
                });
    }

    // ---------- 删除 ----------

    public static void confirmDelete(@NonNull Context context, @NonNull OxChatEntry entry,
                                     boolean isLocalAgentChat, @NonNull Callback cb) {
        String message = "user".equals(entry.role) && entry.turnId != null
                ? "删除这条消息及其关联回复、工具记录。正在进行的回复会停止。"
                : ("reply".equals(entry.kind) || "reply_segment".equals(entry.kind))
                ? "删除这次完整回复及其切句分段。正在进行的回复会停止。"
                : "tool".equals(entry.kind) && entry.turnId != null
                ? "删除该回合的全部工具记录。正在进行的回复会停止。"
                : "从本地会话删除这条消息。正在进行的回复会停止。";

        if (!(context instanceof android.app.Activity)) return;
        // 删除是不可恢复的，用危险确认（红按钮）。
        org.telegram.ox.ui.component.OxDialog.confirm(
                (android.app.Activity) context,
                "删除消息", message, "删除",
                () -> {
                    String id = entry.id != null ? entry.id
                            : OxChatEntry.deriveId(entry.role, entry.ts, entry.content);
                    cb.onDeleted(id);
                }, true);
    }

    // ---------- 回复 / 转发 ----------

    public static void reply(@NonNull OxChatEntry entry, @NonNull Callback cb) {
        cb.onReply(entry);
    }

    public static void forward(@NonNull OxChatEntry entry, @NonNull Callback cb) {
        cb.onForward(entry);
    }

    // ---------- 反应 ----------

    /** 加一个反应。多个反应存 JSON 数组。 */
    public static void addReaction(@NonNull OxChatEntry entry, @NonNull String emoji,
                                   @NonNull Callback cb) {
        List<String> list = parseReactions(entry.reactions);
        if (!list.contains(emoji)) {
            list.add(emoji);
        }
        entry.reactions = toJson(list);
        // 兼容旧字段：只存第一个
        entry.reaction = list.isEmpty() ? null : list.get(0);
        cb.onChanged(entry);
    }

    /** 去掉一个反应。 */
    public static void removeReaction(@NonNull OxChatEntry entry, @NonNull String emoji,
                                      @NonNull Callback cb) {
        List<String> list = parseReactions(entry.reactions);
        list.remove(emoji);
        entry.reactions = toJson(list);
        entry.reaction = list.isEmpty() ? null : list.get(0);
        cb.onChanged(entry);
    }

    @NonNull
    public static List<String> parseReactions(@Nullable String json) {
        List<String> out = new ArrayList<>();
        if (json == null || json.isEmpty()) return out;
        try {
            org.json.JSONArray a = new org.json.JSONArray(json);
            for (int i = 0; i < a.length(); i++) {
                String s = a.optString(i, "");
                if (!s.isEmpty()) out.add(s);
            }
        } catch (Exception t) {
        org.telegram.ox.OxLog.e("MessageActions", "解析 JSON 失败", t);
        }
        return out;
    }

    @NonNull
    private static String toJson(@NonNull List<String> list) {
        org.json.JSONArray a = new org.json.JSONArray();
        for (String s : list) a.put(s);
        return a.toString();
    }

    // ---------- 标签 ----------

    /** 加标签。逗号分隔。 */
    public static void addTag(@NonNull OxChatEntry entry, @NonNull String tag,
                              @NonNull Callback cb) {
        List<String> list = parseTags(entry.tags);
        if (!list.contains(tag)) list.add(tag);
        entry.tags = String.join(",", list);
        cb.onChanged(entry);
    }

    @NonNull
    public static List<String> parseTags(@Nullable String csv) {
        List<String> out = new ArrayList<>();
        if (csv == null || csv.isEmpty()) return out;
        for (String s : csv.split(",")) {
            String t = s.trim();
            if (!t.isEmpty()) out.add(t);
        }
        return out;
    }

    private static int dp(@NonNull Context context, float v) {
        return Math.round(android.util.TypedValue.applyDimension(
                android.util.TypedValue.COMPLEX_UNIT_DIP, v,
                context.getResources().getDisplayMetrics()));
    }
}
