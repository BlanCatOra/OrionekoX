package org.telegram.ox.ui.icon;

import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.Path;
import android.graphics.RectF;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.util.Collections;
import java.util.LinkedHashMap;
import java.util.Map;

/**
 * 语义图标注册表。一个语义名只对应一个图形，一个图形只挂一个语义名。
 *
 * <p>清单来自 {@code D1-设计系统.md} §6，共 38 个。全部 24×24 视口、
 * 1.75 线宽、2dp 内边距，视觉重心一致。
 *
 * <p>命名规则：写动作或对象，小写加连字符。例如 {@code theme.nightMode}
 * 这类带点的名字在 D1 清单里写作 {@code theme}，B3 保持清单原名。
 */
public final class OxIcons {

    /** 一个图标的绘制单元。 */
    public interface Glyph {
        /**
         * 在 24×24 视口里画自己。
         *
         * @param c      画布（已缩放到视口坐标）
         * @param stroke 描边笔（线宽已按视口缩放）
         * @param fill   填充笔
         * @param tmp    可复用的矩形，避免每次分配
         */
        void draw(@NonNull Canvas c, @NonNull Paint stroke, @NonNull Paint fill,
                  @NonNull RectF tmp);
    }

    private static final Map<String, Glyph> REGISTRY = new LinkedHashMap<>();

    private OxIcons() {
    }

    /** 按语义名取图标。未注册的名字返回 {@link #fallback()}。 */
    @NonNull
    public static Glyph get(@Nullable String semanticName) {
        if (semanticName == null) return fallback();
        Glyph g = REGISTRY.get(semanticName);
        return g == null ? fallback() : g;
    }

    /** 是否已注册。 */
    public static boolean has(@Nullable String semanticName) {
        return semanticName != null && REGISTRY.containsKey(semanticName);
    }

    /** 全部语义名，按注册顺序。 */
    @NonNull
    public static Iterable<String> names() {
        return Collections.unmodifiableSet(REGISTRY.keySet());
    }

    /** 注册表大小。 */
    public static int size() {
        return REGISTRY.size();
    }

    /** 未注册时的兜底：一个空心圆。 */
    @NonNull
    public static Glyph fallback() {
        return (c, s, f, t) -> {
            t.set(4, 4, 20, 20);
            c.drawRoundRect(t, 8, 8, s);
        };
    }

    // ---------- 注册 ----------

    private static void reg(@NonNull String name, @NonNull Glyph g) {
        REGISTRY.put(name, g);
    }

    private static void line(@NonNull Canvas c, @NonNull Paint p, float x1, float y1, float x2, float y2) {
        c.drawLine(x1, y1, x2, y2, p);
    }

    private static void circle(@NonNull Canvas c, @NonNull Paint p, float cx, float cy, float r) {
        c.drawCircle(cx, cy, r, p);
    }

    private static void roundRect(@NonNull Canvas c, @NonNull Paint p, @NonNull RectF t,
                                  float l, float tp, float r, float b, float rad) {
        t.set(l, tp, r, b);
        c.drawRoundRect(t, rad, rad, p);
    }

    static {
        // ---------- 导航与外壳 ----------

        reg("agents", (c, s, f, t) -> {
            // 一个人形：圆头 + 半圆肩，右侧一个小人
            circle(c, s, 10, 8, 3.2f);
            t.set(3.5f, 13, 16.5f, 26);
            c.drawArc(t, 180, 180, false, s);
            // 右后方的小人只画头和一段肩
            circle(c, s, 18, 9.5f, 2.2f);
            t.set(14.5f, 13.5f, 21.5f, 20.5f);
            c.drawArc(t, 180, 180, false, s);
        });

        reg("search", (c, s, f, t) -> {
            circle(c, s, 10.5f, 10.5f, 6.5f);
            line(c, s, 15.5f, 15.5f, 20, 20);
        });

        reg("terminal", (c, s, f, t) -> {
            roundRect(c, s, t, 3, 4, 21, 20, 3);
            line(c, s, 7, 10, 10, 12);
            line(c, s, 10, 12, 7, 14);
            line(c, s, 12.5f, 15, 17, 15);
        });

        reg("settings", (c, s, f, t) -> {
            circle(c, s, 12, 12, 3);
            circle(c, s, 12, 12, 7.5f);
            // 六个齿
            for (int i = 0; i < 6; i++) {
                double a = Math.toRadians(i * 60);
                float x1 = (float) (12 + Math.cos(a) * 7.5);
                float y1 = (float) (12 + Math.sin(a) * 7.5);
                float x2 = (float) (12 + Math.cos(a) * 9.5);
                float y2 = (float) (12 + Math.sin(a) * 9.5);
                line(c, s, x1, y1, x2, y2);
            }
        });

        reg("back", (c, s, f, t) -> {
            line(c, s, 15, 5, 8, 12);
            line(c, s, 8, 12, 15, 19);
        });

        reg("close", (c, s, f, t) -> {
            line(c, s, 6, 6, 18, 18);
            line(c, s, 18, 6, 6, 18);
        });

        // 改大小：四角向外的小箭头，跟 iOS 的缩放角标同义。
        reg("resize", (c, s, f, t) -> {
            // 左上角
            line(c, s, 4, 9, 4, 4);
            line(c, s, 4, 4, 9, 4);
            // 右下角
            line(c, s, 20, 15, 20, 20);
            line(c, s, 20, 20, 15, 20);
            // 中间斜线
            line(c, s, 4, 4, 10, 10);
            line(c, s, 20, 20, 14, 14);
        });

        reg("more", (c, s, f, t) -> {
            circle(c, f, 6, 12, 1.6f);
            circle(c, f, 12, 12, 1.6f);
            circle(c, f, 18, 12, 1.6f);
        });

        // ---------- 输入区 ----------

        reg("send", (c, s, f, t) -> {
            Path p = new Path();
            p.moveTo(4, 12);
            p.lineTo(20, 5);
            p.lineTo(14, 20);
            p.lineTo(11, 13);
            p.close();
            c.drawPath(p, s);
        });

        reg("attach", (c, s, f, t) -> {
            // 回形针：外圈大 U + 内圈小 U，两笔不重叠
            Path outer = new Path();
            outer.moveTo(17.5f, 8);
            outer.lineTo(17.5f, 17);
            outer.cubicTo(17.5f, 20, 15, 21.5f, 12, 21.5f);
            outer.cubicTo(9, 21.5f, 6.5f, 20, 6.5f, 17);
            outer.lineTo(6.5f, 6.5f);
            outer.cubicTo(6.5f, 4.5f, 8, 3, 10, 3);
            outer.cubicTo(12, 3, 13.5f, 4.5f, 13.5f, 6.5f);
            outer.lineTo(13.5f, 16);
            c.drawPath(outer, s);
            // 内钩
            line(c, s, 13.5f, 16, 13.5f, 9);
        });

        reg("mic", (c, s, f, t) -> {
            // 胶囊话筒：8-16 宽，3-13 高
            roundRect(c, s, t, 8, 3, 16, 13, 4);
            // 支架弧：从左侧绕过底部到右侧
            Path p = new Path();
            p.moveTo(5, 11);
            p.cubicTo(5, 16, 8, 18.5f, 12, 18.5f);
            p.cubicTo(16, 18.5f, 19, 16, 19, 11);
            c.drawPath(p, s);
            // 立杆和底座
            line(c, s, 12, 18.5f, 12, 21);
            line(c, s, 9, 21, 15, 21);
        });

        reg("emoji", (c, s, f, t) -> {
            circle(c, s, 12, 12, 8.5f);
            circle(c, f, 9, 10, 1.2f);
            circle(c, f, 15, 10, 1.2f);
            t.set(8, 12, 16, 18);
            c.drawArc(t, 20, 140, false, s);
        });

        // ---------- 消息操作 ----------

        reg("reply", (c, s, f, t) -> {
            Path p = new Path();
            p.moveTo(9, 6);
            p.lineTo(4, 11);
            p.lineTo(9, 16);
            c.drawPath(p, s);
            Path p2 = new Path();
            p2.moveTo(4, 11);
            p2.lineTo(14, 11);
            p2.cubicTo(19, 11, 20, 15, 20, 19);
            c.drawPath(p2, s);
        });

        reg("forward", (c, s, f, t) -> {
            Path p = new Path();
            p.moveTo(15, 6);
            p.lineTo(20, 11);
            p.lineTo(15, 16);
            c.drawPath(p, s);
            Path p2 = new Path();
            p2.moveTo(20, 11);
            p2.lineTo(10, 11);
            p2.cubicTo(5, 11, 4, 15, 4, 19);
            c.drawPath(p2, s);
        });

        reg("edit", (c, s, f, t) -> {
            Path p = new Path();
            p.moveTo(4, 20);
            p.lineTo(5, 15);
            p.lineTo(16, 4);
            p.lineTo(20, 8);
            p.lineTo(9, 19);
            p.close();
            c.drawPath(p, s);
        });

        // 危险动作的语义标识（B05.研究1 契约第 1 条：不能只换颜色）。
        // 2026-11-12 补：info 图标。
        //
        // 真机/代码审查发现 `OxTerminalView:748` 用了 `OxIcons.get("info")`，
        // 但注册表里没有 "info"——fallback 成圆角方块，横幅左侧显示成一个
        // 无意义的方框（用户报的「夜间菜单显示成日历」是同一类问题：
        // 图标名拼错或未注册，静默 fallback）。
        //
        // 图形：圆圈 + 中间竖线 + 上方点（i 的标准画法）。
        reg("info", (c, s, f, t) -> {
            circle(c, s, 12, 12, 8.5f);
            line(c, s, 12, 11, 12, 17);
            circle(c, f, 12, 7.8f, 1.1f);
        });

        reg("warning", (c, s, f, t) -> {
            Path p = new Path();
            p.moveTo(12, 3.5f);
            p.lineTo(21.5f, 20);
            p.lineTo(2.5f, 20);
            p.close();
            c.drawPath(p, s);
            line(c, s, 12, 9, 12, 14.5f);
            c.drawPoint(12, 17.5f, s);
        });

        reg("delete", (c, s, f, t) -> {
            line(c, s, 4, 7, 20, 7);
            line(c, s, 9, 7, 9, 4);
            line(c, s, 9, 4, 15, 4);
            line(c, s, 15, 4, 15, 7);
            roundRect(c, s, t, 6, 7, 18, 20, 2);
            line(c, s, 10, 11, 10, 17);
            line(c, s, 14, 11, 14, 17);
        });

        reg("copy", (c, s, f, t) -> {
            roundRect(c, s, t, 8, 8, 20, 20, 2);
            Path p = new Path();
            p.moveTo(16, 8);
            p.lineTo(16, 4);
            p.lineTo(4, 4);
            p.lineTo(4, 16);
            p.lineTo(8, 16);
            c.drawPath(p, s);
        });

        reg("pin", (c, s, f, t) -> {
            // 图钉：宽帽 + 收窄 + 长针
            Path p = new Path();
            p.moveTo(7, 2.5f);
            p.lineTo(17, 2.5f);
            p.lineTo(17, 6);
            p.lineTo(14.5f, 8.5f);
            p.lineTo(14.5f, 13);
            p.lineTo(9.5f, 13);
            p.lineTo(9.5f, 8.5f);
            p.lineTo(7, 6);
            p.close();
            c.drawPath(p, s);
            line(c, s, 12, 13, 12, 21.5f);
        });

        reg("reaction", (c, s, f, t) -> {
            circle(c, s, 12, 12, 8.5f);
            circle(c, f, 9, 10, 1.2f);
            circle(c, f, 15, 10, 1.2f);
            t.set(8, 13, 16, 18);
            c.drawArc(t, 20, 140, false, s);
        });

        // ---------- 皮肤编辑器 ----------

        reg("theme", (c, s, f, t) -> {
            // 外圈 + 右半实心，表示明暗切换
            circle(c, s, 12, 12, 8.5f);
            Path p = new Path();
            p.addArc(new RectF(3.5f, 3.5f, 20.5f, 20.5f), -90, 180);
            p.close();
            c.drawPath(p, f);
        });

        reg("palette", (c, s, f, t) -> {
            // 调色盘：圆盘 + 右上角缺口 + 三个颜料孔
            Path p = new Path();
            p.addArc(new RectF(3.5f, 3.5f, 20.5f, 20.5f), 30, 330);
            p.close();
            c.drawPath(p, s);
            circle(c, f, 9, 10, 1.4f);
            circle(c, f, 13.5f, 8.5f, 1.4f);
            circle(c, f, 9, 15, 1.4f);
        });

        reg("font", (c, s, f, t) -> {
            line(c, s, 5, 19, 12, 5);
            line(c, s, 12, 5, 19, 19);
            line(c, s, 8, 14, 16, 14);
        });

        reg("radius", (c, s, f, t) -> {
            // 一个圆角矩形的左上角，加虚线示意
            Path p = new Path();
            p.moveTo(4, 19);
            p.lineTo(4, 11);
            p.cubicTo(4, 7, 7, 4, 11, 4);
            p.lineTo(19, 4);
            c.drawPath(p, s);
            // 右下角补一小段，暗示这是矩形的一角
            line(c, s, 4, 19, 8, 19);
            line(c, s, 19, 4, 19, 8);
        });

        reg("material", (c, s, f, t) -> {
            roundRect(c, s, t, 3, 6, 21, 18, 3);
            line(c, s, 3, 12, 21, 12);
        });

        reg("layout", (c, s, f, t) -> {
            roundRect(c, s, t, 3, 4, 21, 20, 2);
            line(c, s, 3, 9, 21, 9);
            line(c, s, 10, 9, 10, 20);
        });

        // ---------- 通用 ----------

        reg("check", (c, s, f, t) -> {
            line(c, s, 5, 12, 10, 17);
            line(c, s, 10, 17, 19, 7);
        });

        reg("chevron-right", (c, s, f, t) -> {
            line(c, s, 9, 5, 16, 12);
            line(c, s, 16, 12, 9, 19);
        });

        reg("chevron-down", (c, s, f, t) -> {
            line(c, s, 5, 9, 12, 16);
            line(c, s, 12, 16, 19, 9);
        });

        reg("plus", (c, s, f, t) -> {
            line(c, s, 12, 5, 12, 19);
            line(c, s, 5, 12, 19, 12);
        });

        // 减号：折叠组展开后用，和 plus 同一套线宽与端点
        reg("minus", (c, s, f, t) -> {
            line(c, s, 5, 12, 19, 12);
        });

        reg("refresh", (c, s, f, t) -> {
            // 3/4 圆弧 + 端点箭头
            t.set(4, 4, 20, 20);
            c.drawArc(t, -60, 300, false, s);
            Path p = new Path();
            p.moveTo(15.5f, 3);
            p.lineTo(20, 5.5f);
            p.lineTo(16, 8.5f);
            c.drawPath(p, s);
        });

        /**
         * 红圈斜杠：拉黑 / 禁止。
         *
         * <p>M1.6 要求拉黑与删除用不同图形：拉黑是「禁止这个对象」，删除是「把它扔掉」。
         * 之前资料页的拉黑按钮用的是垃圾桶，语义直接指错。
         */
        reg("block", (c, s, f, t) -> {
            circle(c, s, 12, 12, 8);
            // 斜杠从左上到右下，与圆形同宽，端点略微出圈便于辨识
            line(c, s, 6.5f, 6.5f, 17.5f, 17.5f);
        });

        reg("trash", (c, s, f, t) -> {
            // 垃圾桶：桶身带斜纹，和 delete 的「删除线」区分
            line(c, s, 4, 7, 20, 7);
            line(c, s, 9, 7, 9, 4);
            line(c, s, 9, 4, 15, 4);
            line(c, s, 15, 4, 15, 7);
            Path p = new Path();
            p.moveTo(6, 7);
            p.lineTo(7.5f, 20);
            p.lineTo(16.5f, 20);
            p.lineTo(18, 7);
            c.drawPath(p, s);
            line(c, s, 10, 11, 10.5f, 17);
            line(c, s, 14, 11, 13.5f, 17);
        });

        reg("key", (c, s, f, t) -> {
            circle(c, s, 8, 8, 4);
            line(c, s, 11, 11, 20, 20);
            line(c, s, 17, 17, 19, 15);
            line(c, s, 15, 15, 17, 13);
        });

        // ---------- 附件类型 ----------

        reg("image", (c, s, f, t) -> {
            roundRect(c, s, t, 3, 4, 21, 20, 2);
            circle(c, f, 8, 9, 1.8f);
            Path p = new Path();
            p.moveTo(3, 17);
            p.lineTo(9, 12);
            p.lineTo(14, 16);
            p.lineTo(17, 13);
            p.lineTo(21, 17);
            c.drawPath(p, s);
        });

        reg("video", (c, s, f, t) -> {
            roundRect(c, s, t, 3, 5, 17, 19, 2);
            Path p = new Path();
            p.moveTo(17, 10);
            p.lineTo(21, 7);
            p.lineTo(21, 17);
            p.lineTo(17, 14);
            p.close();
            c.drawPath(p, s);
        });

        reg("file", (c, s, f, t) -> {
            Path p = new Path();
            p.moveTo(6, 3);
            p.lineTo(14, 3);
            p.lineTo(19, 8);
            p.lineTo(19, 21);
            p.lineTo(6, 21);
            p.close();
            c.drawPath(p, s);
            line(c, s, 14, 3, 14, 8);
            line(c, s, 14, 8, 19, 8);
        });

        reg("location", (c, s, f, t) -> {
            Path p = new Path();
            p.moveTo(12, 21);
            p.cubicTo(12, 21, 19, 14, 19, 9);
            p.cubicTo(19, 5, 16, 3, 12, 3);
            p.cubicTo(8, 3, 5, 5, 5, 9);
            p.cubicTo(5, 14, 12, 21, 12, 21);
            p.close();
            c.drawPath(p, s);
            circle(c, s, 12, 9, 2.5f);
        });

        reg("contact", (c, s, f, t) -> {
            circle(c, s, 12, 9, 3.5f);
            t.set(5, 14, 19, 24);
            c.drawArc(t, 180, 180, false, s);
        });

        reg("music", (c, s, f, t) -> {
            line(c, s, 9, 18, 9, 5);
            line(c, s, 9, 5, 19, 7);
            line(c, s, 19, 7, 19, 16);
            circle(c, f, 7, 18, 2.2f);
            circle(c, f, 17, 16, 2.2f);
        });

        reg("sticker", (c, s, f, t) -> {
            // 圆角方块，右下角折起
            Path p = new Path();
            p.moveTo(7, 3);
            p.lineTo(17, 3);
            p.lineTo(21, 7);
            p.lineTo(21, 15);
            p.lineTo(15, 21);
            p.lineTo(7, 21);
            p.lineTo(3, 17);
            p.lineTo(3, 7);
            p.close();
            c.drawPath(p, s);
            // 折角
            line(c, s, 21, 15, 15, 15);
            line(c, s, 15, 15, 15, 21);
        });

        // 展开箭头：指向右，展开时旋转 90 度朝下
        reg("chevron", (c, s, f, t) -> {
            line(c, s, 9, 5, 16, 12);
            line(c, s, 16, 12, 9, 19);
        });

        // 向下箭头：回底按钮用
        reg("arrowDown", (c, s, f, t) -> {
            line(c, s, 12, 4, 12, 19);
            line(c, s, 12, 19, 5, 12);
            line(c, s, 12, 19, 19, 12);
        });
    }
}
