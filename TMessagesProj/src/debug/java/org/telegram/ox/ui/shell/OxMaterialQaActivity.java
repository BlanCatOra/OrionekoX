package org.telegram.ox.ui.shell;

import android.os.Bundle;
import android.widget.*;
import org.telegram.ox.ui.component.OxDialog;

/** Debug-only rendering fixture. Never reads credentials or changes business records. */
public final class OxMaterialQaActivity extends OxMaterialActivity {
    private TextView anchor;
    @Override protected void onCreate(Bundle state) {
        super.onCreate(state);
        OxMaterialScene scene=new OxMaterialScene(this,"home");
        anchor=new TextView(this);anchor.setText("OxUI · 材质验收");anchor.setTextSize(22);
        anchor.setTextColor(0xFFF5F5F7);anchor.setGravity(17);
        android.widget.FrameLayout.LayoutParams lp=new android.widget.FrameLayout.LayoutParams(-1,160,17);
        scene.addView(anchor,lp);setContentView(scene);OxInsets.edgeToEdge(this);OxInsets.applyBoth(scene);
        scene.postDelayed(this::present,500);
    }
    private TextView body(){TextView t=new TextView(this);t.setText("内容保持清晰；背景通过材质散射。\n这是独立的渲染验收内容。");t.setTextSize(15);return t;}
    private void present(){
        String kind=getIntent().getStringExtra("kind");if(kind==null)kind="alert";
        OxDialog.Item[] items={new OxDialog.Item("标准玻璃"),new OxDialog.Item("柔雾玻璃",false,true),new OxDialog.Item("通透玻璃"),new OxDialog.Item("删除示例",true,false)};
        switch(kind){
            case "startup-preview":startActivity(new android.content.Intent(this,OxSplashActivity.class).putExtra(OxSplashActivity.EXTRA_PREVIEW,true));finish();break;
            case "startup-normal":startActivity(new android.content.Intent(this,OxSplashActivity.class));finish();break;
            case "startup-settings":startActivity(new android.content.Intent(this,org.telegram.ox.ui.settings.OxStartupSettingsActivity.class));finish();break;
            case "startup-state":startupState(false);break;
            case "startup-restore":startupState(true);break;
            case "long-alert":OxDialog.alert(this,"长文阅读验收",longText());break;
            case "long-sheet":OxDialog.Item[] longItems=new OxDialog.Item[18];
                for(int i=0;i<longItems.length;i++)longItems[i]=new OxDialog.Item("选项 "+(i+1)+" · 两行长标签与较大的字体应当完整显示",i==17,i==2);
                OxDialog.sheet(this,"长列表与选中态验收",longItems,v->{});break;
            case "long-form":LinearLayout longForm=new LinearLayout(this);longForm.setOrientation(1);
                TextView explanation=body();explanation.setText(longText());longForm.addView(explanation);
                EditText longInput=new EditText(this);longInput.setHint("填写验收内容");longInput.setMinLines(3);longForm.addView(longInput);
                OxDialog.form(this,"长表单验收",longForm,"保存",()->{});break;
            case "async-form":LinearLayout async=new LinearLayout(this);async.setOrientation(1);
                EditText draft=new EditText(this);draft.setText("保留的草稿");async.addView(draft);
                TextView validation=body();validation.setText("提交前可编辑草稿");async.addView(validation);
                OxDialog.formDialogValidated(this,"异步表单验收",async,"保存",()->{validation.setText("校验未通过，草稿保留");return false;});break;
            case "long-full":TextView longPage=body();longPage.setText(longText());OxDialog.fullScreen(this,"完整长文验收",longPage,"完成",()->{});break;
            case "motion":motionProbe();break;
            case "home-drag":homeDragProbe();break;
            case "optics-identity":opticsProbe(true);break;
            case "optics-refraction":opticsProbe(false);break;
            case "actions":actionShowcase();break;
            case "agent-editor":org.telegram.ox.ui.agents.OxAgentEditor.Result initial=new org.telegram.ox.ui.agents.OxAgentEditor.Result();
                initial.name="材质验收";initial.temperature=.7f;initial.maxTokens=0;initial.toolPolicy="ask";
                org.telegram.ox.ui.agents.OxAgentEditor.show(this,"material-qa-unsaved",initial,result->true);break;
            case "profile":org.telegram.ox.ui.agents.OxAgentProfileView profile=new org.telegram.ox.ui.agents.OxAgentProfileView(this);
                profile.setProfile("材质验收","独立的界面样例");profile.setBlocked(false);sceneContent(profile);break;
            case "onboarding-last":org.telegram.ox.ui.onboarding.OxOnboardingOxView onboarding=new org.telegram.ox.ui.onboarding.OxOnboardingOxView(this);
                OxMaterialScene onboardingScene=OxMaterialScene.find(anchor);onboardingScene.removeAllViews();
                onboardingScene.addView(onboarding,new FrameLayout.LayoutParams(-1,-1));onboarding.previewStep(6);break;
            case "alert":OxDialog.alert(this,"提示","背景与内容分层绘制。");break;
            case "confirm":OxDialog.confirm(this,"确认操作","确认前可完整查看内容。","确认",()->{},true);break;
            case "prompt":OxDialog.prompt(this,"编辑名称","原始内容",v->{});break;
            case "edit":EditText e=new EditText(this);e.setText("多行编辑内容");e.setMinLines(3);OxDialog.editText(this,"编辑内容",e,"保存",v->{});break;
            case "form":LinearLayout col=new LinearLayout(this);col.setOrientation(1);col.addView(body());EditText f=new EditText(this);f.setHint("输入内容");col.addView(f);OxDialog.form(this,"表单",col,"保存",()->{});break;
            case "sheet":OxDialog.sheet(this,"选择调校",items,v->{});break;
            case "full":OxDialog.fullScreen(this,"完整内容",body(),"完成",()->{});break;
            case "menu":OxDialog.menu(this,items,v->{});break;
            case "dropdown":OxDialog.dropdown(this,new String[]{"标准玻璃","柔雾玻璃","通透玻璃"},1,v->{});break;
            case "toast":OxDialog.toast(this,"背景图片已保存");break;
            case "snackbar":OxDialog.snackbar(this,"操作已完成","撤销",()->{});break;
            case "banner":OxDialog.banner(this,"提示","正文与提示的对比度",1);break;
            case "tooltip":OxDialog.tooltip(this,"长按查看详情");break;
            case "side":OxDialog.sideSheet(this,"侧边面板",body());break;
            case "progress":Runnable close=OxDialog.progress(this,"正在处理…");anchor.postDelayed(close,6000);break;
            case "result":OxDialog.result(this,"已完成","内容已保存",true,"完成");break;
            case "permission":OxDialog.permission(this,"访问说明","说明用途与结果。","仅在本机使用。","暂不","继续",()->{});break;
            case "force":OxDialog.force(this,"需要处理","请先完成这一步。","知道了","稍后",()->{});break;
            case "error":OxDialog.errorRecovery(this,"连接失败","检查地址后重试。","重试",()->{},"稍后",()->{});break;
            case "notice":sceneContent(OxDialog.notice(this,"这是一条内联提示",1));break;
            case "empty":sceneContent(OxDialog.emptyState(this,"还没有内容","添加后会显示在这里。"));break;
            case "attach":new org.telegram.ox.ui.chat.OxAttachPanel(this).show(anchor,new org.telegram.ox.ui.chat.OxAttachPanel.OnPick(){public void onPick(org.telegram.ox.ui.chat.OxAttachPanel.Kind k){}public void onPickNoFile(String k){}});break;
            case "darkstyle":org.telegram.ox.ui.skin.DarkStylePicker.show(this,org.telegram.ox.ui.skin.SkinSwitcher.getStyle(this),v->{});break;
            case "size":org.telegram.ox.ui.home.OxCardSizePicker.show(this,org.telegram.ox.ui.home.OxCardSize.values()[0],v->{});break;
            case "chatmenu":new org.telegram.ox.ui.chat.OxChatMenu(this).show(anchor,org.telegram.ox.ui.chat.OxChatMenu.defaultItems(false),v->{});break;
            case "agent-config":org.telegram.ox.OxAgent a=new org.telegram.ox.OxAgent();a.id="material-qa-unsaved";org.telegram.ox.ui.chat.OxAgentConfig.show(this,a,null);break;
        }
    }
    /** Only the two non-secret preferences changed by this UI test are exposed. */
    private void startupState(boolean restore){
        org.telegram.ox.OxRuntime.io().execute(()->{
            boolean saved=true;
            if(restore){saved=org.telegram.ox.OxMode.saveSplashEnabled(getIntent().getBooleanExtra("enabled",true));saved=org.telegram.ox.OxMode.saveSplashSkipDate(getIntent().getStringExtra("date"))&&saved;}
            try{
                java.io.File directory=new java.io.File(getFilesDir(),"ox-startup-qa");if(!directory.isDirectory()&&!directory.mkdirs())throw new java.io.IOException("probe directory");
                org.json.JSONObject value=new org.json.JSONObject().put("enabled",org.telegram.ox.OxMode.isSplashEnabled()).put("date",org.telegram.ox.OxMode.getSplashSkipDate()).put("saved",saved);
                try(java.io.FileOutputStream stream=new java.io.FileOutputStream(new java.io.File(directory,"state.json"))){stream.write(value.toString().getBytes(java.nio.charset.StandardCharsets.UTF_8));stream.getFD().sync();}
                runOnUiThread(()->anchor.setText("启动偏好已核对"));
            }catch(Exception error){runOnUiThread(()->anchor.setText("启动偏好核对失败"));}
        });
    }
    private String longText(){StringBuilder value=new StringBuilder("开头标记：正文应与标题保持距离。\n\n");for(int i=1;i<=18;i++)value.append("第 ").append(i).append(" 段：这是一段独立的界面验收内容，用于检查较大字体、换行、正文滚动和按钮的呼吸空间。\n\n");return value.append("末尾标记：滚动到底后能够完整读到本段。").toString();}
    private void actionShowcase(){
        OxMaterialScene scene=OxMaterialScene.find(anchor);scene.removeAllViews();
        ScrollView scroll=new ScrollView(this);LinearLayout col=new LinearLayout(this);col.setOrientation(1);
        int pad=Math.round(20*getResources().getDisplayMetrics().density);col.setPadding(pad,pad,pad,pad);
        for(String state:new String[]{"正常","禁用","执行中"}){
            TextView label=body();label.setText(state);col.addView(label);
            for(OxAction.Role role:OxAction.Role.values()){
                TextView action=new TextView(this);action.setText(role==OxAction.Role.DANGER?"加入黑名单":role==OxAction.Role.PRIMARY?"保存全部修改":"取消操作");
                action.setTextSize(15);action.setClickable(true);action.setContentDescription(state+role.name());
                LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(-1,-2);lp.topMargin=pad/2;lp.bottomMargin=pad/2;col.addView(action,lp);
                OxAction.apply(action,role);if("禁用".equals(state))action.setEnabled(false);
                if("执行中".equals(state)){action.setText("正在处理…");action.setEnabled(false);}
            }
        }
        scroll.addView(col);scene.addView(scroll,new FrameLayout.LayoutParams(-1,-1));
    }

    private void motionProbe(){
        OxMaterialScene scene=OxMaterialScene.find(anchor);scene.removeAllViews();
        android.view.View pattern=new android.view.View(this){
            final android.graphics.Paint p=new android.graphics.Paint();
            @Override protected void onDraw(android.graphics.Canvas c){
                float phase=(android.os.SystemClock.uptimeMillis()%4000)/4000f;
                c.drawColor(0xFF112134);p.setColor(0xFF2C9BB9);
                float x=(phase*1.8f-.4f)*getWidth();c.drawRect(x,0,x+getWidth()*.55f,getHeight(),p);
                p.setColor(0xFFD48152);c.drawCircle(getWidth()-x,getHeight()*.66f,getWidth()*.36f,p);
                if(isAttachedToWindow())postInvalidateOnAnimation();
            }
        };
        scene.addView(pattern,new FrameLayout.LayoutParams(-1,-1));
        TextView button=new TextView(this);button.setText("实时背景 · 打开浮层");button.setTextSize(16);
        button.setContentDescription("动态玻璃测试");button.setGravity(17);
        FrameLayout.LayoutParams lp=new FrameLayout.LayoutParams(-1,Math.round(52*getResources().getDisplayMetrics().density),17);
        lp.setMargins(60,0,60,0);scene.addView(button,lp);OxAction.apply(button,OxAction.Role.PRIMARY);
        button.setOnClickListener(v->OxDialog.confirm(this,"动态浮层","打开后背景仍在运动，玻璃应同步更新。","关闭",()->{},false));
    }

    /** Exercises the production home/grid/drag path over a stationary contrast target. */
    private void homeDragProbe(){
        OxMaterialScene scene=OxMaterialScene.find(anchor);scene.removeAllViews();
        android.view.View pattern=new android.view.View(this){
            final android.graphics.Paint p=new android.graphics.Paint();
            @Override protected void onDraw(android.graphics.Canvas c){
                int[] colors={0xFF237C93,0xFFBD7045,0xFF293D65,0xFF9F9449};
                float unit=70*getResources().getDisplayMetrics().density;
                for(int i=0;i*unit<getWidth();i++){
                    p.setColor(colors[i%colors.length]);c.drawRect(i*unit,0,(i+1)*unit,getHeight(),p);
                }
            }
        };
        scene.addView(pattern,new FrameLayout.LayoutParams(-1,-1));
        org.telegram.ox.ui.home.OxHomeView home=new org.telegram.ox.ui.home.OxHomeView(this);
        scene.addView(home,new FrameLayout.LayoutParams(-1,-1));home.setEditing(true);
    }

    private void opticsProbe(boolean identity){
        LinearLayout column=new LinearLayout(this);column.setOrientation(1);
        TextView original=new TextView(this);original.setText("Original ABC 原始内容");original.setTextSize(24);original.setTextColor(0xFFFFFFFF);
        original.setBackgroundColor(0xFF2C9BB9);original.setGravity(17);
        column.addView(original,new LinearLayout.LayoutParams(-1,200));
        TextView effect=new TextView(this);effect.setText("Filtered ABC 模糊内容");effect.setTextSize(24);effect.setTextColor(0xFFFFFFFF);
        effect.setBackgroundColor(0xFF2C9BB9);effect.setGravity(17);
        column.addView(effect,new LinearLayout.LayoutParams(-1,200));
        sceneContent(column);
        if(android.os.Build.VERSION.SDK_INT>=33){
            android.graphics.RuntimeShader shader=new android.graphics.RuntimeShader(identity?"uniform shader image; half4 main(float2 p){return image.eval(p);}":OxOptics.REFRACTION);
            if(!identity){shader.setFloatUniform("origin",0,0);shader.setFloatUniform("size",1200,200);
                shader.setFloatUniform("radius",30);shader.setFloatUniform("edge",30);shader.setFloatUniform("strength",8);shader.setFloatUniform("trace",0);}
            effect.setRenderEffect(android.graphics.RenderEffect.createChainEffect(
                android.graphics.RenderEffect.createBlurEffect(20,20,android.graphics.Shader.TileMode.CLAMP),
                android.graphics.RenderEffect.createRuntimeShaderEffect(shader,"image")));
        }
    }

    private void sceneContent(android.view.View view){
        OxMaterialScene scene=OxMaterialScene.find(anchor);
        android.widget.FrameLayout.LayoutParams lp=new android.widget.FrameLayout.LayoutParams(-1,-2,80);lp.setMargins(40,0,40,100);scene.addView(view,lp);
    }
}
