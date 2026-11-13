package org.telegram.ox.ui.chat;

import android.app.Activity;
import android.app.Dialog;
import android.content.Context;
import android.content.ContextWrapper;
import android.graphics.Bitmap;
import android.graphics.Outline;
import android.graphics.drawable.GradientDrawable;
import android.view.Gravity;
import android.view.View;
import android.view.ViewOutlineProvider;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;
import org.telegram.ox.OxChatEntry;
import org.telegram.ox.OxAttachmentFiles;
import org.telegram.ox.OxRuntime;
import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.shell.OxMaterial;
import org.telegram.ox.ui.skin.SkinEngine;
import java.io.*;
import java.lang.ref.WeakReference;
import java.util.concurrent.*;

/** Real saved attachments in message rows; recycled rows never receive an old decode. */
final class OxAttachmentView extends LinearLayout {
    private static final ExecutorService IO=Executors.newFixedThreadPool(2);
    private final ImageView image;
    private final TextView label;
    private final TextView meta;
    private OxChatEntry entry;
    private Future<?> task,viewerTask;
    private Dialog viewer;
    private int generation;

    OxAttachmentView(Context context){
        super(context);setOrientation(VERTICAL);setVisibility(GONE);
        setPadding(dp(12),dp(12),dp(12),dp(12));
        image=new ImageView(context);image.setScaleType(ImageView.ScaleType.FIT_CENTER);
        image.setContentDescription("聊天图片附件");
        image.setOutlineProvider(new ViewOutlineProvider(){@Override public void getOutline(View view,Outline outline){outline.setRoundRect(0,0,view.getWidth(),view.getHeight(),dp(12));}});
        image.setClipToOutline(true);addView(image,new LayoutParams(-1,dp(180)));
        label=new TextView(context);label.setTextSize(14);org.telegram.ox.OxTextMetrics.apply(label, org.telegram.ox.OxTextMetrics.LABEL);
        label.setMaxLines(2);label.setEllipsize(android.text.TextUtils.TruncateAt.END);
        LayoutParams lp=new LayoutParams(-1,-2);lp.topMargin=dp(8);addView(label,lp);
        meta=new TextView(context);meta.setTextSize(12);org.telegram.ox.OxTextMetrics.apply(meta, org.telegram.ox.OxTextMetrics.META);
        LayoutParams mp=new LayoutParams(-1,-2);mp.topMargin=dp(4);addView(meta,mp);
        setOnClickListener(v->open());image.setOnClickListener(v->open());label.setOnClickListener(v->open());
        org.telegram.ox.ui.motion.OxMotion.press(this);
    }

    void bind(OxChatEntry value,View.OnLongClickListener longPress){
        release();entry=value;
        if(value==null||path(value)==null){setVisibility(GONE);return;}
        setVisibility(VISIBLE);setGravity(value.role!=null&&value.role.equals("user")?Gravity.END:Gravity.START);
        label.setText(name(value));meta.setText("正在读取…");
        label.setContentDescription(name(value));
        setOnLongClickListener(longPress);image.setOnLongClickListener(longPress);label.setOnLongClickListener(longPress);
        image.setVisibility(value.imagePath!=null?VISIBLE:GONE);restyle();load();
    }
    private static String path(OxChatEntry value){return value.imagePath!=null&&!value.imagePath.isEmpty()?value.imagePath:value.filePath;}
    private static String name(OxChatEntry value){return value.fileName!=null&&!value.fileName.isEmpty()?value.fileName:new File(path(value)).getName();}
    private void load(){
        if(entry==null||path(entry)==null)return;
        if(task!=null)task.cancel(true);
        final int ticket=++generation;final File file=new File(path(entry));final boolean photo=entry.imagePath!=null;
        WeakReference<OxAttachmentView> owner=new WeakReference<>(this);
        task=IO.submit(()->{
            Bitmap bitmap=null;String detail;
            try{
                if(!file.isFile())throw new IOException("附件文件已不存在");
                if(photo)bitmap=OxAttachmentImages.decode(file,768);
                detail=human(file.length())+" · 点击查看";
            }catch(IOException|RuntimeException|OutOfMemoryError error){detail=error instanceof OutOfMemoryError?"图片较大，点按后重试":error.getMessage();}
            final Bitmap decoded=bitmap;final String state=detail;
            OxRuntime.runOnUi(()->{
                OxAttachmentView view=owner.get();
                if(view==null||view.generation!=ticket||view.entry==null){if(decoded!=null)decoded.recycle();return;}
                view.image.setImageBitmap(decoded);
                view.meta.setText(state);
                view.setContentDescription((photo?"查看图片：":"查看文件：")+name(view.entry));
            });
        });
    }
    private void open(){
        if(entry==null||path(entry)==null||viewer!=null)return;
        Activity activity=activity(getContext());if(activity==null||activity.isFinishing())return;
        final File file=new File(path(entry));final boolean photo=entry.imagePath!=null;
        LinearLayout body=new LinearLayout(activity);body.setOrientation(VERTICAL);
        TextView title=fileNameLabel(activity,name(entry));body.addView(title);
        ImageView full=new ImageView(activity);full.setScaleType(ImageView.ScaleType.FIT_CENTER);full.setContentDescription("附件大图");
        LayoutParams ip=new LayoutParams(-1,dp(320));ip.topMargin=dp(16);body.addView(full,ip);full.setVisibility(photo?VISIBLE:GONE);
        TextView status=text(activity,"正在读取…");status.setPadding(0,dp(16),0,dp(8));status.setTextIsSelectable(true);body.addView(status);
        viewer=OxDialog.contentDialog(activity,"查看附件",body);
        final Dialog opened=viewer;
        opened.setOnDismissListener(d->{if(viewerTask!=null)viewerTask.cancel(true);full.setImageDrawable(null);if(viewer==opened)viewer=null;});
        WeakReference<Dialog> dialog=new WeakReference<>(opened);
        viewerTask=IO.submit(()->{
            Bitmap bitmap=null;String detail;
            try{
                if(!file.isFile())throw new IOException("附件文件已不存在");
                if(photo){bitmap=OxAttachmentImages.decode(file,2048);detail=human(file.length());}
                else{
                    int count=(int)Math.min(8192,file.length());byte[] bytes=new byte[count];
                    try(DataInputStream in=new DataInputStream(new FileInputStream(file))){in.readFully(bytes);}
                    String excerpt=OxAttachmentFiles.previewUtf8(bytes,count,file.length()>count);
                    boolean binary=excerpt==null||excerpt.indexOf('\0')>=0;
                    detail=human(file.length())+"\n\n"+(binary?"此格式没有文本预览。原文件保留在工作区。":excerpt+(file.length()>count?"\n…（仅预览开头）":""));
                }
            }catch(IOException|RuntimeException|OutOfMemoryError error){detail=error instanceof OutOfMemoryError?"内存不足，请稍后重试":"无法查看："+error.getMessage();}
            final Bitmap decoded=bitmap;final String message=detail;
            OxRuntime.runOnUi(()->{
                Dialog live=dialog.get();if(live==null||!live.isShowing()){if(decoded!=null)decoded.recycle();return;}
                full.setImageBitmap(decoded);status.setText(message);
            });
        });
    }
    private static Activity activity(Context context){
        while(context instanceof ContextWrapper){if(context instanceof Activity)return (Activity)context;context=((ContextWrapper)context).getBaseContext();}return null;
    }
    private static TextView text(Context context,String value){TextView view=new TextView(context);view.setText(value);view.setTextSize(15);org.telegram.ox.OxTextMetrics.apply(view, org.telegram.ox.OxTextMetrics.DIALOG);view.setTextColor(OxMaterial.foreground(SkinEngine.isDark()));return view;}
    static TextView fileNameLabel(Activity activity,String value){
        TextView view=text(activity,value);view.setMaxLines(2);view.setEllipsize(android.text.TextUtils.TruncateAt.END);
        // Selectable TextView keeps the full multi-line layout and suppresses
        // ellipsis. Selection belongs in the expanded, scrollable detail window.
        view.setOnClickListener(v->{
            TextView full=text(activity,view.getText().toString());full.setTextIsSelectable(true);
            OxDialog.contentDialog(activity,"完整文件名",full);
        });
        return view;
    }
    private static String human(long bytes){return bytes<1024?bytes+" B":String.format(java.util.Locale.ROOT,bytes<1024*1024?"%.1f KB":"%.1f MB",bytes/(bytes<1024*1024?1024.0:1024.0*1024));}
    void restyle(){
        boolean dark=SkinEngine.isDark();
        int foreground=OxMaterial.enabled()?OxMaterial.foreground(dark):SkinEngine.resolve("page",null,SkinEngine.STATE_DEFAULT,null).color("foreground",dark?0xFFF5F5F7:0xFF16171C);
        label.setTextColor(foreground);meta.setTextColor(foreground);
        // E-02：走统一的卡片材质，不再这里硬编码 alpha。
        setBackground(OxMessageCardStyle.cardBackground(dark,
                getResources().getDisplayMetrics().density));
    }
    void release(){
        generation++;if(task!=null)task.cancel(true);task=null;image.setImageDrawable(null);
        if(viewer!=null)viewer.dismiss();if(viewerTask!=null)viewerTask.cancel(true);viewerTask=null;entry=null;
    }
    @Override protected void onDetachedFromWindow(){
        generation++;if(task!=null)task.cancel(true);task=null;image.setImageDrawable(null);
        if(viewer!=null)viewer.dismiss();super.onDetachedFromWindow();
    }
    @Override protected void onAttachedToWindow(){super.onAttachedToWindow();if(entry!=null)load();}
    private int dp(int value){return Math.round(value*getResources().getDisplayMetrics().density);}
}
