package org.telegram.ox.ui.chat;

import android.app.Activity;
import android.content.ClipData;
import android.content.ClipboardManager;
import android.content.Context;
import android.view.ViewGroup;
import android.widget.TextView;
import androidx.annotation.NonNull;
import androidx.recyclerview.widget.LinearLayoutManager;
import androidx.recyclerview.widget.RecyclerView;
import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.shell.OxMaterial;
import org.telegram.ox.ui.skin.SkinEngine;

/** One recycled, bounded native layout per visible chunk. Raw text stays in its journal entry. */
final class ToolOutputReader {
    static android.app.Dialog show(Context context,String source,Runnable onClose){
        while(context instanceof android.content.ContextWrapper&&!(context instanceof Activity))context=((android.content.ContextWrapper)context).getBaseContext();
        if(!(context instanceof Activity))return null;
        Activity activity=(Activity)context;if(activity.isFinishing()||activity.isDestroyed())return null;
        int[] ends=TextChunks.ends(source,2048);
        RecyclerView list=new RecyclerView(activity);list.setLayoutManager(new LinearLayoutManager(activity));
        list.setContentDescription("完整工具输出");list.setTag("ox-tool-output-reader");list.setClipToPadding(false);
        int pad=Math.round(20*activity.getResources().getDisplayMetrics().density);list.setPadding(pad,pad,pad,pad);
        list.setAdapter(new RecyclerView.Adapter<Holder>(){
            @NonNull @Override public Holder onCreateViewHolder(@NonNull ViewGroup parent,int type){
                TextView text=new TextView(activity);text.setTextSize(14);text.setTypeface(OxFonts.mono());
                text.setTextColor(OxMaterial.enabled()?OxMaterial.foreground(SkinEngine.isDark()):SkinEngine.resolve("page",null,SkinEngine.STATE_DEFAULT,null).color("foreground",0xFF202420));
                text.setIncludeFontPadding(false);text.setLineSpacing(0,1.35f);text.setTextIsSelectable(true);
                text.setLayoutParams(new RecyclerView.LayoutParams(-1,-2));return new Holder(text);
            }
            @Override public void onBindViewHolder(@NonNull Holder holder,int position){holder.text.setText(source.substring(position==0?0:ends[position-1],ends[position]));}
            @Override public int getItemCount(){return ends.length;}
        });
        android.app.Dialog dialog=OxDialog.fullScreenValidated(activity,"完整工具输出",list,"复制全部",()->{
            ClipboardManager cm=(ClipboardManager)activity.getSystemService(Context.CLIPBOARD_SERVICE);
            if(cm!=null)cm.setPrimaryClip(ClipData.newPlainText("tool output",source));return false;
        });
        dialog.setOnDismissListener(d->{list.setAdapter(null);onClose.run();});
        return dialog;
    }
    private static final class Holder extends RecyclerView.ViewHolder {
        final TextView text;Holder(TextView text){super(text);this.text=text;}
    }
}
