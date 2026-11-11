package org.telegram.ox.ui.home;

import android.content.Context;
import android.view.View;
import android.view.ViewGroup;
import java.util.ArrayList;
import java.util.List;

/** Two-column card grid. Existing child views survive every drag layout update. */
final class OxCardGrid extends ViewGroup implements org.telegram.ox.ui.shell.OxMaterialScene.BackdropPaint {
    private List<OxCardData> order=new ArrayList<>();
    private List<OxCardLayout.Cell> cells=new ArrayList<>();
    private final int gap,unit;
    private int columns=2;

    static final int MODE_WATERFALL = 0;
    static final int MODE_LIST = 1;
    static final int MODE_COMPACT = 2;

    /** 当前布局模式。 */
    private int mode = MODE_WATERFALL;

    /** 设布局模式，触发重排。 */
    void setMode(int m) {
        if (mode == m) return;
        mode = m;
        requestLayout();
        invalidate();
    }

    /** 当前模式。 */
    int getMode() {
        return mode;
    }
    private String dragged;
    private final android.graphics.Paint placeholder=new android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG);
    OxCardGrid(Context context){super(context);float d=getResources().getDisplayMetrics().density;
        // Match the reference's intrinsic CSS geometry at the 411dp viewport.
        // A scaled browser screenshot is not a dp measurement.
        gap=Math.round(10*d);unit=Math.round(118*d*Math.max(1,getResources().getConfiguration().fontScale));
        setClipChildren(false);setClipToPadding(false);setWillNotDraw(false);}
    void setDragged(String id){dragged=id;invalidate();}
    @Override protected void onDraw(android.graphics.Canvas canvas){
        super.onDraw(canvas);drawBackdrop(canvas);
    }
    @Override public void drawBackdrop(android.graphics.Canvas canvas){
        if(dragged==null)return;View slot=findViewWithTag("wrap:"+dragged);if(slot==null)return;
        float d=getResources().getDisplayMetrics().density;
        android.graphics.RectF rect=new android.graphics.RectF(slot.getLeft()+d,slot.getTop()+d,slot.getRight()-d,slot.getBottom()-d);
        int ink=org.telegram.ox.ui.shell.OxAction.ink(org.telegram.ox.ui.shell.OxAction.Role.PRIMARY,org.telegram.ox.ui.skin.SkinEngine.isDark());
        placeholder.setColor((ink&0xFFFFFF)|0x12000000);placeholder.setStyle(android.graphics.Paint.Style.FILL);canvas.drawRoundRect(rect,18*d,18*d,placeholder);
        placeholder.setColor((ink&0xFFFFFF)|0x70000000);placeholder.setStyle(android.graphics.Paint.Style.STROKE);placeholder.setStrokeWidth(d);
        canvas.drawRoundRect(rect,18*d,18*d,placeholder);
    }
    /**
     * 换顺序（LB16）。
     *
     * <p>同一批卡片在两个视图之间重排时，位置变化要有连续动画——不是
     * 瞬间跳过去。用 LayoutTransition 捕获 onLayout 里的 child.layout()
     * 位移，CHANGE 动画负责「同一个元素从旧位置滑到新位置」。
     *
     * <p>减动效时关掉动画，直接跳。
     */
    void setOrder(List<OxCardData> data){
        order=new ArrayList<>();
        for(OxCardData d:data)if(!d.hidden)order.add(d);
        if (org.telegram.ox.OxMode.isReducedMotion()) setLayoutTransition(null);
        else if (getLayoutTransition() == null) setLayoutTransition(buildTransition());
        requestLayout();
    }

    /** 重排动画：位移 + 淡入淡出，时长跟全局动效档位。 */
    private static android.animation.LayoutTransition buildTransition() {
        android.animation.LayoutTransition t = new android.animation.LayoutTransition();
        long dur = org.telegram.ox.ui.motion.OxMotion.duration("standard");
        t.setDuration(dur);
        t.setInterpolator(android.animation.LayoutTransition.APPEARING,
                org.telegram.ox.ui.motion.OxMotion.easing("standard"));
        t.setInterpolator(android.animation.LayoutTransition.DISAPPEARING,
                org.telegram.ox.ui.motion.OxMotion.easing("standard"));
        t.setInterpolator(android.animation.LayoutTransition.CHANGE_APPEARING,
                org.telegram.ox.ui.motion.OxMotion.easing("standard"));
        t.setInterpolator(android.animation.LayoutTransition.CHANGE_DISAPPEARING,
                org.telegram.ox.ui.motion.OxMotion.easing("standard"));
        t.setInterpolator(android.animation.LayoutTransition.CHANGING,
                org.telegram.ox.ui.motion.OxMotion.easing("standard"));
        // 卡片重排只关心位移，不淡出——淡出会让「同一元素」看起来像换了一个。
        t.setDuration(android.animation.LayoutTransition.CHANGING, dur);
        t.disableTransitionType(android.animation.LayoutTransition.DISAPPEARING);
        t.disableTransitionType(android.animation.LayoutTransition.APPEARING);
        return t;
    }
    @Override protected void onMeasure(int widthSpec,int heightSpec){
        int width=MeasureSpec.getSize(widthSpec),available=width-getPaddingLeft()-getPaddingRight();

        // 2026-11-12：列表模式下所有卡单列、固定行高。
        //
        // 可以调整为我之前说过的非瀑布流首页」。
        if (mode != MODE_WATERFALL) {
            measureAsList(available);
            int rowH = mode == MODE_COMPACT ? Math.round(unit * 0.62f) : unit;
            int n = 0;
            for (OxCardData d : order) if (!d.hidden) n++;
            int height = getPaddingTop() + getPaddingBottom()
                    + Math.max(0, n * rowH + Math.max(0, n - 1) * gap);
            setMeasuredDimension(width, resolveSize(height, heightSpec));
            return;
        }

        columns=getResources().getConfiguration().fontScale>=1.6f?1:2;
        int half=columns==1?available:(available-gap)/2,maxRow=0;
        List<OxCardSize> sizes=new ArrayList<>();for(OxCardData d:order)sizes.add(d.size);
        cells=OxCardLayout.pack(sizes,columns);
        for(int i=0;i<order.size();i++){
            View child=findViewWithTag("wrap:"+order.get(i).id);if(child==null)continue;
            OxCardLayout.Cell cell=cells.get(i);
            child.measure(MeasureSpec.makeMeasureSpec(cell.columns==columns?available:half,MeasureSpec.EXACTLY),
                    MeasureSpec.makeMeasureSpec(unit*cell.rows+gap*(cell.rows-1),MeasureSpec.EXACTLY));
            maxRow=Math.max(maxRow,cell.row+cell.rows);
        }
        int height=getPaddingTop()+getPaddingBottom()+Math.max(0,maxRow*unit+(maxRow-1)*gap);
        setMeasuredDimension(width,resolveSize(height,heightSpec));
    }

    /**
     * 列表模式下的测量：每张卡占满宽，行高按模式定。
     *
     * <p>同时重建 {@link #cells}，让 {@link #onLayout} 能按单列排。
     */
    private void measureAsList(int available) {
        int rowH = mode == MODE_COMPACT ? Math.round(unit * 0.62f) : unit;
        cells = new ArrayList<>();
        int row = 0;
        for (int i = 0; i < order.size(); i++) {
            OxCardData d = order.get(i);
            if (d.hidden) {
                cells.add(new OxCardLayout.Cell(0, row, 1, 1));
                continue;
            }
            View child = findViewWithTag("wrap:" + d.id);
            if (child != null) {
                child.measure(
                        MeasureSpec.makeMeasureSpec(available, MeasureSpec.EXACTLY),
                        MeasureSpec.makeMeasureSpec(rowH, MeasureSpec.EXACTLY));
            }
            cells.add(new OxCardLayout.Cell(0, row, 1, 1));
            row++;
        }
    }

    @Override protected void onLayout(boolean changed,int l,int t,int r,int b){
        int available=getWidth()-getPaddingLeft()-getPaddingRight();

        // 列表模式：单列，从上往下排。
        if (mode != MODE_WATERFALL) {
            int rowH = mode == MODE_COMPACT ? Math.round(unit * 0.62f) : unit;
            int y = getPaddingTop();
            for (int i = 0; i < order.size(); i++) {
                OxCardData d = order.get(i);
                if (d.hidden) continue;
                View child = findViewWithTag("wrap:" + d.id);
                if (child == null) continue;
                child.layout(getPaddingLeft(), y,
                        getPaddingLeft() + child.getMeasuredWidth(),
                        y + child.getMeasuredHeight());
                y += rowH + gap;
            }
            layoutTraversal();
            return;
        }

        int half=columns==1?available:(available-gap)/2;
        for(int i=0;i<order.size()&&i<cells.size();i++){
            View child=findViewWithTag("wrap:"+order.get(i).id);if(child==null)continue;
            OxCardLayout.Cell cell=cells.get(i);
            int x=getPaddingLeft()+cell.column*(half+gap),y=getPaddingTop()+cell.row*(unit+gap);
            child.layout(x,y,x+child.getMeasuredWidth(),y+child.getMeasuredHeight());
        }
        layoutTraversal();
    }

    /** 无障碍遍历顺序：按视觉位置（上→下、左→右）。 */
    private void layoutTraversal() {
        java.util.List<View> spatial=new java.util.ArrayList<>();
        for(int i=0;i<getChildCount();i++)spatial.add(getChildAt(i));
        spatial.sort((a,z)->a.getTop()==z.getTop()?Integer.compare(a.getLeft(),z.getLeft()):Integer.compare(a.getTop(),z.getTop()));
        int previous=View.NO_ID;
        for(View child:spatial){if(child instanceof ViewGroup&&((ViewGroup)child).getChildCount()>0){
            View body=((ViewGroup)child).getChildAt(0);body.setAccessibilityTraversalAfter(previous);previous=body.getId();}}
    }
    @Override protected LayoutParams generateDefaultLayoutParams(){return new LayoutParams(-2,-2);}
}
