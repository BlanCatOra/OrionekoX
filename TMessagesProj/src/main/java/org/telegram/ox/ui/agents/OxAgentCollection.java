package org.telegram.ox.ui.agents;

import android.animation.ValueAnimator;
import android.content.Context;
import android.graphics.RectF;
import android.view.View;
import androidx.annotation.NonNull;
import android.view.ViewGroup;
import android.widget.TextView;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.shell.OxMaterial;
import org.telegram.ox.ui.shell.OxPresentation;
import org.telegram.ox.ui.skin.SkinEngine;
import java.util.ArrayList;
import java.util.LinkedHashMap;
import java.util.List;

/** Stable native Agent rows morph between a reading list and a card collection. */
final class OxAgentCollection extends ViewGroup {
    private final LinkedHashMap<String,Row> rows=new LinkedHashMap<>();
    private final ArrayList<Row> visible=new ArrayList<>();
    private final LinkedHashMap<Row,RectF> current=new LinkedHashMap<>(),from=new LinkedHashMap<>(),target=new LinkedHashMap<>();
    private ValueAnimator animator;
    private boolean cards;
    private float mode,fromMode;
    private int knownWidth;
    private android.widget.ScrollView viewport;
    private Row scrollAnchor;
    private float anchorOffset,anchorFrom,anchorTo;
    /** 拖拽重排（LB16.2）：正在拖的 Row，null 表示没在拖。 */
    private Row dragRow;
    /** 拖拽起点（相对本 View）。 */
    private float dragStartX, dragStartY;
    /** 拖拽中手指位置。 */
    private float dragX, dragY;
    /** 顺序变化回调（落盘用）。 */
    private java.util.function.Consumer<java.util.List<String>> orderListener;
    private OxAgentListView.OnAgentClick click;
    private OxAgentListView.OnAgentLongClick longClick;
    OxAgentCollection(Context context,boolean cards){
        super(context);this.cards=cards;mode=cards?1:0;setClipChildren(false);setClipToPadding(false);setPadding(dp(16),dp(8),dp(16),dp(16));
        getViewTreeObserver().addOnPreDrawListener(()->{if(animator!=null&&OxMotion.reduced())settle();return true;});
    }
    void callbacks(OxAgentListView.OnAgentClick click,OxAgentListView.OnAgentLongClick longClick){this.click=click;this.longClick=longClick;}

    /** 设置顺序变化回调（LB16.2 落盘）。 */
    void orderListener(java.util.function.Consumer<java.util.List<String>> listener){orderListener=listener;}

    /** 当前可见顺序的 id 列表。 */
    @NonNull java.util.List<String> order(){
        java.util.ArrayList<String> ids=new java.util.ArrayList<>();
        for(Row row:visible)ids.add(row.agent.id);
        return ids;
    }

    /** 按给定 id 顺序重排可见列表（LB16.2 恢复偏好）。 */
    void applyOrder(@NonNull java.util.List<String> ids){
        if(ids.isEmpty())return;
        java.util.LinkedHashMap<String,Row> byId=new java.util.LinkedHashMap<>();
        for(Row row:visible)byId.put(row.agent.id,row);
        java.util.ArrayList<Row> next=new java.util.ArrayList<>();
        for(String id:ids){Row row=byId.remove(id);if(row!=null)next.add(row);}
        next.addAll(byId.values());
        if(next.size()!=visible.size())return;
        visible.clear();visible.addAll(next);
        from.clear();target.clear();current.clear();knownWidth=0;requestLayout();
    }

    /** 是否正在拖拽。 */
    boolean dragging(){return dragRow!=null;}
    void viewport(android.widget.ScrollView view){viewport=view;}
    private Row firstVisible(){
        if(viewport==null)return null;int top=viewport.getScrollY()-getTop();
        for(Row row:visible)if(row.getBottom()>top)return row;return null;
    }
    void saveViewport(android.os.Bundle state){
        Row row=firstVisible();if(row==null)return;
        state.putString("agent-anchor",row.agent.id);state.putFloat("agent-offset",row.getTop()+getTop()-viewport.getScrollY());
    }
    boolean restoreViewport(android.os.Bundle state){
        Row row=rows.get(state.getString("agent-anchor"));if(row==null||!visible.contains(row))return false;
        scrollAnchor=row;anchorOffset=anchorFrom=anchorTo=state.getFloat("agent-offset");requestLayout();return true;
    }
    void data(List<OxAgentListView.Agent> agents,boolean archived){
        stop();mode=cards?1:0;visible.clear();
        java.util.HashSet<String> ids=new java.util.HashSet<>();
        for(OxAgentListView.Agent agent:agents){
            if(!ids.add(agent.id))continue;
            Row row=rows.get(agent.id);if(row==null){row=new Row(getContext());rows.put(agent.id,row);addView(row);}
            row.update(agent);row.setVisibility(agent.archived==archived?VISIBLE:GONE);if(row.getVisibility()==VISIBLE)visible.add(row);
        }
        java.util.Iterator<java.util.Map.Entry<String,Row>> iterator=rows.entrySet().iterator();
        while(iterator.hasNext()){java.util.Map.Entry<String,Row> entry=iterator.next();if(!ids.contains(entry.getKey())){removeView(entry.getValue());iterator.remove();}}
        scrollAnchor=null;from.clear();target.clear();current.clear();knownWidth=0;requestLayout();
    }
    void restyle(){for(Row row:rows.values())row.style();}
    boolean cards(){return cards;}
    boolean moving(){return animator!=null;}
    float mode(){return mode;}
    void mode(boolean next,boolean animate){
        if(cards==next&&animator==null)return;
        stop();scrollAnchor=firstVisible();
        if(scrollAnchor!=null)anchorOffset=anchorFrom=anchorTo=scrollAnchor.getTop()+getTop()-viewport.getScrollY();
        cards=next;
        if(visible.isEmpty()||getWidth()==0||!animate||OxMotion.reduced()||!isAttachedToWindow()){settle();return;}
        from.clear();for(Row row:visible)from.put(row,new RectF(row.getLeft(),row.getTop(),row.getRight(),row.getBottom()));
        fromMode=mode;targets(getWidth());
        if(scrollAnchor!=null&&target.containsKey(scrollAnchor))anchorTo=Math.max(anchorFrom,Math.min(0,dp(32)-target.get(scrollAnchor).height()));
        ValueAnimator change=ValueAnimator.ofFloat(0,1);animator=change;change.setDuration(OxMotion.duration("slow"));change.setInterpolator(OxMotion.easing("decelerate"));
        change.addUpdateListener(value->{if(animator!=change)return;float t=(float)value.getAnimatedValue();mode=mix(fromMode,cards?1:0,t);anchorOffset=mix(anchorFrom,anchorTo,t);
            for(Row row:visible){RectF a=from.get(row),b=target.get(row);current.put(row,new RectF(mix(a.left,b.left,t),mix(a.top,b.top,t),mix(a.right,b.right,t),mix(a.bottom,b.bottom,t)));}
            requestLayout();
        });
        change.addListener(new android.animation.AnimatorListenerAdapter(){@Override public void onAnimationEnd(android.animation.Animator value){if(animator==change){animator=null;settle();}}});change.start();
    }
    private void stop(){if(animator!=null){ValueAnimator old=animator;animator=null;old.cancel();}}
    private void settle(){stop();mode=cards?1:0;anchorOffset=anchorTo;if(getWidth()>0){targets(getWidth());copyTarget();}requestLayout();}
    private void copyTarget(){current.clear();for(java.util.Map.Entry<Row,RectF> entry:target.entrySet())current.put(entry.getKey(),new RectF(entry.getValue()));}
    private void targets(int width){
        target.clear();int available=Math.max(1,width-getPaddingLeft()-getPaddingRight());
        int columns=cards&&getResources().getConfiguration().fontScale<1.6f&&available>=dp(320)?2:1;
        int gap=dp(12),cell=(available-gap*(columns-1))/columns,y=getPaddingTop();
        for(int i=0;i<visible.size();i+=columns){int height=0;
            for(int j=i;j<Math.min(i+columns,visible.size());j++)height=Math.max(height,visible.get(j).preferredHeight(cell,cards));
            for(int j=i;j<Math.min(i+columns,visible.size());j++){int x=getPaddingLeft()+(j-i)*(cell+gap);target.put(visible.get(j),new RectF(x,y,x+cell,y+height));}
            y+=height+gap;
        }
    }
    @Override protected void onMeasure(int widthSpec,int heightSpec){
        int width=MeasureSpec.getSize(widthSpec);
        if(width!=knownWidth||current.size()!=visible.size()){stop();mode=cards?1:0;knownWidth=width;targets(width);copyTarget();}
        int height=getPaddingTop();
        for(Row row:visible){RectF box=current.get(row);if(box==null)continue;int w=Math.max(1,Math.round(box.width())),h=Math.max(1,Math.round(box.height()));row.measure(MeasureSpec.makeMeasureSpec(w,MeasureSpec.EXACTLY),MeasureSpec.makeMeasureSpec(h,MeasureSpec.EXACTLY));height=Math.max(height,Math.round(box.bottom));}
        setMeasuredDimension(width,height+getPaddingBottom());
    }
    /**
     * 拖拽重排（LB16.2）。
     *
     * <p>长按 400ms 进入拖拽，移动时按手指位置交换 visible 顺序，
     * 松手落盘。拖拽中不响应点击，避免误触。
     *
     * <p>用 postDelayed 做长按判定——View 自己的 OnLongClickListener 会被
     * Row 的点击吃掉。
     */
    @Override public boolean onInterceptTouchEvent(android.view.MotionEvent event){
        if(event.getActionMasked()==android.view.MotionEvent.ACTION_DOWN){
            Row hit=rowAt(event.getX(),event.getY());
            if(hit!=null){
                pendingRow=hit;pendingX=event.getX();pendingY=event.getY();
                postDelayed(longPress,android.view.ViewConfiguration.getLongPressTimeout());
            }
            return false;
        }
        return dragRow!=null;
    }

    @Override public boolean onTouchEvent(android.view.MotionEvent event){
        switch(event.getActionMasked()){
            case android.view.MotionEvent.ACTION_MOVE:
                if(dragRow!=null){
                    dragX=event.getX();dragY=event.getY();
                    reorderUnder(dragX,dragY);
                    requestLayout();
                    return true;
                }
                break;
            case android.view.MotionEvent.ACTION_UP:
            case android.view.MotionEvent.ACTION_CANCEL:
                removeCallbacks(longPress);
                pendingRow=null;
                if(dragRow!=null){
                    dragRow=null;
                    settle();
                    if(orderListener!=null)orderListener.accept(order());
                    return true;
                }
                break;
            default:break;
        }
        return dragRow!=null;
    }

    private Row pendingRow;
    private float pendingX,pendingY;
    private final Runnable longPress=()->{
        if(pendingRow==null)return;
        dragRow=pendingRow;dragX=pendingX;dragY=pendingY;
        dragRow.setElevation(dp(8));
        dragRow.setAlpha(0.92f);
        performHapticFeedback(android.view.HapticFeedbackConstants.LONG_PRESS);
    };

    /** 找坐标下的 Row。 */
    private Row rowAt(float x,float y){
        for(Row row:visible){
            RectF box=current.get(row);
            if(box!=null&&box.contains(x,y))return row;
        }
        return null;
    }

    /** 手指移到某位置时，把 dragRow 换到那一格。 */
    private void reorderUnder(float x,float y){
        if(dragRow==null)return;
        Row under=rowAt(x,y);
        if(under==null||under==dragRow)return;
        int fromIndex=visible.indexOf(dragRow),toIndex=visible.indexOf(under);
        if(fromIndex<0||toIndex<0||fromIndex==toIndex)return;
        visible.remove(fromIndex);visible.add(toIndex,dragRow);
        // 重排后按新顺序算目标位置，动画过渡。
        from.clear();for(Row row:visible){RectF box=current.get(row);if(box!=null)from.put(row,new RectF(box));}
        target.clear();targets(getWidth());
        animateReorder();
    }

    /** 顺序变化动画：从当前位置滑到新位置。 */
    private void animateReorder(){
        if(OxMotion.reduced()||!isAttachedToWindow()){copyTarget();return;}
        stop();
        ValueAnimator change=ValueAnimator.ofFloat(0,1);animator=change;
        change.setDuration(OxMotion.duration("standard"));
        change.setInterpolator(OxMotion.easing("standard"));
        change.addUpdateListener(value->{
            if(animator!=change)return;
            float t=(float)value.getAnimatedValue();
            for(Row row:visible){
                RectF a=from.get(row),b=target.get(row);
                if(a==null||b==null)continue;
                current.put(row,new RectF(mix(a.left,b.left,t),mix(a.top,b.top,t),mix(a.right,b.right,t),mix(a.bottom,b.bottom,t)));
            }
            requestLayout();
        });
        change.addListener(new android.animation.AnimatorListenerAdapter(){
            @Override public void onAnimationEnd(android.animation.Animator value){
                if(animator==change){animator=null;copyTarget();requestLayout();}
            }
        });
        change.start();
    }

    @Override protected void onLayout(boolean changed,int l,int t,int r,int b){
        int previous=View.NO_ID;
        for(Row row:visible){row.setAccessibilityTraversalAfter(previous);previous=row.getId();RectF box=current.get(row);if(box==null)continue;row.layout(Math.round(box.left),Math.round(box.top),Math.round(box.right),Math.round(box.bottom));OxMaterial.cornerRadius(row,18+6*mode);}
        if(scrollAnchor!=null&&viewport!=null){
            float offset=animator==null?Math.max(anchorOffset,Math.min(0,dp(32)-scrollAnchor.getHeight())):anchorOffset;
            viewport.scrollTo(0,Math.round(scrollAnchor.getTop()+getTop()-offset));if(animator==null)scrollAnchor=null;
        }
    }
    @Override protected void onDetachedFromWindow(){settle();scrollAnchor=null;super.onDetachedFromWindow();}
    @Override protected void onWindowVisibilityChanged(int visibility){super.onWindowVisibilityChanged(visibility);if(visibility!=VISIBLE&&rows!=null)settle();}
    @Override public void onWindowFocusChanged(boolean focus){super.onWindowFocusChanged(focus);if(!focus)settle();}
    private int dp(float value){return Math.round(value*getResources().getDisplayMetrics().density);}
    private static float mix(float a,float b,float t){return a+(b-a)*t;}

    private final class Row extends ViewGroup {
        private final TextView avatar,name,subtitle,badge;
        private OxAgentListView.Agent agent;
        private int avatarExtent;
        Row(Context context){
            super(context);setClickable(true);setFocusable(true);setClipChildren(false);setClipToPadding(false);setTag("agent-row");setId(View.generateViewId());
            avatar=text(16);avatar.setTag("avatar-agent");avatar.setGravity(android.view.Gravity.CENTER);name=text(15);name.setTypeface(org.telegram.ox.ui.font.OxFonts.medium(context));subtitle=text(12);badge=text(11);badge.setGravity(android.view.Gravity.CENTER);badge.setPadding(dp(8),dp(4),dp(8),dp(4));badge.setMinWidth(dp(24));
            addView(avatar);addView(name);addView(subtitle);addView(badge);
            if(android.os.Build.VERSION.SDK_INT>=28)setScreenReaderFocusable(true);
            for(View child:new View[]{avatar,name,subtitle,badge})child.setImportantForAccessibility(IMPORTANT_FOR_ACCESSIBILITY_NO);
            setOnClickListener(v->{if(click!=null&&agent!=null)click.onClick(agent);});
            setOnLongClickListener(v->{if(longClick==null||agent==null)return false;longClick.onLongClick(agent,this);return true;});OxMotion.press(this);
        }
        private TextView text(int sp){TextView view=new TextView(getContext());view.setTextSize(sp);view.setTypeface(org.telegram.ox.ui.font.OxFonts.regular(getContext()));view.setIncludeFontPadding(false);view.setSingleLine(true);view.setEllipsize(android.text.TextUtils.TruncateAt.END);return view;}
        void update(OxAgentListView.Agent data){agent=data;setTag(org.telegram.ox.R.id.ox_component,"agent."+data.id);name.setText(data.name);subtitle.setText(data.subtitle);
            avatar.setText(data.name.isEmpty()?"?":data.name.substring(0,data.name.offsetByCodePoints(0,1)));avatar.measure(MeasureSpec.makeMeasureSpec(0,MeasureSpec.UNSPECIFIED),MeasureSpec.makeMeasureSpec(0,MeasureSpec.UNSPECIFIED));avatarExtent=Math.max(dp(44),Math.max(avatar.getMeasuredWidth(),avatar.getMeasuredHeight())+dp(8));badge.setText(String.valueOf(data.unread));badge.setVisibility(data.unread>0?VISIBLE:GONE);
            setContentDescription(data.name+"，"+data.subtitle+(data.unread>0?"，"+data.unread+"条未读":""));style();
        }
        void style(){boolean dark=SkinEngine.isDark();int fg=OxMaterial.foreground(dark);name.setTextColor(fg);subtitle.setTextColor(OxMaterial.muted(dark));avatar.setTextColor(fg);
            avatar.setBackground(OxPresentation.rounded(dark?0x22FFFFFF:0x16000000,0,dp(22),0));badge.setTextColor(dark?0xFFFFA39C:0xFF9C2630);badge.setBackground(OxPresentation.rounded(dark?0x33A93239:0x1AA93239,0,dp(14),0));
            if(OxMaterial.enabled())OxMaterial.apply(this,OxMaterial.resolve(OxMaterial.Layer.CONTENT,org.telegram.ox.OxMode.getMaterialStudy(),18+6*mode),OxMaterial.surface(dark),0);
            else setBackground(OxPresentation.rounded(dark?0xFF272A2E:0xFFFFFFFF,dark?0x30FFFFFF:0x18000000,dp(18+6*mode),dp(.5f)));
        }
        int preferredHeight(int width,boolean card){
            int textWidth=Math.max(1,width-(card?dp(40):avatarExtent+dp(40)));measureText(name,textWidth);measureText(subtitle,textWidth);
            return card?dp(20+12+6+20)+avatarExtent+name.getMeasuredHeight()+subtitle.getMeasuredHeight():Math.max(Math.max(dp(68),avatarExtent+dp(24)),dp(28+4)+name.getMeasuredHeight()+subtitle.getMeasuredHeight());
        }
        private void measureText(TextView text,int width){text.measure(MeasureSpec.makeMeasureSpec(Math.max(1,width),MeasureSpec.EXACTLY),MeasureSpec.makeMeasureSpec(0,MeasureSpec.UNSPECIFIED));}
        @Override protected void onMeasure(int widthSpec,int heightSpec){
            int width=MeasureSpec.getSize(widthSpec),height=MeasureSpec.getSize(heightSpec),space=dp(14),avatarSize=avatarExtent;
            avatar.measure(MeasureSpec.makeMeasureSpec(avatarSize,MeasureSpec.EXACTLY),MeasureSpec.makeMeasureSpec(avatarSize,MeasureSpec.EXACTLY));
            badge.measure(MeasureSpec.makeMeasureSpec(dp(56),MeasureSpec.AT_MOST),MeasureSpec.makeMeasureSpec(0,MeasureSpec.UNSPECIFIED));
            int badgeSpace=badge.getVisibility()==VISIBLE?badge.getMeasuredWidth()+dp(12):0;
            int textLeft=Math.round(mix(space+avatarSize+dp(12),dp(20),mode));
            int textRight=Math.round(mix(space+badgeSpace,dp(20),mode));
            measureText(name,width-textLeft-textRight);measureText(subtitle,width-textLeft-textRight);setMeasuredDimension(width,height);
        }
        @Override protected void onLayout(boolean changed,int l,int t,int r,int b){
            int width=getWidth(),height=getHeight(),space=dp(14),avatarSize=avatarExtent;
            int ax=Math.round(mix(space,dp(20),mode)),ay=Math.round(mix((height-avatarSize)/2f,dp(20),mode));avatar.layout(ax,ay,ax+avatarSize,ay+avatarSize);OxMaterial.cornerRadius(avatar,avatarSize/getResources().getDisplayMetrics().density/2);
            int listY=(height-name.getMeasuredHeight()-subtitle.getMeasuredHeight()-dp(4))/2;
            int nx=Math.round(mix(space+avatarSize+dp(12),dp(20),mode)),ny=Math.round(mix(listY,dp(20+12)+avatarExtent,mode));
            name.layout(nx,ny,nx+name.getMeasuredWidth(),ny+name.getMeasuredHeight());int sy=ny+name.getMeasuredHeight()+Math.round(mix(dp(4),dp(6),mode));subtitle.layout(nx,sy,nx+subtitle.getMeasuredWidth(),sy+subtitle.getMeasuredHeight());
            int bx=width-dp(16)-badge.getMeasuredWidth(),by=Math.round(mix((height-badge.getMeasuredHeight())/2f,dp(20),mode));badge.layout(bx,by,bx+badge.getMeasuredWidth(),by+badge.getMeasuredHeight());OxMaterial.cornerRadius(badge,badge.getMeasuredHeight()/getResources().getDisplayMetrics().density/2);
        }
    }
}
