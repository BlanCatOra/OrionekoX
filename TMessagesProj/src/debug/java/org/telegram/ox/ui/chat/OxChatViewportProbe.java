package org.telegram.ox.ui.chat;

import android.graphics.Rect;
import android.view.View;
import android.view.ViewGroup;
import android.view.WindowInsets;
import android.widget.TextView;
import androidx.recyclerview.widget.RecyclerView;
import org.json.JSONArray;
import org.json.JSONObject;
import java.lang.reflect.Field;

/** Debug-only observation of the actual laid-out chat. Does not alter scrolling or messages. */
public final class OxChatViewportProbe {
    private static View view(OxChatView chat,String name)throws Exception{
        Field f=OxChatView.class.getDeclaredField(name);f.setAccessible(true);return (View)f.get(chat);
    }
    private static JSONArray rect(Rect r){return new JSONArray().put(r.left).put(r.top).put(r.right).put(r.bottom);}
    private static JSONObject bounds(View v)throws Exception{
        int[] xy=new int[2];v.getLocationOnScreen(xy);Rect visible=new Rect();boolean shown=v.getGlobalVisibleRect(visible);
        return new JSONObject().put("rect",rect(new Rect(xy[0],xy[1],xy[0]+v.getWidth(),xy[1]+v.getHeight())))
                .put("visible_rect",rect(visible)).put("shown",shown&&v.isShown()).put("visibility",v.getVisibility())
                .put("alpha",v.getAlpha()).put("measured_height",v.getMeasuredHeight());
    }
    private static void text(View v,JSONArray result)throws Exception{
        if(v instanceof TextView){
            TextView t=(TextView)v;JSONObject data=bounds(t).put("text",t.getText().toString())
                    .put("text_color",String.format(java.util.Locale.ROOT,"%08x",t.getCurrentTextColor())).put("text_size_px",t.getTextSize());
            android.text.Layout layout=t.getLayout();JSONArray lines=new JSONArray();int[] xy=new int[2];t.getLocationOnScreen(xy);
            if(layout!=null)for(int i=0;i<layout.getLineCount();i++)lines.put(new JSONObject()
                    .put("start",layout.getLineStart(i)).put("end",layout.getLineEnd(i)).put("ellipsis",layout.getEllipsisCount(i))
                    .put("top",xy[1]+t.getTotalPaddingTop()-t.getScrollY()+layout.getLineTop(i))
                    .put("bottom",xy[1]+t.getTotalPaddingTop()-t.getScrollY()+layout.getLineBottom(i)));
            result.put(data.put("lines",lines));
        }
        if(v instanceof ViewGroup)for(int i=0;i<((ViewGroup)v).getChildCount();i++)text(((ViewGroup)v).getChildAt(i),result);
    }
    public static JSONObject snapshot(OxChatView chat)throws Exception{
        RecyclerView list=chat.list();JSONObject result=new JSONObject();
        for(String name:new String[]{"root","headerWrap","headerPill","bottomStack","composer","quoteBar","search","jumpWrap","input"})result.put(name,bounds(view(chat,name)));
        result.put("list",bounds(list)).put("padding_top",list.getPaddingTop()).put("padding_bottom",list.getPaddingBottom())
                .put("can_scroll_up",list.canScrollVertically(-1)).put("can_scroll_down",list.canScrollVertically(1)).put("is_at_bottom",chat.isAtBottom()).put("scroll_state",list.getScrollState());
        for(String name:new String[]{"followLatest","readingAnchorRequested"}){Field f=OxChatView.class.getDeclaredField(name);f.setAccessible(true);result.put(name,f.get(chat));}
        Field anchor=OxChatView.class.getDeclaredField("readingAnchor");anchor.setAccessible(true);result.put("anchor_pending",anchor.get(chat)!=null);
        WindowInsets insets=chat.getRootWindowInsets();
        if(insets!=null&&android.os.Build.VERSION.SDK_INT>=30)result.put("ime_visible",insets.isVisible(WindowInsets.Type.ime())).put("ime_bottom",insets.getInsets(WindowInsets.Type.ime()).bottom);
        JSONArray rows=new JSONArray();
        for(int i=0;i<list.getChildCount();i++){
            View child=list.getChildAt(i);int position=list.getChildAdapterPosition(child);JSONArray texts=new JSONArray();text(child,texts);
            JSONObject row=bounds(child).put("position",position).put("texts",texts);
            if(child instanceof MessageRow){
                for(String fieldName:new String[]{"flatRow","flatBody","flatActions"}){
                    Field field=MessageRow.class.getDeclaredField(fieldName);field.setAccessible(true);row.put(fieldName,bounds((View)field.get(child)));
                }
                Field dialogField=MessageRow.class.getDeclaredField("outputDialog");dialogField.setAccessible(true);
                android.app.Dialog dialog=(android.app.Dialog)dialogField.get(child);
                if(dialog!=null&&dialog.isShowing()){
                    RecyclerView reader=dialog.getWindow().getDecorView().findViewWithTag("ox-tool-output-reader");
                    JSONArray rendered=new JSONArray();text(reader,rendered);
                    result.put("tool_reader",bounds(reader).put("texts",rendered).put("children",reader.getChildCount())
                            .put("chunks",reader.getAdapter().getItemCount()).put("can_scroll_down",reader.canScrollVertically(1)));
                }
            }
            if(position>=0&&position<chat.adapter().count())row.put("id",chat.adapter().items().get(position).id);
            rows.put(row);
        }
        return result.put("rows",rows).put("adapter_count",chat.adapter().count());
    }
}
