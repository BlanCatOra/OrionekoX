package org.telegram.ox.ui.shell;

import android.graphics.Rect;
import android.view.MotionEvent;
import android.view.TouchDelegate;
import android.view.View;
import android.view.ViewGroup;
import java.lang.ref.WeakReference;
import java.util.ArrayList;
import java.util.WeakHashMap;

/** Expands compact visual capsules without replacing the parent's other delegates. */
final class OxTouchTargets {
    private static final WeakHashMap<ViewGroup,WeakReference<Group>> groups=new WeakHashMap<>();
    static void register(View view){
        view.post(()->{
            if(!(view.getParent() instanceof ViewGroup))return;
            ViewGroup parent=(ViewGroup)view.getParent();
            WeakReference<Group> reference=groups.get(parent);Group group=reference==null?null:reference.get();
            if(group==null){group=new Group(parent);groups.put(parent,new WeakReference<>(group));parent.setTouchDelegate(group);}
            group.add(view);
        });
    }
    private static final class Group extends TouchDelegate {
        final ArrayList<WeakReference<View>> children=new ArrayList<>();TouchDelegate active;final TouchDelegate fallback;
        Group(View parent){super(new Rect(),parent);fallback=android.os.Build.VERSION.SDK_INT>=29?parent.getTouchDelegate():null;}
        void add(View view){for(WeakReference<View> child:children)if(child.get()==view)return;children.add(new WeakReference<>(view));}
        @Override public boolean onTouchEvent(MotionEvent event){
            if(event.getActionMasked()==MotionEvent.ACTION_DOWN){
                active=null;View closest=null;Rect best=null;float score=Float.MAX_VALUE;
                children.removeIf(reference->reference.get()==null||reference.get().getParent()==null);
                for(WeakReference<View> reference:children){View child=reference.get();
                    if(child==null||!child.isShown()||!child.isEnabled())continue;
                    Rect actual=new Rect();child.getHitRect(actual);Rect hit=new Rect(actual);
                    int min=Math.round(48*child.getResources().getDisplayMetrics().density);
                    hit.inset(-Math.max(0,(min-hit.width())/2),-Math.max(0,(min-hit.height())/2));
                    if(!hit.contains((int)event.getX(),(int)event.getY()))continue;
                    float distance=(float)Math.hypot(event.getX()-actual.centerX(),event.getY()-actual.centerY());
                    if(actual.contains((int)event.getX(),(int)event.getY()))distance-=10000;
                    if(distance<score){score=distance;closest=child;best=hit;}
                }
                if(closest!=null)active=new TouchDelegate(best,closest);
            }
            if(active==null)return fallback!=null&&fallback.onTouchEvent(event);
            MotionEvent copy=MotionEvent.obtain(event);boolean handled=active.onTouchEvent(copy);copy.recycle();
            if(event.getActionMasked()==MotionEvent.ACTION_UP||event.getActionMasked()==MotionEvent.ACTION_CANCEL)active=null;
            return handled;
        }
    }
}
