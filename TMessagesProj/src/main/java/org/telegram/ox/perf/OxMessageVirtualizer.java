package org.telegram.ox.perf;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.util.ArrayList;
import java.util.Collections;
import java.util.LinkedHashSet;
import java.util.List;
import java.util.Locale;
import java.util.Set;

/**
 * P7-6：L1 前端虚拟化——游标分页 + 内存窗口 + 折叠 + 流式只更新最后一条。
 *
 * <p><b>四条</b>：
 * <ol>
 *   <li>会话消息游标分页，每次 <b>30-50 条</b></li>
 *   <li>内存窗口 <b>150-200 条</b>，滑远释放</li>
 *   <li>思考与工具调用卡片<b>默认折叠，同时最多展开 1 张</b></li>
 *   <li>流式输出<b>只更新最后一条</b>，不全量重排</li>
 * </ol>
 *
 * <p><b>为什么这些逻辑抽出来</b>：RecyclerView / Adapter 是 Android 依赖，
 * 纯 JVM 测不了。这里管「窗口该保留哪些、折叠状态、流式更新范围」。
 */
public final class OxMessageVirtualizer {

    private OxMessageVirtualizer() {}

    /** 每页条数（P7-6：30-50）。默认 40。 */
    public static final int PAGE_SIZE = 40;
    /** 每页最小条数。 */
    public static final int PAGE_SIZE_MIN = 30;
    /** 每页最大条数。 */
    public static final int PAGE_SIZE_MAX = 50;

    /** 内存窗口条数（P7-6：150-200）。默认 180。 */
    public static final int MEMORY_WINDOW = 180;
    /** 窗口最小条数。 */
    public static final int MEMORY_WINDOW_MIN = 150;
    /** 窗口最大条数。 */
    public static final int MEMORY_WINDOW_MAX = 200;

    /** 一条消息的轻量表示（只放虚拟化需要的字段）。 */
    public static final class Item {
        public final long id;
        /** 类型：text / thinking / tool_call。 */
        @NonNull public final String kind;
        /** 折叠状态（只对 thinking / tool_call 有意义）。 */
        public boolean collapsed;

        public Item(long id, @NonNull String kind) {
            this.id = id;
            this.kind = kind;
            // P7-6：思考与工具调用卡片默认折叠
            this.collapsed = isCollapsible(kind);
        }

        /** 可折叠吗。 */
        public static boolean isCollapsible(@Nullable String kind) {
            return "thinking".equals(kind) || "tool_call".equals(kind);
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("id", id);
                o.put("kind", kind);
                o.put("collapsed", collapsed);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    // ---------- 游标分页 ----------

    /** 一页。 */
    public static final class Page {
        @NonNull public final List<Item> items;
        /** 下一页游标（最后一条 id）；没有更多为 0。 */
        public final long nextCursor;
        /** 还有更多吗。 */
        public final boolean hasMore;

        Page(@NonNull List<Item> items, long nextCursor, boolean hasMore) {
            this.items = Collections.unmodifiableList(new ArrayList<>(items));
            this.nextCursor = nextCursor;
            this.hasMore = hasMore;
        }

        public int size() {
            return items.size();
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("next_cursor", nextCursor);
                o.put("has_more", hasMore);
                o.put("size", items.size());
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }
    }

    /**
     * 从全量列表里取一页。
     *
     * <p>游标分页：{@code cursor} 是上一页最后一条的 id，
     * 0 表示从最新开始。
     *
     * @param all    全量（按时间升序）
     * @param cursor 游标
     * @param size   每页条数
     * @return 一页
     */
    @NonNull
    public static Page page(@NonNull List<Item> all, long cursor, int size) {
        int n = clampPageSize(size);
        if (all.isEmpty()) return new Page(new ArrayList<>(), 0, false);

        // 找游标位置
        int end = all.size();
        if (cursor > 0) {
            for (int i = all.size() - 1; i >= 0; i--) {
                if (all.get(i).id == cursor) {
                    end = i;
                    break;
                }
            }
        }
        int start = Math.max(0, end - n);
        List<Item> slice = new ArrayList<>(all.subList(start, end));
        boolean hasMore = start > 0;
        long next = slice.isEmpty() ? 0 : slice.get(0).id;
        return new Page(slice, hasMore ? next : 0, hasMore);
    }

    /** 夹取每页条数到 30-50。 */
    public static int clampPageSize(int size) {
        return Math.max(PAGE_SIZE_MIN, Math.min(PAGE_SIZE_MAX, size));
    }

    // ---------- 内存窗口 ----------

    /**
     * 按窗口裁剪——只保留最近 N 条，滑远的释放。
     *
     * @param all     全量
     * @param window  窗口条数
     * @return 保留的条目
     */
    @NonNull
    public static List<Item> trimToWindow(@NonNull List<Item> all, int window) {
        int w = clampWindow(window);
        if (all.size() <= w) return new ArrayList<>(all);
        return new ArrayList<>(all.subList(all.size() - w, all.size()));
    }

    /** 夹取窗口到 150-200。 */
    public static int clampWindow(int window) {
        return Math.max(MEMORY_WINDOW_MIN, Math.min(MEMORY_WINDOW_MAX, window));
    }

    /** 该释放多少条。 */
    public static int releaseCount(int total, int window) {
        int w = clampWindow(window);
        return Math.max(0, total - w);
    }

    // ---------- 折叠状态 ----------

    /**
     * 折叠管理器。
     *
     * <p>P7-6：思考与工具调用卡片默认折叠，<b>同时最多展开 1 张</b>。
     */
    public static final class CollapseState {
        /** 当前展开的那一条 id；0 表示都折叠。 */
        private long expandedId;

        public CollapseState() {}

        /**
         * 展开某一条。
         *
         * <p>会先把之前展开的收起——同时最多 1 张。
         *
         * @param id 要展开的 id
         * @return 被收起的那条 id；没有返回 0
         */
        public long expand(long id) {
            long prev = expandedId;
            expandedId = id;
            return prev == id ? 0 : prev;
        }

        /** 收起某一条。 */
        public void collapse(long id) {
            if (expandedId == id) expandedId = 0;
        }

        /** 全部收起。 */
        public void collapseAll() {
            expandedId = 0;
        }

        /** 某条展开着吗。 */
        public boolean isExpanded(long id) {
            return expandedId == id && id != 0;
        }

        /** 当前展开的 id；0 表示都折叠。 */
        public long expandedId() {
            return expandedId;
        }

        /** 展开了几张（0 或 1）。 */
        public int expandedCount() {
            return expandedId == 0 ? 0 : 1;
        }
    }

    /** 新建折叠管理器。 */
    @NonNull
    public static CollapseState newCollapseState() {
        return new CollapseState();
    }

    // ---------- 流式更新 ----------

    /**
     * 流式更新范围。
     *
     * <p>P7-6：流式输出<b>只更新最后一条</b>，不全量重排。
     */
    public static final class StreamUpdate {
        /** 只该更新这一条（id）。 */
        public final long targetId;
        /** 该更新的下标。 */
        public final int targetIndex;
        /** 需要重排的条数（永远是 1）。 */
        public final int rebindCount;
        /** 需要全量重排吗（永远 false）。 */
        public final boolean fullRebind;

        StreamUpdate(long targetId, int targetIndex) {
            this.targetId = targetId;
            this.targetIndex = targetIndex;
            this.rebindCount = 1;
            this.fullRebind = false;
        }

        @NonNull
        public JSONObject toJson() {
            JSONObject o = new JSONObject();
            try {
                o.put("target_id", targetId);
                o.put("target_index", targetIndex);
                o.put("rebind_count", rebindCount);
                o.put("full_rebind", fullRebind);
            } catch (Exception ignored) {
                // key 都是常量
            }
            return o;
        }

        @NonNull
        @Override
        public String toString() {
            return "只更新 index " + targetIndex + "（id " + targetId + "），重排 1 条";
        }
    }

    /**
     * 算流式更新范围。
     *
     * @param items 当前列表
     * @return 更新范围；列表为空返回 null
     */
    @Nullable
    public static StreamUpdate streamUpdate(@NonNull List<Item> items) {
        if (items.isEmpty()) return null;
        int last = items.size() - 1;
        return new StreamUpdate(items.get(last).id, last);
    }

    // ---------- 虚拟化状态（组合） ----------

    /** 虚拟化器实例。 */
    public static final class Virtualizer {
        private final int pageSize;
        private final int window;
        @NonNull private final List<Item> loaded = new ArrayList<>();
        @NonNull private final CollapseState collapse = new CollapseState();
        /** 已加载的页数。 */
        private int pagesLoaded;
        /** 被释放的条数。 */
        private int releasedCount;

        public Virtualizer() {
            this(PAGE_SIZE, MEMORY_WINDOW);
        }

        public Virtualizer(int pageSize, int window) {
            this.pageSize = clampPageSize(pageSize);
            this.window = clampWindow(window);
        }

        /** 加载一页。 */
        @NonNull
        public Page loadPage(@NonNull List<Item> all, long cursor) {
            Page p = page(all, cursor, pageSize);
            loaded.addAll(0, p.items);
            pagesLoaded++;
            // 超窗口就释放
            if (loaded.size() > window) {
                int drop = loaded.size() - window;
                for (int i = 0; i < drop; i++) loaded.remove(0);
                releasedCount += drop;
            }
            return p;
        }

        /** 当前加载的条目。 */
        @NonNull
        public List<Item> loaded() {
            return Collections.unmodifiableList(new ArrayList<>(loaded));
        }

        /** 加载了几页。 */
        public int pagesLoaded() {
            return pagesLoaded;
        }

        /** 释放了几条。 */
        public int releasedCount() {
            return releasedCount;
        }

        /** 折叠状态。 */
        @NonNull
        public CollapseState collapse() {
            return collapse;
        }

        /** 流式更新范围。 */
        @Nullable
        public StreamUpdate streamUpdate() {
            return OxMessageVirtualizer.streamUpdate(loaded);
        }

        /** 状态摘要。 */
        @NonNull
        public String summary() {
            return String.format(Locale.US,
                    "已加载 %d 条 / %d 页 / 释放 %d 条 / 展开 %d 张",
                    loaded.size(), pagesLoaded, releasedCount,
                    collapse.expandedCount());
        }
    }

    /** 新建虚拟化器。 */
    @NonNull
    public static Virtualizer newVirtualizer() {
        return new Virtualizer();
    }

    /** 说明文案。 */
    @NonNull
    public static String noticeText() {
        return String.format(Locale.US,
                "会话消息按游标分页，每次 %d-%d 条；内存窗口 %d-%d 条，滑远释放；"
                        + "思考与工具调用卡片默认折叠，同时最多展开 1 张；"
                        + "流式输出只更新最后一条。",
                PAGE_SIZE_MIN, PAGE_SIZE_MAX, MEMORY_WINDOW_MIN, MEMORY_WINDOW_MAX);
    }

    /** 空集合（测试辅助）。 */
    @NonNull
    static Set<Long> emptySet() {
        return new LinkedHashSet<>();
    }
}
