package org.telegram.ox.ui.chat;

import android.content.Context;
import android.view.View;
import android.view.ViewGroup;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import androidx.recyclerview.widget.DiffUtil;
import androidx.recyclerview.widget.RecyclerView;


import java.util.ArrayList;
import java.util.List;

/**
 * 消息列表适配器。{@code RecyclerListView} + 稳定 id + {@code DiffUtil}。
 *
 * <p>架构决策 D4：
 * <ul>
 *   <li>每种消息类型一个 view type</li>
 *   <li>每条消息的已解析样式按 {@code (消息 id, 皮肤版本号)} 缓存</li>
 *   <li>皮肤改了只让缓存失效、{@code notifyItemRangeChanged}，不重建列表</li>
 *   <li>全量历史分页加载，不再截 80 条</li>
 * </ul>
 *
 * <p>这个适配器只画气泡和头像，不含长按菜单（C2 的 {@code OxChatFragment} 负责）。
 */
public class ChatAdapter extends RecyclerView.Adapter<ChatAdapter.Holder> {

    /** 消息点击回调。 */
    public interface OnMessageClick {
        void onClick(@NonNull ChatMessage msg, @NonNull View anchor);
    }

    /** 消息长按回调。 */
    public interface OnMessageLongClick {
        void onLongClick(@NonNull ChatMessage msg, @NonNull View anchor);
    }

    @NonNull private final List<ChatMessage> items = new ArrayList<>();
    private final java.util.Map<String,Boolean> expandedRows=new java.util.HashMap<>();
    @Nullable private String dialogId;
    /** M4.3：折叠动画开始通知，用于冻结材质背景、避免整页反复重采样。 */
    @Nullable private Runnable onFoldStarted;

    void setOnFoldStarted(@Nullable Runnable l) {
        this.onFoldStarted = l;
    }

    @Nullable private OnMessageClick clickListener;
    @Nullable private OnMessageLongClick longClickListener;
    @Nullable private MessageRow.OnNameClick nameClickListener;

    /** 头像是否独立成列（3-3 模式）。默认 false，走 3-7。 */
    private boolean avatarInColumn;

    /** 纯文本模式（3-4）：无竖线无头像。 */
    private boolean plainMode;

    void saveExpanded(android.os.Bundle state){
        android.os.Bundle saved=new android.os.Bundle();
        for(java.util.Map.Entry<String,Boolean> row:expandedRows.entrySet())saved.putBoolean(row.getKey(),row.getValue());
        state.putBundle("ox.chat.expanded",saved);
    }
    void restoreExpanded(android.os.Bundle state){
        android.os.Bundle saved=state.getBundle("ox.chat.expanded");
        if(saved!=null)for(String id:saved.keySet())expandedRows.put(id,saved.getBoolean(id));
    }

    public void setDialogId(@Nullable String id) {
        this.dialogId = id;
    }

    public void setOnMessageClick(@Nullable OnMessageClick l) {
        this.clickListener = l;
    }

    public void setOnMessageLongClick(@Nullable OnMessageLongClick l) {
        this.longClickListener = l;
    }

    /** F-04：点助手名。 */
    public void setOnNameClick(@Nullable MessageRow.OnNameClick l) {
        this.nameClickListener = l;
    }

    /** 切换成 3-3 的布局：头像独立成列。 */
    public void setAvatarInColumn(boolean inColumn) {
        this.avatarInColumn = inColumn;
        notifyItemRangeChanged(0, items.size());
    }

    /** 切换成 3-4 的布局：纯文本。 */
    public void setPlainMode(boolean plain) {
        this.plainMode = plain;
        notifyItemRangeChanged(0, items.size());
    }

    // ---------- 数据 ----------

    /**
     * 换全部数据，用 DiffUtil 算差异。
     *
     * <p>不调 {@code notifyDataSetChanged()}，因为那会让列表失去动画和滚动位置。
     */
    public void submit(@NonNull List<ChatMessage> next) {
        DiffUtil.DiffResult diff = DiffUtil.calculateDiff(new Diff(items, next), true);
        items.clear();
        items.addAll(next);
        java.util.Set<String> retained=new java.util.HashSet<>();
        for(ChatMessage item:next)retained.add(item.id);
        expandedRows.keySet().retainAll(retained);
        diff.dispatchUpdatesTo(this);
    }

    /** 追加一页历史（往前插）。 */
    public void prepend(@NonNull List<ChatMessage> older) {
        if (older.isEmpty()) return;
        items.addAll(0, older);
        notifyItemRangeInserted(0, older.size());
    }

    /** 追加一条新消息（往后加）。 */
    public void append(@NonNull ChatMessage msg) {
        items.add(msg);
        notifyItemInserted(items.size() - 1);
    }

    /** 皮肤变了：只让样式失效，不重建列表。 */
    public void onSkinChanged() {
        if (items.isEmpty()) return;
        notifyItemRangeChanged(0, items.size(), PAYLOAD_STYLE);
    }

    /** 样式变更的 payload。 */
    public static final Object PAYLOAD_STYLE = new Object();

    @NonNull
    public List<ChatMessage> items() {
        return items;
    }

    public int count() {
        return items.size();
    }

    // ---------- RecyclerView ----------

    @Override
    public int getItemCount() {
        return items.size();
    }

    @Override
    public int getItemViewType(int position) {
        return items.get(position).kind.ordinal();
    }

    @Override
    public long getItemId(int position) {
        return items.get(position).id.hashCode();
    }

    @NonNull
    @Override
    public Holder onCreateViewHolder(@NonNull ViewGroup parent, int viewType) {
        MessageRow row = new MessageRow(parent.getContext());
        // 行必须铺满列表宽度：头像/时间靠右（出向）、竖线贴右、正文靠右都依赖整行宽度。
        // 不给 LayoutParams 时 RecyclerView 会退回 wrap_content，整行缩成正文宽度，
        // 出向消息的时间被裁到屏幕外（左边缘只剩半截「19:50」）。
        row.setLayoutParams(new RecyclerView.LayoutParams(
                ViewGroup.LayoutParams.MATCH_PARENT,
                ViewGroup.LayoutParams.WRAP_CONTENT));
        row.setAvatarInColumn(avatarInColumn);
        row.setPlainMode(plainMode);
        row.setLongPress((msg, anchor) -> {
            if (longClickListener != null) longClickListener.onLongClick(msg, anchor);
        });
        row.setNameClick((msg, anchor) -> {
            if (nameClickListener != null) nameClickListener.onNameClick(msg, anchor);
        });
        row.setOnExpandChanged(() -> {
            String id=row.boundId();
            if (id == null) return;
            boolean now = row.isExpanded();
            expandedRows.put(id, now);
            // M4.3：折叠是带动画的布局变化，期间冻结背景可避免每帧重录整张底图。
            if (onFoldStarted != null) onFoldStarted.run();
            // M4.1：单展开——同一个列表里只留一个展开的组，其余静默收起。
            if (now) collapseOtherRows(id);
        });
        return new Holder(row);
    }

    /** M4.1：把除 keepId 之外已展开的行收起。 */
    private void collapseOtherRows(@NonNull String keepId) {
        if (expandedRows.isEmpty()) return;
        java.util.List<String> toCollapse = new java.util.ArrayList<>();
        for (java.util.Map.Entry<String, Boolean> e : expandedRows.entrySet()) {
            if (!keepId.equals(e.getKey()) && Boolean.TRUE.equals(e.getValue())) {
                toCollapse.add(e.getKey());
            }
        }
        if (toCollapse.isEmpty()) return;
        for (String id : toCollapse) expandedRows.put(id, false);
        for (int i = 0; i < items.size(); i++) {
            if (toCollapse.contains(items.get(i).id)) notifyItemChanged(i);
        }
    }

    @Override
    public void onBindViewHolder(@NonNull Holder holder, int position) {
        ChatMessage item=items.get(position);
        // 2026-11-12（UI-14）：把 adapter 的 dialogId 补进 scope。
        //
        // 之前 dialogId 只写不读（死字段），三处调用点设了都没用。
        // 现在 bind 时用它覆盖 scope 的 dialogId，会话级作用域
        // （scopes.dialog）才能真正命中。
        if (dialogId != null && !dialogId.isEmpty()) {
            item = item.withDialogId(dialogId);
        }
        holder.row.bind(item,expandedRows.get(item.id));

        // 新到的消息滑入 + 淡入。只对最后一条做，滚动时重绑不重播。
        if (position == items.size() - 1 && position >= animatedUpTo) {
            animatedUpTo = items.size();
            org.telegram.ox.ui.motion.OxMotion.fadeSlideIn(
                    holder.row, org.telegram.ox.ui.motion.OxMotion.MSG_ENTER_DY);
        }
    }

    /** 已经播过入场动画的位置。滚动重绑不重播。 */
    private int animatedUpTo = -1;

    @Override
    public void onBindViewHolder(@NonNull Holder holder, int position, @NonNull List<Object> payloads) {
        if (payloads.contains(PAYLOAD_STYLE)) {
            holder.row.reapplyStyle();
        } else {
            super.onBindViewHolder(holder, position, payloads);
        }
    }

    @Override
    public void onViewRecycled(@NonNull Holder holder) {
        holder.row.release();
        super.onViewRecycled(holder);
    }

    static final class Holder extends RecyclerView.ViewHolder {
        final MessageRow row;

        Holder(@NonNull MessageRow r) {
            super(r);
            this.row = r;
        }
    }

    /** Diff 回调。 */
    private static final class Diff extends DiffUtil.Callback {
        @NonNull private final List<ChatMessage> oldList;
        @NonNull private final List<ChatMessage> newList;

        Diff(@NonNull List<ChatMessage> o, @NonNull List<ChatMessage> n) {
            oldList = new ArrayList<>(o);
            newList = n;
        }

        @Override
        public int getOldListSize() {
            return oldList.size();
        }

        @Override
        public int getNewListSize() {
            return newList.size();
        }

        @Override
        public boolean areItemsTheSame(int o, int n) {
            return oldList.get(o).id.equals(newList.get(n).id);
        }

        @Override
        public boolean areContentsTheSame(int o, int n) {
            ChatMessage a = oldList.get(o);
            ChatMessage b = newList.get(n);
            return a.text().equals(b.text())
                    && a.kind == b.kind
                    && a.entry.edited == b.entry.edited
                    && java.util.Objects.equals(a.entry.imagePath,b.entry.imagePath)
                    && java.util.Objects.equals(a.entry.filePath,b.entry.filePath)
                    && java.util.Objects.equals(a.entry.fileName,b.entry.fileName)
                    && java.util.Objects.equals(a.entry.payload,b.entry.payload)
                    && java.util.Objects.equals(a.entry.contextMessage,b.entry.contextMessage)
                    && java.util.Objects.equals(a.flatTitle,b.flatTitle)
                    && java.util.Objects.equals(a.flatBody,b.flatBody)
                    && java.util.Objects.equals(a.flatCode,b.flatCode)
                    && java.util.Objects.equals(a.entry.delivery,b.entry.delivery);
        }
    }
}
