package org.telegram.ox.ui.home;

import android.app.Activity;
import android.graphics.Typeface;
import android.view.Gravity;
import android.view.ViewGroup;
import android.view.View;
import android.widget.LinearLayout;
import android.widget.ScrollView;
import android.widget.TextView;
import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.shell.OxAction;
import org.telegram.ox.ui.shell.OxMaterial;
import org.telegram.ox.ui.skin.SkinEngine;
import java.util.ArrayList;
import java.util.List;

/** A widget catalogue creates independent layout instances; removed widgets have a separate restore path. */
final class OxCardLibrary {
    interface Add {void add(OxCardData template,OxCardSize size);}
    interface Restore {void restore(String id);}
    static void show(Activity activity,View anchor,List<OxCardData> templates,List<OxCardData> existing,Add onAdd,Restore onRestore){
        if(templates.isEmpty())return;
        final org.telegram.ox.ui.shell.OxMorphMenu[] menu={null};
        android.content.Context context=anchor.getContext();
        boolean dark=SkinEngine.isDark();float density=context.getResources().getDisplayMetrics().density;
        LinearLayout content=new LinearLayout(context);content.setOrientation(1);
        // E-09：描述文案从 33 字压到 12 字。
        //
        // 原来「选择卡片和尺寸。每张卡片可单独排布，同类卡片显示相同的数据
        // 来源。」——三句话讲了三件事，用户扫一眼抓不到重点。现在只留
        // 一句：选卡片。
        TextView note=text(context,"选一张卡片",13);
        note.setTextColor(OxMaterial.muted(dark));note.setPadding(0,0,0,dp(density,12));content.addView(note);
        LinearLayout grid=new LinearLayout(context);grid.setOrientation(1);
        content.addView(grid,new LinearLayout.LayoutParams(-1,-2));
        OxCardData[] selected={templates.get(0)};OxCardSize[] size={selected[0].size};
        int columns=context.getResources().getConfiguration().fontScale>=1.6f?1:2;
        TextView previewLabel=text(context,"落位预览 · 添加到当前草稿",12);
        View placement=new View(context){
            final android.graphics.Paint paint=new android.graphics.Paint(android.graphics.Paint.ANTI_ALIAS_FLAG);
            @Override protected void onDraw(android.graphics.Canvas canvas){
                List<OxCardSize> sizes=new ArrayList<>();for(OxCardData card:existing)if(!card.hidden)sizes.add(card.size);sizes.add(size[0]);
                List<OxCardLayout.Cell> cells=OxCardLayout.pack(sizes,columns);int rows=1;for(OxCardLayout.Cell cell:cells)rows=Math.max(rows,cell.row+cell.rows);
                float gap=dp(density,3),unitX=(getWidth()+gap)/(float)columns,unitY=(getHeight()+gap)/rows;
                for(int i=0;i<cells.size();i++){OxCardLayout.Cell cell=cells.get(i);paint.setColor(i==cells.size()-1?OxAction.ink(OxAction.Role.PRIMARY,dark):(dark?0x30FFFFFF:0x30000000));
                    float x=cell.column*unitX,y=cell.row*unitY;canvas.drawRoundRect(x,y,x+cell.columns*unitX-gap,y+cell.rows*unitY-gap,dp(density,3),dp(density,3),paint);}
            }
        };
        placement.setContentDescription("新增卡片的网格落位预览，强调色是待添加的位置");
        Runnable updatePreview=()->{
            List<OxCardSize> sizes=new ArrayList<>();for(OxCardData card:existing)if(!card.hidden)sizes.add(card.size);sizes.add(size[0]);
            List<OxCardLayout.Cell> cells=OxCardLayout.pack(sizes,columns);OxCardLayout.Cell target=cells.get(cells.size()-1);
            previewLabel.setText("布局示意 · 第 "+(target.row+1)+" 行，第 "+(target.column+1)+" 列");placement.invalidate();
        };
        List<View> previews=new ArrayList<>();
        for(int i=0;i<templates.size();i+=columns){
            LinearLayout row=new LinearLayout(context);row.setOrientation(0);
            for(int j=i;j<Math.min(i+columns,templates.size());j++){
                OxCardData template=templates.get(j);int count=0;for(OxCardData item:existing)if(!item.hidden&&item.kind().equals(template.kind()))count++;
                LinearLayout preview=new LinearLayout(context);preview.setOrientation(1);
                preview.setTag("preview-catalogue");preview.setGravity(Gravity.TOP);
                preview.setPadding(dp(density,14),dp(density,14),dp(density,14),dp(density,14));
                // E-09：卡片预览从 128dp 压到 96dp，去掉正文两行。
                //
                // 原来每张预览是「标题 + 两行正文 + meta」三行，10 张卡
                // 排下来一屏放不下，必须滚动——这就是用户说的「下面布局丑」
                // 和「右边出现滑动条」的根源。
                //
                // 现在只留「标题 + meta」两行，96dp 高，10 张卡一屏能放下。
                // 正文（sample）不再显示——用户选的是卡片类型，不是内容。
                preview.setMinimumHeight(dp(density,96));preview.setContentDescription("选择卡片："+template.label);
                TextView title=text(context,template.label,13);title.setTypeface(null,Typeface.BOLD);
                title.setSingleLine(true);title.setEllipsize(android.text.TextUtils.TruncateAt.END);preview.addView(title);
                TextView meta=text(context,count==0?"可添加":"已添加 "+count,11);meta.setSingleLine(true);meta.setEllipsize(android.text.TextUtils.TruncateAt.END);
                meta.setTextColor(OxMaterial.muted(dark));LinearLayout.LayoutParams metaLp=new LinearLayout.LayoutParams(-1,-2);metaLp.topMargin=dp(density,8);preview.addView(meta,metaLp);
                LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(0,-2,1);lp.bottomMargin=dp(density,9);if(j>i)lp.leftMargin=dp(density,9);row.addView(preview,lp);
                previews.add(preview);preview.setOnClickListener(v->{selected[0]=template;select(previews,preview,dark,density);});
            }
            if(columns==2&&row.getChildCount()==1)row.addView(new TextView(context),new LinearLayout.LayoutParams(0,1,1));grid.addView(row);
        }
        select(previews,previews.get(0),dark,density);
        TextView label=text(context,"卡片尺寸",13);label.setPadding(0,dp(density,16),0,dp(density,10));content.addView(label);
        LinearLayout sizeGrid=new LinearLayout(context);sizeGrid.setOrientation(1);List<TextView> sizeViews=new ArrayList<>();
        int sizeColumns=columns==1?2:4;LinearLayout sizeRow=null;
        for(OxCardSize choice:OxCardSize.values()){
            if(sizeViews.size()%sizeColumns==0){sizeRow=new LinearLayout(context);sizeRow.setOrientation(0);
                LinearLayout.LayoutParams rowLp=new LinearLayout.LayoutParams(-1,-2);rowLp.bottomMargin=dp(density,8);sizeGrid.addView(sizeRow,rowLp);}
            TextView button=text(context,choice.key.replace('x','×'),13);button.setContentDescription("卡片尺寸 "+choice.key);
            LinearLayout.LayoutParams lp=new LinearLayout.LayoutParams(0,dp(density,44),1);if(sizeRow.getChildCount()>0)lp.leftMargin=dp(density,6);sizeRow.addView(button,lp);sizeViews.add(button);
            button.setOnClickListener(v->{size[0]=choice;updatePreview.run();for(TextView item:sizeViews){item.setSelected(item==button);OxAction.apply(item,item==button?OxAction.Role.PRIMARY:OxAction.Role.SECONDARY);item.setPadding(0,0,0,0);}});
            OxAction.apply(button,choice==size[0]?OxAction.Role.PRIMARY:OxAction.Role.SECONDARY);button.setPadding(0,0,0,0);
        }
        content.addView(sizeGrid);
        previewLabel.setPadding(0,dp(density,12),0,dp(density,10));content.addView(previewLabel);
        content.addView(placement,new LinearLayout.LayoutParams(-1,dp(density,88)));
        updatePreview.run();
        // E-10：删掉「已移除卡片（N）」和它的说明。
        //
        // 「已移除卡片（3）」这种是调试信息伪装成功能入口——用户不关心
        // 移除了几张，只关心怎么加回来。恢复入口挪到长按菜单里。
        LinearLayout body=new LinearLayout(context);body.setOrientation(1);body.setPadding(dp(density,18),dp(density,10),dp(density,18),dp(density,14));
        LinearLayout header=new LinearLayout(context);header.setGravity(Gravity.CENTER_VERTICAL);
        TextView title=text(context,"添加卡片",18);title.setTypeface(null,Typeface.BOLD);header.addView(title,new LinearLayout.LayoutParams(0,-2,1));
        android.widget.ImageView close=OxAction.icon(context,"close","关闭卡片库",OxAction.Role.SECONDARY);header.addView(close,new LinearLayout.LayoutParams(dp(density,44),dp(density,44)));
        close.setOnClickListener(v->{if(menu[0]!=null)menu[0].dismiss();});
        LinearLayout.LayoutParams headerLp=new LinearLayout.LayoutParams(-1,-2);headerLp.bottomMargin=dp(density,14);body.addView(header,headerLp);
        // E-09：关掉滚动条。
        //
        // 大多数情况下不需要滚；真需要滚时也不显示条。
        ScrollView catalogue=new ScrollView(context);catalogue.addView(content);
        catalogue.setClipToPadding(false);
        catalogue.setVerticalScrollBarEnabled(false);
        catalogue.setScrollbarFadingEnabled(true);
        body.addView(catalogue,new LinearLayout.LayoutParams(-1,0,1));
        // E-10：「添加到首页」→「添加」。照 Chatbox / Operit 的「动词+名词」，
        // 这里名词由上下文给出（标题已经是「添加卡片」），按钮只留动词。
        TextView add=text(context,"添加",14);add.setContentDescription("添加所选卡片到首页草稿");LinearLayout.LayoutParams addLp=new LinearLayout.LayoutParams(-1,-2);addLp.topMargin=dp(density,14);body.addView(add,addLp);OxAction.apply(add,OxAction.Role.PRIMARY);
        add.setOnClickListener(v->{if(menu[0]!=null)menu[0].dismissThen(()->onAdd.add(selected[0],size[0]));});
        menu[0]=new org.telegram.ox.ui.shell.OxMorphMenu(anchor,body,380);menu[0].show();
    }
    private static void select(List<View> views,View selected,boolean dark,float d){
        for(View view:views){boolean on=view==selected;view.setSelected(on);
            view.setBackground(org.telegram.ox.ui.shell.OxPresentation.rounded(on?(dark?0x22C8EF9B:0x15486A24):(dark?0x12FFFFFF:0x09000000),
                    on?OxAction.ink(OxAction.Role.PRIMARY,dark):(dark?0x30FFFFFF:0x22000000),18*d,d*(on?1.2f:.5f)));}
    }
    private static TextView text(android.content.Context a,String value,int sp){TextView v=new TextView(a);v.setText(value);v.setTextSize(sp);v.setIncludeFontPadding(false);v.setLineSpacing(0,1.35f);v.setTextColor(OxMaterial.foreground(SkinEngine.isDark()));return v;}
    private static int dp(float density,int value){return Math.round(density*value);}
}
