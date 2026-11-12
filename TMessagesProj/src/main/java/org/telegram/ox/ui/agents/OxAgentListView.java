package org.telegram.ox.ui.agents;

import android.content.Context;
import android.view.Gravity;
import android.view.View;
import android.view.ViewGroup;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import org.telegram.ox.ui.shell.OxAction;
import org.telegram.ox.ui.shell.OxMaterial;
import org.telegram.ox.ui.skin.SkinEngine;
import java.util.ArrayList;
import java.util.List;

/** Real Agent identities share native rows across list/card layouts and blacklist filtering. */
public class OxAgentListView extends FrameLayout {
    public static final class Agent {
        public final String id,name,subtitle;
        public int unread;public boolean archived;
        public Agent(@NonNull String id,@NonNull String name,@NonNull String subtitle){this.id=id;this.name=name;this.subtitle=subtitle;}
    }
    public interface OnAgentClick {void onClick(@NonNull Agent agent);}
    public interface OnAgentLongClick {void onLongClick(@NonNull Agent agent,@NonNull View anchor);}
    private final List<Agent> agents=new ArrayList<>();
    private final OxAgentCollection collection;
    private final ScrollView scroll;
    private final TextView title,filter,empty,add;
    private final ImageView back,layout,plus;
    private boolean showArchived;
    private final boolean persistentLayout;
    @Nullable private Runnable backAction,createAction;
    @Nullable private OnAgentClick clickListener;
    @Nullable private OnAgentLongClick longClickListener;

    public OxAgentListView(@NonNull Context context){
        this(context,true);
    }
    public OxAgentListView(@NonNull Context context,boolean persistentLayout){
        super(context);this.persistentLayout=persistentLayout;
        LinearLayout column=new LinearLayout(context);column.setOrientation(LinearLayout.VERTICAL);addView(column,new LayoutParams(-1,-1));
        FrameLayout header=new FrameLayout(context);header.setMinimumHeight(dp(52));header.setPadding(dp(16),dp(4),dp(16),dp(4));
        back=OxAction.icon(context,"back","返回",OxAction.Role.SECONDARY);back.setTag("back");back.setOnClickListener(v->{if(backAction!=null){backAction.run();return;}android.app.Activity owner=activity();if(owner!=null)owner.finish();});
        header.addView(back,new FrameLayout.LayoutParams(dp(44),dp(44),Gravity.START|Gravity.CENTER_VERTICAL));
        title=new TextView(context);title.setTag("agent-title");title.setText("Agent");title.setTextSize(20);title.setTypeface(org.telegram.ox.ui.font.OxFonts.medium(context));title.setIncludeFontPadding(false);title.setGravity(Gravity.CENTER);title.setSingleLine(true);title.setEllipsize(android.text.TextUtils.TruncateAt.END);
        FrameLayout.LayoutParams titleLp=new FrameLayout.LayoutParams(-1,-2,Gravity.CENTER);titleLp.leftMargin=dp(96);titleLp.rightMargin=dp(96);header.addView(title,titleLp);
        layout=OxAction.icon(context,"layout","切换为卡片视图",OxAction.Role.SECONDARY);layout.setTag("agent-layout");FrameLayout.LayoutParams modeLp=new FrameLayout.LayoutParams(dp(44),dp(44),Gravity.END|Gravity.CENTER_VERTICAL);modeLp.rightMargin=dp(52);header.addView(layout,modeLp);
        plus=OxAction.icon(context,"plus","添加 Agent",OxAction.Role.PRIMARY);plus.setTag("newAgent");plus.setOnClickListener(v->createAgent());header.addView(plus,new FrameLayout.LayoutParams(dp(44),dp(44),Gravity.END|Gravity.CENTER_VERTICAL));column.addView(header,new LinearLayout.LayoutParams(-1,-2));
        filter=new TextView(context);filter.setTextSize(13);filter.setTypeface(org.telegram.ox.ui.font.OxFonts.regular(context));filter.setIncludeFontPadding(false);filter.setPadding(dp(20),dp(12),dp(20),dp(12));filter.setMinHeight(dp(44));filter.setGravity(Gravity.CENTER_VERTICAL);filter.setOnClickListener(v->{showArchived=!showArchived;refresh();});column.addView(filter,new LinearLayout.LayoutParams(-1,-2));
        scroll=new ScrollView(context);scroll.setFillViewport(false);scroll.setClipToPadding(false);scroll.setClipChildren(false);
        LinearLayout body=new LinearLayout(context);body.setOrientation(LinearLayout.VERTICAL);scroll.addView(body,new ScrollView.LayoutParams(-1,-2));
        boolean cards="cards".equals(context.getSharedPreferences("ox_agent_list",Context.MODE_PRIVATE).getString("layout","list"));
        collection=new OxAgentCollection(context,cards);collection.viewport(scroll);collection.setTag("agent-collection");body.addView(collection,new LinearLayout.LayoutParams(-1,-2));
        // 拖拽重排后落盘（LB16.2）。
        //
        // 顺序存 ox_agent_list 的 agent_order，逗号分隔 id。
        // 不存 Row 对象——那是 View，重建就没了；存 id 才能跨进程恢复。
        collection.orderListener(ids->{
            if(!persistentLayout)return;
            getContext().getSharedPreferences("ox_agent_list",Context.MODE_PRIVATE)
                    .edit().putString("agent_order",android.text.TextUtils.join(",",ids)).apply();
        });
        empty=new TextView(context);empty.setTextSize(15);empty.setIncludeFontPadding(false);empty.setLineSpacing(0,1.35f);empty.setGravity(Gravity.CENTER);empty.setPadding(dp(32),dp(64),dp(32),dp(64));body.addView(empty,new LinearLayout.LayoutParams(-1,-2));column.addView(scroll,new LinearLayout.LayoutParams(-1,0,1));
        add=new TextView(context);add.setText("添加 Agent");add.setTextSize(14);add.setTypeface(org.telegram.ox.ui.font.OxFonts.medium(context));add.setContentDescription("添加 Agent");LinearLayout.LayoutParams addLp=new LinearLayout.LayoutParams(-1,-2);addLp.setMargins(dp(16),dp(8),dp(16),dp(16));column.addView(add,addLp);OxAction.apply(add,OxAction.Role.PRIMARY);add.setOnClickListener(v->createAgent());
        layout.setOnClickListener(v->{boolean next=!collection.cards();collection.mode(next,true);if(this.persistentLayout)getContext().getSharedPreferences("ox_agent_list",Context.MODE_PRIVATE).edit().putString("layout",next?"cards":"list").apply();updateLayoutDescription();});
        loadAgents();refresh();
    }
    public void setOnAgentClick(@Nullable OnAgentClick listener){clickListener=listener;callbacks();}
    public void setOnBack(@Nullable Runnable action){backAction=action;}
    public void setOnCreateAgent(@Nullable Runnable action){createAction=action;}
    public void setOnAgentLongClick(@Nullable OnAgentLongClick listener){longClickListener=listener;callbacks();}
    private void callbacks(){collection.callbacks(clickListener,longClickListener);}
    public void setAgents(@NonNull List<Agent> list){agents.clear();agents.addAll(list);refresh();}
    /** M3.5：从存储重新读一遍并重排（改名/换头像后调用）。 */
    public void reload(){loadAgents();refresh();}
    private final org.telegram.ox.OxIdentityEvents.Listener identityListener =
            change -> { if (change.agentId != null) post(this::reload); };
    @Override protected void onAttachedToWindow(){
        super.onAttachedToWindow();
        org.telegram.ox.OxIdentityEvents.addListener(identityListener);
    }
    @Override protected void onDetachedFromWindow(){
        org.telegram.ox.OxIdentityEvents.removeListener(identityListener);
        super.onDetachedFromWindow();
    }
    public void onSkinChanged(){style();collection.restyle();}
    public void saveState(android.os.Bundle state){state.putBoolean("archived",showArchived);state.putInt("scroll",scroll.getScrollY());collection.saveViewport(state);}
    public void restoreState(android.os.Bundle state){if(state==null)return;showArchived=state.getBoolean("archived");refresh();if(!collection.restoreViewport(state))scroll.post(()->scroll.scrollTo(0,state.getInt("scroll")));}
    private void updateLayoutDescription(){layout.setContentDescription(collection.cards()?"切换为列表视图":"切换为卡片视图");if(android.os.Build.VERSION.SDK_INT>=30)layout.setStateDescription(collection.cards()?"卡片视图":"列表视图");}
    private void refresh(){
        int archived=0,visible=0;for(Agent agent:agents){if(agent.archived)archived++;if(agent.archived==showArchived)visible++;}
        if(archived==0)showArchived=false;
        if(!showArchived){visible=0;for(Agent agent:agents)if(!agent.archived)visible++;}
        title.setText(showArchived?"黑名单":"Agent");filter.setVisibility(archived>0?VISIBLE:GONE);filter.setText(showArchived?"返回 Agent 列表":"黑名单 · "+archived);filter.setContentDescription(showArchived?"返回 Agent 列表":"查看黑名单");
        empty.setText(showArchived?"黑名单为空":"还没有 Agent\n点下方按钮新建，或在引导中选择接入方式。");empty.setVisibility(visible==0?VISIBLE:GONE);
        collection.setVisibility(visible==0?GONE:VISIBLE);collection.data(agents,showArchived);
        // 恢复用户拖过的顺序（LB16.2）。
        //
        // 必须在 data() 之后——data() 才建好 visible 列表，之前调用
        // applyOrder 是在空列表上跑，顺序恢复不了（实测重启后丢顺序）。
        if(persistentLayout){
            String saved=getContext().getSharedPreferences("ox_agent_list",Context.MODE_PRIVATE)
                    .getString("agent_order","");
            if(!saved.isEmpty())collection.applyOrder(java.util.Arrays.asList(saved.split(",")));
        }
        callbacks();updateLayoutDescription();style();
    }
    private void style(){boolean dark=SkinEngine.isDark();setBackgroundColor(OxMaterial.enabled()?android.graphics.Color.TRANSPARENT:OxMaterial.background(dark));title.setTextColor(OxMaterial.foreground(dark));filter.setTextColor(OxAction.ink(OxAction.Role.PRIMARY,dark));empty.setTextColor(OxMaterial.muted(dark));OxAction.apply(back,OxAction.Role.SECONDARY);OxAction.apply(layout,OxAction.Role.SECONDARY);OxAction.apply(plus,OxAction.Role.PRIMARY);OxAction.apply(add,OxAction.Role.PRIMARY);}
    private void loadAgents(){agents.clear();try{for(org.telegram.ox.OxAgent data:org.telegram.ox.OxAgentStore.listAgents()){Agent item=new Agent(data.id,data.name==null?data.id:data.name,data.archived?"已加入黑名单":"");item.archived=data.archived;agents.add(item);}}catch(Exception e){org.telegram.ox.OxLog.w("OxAgents","Agent列表读取失败",e);}}
    private void createAgent(){
        if(createAction!=null){createAction.run();return;}
        android.app.Activity owner=activity();if(owner==null)return;
        org.telegram.ox.ui.component.OxDialog.prompt(owner,"新建 Agent","",name->{
            if(name.trim().isEmpty()){org.telegram.ox.ui.component.OxDialog.toast(owner,"请输入名字");return;}
            org.telegram.ox.OxAgent agent=new org.telegram.ox.OxAgent();agent.id="agent-"+java.util.UUID.randomUUID();agent.name=name.trim();
            org.telegram.ox.ui.chat.OxAgentConfig.show(owner,agent,()->{loadAgents();refresh();});
        });
    }
    private android.app.Activity activity(){Context context=getContext();while(context instanceof android.content.ContextWrapper){if(context instanceof android.app.Activity)return (android.app.Activity)context;context=((android.content.ContextWrapper)context).getBaseContext();}return null;}
    private int dp(float value){return Math.round(value*getResources().getDisplayMetrics().density);}
}
