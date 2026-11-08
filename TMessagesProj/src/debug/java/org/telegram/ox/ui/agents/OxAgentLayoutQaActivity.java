package org.telegram.ox.ui.agents;

import android.content.Context;
import android.content.ContextWrapper;
import android.content.SharedPreferences;
import android.os.Bundle;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import org.json.JSONArray;
import org.json.JSONObject;
import org.telegram.ox.ui.shell.OxMaterialActivity;
import org.telegram.ox.ui.shell.OxMaterialScene;
import org.telegram.ox.ui.shell.OxInsets;
import org.telegram.ox.ui.skin.SkinEngine;
import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.ArrayList;
import java.util.Arrays;
import java.util.List;

/** Controlled view models only; no agents or chat records are saved by this fixture. */
public final class OxAgentLayoutQaActivity extends OxMaterialActivity {
    private Context ui;private OxMaterialScene scene;private OxAgentListView list;private OxAgentCollection collection;
    private File folder;private String scenario;private final JSONArray checks=new JSONArray(),anchors=new JSONArray();private int clicks,longClicks,frames;private String selected;
    private int backs,creates;
    private boolean intermediate;private List<OxAgentListView.Agent> data;private View toggle;private List<View> originals;
    private SharedPreferences prefs(){return getSharedPreferences("orioneko_config",MODE_PRIVATE);}
    @Override public void onCreate(Bundle state){
        super.onCreate(state);getWindow().setWindowAnimations(0);overridePendingTransition(0,0);folder=new File(getFilesDir(),"ox-agent-layout-qa");folder.mkdirs();scenario=getIntent().getStringExtra("case");
        try{
            if("restore".equals(scenario)){restore();return;}
            File before=new File(folder,"before.json");if(!before.exists())write(before,new JSONObject().put("present",prefs().contains("material_reduce_motion")).put("value",prefs().getBoolean("material_reduce_motion",false)));
            prefs().edit().putBoolean("material_reduce_motion","reduced".equals(scenario)).commit();SkinEngine.setDark(!getIntent().getBooleanExtra("light",false));
            android.view.ContextThemeWrapper themed=new android.view.ContextThemeWrapper(this,getTheme());android.content.res.Configuration config=new android.content.res.Configuration(getResources().getConfiguration());config.fontScale=getIntent().getFloatExtra("font",config.fontScale);themed.applyOverrideConfiguration(config);
            ui=new ContextWrapper(themed){@Override public SharedPreferences getSharedPreferences(String name,int mode){return super.getSharedPreferences("ox_agent_list".equals(name)?"ox_agent_layout_qa":name,mode);}};
            if(!"reload".equals(scenario))ui.getSharedPreferences("ox_agent_list",MODE_PRIVATE).edit().putString("layout","list").commit();
            scene=new OxMaterialScene(this,"agents");setContentView(scene);OxInsets.edgeToEdge(this);OxInsets.applyBoth(scene);create();
            scene.getViewTreeObserver().addOnPreDrawListener(()->{frames++;if(collection.mode()>0&&collection.mode()<1)intermediate=true;return true;});scene.postDelayed(this::run,600);
        }catch(Exception e){throw new RuntimeException(e);}
    }
    private void create(){
        list=new OxAgentListView(ui,!"preview".equals(scenario));list.setOnAgentClick(agent->{clicks++;selected=agent.id;});list.setOnAgentLongClick((agent,view)->longClicks++);
        OxAgentListView.Agent one=new OxAgentListView.Agent("qa-one","布局样本 · 一","受控视图数据，不写入Agent记录"),two=new OxAgentListView.Agent("qa-two","布局样本 · 二","原生文字保持清晰"),blocked=new OxAgentListView.Agent("qa-blocked","布局样本 · 黑名单","仅供过滤检查");one.unread=3;blocked.archived=true;data=Arrays.asList(one,two,blocked);list.setAgents(data);
        scene.addView(list,new FrameLayout.LayoutParams(-1,-1));collection=(OxAgentCollection)list.findViewWithTag("agent-collection");toggle=list.findViewWithTag("agent-layout");
    }
    private List<View> visibleRows(){List<View> result=new ArrayList<>();for(int i=0;i<collection.getChildCount();i++)if(collection.getChildAt(i).getVisibility()==View.VISIBLE)result.add(collection.getChildAt(i));return result;}
    private void run(){
        originals=visibleRows();check("real native rows present",originals.size()==2);
        View title=list.findViewWithTag("agent-title");int[] titleAt=new int[2],listAt=new int[2];title.getLocationOnScreen(titleAt);list.getLocationOnScreen(listAt);check("header title optically centred",Math.abs(titleAt[0]+title.getWidth()/2f-listAt[0]-list.getWidth()/2f)<=1);
        if(android.os.Build.VERSION.SDK_INT>=26)check("keyboard focus uses material outline",!list.findViewWithTag("back").getDefaultFocusHighlightEnabled());
        if("flow_preview".equals(scenario)){
            scene.removeView(list);org.telegram.ox.ui.skineditor.OxFlowPreviewView flow=new org.telegram.ox.ui.skineditor.OxFlowPreviewView(ui);scene.addView(flow,new FrameLayout.LayoutParams(-1,-1));flow.push("agents");
            String before=ui.getSharedPreferences("ox_agent_list",MODE_PRIVATE).getString("layout","");int count=org.telegram.ox.OxAgentStore.listAgents().size();
            OxAgentListView page=findAgentPage(flow);check("actual flow contains Agent page",page!=null);if(page==null){save();return;}
            collection=(OxAgentCollection)page.findViewWithTag("agent-collection");page.findViewWithTag("agent-layout").performClick();
            later(650,()->{check("actual flow preview changes native layout",collection.cards());check("actual flow preview leaves preference unchanged",before.equals(ui.getSharedPreferences("ox_agent_list",MODE_PRIVATE).getString("layout","")));page.findViewWithTag("back").performClick();check("flow Back returns to preview stack",flow.currentKey().equals("splash"));check("flow Back does not finish editor",!isFinishing());flow.push("agents");OxAgentListView next=findAgentPage(flow);check("Agent preview can be reopened",next!=null);if(next!=null){next.findViewWithTag("newAgent").performClick();check("flow create opens preview profile",flow.currentKey().equals("profile"));}check("flow create does not save real Agent",org.telegram.ox.OxAgentStore.listAgents().size()==count);save();});return;
        }
        if("preview".equals(scenario)){
            String before=ui.getSharedPreferences("ox_agent_list",MODE_PRIVATE).getString("layout","");list.setOnBack(()->backs++);list.setOnCreateAgent(()->creates++);toggle.performClick();
            later(650,()->{check("preview mode still changes native layout",collection.cards());check("preview does not persist layout choice",before.equals(ui.getSharedPreferences("ox_agent_list",MODE_PRIVATE).getString("layout","")));list.findViewWithTag("back").performClick();list.findViewWithTag("newAgent").performClick();check("preview Back routed to preview owner",backs==1);check("preview create routed without saving Agent",creates==1);save();});return;
        }
        if("scroll_anchor".equals(scenario)){scrollAnchorCase();return;}
        if("reload".equals(scenario)){check("mode survives process restart",collection.cards());later(100,()->{geometry();save();});return;}
        if("empty".equals(scenario)){list.setAgents(new ArrayList<>());list.onSkinChanged();later(100,()->{check("empty data removes old rows",visibleRows().isEmpty());check("empty state survives restyle",findText(list,"还没有 Agent"));toggle.performClick();check("empty layout choice does not start an animation",collection.cards()&&collection.mode()==1&&!collection.moving());save();});return;}
        if("filter".equals(scenario)){findDesc(list,"查看黑名单").performClick();later(100,()->{check("blacklist has only archived row",visibleRows().size()==1&&"agent.qa-blocked".equals(visibleRows().get(0).getTag(org.telegram.ox.R.id.ox_component)));findDesc(list,"返回 Agent 列表").performClick();later(100,()->{check("filter preserves native row identities",visibleRows().equals(originals));save();});});return;}
        toggle.performClick();
        if("reduced".equals(scenario)){check("reduced mode immediate",collection.cards()&&collection.mode()==1&&!collection.moving());later(100,()->{geometry();save();});return;}
        if("detach".equals(scenario)){later(100,()->{scene.removeView(list);check("detaching stops motion",!collection.moving()&&collection.mode()==1);save();});return;}
        if("reverse".equals(scenario)){reverseWhenMoving(android.os.SystemClock.uptimeMillis()+2000);return;}
        later(650,()->{
            check("cards settle",collection.cards()&&collection.mode()==1&&!collection.moving());check("real intermediate layout rendered",intermediate);check("mode change preserves native identities",visibleRows().equals(originals));geometry();
            if("click".equals(scenario)){originals.get(0).performClick();originals.get(0).performLongClick();check("click routes the actual identity",clicks==1&&"qa-one".equals(selected));check("long click retained",longClicks==1);save();}
            else if("rebind".equals(scenario)){OxAgentListView.Agent fresh=new OxAgentListView.Agent("qa-one","修改后的布局样本","新副标题");list.setAgents(Arrays.asList(fresh,data.get(1),data.get(2)));later(100,()->{check("rebind keeps native identity",visibleRows().equals(originals));check("rebind refreshes visible text",findText(originals.get(0),"修改后的布局样本"));originals.get(0).performClick();check("rebind callback uses current identity",clicks==1&&"qa-one".equals(selected));save();});}
            else if("persist".equals(scenario)){scene.removeView(list);create();later(120,()->{check("new view reads actual saved preference",collection.cards());geometry();save();});}
            else save();
        });
    }
    private Bundle viewportState(){
        Bundle state=new Bundle();list.saveState(state);try{anchors.put(new JSONObject().put("id",state.getString("agent-anchor")).put("offset",state.getFloat("agent-offset")).put("scroll",state.getInt("scroll")));}catch(Exception e){throw new RuntimeException(e);}return state;
    }
    private void scrollAnchorCase(){
        List<OxAgentListView.Agent> longRows=new ArrayList<>();for(int i=0;i<24;i++)longRows.add(new OxAgentListView.Agent("qa-long-"+i,"阅读位置样本 "+i,"仅用于原生长列表检查"));list.setAgents(longRows);
        later(180,()->{
            android.widget.ScrollView scroll=(android.widget.ScrollView)collection.getParent().getParent();View anchor=visibleRows().get(6);scroll.scrollTo(0,anchor.getTop()+dp(10));Bundle before=viewportState();check("reading anchor identifies real row",before.getString("agent-anchor")!=null);
            toggle.performClick();later(650,()->{
                Bundle after=viewportState();check("mode preserves visible Agent identity",before.getString("agent-anchor").equals(after.getString("agent-anchor")));check("mode preserves visible offset",Math.abs(before.getFloat("agent-offset")-after.getFloat("agent-offset"))<=1);
                scene.removeView(list);create();list.setAgents(longRows);list.restoreState(after);
                later(180,()->{Bundle restored=viewportState();check("new view restores same reading identity",after.getString("agent-anchor").equals(restored.getString("agent-anchor")));check("new view restores reading offset",Math.abs(after.getFloat("agent-offset")-restored.getFloat("agent-offset"))<=1);
                    android.widget.ScrollView nextScroll=(android.widget.ScrollView)collection.getParent().getParent();View deep=visibleRows().get(6);nextScroll.scrollTo(0,deep.getBottom()-dp(8));Bundle clipped=viewportState();toggle.performClick();
                    later(650,()->{Bundle finalState=viewportState();check("reverse from clipped card retains Agent",clipped.getString("agent-anchor").equals(finalState.getString("agent-anchor")));View same=visibleRows().get(6);check("reverse keeps readable part of target row",same.getBottom()-nextScroll.getScrollY()>=dp(32)-1);save();});
                });
            });
        });
    }
    private int dp(float value){return Math.round(value*getResources().getDisplayMetrics().density);}
    private void reverseWhenMoving(long deadline){
        if(collection.mode()==0&&android.os.SystemClock.uptimeMillis()<deadline){later(10,()->reverseWhenMoving(deadline));return;}
        check("reverse interrupts real transition",collection.mode()>0&&collection.mode()<1);float before=collection.mode();toggle.performClick();check("reverse retains current progress",Math.abs(collection.mode()-before)<.001f);
        later(650,()->{check("reverse settles list",!collection.cards()&&collection.mode()==0&&!collection.moving());check("reverse keeps native identities",visibleRows().equals(originals));geometry();save();});
    }
    private void geometry(){
        List<View> rows=visibleRows();boolean overlap=false,inside=true,sharp=true;int previous=View.NO_ID;
        for(int i=0;i<rows.size();i++){View row=rows.get(i);inside&=row.getLeft()>=0&&row.getRight()<=collection.getWidth();sharp&=row.getScaleX()==1&&row.getScaleY()==1;check("visual order matches accessibility "+i,row.getAccessibilityTraversalAfter()==previous);previous=row.getId();
            for(int j=0;j<i;j++){View other=rows.get(j);overlap|=row.getLeft()<other.getRight()&&row.getRight()>other.getLeft()&&row.getTop()<other.getBottom()&&row.getBottom()>other.getTop();}textFits(row);
        }
        boolean oneColumn=ui.getResources().getConfiguration().fontScale>=1.6f;
        if(collection.cards()&&rows.size()>1)check("adaptive card columns",oneColumn?rows.get(0).getLeft()==rows.get(1).getLeft():rows.get(0).getLeft()!=rows.get(1).getLeft());
        check("row bounds do not overlap",!overlap);check("rows fit viewport width",inside);check("foreground never scaled",sharp);
    }
    private void textFits(View view){
        if(view instanceof android.widget.TextView&&view.getVisibility()==View.VISIBLE){android.widget.TextView text=(android.widget.TextView)view;check("native text height fits",text.getLayout()!=null&&text.getLayout().getHeight()<=text.getHeight()-text.getTotalPaddingTop()-text.getTotalPaddingBottom()+1);}
        if(view instanceof ViewGroup)for(int i=0;i<((ViewGroup)view).getChildCount();i++)textFits(((ViewGroup)view).getChildAt(i));
    }
    private boolean findText(View view,String value){if(view instanceof android.widget.TextView&&((android.widget.TextView)view).getText().toString().startsWith(value))return true;if(view instanceof ViewGroup)for(int i=0;i<((ViewGroup)view).getChildCount();i++)if(findText(((ViewGroup)view).getChildAt(i),value))return true;return false;}
    private OxAgentListView findAgentPage(View view){if(view instanceof OxAgentListView)return (OxAgentListView)view;if(view instanceof ViewGroup)for(int i=0;i<((ViewGroup)view).getChildCount();i++){OxAgentListView found=findAgentPage(((ViewGroup)view).getChildAt(i));if(found!=null)return found;}return null;}
    private View findDesc(View view,String description){if(description.equals(view.getContentDescription()))return view;if(view instanceof ViewGroup)for(int i=0;i<((ViewGroup)view).getChildCount();i++){View found=findDesc(((ViewGroup)view).getChildAt(i),description);if(found!=null)return found;}return null;}
    private void later(long delay,Runnable run){scene.postDelayed(run,delay);}
    private void check(String name,boolean pass){try{checks.put(new JSONObject().put("name",name).put("pass",pass));}catch(Exception e){throw new RuntimeException(e);}}
    private void save(){try{write(new File(folder,"state.json"),new JSONObject().put("nonce",getIntent().getStringExtra("nonce")).put("case",scenario).put("checks",checks).put("frames",frames).put("cards",collection.cards()).put("anchors",anchors));}catch(Exception e){throw new RuntimeException(e);}}
    private void restore()throws Exception{JSONObject before=new JSONObject(new String(java.nio.file.Files.readAllBytes(new File(folder,"before.json").toPath()),StandardCharsets.UTF_8));SharedPreferences.Editor edit=prefs().edit();if(before.getBoolean("present"))edit.putBoolean("material_reduce_motion",before.getBoolean("value"));else edit.remove("material_reduce_motion");boolean ok=edit.commit()&&prefs().contains("material_reduce_motion")==before.getBoolean("present");if(before.getBoolean("present"))ok&=prefs().getBoolean("material_reduce_motion",false)==before.getBoolean("value");write(new File(folder,"restored.json"),new JSONObject().put("exact",ok));finish();}
    private void write(File file,JSONObject value)throws Exception{try(FileOutputStream stream=new FileOutputStream(file)){stream.write(value.toString().getBytes(StandardCharsets.UTF_8));stream.getFD().sync();}}
}
