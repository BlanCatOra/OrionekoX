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

        @NonNull public final Props props;

        /**
         * 原 View 的弱引用。
         *
         * <p>用来「实时预览」——改了属性立刻 apply 到它身上看效果。
         * 弱引用是因为选择器可能比 View 活得久（View 被回收了不该拖住）。
         */
        @Nullable public final java.lang.ref.WeakReference<View> viewRef;

        Picked(@NonNull String idName, @NonNull String className,
               @NonNull String fullClassName, int width, int height,
               @NonNull Rect bounds, @NonNull String text, int depth,
               @NonNull Props props, @Nullable View view) {
            this.idName = idName;
            this.className = className;
            this.fullClassName = fullClassName;
            this.width = width;
            this.height = height;
            this.bounds = bounds;
            this.text = text;
            this.depth = depth;
            this.props = props;
            this.viewRef = view == null ? null : new java.lang.ref.WeakReference<>(view);
        }

        /** 拿原 View（可能已被回收）。 */
        @Nullable
        public View view() {
            return viewRef == null ? null : viewRef.get();
        }

        /**
         * 可编辑属性快照。
         *
         * <p>只收「微调页能改的」——不是 View 的全部属性。
         */
        public static final class Props {
            /** 文本内容（TextView）。 */
            @NonNull public String text = "";
            /** 字号（sp）。 */
            public float textSizeSp;
            /** 文字色（ARGB）。 */
            public int textColor;
            /** 背景色（ARGB）；0 = 透明。 */
            public int backgroundColor;
            /** 内边距（px，四边相同）。 */
            public int padding;
            /** 圆角（px）；-1 = 不知道（不是 GradientDrawable）。 */
            public int cornerRadius = -1;
            /** 粗体。 */
            public boolean bold;
            /** 可见性。 */
            public boolean visible = true;

            /** 有文本可改吗。 */
            public boolean hasText() { return !text.isEmpty(); }
            /** 有背景可改吗。 */
            public boolean hasBackground() { return backgroundColor != 0; }
            /** 有圆角可改吗。 */
            public boolean hasCorner() { return cornerRadius >= 0; }

            /** 转 JSON（落盘用）。 */
            @NonNull
            public org.json.JSONObject toJson() {
                org.json.JSONObject o = new org.json.JSONObject();
                try {
                    o.put("text", text);
                    o.put("textSizeSp", (double) textSizeSp);
                    o.put("textColor", textColor);
                    o.put("backgroundColor", backgroundColor);
                    o.put("padding", padding);
                    o.put("cornerRadius", cornerRadius);
                    o.put("bold", bold);
                    o.put("visible", visible);
                } catch (Throwable ignored) {
                    // key 都是常量
                }
                return o;
            }

            /** 从 JSON 读（落盘恢复用）。 */
            @NonNull
            public static Props fromJson(@NonNull org.json.JSONObject o) {
                Props p = new Props();
                p.text = o.optString("text", "");
                p.textSizeSp = (float) o.optDouble("textSizeSp", 0);
                p.textColor = o.optInt("textColor", 0);
                p.backgroundColor = o.optInt("backgroundColor", 0);
                p.padding = o.optInt("padding", 0);
                p.cornerRadius = o.optInt("cornerRadius", -1);
                p.bold = o.optBoolean("bold", false);
                p.visible = o.optBoolean("visible", true);
                return p;
            }

            /** 可读描述。 */
            @NonNull
            public String describe() {
                StringBuilder sb = new StringBuilder();
                if (hasText()) sb.append("文字 ").append(textSizeSp).append("sp");
                if (hasBackground()) {
                    if (sb.length() > 0) sb.append(" · ");
                    sb.append("背景 #").append(String.format("%08X", backgroundColor));
                }
                if (hasCorner()) {
                    if (sb.length() > 0) sb.append(" · ");
                    sb.append("圆角 ").append(cornerRadius).append("px");
                }
                if (sb.length() == 0) sb.append("无样式属性");
                return sb.toString();
            }
        }

        /**
         * 从存盘的 JSON 重建（2026-11-12）。
         *
         * <p>跨 Activity 回传时 View 已经没了，只能靠 key + Props 重建。
         * 这样微调页能继续编辑属性，只是没法实时预览原 View。
         *
         * @param key   元素 key
         * @param props 属性快照
         * @return 重建的 Picked（viewRef 为 null）
         */
        @NonNull
        public static Picked fromStored(@NonNull String key,
                                        @NonNull Props props) {
            return fromStored(key, props, 0, 0, "");
        }

        /**
         * 从存盘数据重建，带尺寸和描述。
         *
         * @param key   元素 key
         * @param props 属性快照
         * @param w     宽（px）
         * @param h     高（px）
         * @param desc  可读描述（空则按 key 生成）
         */
        @NonNull
        public static Picked fromStored(@NonNull String key,
                                        @NonNull Props props,
                                        int w, int h,
                                        @NonNull String desc) {
            String cls = key;
            String id = "";
            int hash = key.indexOf('#');
            if (hash > 0) {
                cls = key.substring(0, hash);
                id = key.substring(hash + 1);
            }
            int dot = cls.lastIndexOf('.');
            String simple = dot >= 0 ? cls.substring(dot + 1) : cls;
            String text = desc.isEmpty() ? props.text : desc;
            return new Picked(id, simple, cls, w, h,
                    new Rect(), text, 0, props, null);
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

        public boolean isHomeRoot() {
            // 1. 类名直接命中
            if (fullClassName.endsWith(".OxHomeView")
                    || fullClassName.endsWith(".OxCardGrid")
                    || className.equals("OxHomeView")
                    || className.equals("OxCardGrid")) {
                return true;
            }
            // 2. 尺寸接近整屏的容器也算「整个页面」。
            //
            // 真机实测：点首页空白处，最深的 View 是外层 LinearLayout
            // （1440×2516），不是 OxHomeView。用户想改的是「整个页面」，
            // 不该因为他点在容器上就看不到布局选项。
            //
            // 判定：宽度 ≥ 屏幕 90% 且高度 ≥ 屏幕 60%，且是 ViewGroup 系。
            // 高度门槛比宽度低，因为页面可能有顶栏占位。
            if (depth <= 3 && width > 0 && height > 0) {
                try {
                    android.util.DisplayMetrics dm =
                            android.content.res.Resources.getSystem().getDisplayMetrics();
                    int sw = dm.widthPixels, sh = dm.heightPixels;
                    if (width >= sw * 0.9f && height >= sh * 0.6f) return true;
                } catch (Throwable ignored) { }
            }
            return false;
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

        @NonNull
        private Picked.Props captureProps(@NonNull View v) {
            Picked.Props pr = new Picked.Props();
            try {
                pr.visible = v.getVisibility() == View.VISIBLE;
                pr.padding = v.getPaddingLeft();
                android.graphics.drawable.Drawable bg = v.getBackground();
                if (bg instanceof android.graphics.drawable.ColorDrawable) {
                    pr.backgroundColor = ((android.graphics.drawable.ColorDrawable) bg).getColor();
                } else if (bg instanceof android.graphics.drawable.GradientDrawable) {
                    android.graphics.drawable.GradientDrawable gd =
                            (android.graphics.drawable.GradientDrawable) bg;
                    try {
                        java.lang.reflect.Field f = android.graphics.drawable.GradientDrawable.class
                                .getDeclaredField("mFillPaint");
                        f.setAccessible(true);
                        Object paint = f.get(gd);
                        if (paint instanceof android.graphics.Paint) {
                            pr.backgroundColor = ((android.graphics.Paint) paint).getColor();
                        }
                    } catch (Throwable ignored) { }
                    try {
                        java.lang.reflect.Field f = android.graphics.drawable.GradientDrawable.class
                                .getDeclaredField("mRadius");
                        f.setAccessible(true);
                        Object r = f.get(gd);
                        if (r instanceof Float) pr.cornerRadius = Math.round((Float) r);
                    } catch (Throwable ignored) { }
                }
                if (v instanceof android.widget.TextView) {
                    android.widget.TextView tv = (android.widget.TextView) v;
                    CharSequence cs = tv.getText();
                    pr.text = cs == null ? "" : cs.toString();
                    pr.textSizeSp = tv.getTextSize()
                            / activity.getResources().getDisplayMetrics().scaledDensity;
                    pr.textColor = tv.getCurrentTextColor();
                    android.graphics.Typeface tf = tv.getTypeface();
                    pr.bold = tf != null && tf.isBold();
                }
            } catch (Throwable ignored) { }
            return pr;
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
            Picked.Props props = captureProps(v);
            return new Picked(idName, simple, full, v.getWidth(), v.getHeight(),
                    r, text, depth, props, v);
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
