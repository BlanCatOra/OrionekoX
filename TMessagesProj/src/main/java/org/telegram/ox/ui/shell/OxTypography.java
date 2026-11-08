package org.telegram.ox.ui.shell;

import android.view.View;
import android.view.ViewGroup;
import android.widget.TextView;
import java.util.WeakHashMap;

/** Reading metrics shared by legacy pages; doesn't change user content, previews or terminal cells. */
final class OxTypography {
    private static final WeakHashMap<TextView,Boolean> fitted=new WeakHashMap<>();
    static void fitTree(View view){
        String tag=String.valueOf(view.getTag());
        if(tag.startsWith("preview")||tag.startsWith("palette")||tag.toLowerCase(java.util.Locale.ROOT).contains("swatch")||tag.startsWith("avatar"))return;
        if(view instanceof TextView)fit((TextView)view);
        if(view instanceof ViewGroup){ViewGroup group=(ViewGroup)view;for(int i=0;i<group.getChildCount();i++)fitTree(group.getChildAt(i));}
    }
    static void fit(TextView text){
        if(fitted.put(text,Boolean.TRUE)!=null)return;
        if(text.getLineSpacingMultiplier()>1.56f)text.setLineSpacing(0,1.45f);
        if(text.getLetterSpacing()>.035f)text.setLetterSpacing(.01f);
        ViewGroup.LayoutParams lp=text.getLayoutParams();
        if(lp!=null&&lp.height>0){
            android.graphics.Paint.FontMetrics fm=text.getPaint().getFontMetrics();
            int required=(int)Math.ceil(fm.descent-fm.ascent)+text.getPaddingTop()+text.getPaddingBottom();
            if(lp.height<required){lp.height=required;text.setLayoutParams(lp);}
        }
        if(text.isClickable())OxTouchTargets.register(text);
    }
}
