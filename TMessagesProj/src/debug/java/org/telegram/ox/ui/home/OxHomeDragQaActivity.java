package org.telegram.ox.ui.home;

import android.app.Activity;
import android.content.Context;
import android.content.ContextWrapper;
import android.os.Bundle;
import android.os.SystemClock;
import android.view.MotionEvent;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.ox.ui.shell.OxInsets;
import org.telegram.ox.ui.shell.OxMaterialScene;
import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;

/** Drives the production card listener. Layout writes are isolated in a QA-only preference. */
public final class OxHomeDragQaActivity extends Activity {
    private OxHomeView home;private OxMaterialScene scene;private View source;private long down;
    private float fromX,fromY,toX,toY;private final JSONArray checks=new JSONArray(),events=new JSONArray(),scrollSamples=new JSONArray();private String scenario;
    private ArrayList<String> before;private Context isolated;private float maxDeform,maxAngle;
    @Override public void onCreate(Bundle state){
        super.onCreate(state);overridePendingTransition(0,0);getWindow().setWindowAnimations(0);
        org.telegram.ox.ui.settings.OxSettingsActivity.loadSkinIfNeeded(this);
        scenario=getIntent().getStringExtra("case");
        android.view.ContextThemeWrapper themed=new android.view.ContextThemeWrapper(this,getTheme());
        android.content.res.Configuration config=new android.content.res.Configuration(getResources().getConfiguration());config.fontScale=getIntent().getFloatExtra("font",config.fontScale);themed.applyOverrideConfiguration(config);
        isolated=new ContextWrapper(themed){
            @Override public android.content.SharedPreferences getSharedPreferences(String name,int mode){return super.getSharedPreferences("ox_home_cards".equals(name)?"ox_drag_qa_cards":name,mode);}
            @Override public Context getApplicationContext(){return this;}
        };
        isolated.getSharedPreferences("ox_home_cards",MODE_PRIVATE).edit().remove("layout").commit();
        scene=new OxMaterialScene(this,"home");setContentView(scene);OxInsets.edgeToEdge(this);OxInsets.applyBoth(scene);
        home=new OxHomeView(isolated);scene.addView(home,new FrameLayout.LayoutParams(-1,-1));home.setEditing(true);
        if(scenario!=null&&scenario.startsWith("edge_")){
            Bundle seed=new Bundle();home.saveEditState(seed);ArrayList<String> layout=new ArrayList<>();
            for(int i=0;i<40;i++)layout.add("notes@qa-edge-"+i+"|1x1|false");
            for(String entry:seed.getStringArrayList("ox.cards.draft"))layout.add(entry.substring(0,entry.lastIndexOf('|')+1)+"true");
            seed.putStringArrayList("ox.cards.before",new ArrayList<>(layout));seed.putStringArrayList("ox.cards.draft",layout);home.restoreEditState(seed);
        }
        if(getIntent().hasExtra("size")){
            Bundle seed=new Bundle();home.saveEditState(seed);ArrayList<String> layout=new ArrayList<>();
            layout.add("memory|"+getIntent().getStringExtra("size")+"|false");layout.add("files|1x1|false");
            for(String entry:seed.getStringArrayList("ox.cards.draft"))if(!entry.startsWith("memory|")&&!entry.startsWith("files|"))layout.add(entry);
            seed.putStringArrayList("ox.cards.before",new ArrayList<>(layout));seed.putStringArrayList("ox.cards.draft",layout);home.restoreEditState(seed);
        }
        scene.getViewTreeObserver().addOnPreDrawListener(()->{View lens=home.findViewWithTag("drag-card-lens");if(lens!=null && lens.isShown()){maxDeform=Math.max(maxDeform,Math.max(Math.abs(lens.getScaleX()-1.025f),Math.abs(lens.getScaleY()-1.025f)));maxAngle=Math.max(maxAngle,Math.abs(lens.getRotation()));}return true;});
        home.postDelayed(this::run,600);
    }
    private ArrayList<String> draft(){Bundle state=new Bundle();home.saveEditState(state);ArrayList<String> value=state.getStringArrayList("ox.cards.draft");return value==null?new ArrayList<>():value;}
    private void run(){
        before=draft();
        if(scenario!=null&&scenario.startsWith("edge_")){runEdge();return;}
        if("library".equals(scenario)){home.findViewWithTag("add-card").performClick();awaitAdded(SystemClock.uptimeMillis()+30000);return;}
        ViewGroup wrap=home.findViewWithTag("wrap:memory");View target=home.findViewWithTag("wrap:files");source=wrap.getChildAt(0);
        int[] at=new int[2];wrap.getLocationOnScreen(at);fromX=at[0]+wrap.getWidth()/2f;fromY=at[1]+wrap.getHeight()/2f;
        target.getLocationOnScreen(at);toX=at[0]+target.getWidth()/2f;toY=at[1]+target.getHeight()/2f;
        check("touch centres inside visible viewport",fromX>=0&&fromX<=scene.getWidth()&&toX>=0&&toX<=scene.getWidth()&&fromY>=0&&fromY<=scene.getHeight()&&toY>=0&&toY<=scene.getHeight());
        touch(MotionEvent.ACTION_DOWN,fromX,fromY);
        later(40,()->touchAt(MotionEvent.ACTION_MOVE,fromX+(toX-fromX)*.35f,fromY+(toY-fromY)*.35f,down+40));
        later(80,()->touchAt(MotionEvent.ACTION_MOVE,toX,toY,down+80));
        awaitCollision(SystemClock.uptimeMillis()+3500,wrap,target);
    }
    private android.widget.ScrollView findScroll(View view){if(view instanceof android.widget.ScrollView)return (android.widget.ScrollView)view;if(view instanceof ViewGroup)for(int i=0;i<((ViewGroup)view).getChildCount();i++){android.widget.ScrollView found=findScroll(((ViewGroup)view).getChildAt(i));if(found!=null)return found;}return null;}
    private void sample(android.widget.ScrollView scroll){try{scrollSamples.put(new JSONObject().put("time",SystemClock.uptimeMillis()).put("y",scroll.getScrollY()));}catch(Exception e){throw new RuntimeException(e);}}
    private void runEdge(){
        android.widget.ScrollView scroll=findScroll(home);int max=Math.max(0,scroll.getChildAt(0).getHeight()-scroll.getHeight());check("controlled long grid can scroll",max>dp(1000));
        scroll.scrollTo(0,"edge_boundary".equals(scenario)?max-dp(100):max/2);
        later(120,()->{
            int[] area=new int[2];scroll.getLocationOnScreen(area);ArrayList<View> wrappers=new ArrayList<>();collect(home,wrappers);ViewGroup selected=null;
            for(View wrap:wrappers){int[] at=new int[2];wrap.getLocationOnScreen(at);if(at[1]>=area[1]+dp(80)&&at[1]+wrap.getHeight()<=area[1]+scroll.getHeight()-dp(80)){selected=(ViewGroup)wrap;break;}}
            check("source is actually visible",selected!=null);if(selected==null){save();return;}
            source=selected.getChildAt(0);int[] at=new int[2];selected.getLocationOnScreen(at);fromX=toX=at[0]+selected.getWidth()/2f;fromY=at[1]+selected.getHeight()/2f;
            boolean up="edge_up".equals(scenario);toY=up?area[1]+dp(2):area[1]+scroll.getHeight()-dp(2);int initial=scroll.getScrollY();touch(MotionEvent.ACTION_DOWN,fromX,fromY);touch(MotionEvent.ACTION_MOVE,toX,toY);sample(scroll);long started=SystemClock.uptimeMillis();
            later(550,()->awaitEdge(scroll,initial,up,"edge_boundary".equals(scenario)?max:-1,SystemClock.uptimeMillis()+6000,()->{
                int moved=scroll.getScrollY()-initial;sample(scroll);check("holding edge scrolls in requested direction",up?moved<-dp(50):moved>dp(50));check("scroll speed bounded by elapsed time",Math.abs(moved)<=dp(720)*(SystemClock.uptimeMillis()-started)/1000f+dp(20));
                View lens=home.findViewWithTag("drag-card-lens");int[] lensAt=new int[2];lens.getLocationOnScreen(lensAt);check("moving lens stays under held pointer",Math.abs(lensAt[1]+lens.getHeight()*lens.getScaleY()/2f-toY)<=dp(2));
                if("edge_reverse".equals(scenario)||"edge_boundary".equals(scenario)){
                    if("edge_boundary".equals(scenario))check("scroll clamps at actual content boundary",scroll.getScrollY()==max);
                    int turn=scroll.getScrollY();toY=area[1]+dp(2);touch(MotionEvent.ACTION_MOVE,toX,toY);later(550,()->awaitEdge(scroll,turn,true,-1,SystemClock.uptimeMillis()+6000,()->{sample(scroll);check("edge reversal moves without stale direction",scroll.getScrollY()<turn-dp(50));finishEdge(scroll);}));
                }else finishEdge(scroll);
            }));
        });
    }
    private void awaitEdge(android.widget.ScrollView scroll,int start,boolean up,int boundary,long deadline,Runnable done){
        boolean reached=boundary>=0?scroll.getScrollY()==boundary:(up?start-scroll.getScrollY():scroll.getScrollY()-start)>dp(50);
        if(!reached&&SystemClock.uptimeMillis()<deadline){later(100,()->awaitEdge(scroll,start,up,boundary,deadline,done));return;}done.run();
    }
    private void finishEdge(android.widget.ScrollView scroll){
        boolean detached="edge_detach".equals(scenario),cancel="edge_cancel".equals(scenario);int stopped=scroll.getScrollY();
        if(detached)scene.removeView(home);else touch(cancel?MotionEvent.ACTION_CANCEL:MotionEvent.ACTION_UP,toX,toY);
        later(350,()->{sample(scroll);check("end of gesture stops automatic scrolling",scroll.getScrollY()==stopped);check("end of gesture clears moving overlay",!home.findViewWithTag("drag-card-lens").isShown());check("end of gesture restores visible originals",opaque(home));if(cancel||detached)check("edge cancel restores exact original draft",before.equals(draft()));save();});
    }
    private int dp(float value){return Math.round(value*getResources().getDisplayMetrics().density);}
    private void awaitAdded(long deadline){
        ArrayList<String> now=draft();if(now.size()==before.size()&&SystemClock.uptimeMillis()<deadline){later(100,()->awaitAdded(deadline));return;}
        check("catalogue adds exactly one independent instance",now.size()==before.size()+1&&now.subList(0,before.size()).equals(before));
        String added=now.size()>before.size()?now.get(now.size()-1):"";
        check("selected size reaches actual draft",added.startsWith("messages@")&&added.endsWith("|2x2|false"));
        home.discardEditing();home.setEditing(true);check("cancel home edit removes unsaved added card",before.equals(draft()));save();
    }
    private void awaitCollision(long deadline,ViewGroup wrap,View target){
        if(before.equals(draft()) && SystemClock.uptimeMillis()<deadline){later(50,()->awaitCollision(deadline,wrap,target));return;}
        later(0,()->{
            check("real collision changes draft",!before.equals(draft()));
            check("velocity changes live lens shape",maxDeform>.001f&&(Math.abs(toX-fromX)<8*getResources().getDisplayMetrics().density||maxAngle>.01f));
            check("native wrappers keep identity",home.findViewWithTag("wrap:memory")==wrap&&home.findViewWithTag("wrap:files")==target);
            ArrayList<String> once=draft();
            later(700,()->{
                check("stationary finger does not cascade swaps",once.equals(draft()));
                if("cancel".equals(scenario)){touch(MotionEvent.ACTION_CANCEL,toX,toY);later(200,()->{check("cancel restores whole draft",before.equals(draft()));check("cancel restores visible originals",opaque(home));save();});}
                else if("detach".equals(scenario)){scene.removeView(home);later(200,()->{check("detach restores whole draft",before.equals(draft()));check("detach clears moving overlay",opaque(home));save();});}
                else if("discard".equals(scenario)){touch(MotionEvent.ACTION_UP,toX,toY);later(220,()->{home.discardEditing();Bundle state=new Bundle();home.saveEditState(state);check("discard exits edit mode",!state.getBoolean("ox.cards.editing"));home.setEditing(true);check("discard restores whole draft",before.equals(draft()));save();});}
                else if("save".equals(scenario)){touch(MotionEvent.ACTION_UP,toX,toY);later(220,()->{home.saveEditing();later(600,()->{ArrayList<String> expected=once;scene.removeView(home);home=new OxHomeView(isolated);scene.addView(home,new FrameLayout.LayoutParams(-1,-1));home.setEditing(true);later(200,()->{check("actual save survives new home instance",expected.equals(draft()));save();});});});}
                else {touch(MotionEvent.ACTION_UP,toX,toY);later(250,()->{check("drop keeps reordered draft",once.equals(draft()));check("drop restores visible originals",opaque(home));save();});}
            });
        });
    }
    private boolean opaque(View view){if(view.getTag()!=null&&String.valueOf(view.getTag()).startsWith("wrap:")&&Math.abs(view.getAlpha()-1)>.001)return false;if(view instanceof ViewGroup)for(int i=0;i<((ViewGroup)view).getChildCount();i++)if(!opaque(((ViewGroup)view).getChildAt(i)))return false;return true;}
    private void touch(int action,float x,float y){if(action==MotionEvent.ACTION_DOWN)down=SystemClock.uptimeMillis();touchAt(action,x,y,SystemClock.uptimeMillis());}
    private void touchAt(int action,float x,float y,long eventTime){try{events.put(new JSONObject().put("action",action).put("elapsed",eventTime-down));}catch(Exception e){throw new RuntimeException(e);}int[] at=new int[2];source.getLocationOnScreen(at);MotionEvent event=MotionEvent.obtain(down,eventTime,action,x,y,0);event.offsetLocation(-at[0],-at[1]);source.dispatchTouchEvent(event);event.recycle();}
    private void later(long delay,Runnable run){scene.postDelayed(run,delay);}
    private void check(String name,boolean pass){try{checks.put(new JSONObject().put("name",name).put("pass",pass));}catch(Exception e){throw new RuntimeException(e);}}
    private void save(){try{check("final grid has no overlapping cards",noOverlap());File folder=new File(getFilesDir(),"ox-drag-qa");folder.mkdirs();try(FileOutputStream out=new FileOutputStream(new File(folder,"state.json"))){out.write(new JSONObject().put("nonce",getIntent().getStringExtra("nonce")).put("case",scenario).put("size",getIntent().getStringExtra("size")).put("font",isolated.getResources().getConfiguration().fontScale).put("checks",checks).put("max_deformation",maxDeform).put("max_angle",maxAngle).put("events",events).put("scroll_samples",scrollSamples).toString().getBytes(StandardCharsets.UTF_8));out.getFD().sync();}}catch(Exception e){throw new RuntimeException(e);}}
    private boolean noOverlap(){
        ArrayList<View> wrappers=new ArrayList<>();collect(home,wrappers);
        for(int i=0;i<wrappers.size();i++)for(int j=i+1;j<wrappers.size();j++){
            View a=wrappers.get(i),b=wrappers.get(j);if(a.getParent()!=b.getParent())continue;
            if(a.getLeft()<b.getRight()&&a.getRight()>b.getLeft()&&a.getTop()<b.getBottom()&&a.getBottom()>b.getTop())return false;
        }return !wrappers.isEmpty();
    }
    private void collect(View view,ArrayList<View> wrappers){if(view.getTag()!=null&&String.valueOf(view.getTag()).startsWith("wrap:"))wrappers.add(view);if(view instanceof ViewGroup)for(int i=0;i<((ViewGroup)view).getChildCount();i++)collect(((ViewGroup)view).getChildAt(i),wrappers);}
}
