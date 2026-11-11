package org.telegram.ox.ui.skineditor;

import android.app.Activity;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Paint;
import android.graphics.Rect;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.view.ViewParent;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.ArrayList;
import java.util.List;

public final class OxElementPicker {

    private OxElementPicker() {}

    /** 选中结果。 */
    public static final class Picked {
        /** View 的资源 id 名（没有则空串）。 */
        @NonNull public final String idName;
        /** 类名简写，如 {@code TextView} / {@code OxCardView}。 */
        @NonNull public final String className;
        /** 完整类名。 */
        @NonNull public final String fullClassName;
        /** 屏幕上的宽（px）。 */
        public final int width;
        /** 屏幕上的高（px）。 */
        public final int height;
        /** 屏幕坐标（相对根 View）。 */
        @NonNull public final Rect bounds;
        /** 文本内容（TextView 有的话）。 */
        @NonNull public final String text;
        /** 层级深度（0 = 根）。 */
        public final int depth;

        Picked(@NonNull String idName, @NonNull String className,
               @NonNull String fullClassName, int width, int height,
               @NonNull Rect bounds, @NonNull String text, int depth) {
            this.idName = idName;
            this.className = className;
            this.fullClassName = fullClassName;
            this.width = width;
            this.height = height;
            this.bounds = bounds;
            this.text = text;
            this.depth = depth;
        }

        /** 可读描述，给微调页显示。 */
        @NonNull
        public String describe() {
            StringBuilder sb = new StringBuilder();
            sb.append(className);
            if (!idName.isEmpty()) sb.append(" #").append(idName);
            sb.append(" · ").append(width).append("×").append(height);
            if (!text.isEmpty()) {
                String t = text.length() > 24 ? text.substring(0, 24) + "…" : text;
                sb.append(" · \"").append(t).append('"');
            }
            return sb.toString();
        }

        /** 用作微调页的 key（稳定、可存盘）。 */
        @NonNull
        public String key() {
            return fullClassName + (idName.isEmpty() ? "" : "#" + idName);
        }
    }

    /** 选中回调。 */
    public interface OnPick {
        void onPicked(@NonNull Picked picked);
    }

    /**
     * 装到 Activity 的根 View 上。
     *
     * <p>返回的控制器由调用方持有，用来切「显示边界」和「开始选中」。
     *
     * @param activity Activity（拿 decorView 的尺寸）
     * @param root     根 View（画边框的容器，通常是 setContentView 的那个）
     * @param onPick   选中回调
     * @return 控制器
     */
    @NonNull
    public static Controller install(@NonNull Activity activity,
                                     @NonNull ViewGroup root,
                                     @NonNull OnPick onPick) {
        return new Controller(activity, root, onPick);
    }

    /** 控制器：持有状态，提供两个按钮要调的方法。 */
    public static final class Controller {

        @NonNull private final Activity activity;
        @NonNull private final ViewGroup root;
        @NonNull private final OnPick onPick;

        /** 边界覆盖层。null = 没装。 */
        @Nullable private BoundsOverlay overlay;
        /** 正在等用户点选。 */
        private boolean picking;
        /** 显示边界中。 */
        private boolean showBounds;

        Controller(@NonNull Activity activity, @NonNull ViewGroup root,
                   @NonNull OnPick onPick) {
            this.activity = activity;
            this.root = root;
            this.onPick = onPick;
        }

        /** 显示 / 隐藏所有元素边界。 */
        public void setShowBounds(boolean show) {
            showBounds = show;
            if (show) {
                ensureOverlay();
                if (overlay != null) {
                    overlay.setVisibility(View.VISIBLE);
                    overlay.invalidate();
                }
            } else if (overlay != null) {
                overlay.setVisibility(View.GONE);
            }
        }

        /** 边界显示着吗。 */
        public boolean isShowingBounds() {
            return showBounds;
        }

        /**
         * 开始选中：下一次点击不触发原交互，而是选中那个 View。
         *
         * <p>幂等：重复调用不会叠拦截器。
         */
        public void startPick() {
            if (picking) return;
            picking = true;
            ensureOverlay();
            if (overlay != null) overlay.setVisibility(View.VISIBLE);
        }

        /** 取消选中（用户按返回）。 */
        public void cancelPick() {
            picking = false;
            if (overlay != null && !showBounds) overlay.setVisibility(View.GONE);
        }

        /** 正在等点选吗。 */
        public boolean isPicking() {
            return picking;
        }

        private void ensureOverlay() {
            if (overlay != null) return;
            overlay = new BoundsOverlay(activity);
            overlay.setLayoutParams(new ViewGroup.LayoutParams(
                    ViewGroup.LayoutParams.MATCH_PARENT,
                    ViewGroup.LayoutParams.MATCH_PARENT));
            overlay.setClickable(false);
            overlay.setFocusable(false);
            // 盖在最上层，但默认不拦截触摸——只有 picking 时才拦。
            root.addView(overlay);
        }

        /** 处理一次点击。返回 true 表示已消费（选中了）。 */
        private boolean handleTap(float x, float y) {
            View hit = findDeepest(root, x, y);
            if (hit == null || hit == overlay) return false;
            Picked p = describe(hit);
            picking = false;
            if (overlay != null && !showBounds) overlay.setVisibility(View.GONE);
            onPick.onPicked(p);
            return true;
        }

        /** 找 (x,y) 处最深的可见 View（跳过覆盖层自己）。 */
        @Nullable
        private View findDeepest(@NonNull View v, float x, float y) {
            if (v == overlay) return null;
            if (v.getVisibility() != View.VISIBLE) return null;
            if (!isInside(v, x, y)) return null;
            if (v instanceof ViewGroup) {
                ViewGroup g = (ViewGroup) v;
                // 倒序：后加的在上层
                for (int i = g.getChildCount() - 1; i >= 0; i--) {
                    View child = g.getChildAt(i);
                    View deep = findDeepest(child, x, y);
                    if (deep != null) return deep;
                }
            }
            return v;
        }

        private boolean isInside(@NonNull View v, float x, float y) {
            int[] loc = new int[2];
            v.getLocationInWindow(loc);
            return x >= loc[0] && x < loc[0] + v.getWidth()
                    && y >= loc[1] && y < loc[1] + v.getHeight();
        }

        /** 把一个 View 转成 Picked。 */
        @NonNull
        private Picked describe(@NonNull View v) {
            String idName = "";
            try {
                int id = v.getId();
                if (id != View.NO_ID) idName = activity.getResources().getResourceEntryName(id);
            } catch (Throwable ignored) {
                // 动态 id 没有名字
            }
            String full = v.getClass().getName();
            String simple = full.substring(full.lastIndexOf('.') + 1);
            String text = "";
            if (v instanceof android.widget.TextView) {
                CharSequence cs = ((android.widget.TextView) v).getText();
                if (cs != null) text = cs.toString();
            }
            int[] loc = new int[2];
            v.getLocationInWindow(loc);
            Rect r = new Rect(loc[0], loc[1], loc[0] + v.getWidth(), loc[1] + v.getHeight());
            int depth = 0;
            ViewParent p = v.getParent();
            while (p instanceof View) {
                depth++;
                p = p.getParent();
            }
            return new Picked(idName, simple, full, v.getWidth(), v.getHeight(), r, text, depth);
        }

        /** 边界覆盖层。 */
        private final class BoundsOverlay extends View {
            private final Paint stroke = new Paint(Paint.ANTI_ALIAS_FLAG);
            private final Paint labelBg = new Paint(Paint.ANTI_ALIAS_FLAG);
            private final Paint labelFg = new Paint(Paint.ANTI_ALIAS_FLAG);
            private final List<View> visible = new ArrayList<>();

            BoundsOverlay(@NonNull Activity ctx) {
                super(ctx);
                stroke.setStyle(Paint.Style.STROKE);
                stroke.setStrokeWidth(1f);
                stroke.setColor(0xCC7BD88F);   // 半透明绿
                labelBg.setStyle(Paint.Style.FILL);
                labelBg.setColor(0xE60E1013);  // 近黑底
                labelFg.setColor(0xFF7BD88F);
                labelFg.setTextSize(9f * getResources().getDisplayMetrics().scaledDensity);
                labelFg.setAntiAlias(true);
            }

            @Override
            protected void onDraw(@NonNull Canvas c) {
                super.onDraw(c);
                visible.clear();
                collect(root, visible);
                int[] rootLoc = new int[2];
                root.getLocationInWindow(rootLoc);
                for (View v : visible) {
                    if (v == this) continue;
                    int[] loc = new int[2];
                    v.getLocationInWindow(loc);
                    float l = loc[0] - rootLoc[0];
                    float t = loc[1] - rootLoc[1];
                    float r = l + v.getWidth();
                    float b = t + v.getHeight();
                    c.drawRect(l, t, r, b, stroke);
                    // 标签：类名简写
                    String full = v.getClass().getName();
                    String simple = full.substring(full.lastIndexOf('.') + 1);
                    float tw = labelFg.measureText(simple);
                    float th = labelFg.getTextSize();
                    c.drawRect(l, t, l + tw + 6f, t + th + 4f, labelBg);
                    c.drawText(simple, l + 3f, t + th, labelFg);
                }
            }

            @Override
            public boolean onTouchEvent(MotionEvent e) {
                if (!picking) return false;   // 不拦触摸
                if (e.getActionMasked() == MotionEvent.ACTION_UP) {
                    return handleTap(e.getRawX(), e.getRawY());
                }
                return true;   // 消费 DOWN/MOVE，避免原控件收到
            }

            /** 收集所有可见 View（跳过自己）。 */
            private void collect(@NonNull View v, @NonNull List<View> out) {
                if (v == this) {
                    if (v instanceof ViewGroup) {
                        ViewGroup g = (ViewGroup) v;
                        for (int i = 0; i < g.getChildCount(); i++) collect(g.getChildAt(i), out);
                    }
                    return;
                }
                if (v.getVisibility() != View.VISIBLE) return;
                if (v.getWidth() <= 0 || v.getHeight() <= 0) return;
                out.add(v);
                if (v instanceof ViewGroup) {
                    ViewGroup g = (ViewGroup) v;
                    for (int i = 0; i < g.getChildCount(); i++) collect(g.getChildAt(i), out);
                }
            }
        }
    }
}
