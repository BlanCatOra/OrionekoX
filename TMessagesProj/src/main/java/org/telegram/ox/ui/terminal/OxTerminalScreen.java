package org.telegram.ox.ui.terminal;

import org.telegram.ox.terminalnative.TerminalPty;
import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.os.Bundle;
import android.text.Editable;
import android.text.InputType;
import android.text.Selection;
import android.text.SpannableStringBuilder;
import android.util.AttributeSet;
import android.view.GestureDetector;
import android.view.KeyEvent;
import android.view.MotionEvent;
import android.view.View;
import android.view.accessibility.AccessibilityNodeInfo;
import android.view.inputmethod.BaseInputConnection;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputConnection;
import android.view.inputmethod.InputMethodManager;
import org.telegram.ox.ui.font.OxFonts;

/** Fixed-cell terminal canvas; all edits go to the live PTY, including IME commits. */
public final class OxTerminalScreen extends View {
    public interface Resize { void resized(int rows,int columns); }
    private final Paint paint=new Paint(Paint.ANTI_ALIAS_FLAG);
    private final GestureDetector gestures;
    private TerminalPty terminal;
    private TerminalPty.Frame frame;
    private Resize resize;
    private float cellWidth,lineHeight,baseline;
    private int rows=24,columns=48,scroll,scrollTotal;
    private int inputEpoch;
    private TerminalConnection inputConnection;
    private String composing="";
    public OxTerminalScreen(Context context){
        super(context);setFocusable(true);setFocusableInTouchMode(true);setContentDescription("终端屏幕");
        gestures=new GestureDetector(context,new GestureDetector.SimpleOnGestureListener(){
            public boolean onDown(MotionEvent event){return true;}
            public boolean onSingleTapUp(MotionEvent event){showKeyboard();return true;}
            public boolean onScroll(MotionEvent first,MotionEvent current,float x,float y){
                if(frame!=null&&!frame.alternate){scroll=Math.max(0,Math.min(frame.history,scroll+Math.round(y/lineHeight)));refresh();}return true;
            }
            public void onLongPress(MotionEvent event){showContextMenu();}
        });
        setOnCreateContextMenuListener((menu,v,info)->menu.add("复制当前屏幕").setOnMenuItemClickListener(item->{
            android.content.ClipboardManager clipboard=(android.content.ClipboardManager)getContext().getSystemService(Context.CLIPBOARD_SERVICE);
            if(clipboard!=null&&frame!=null)clipboard.setPrimaryClip(android.content.ClipData.newPlainText("终端",frame.text()));return true;
        }));
        configure();
    }
    public void configure(){
        paint.setTypeface(OxFonts.mono());paint.setTextSize(org.telegram.ox.OxMode.getTermFontSize()*getResources().getDisplayMetrics().scaledDensity);
        cellWidth=paint.measureText("M");Paint.FontMetrics metrics=paint.getFontMetrics();
        lineHeight=(float)Math.ceil((metrics.descent-metrics.ascent)*1.22f);baseline=-metrics.ascent;
        setPadding(dp(20),dp(12),dp(20),dp(12));dimensions();invalidate();
    }
    public void setResize(Resize listener){resize=listener;dimensions();}
    public void bind(TerminalPty value){
        if(terminal!=value){invalidateInput();terminal=value;frame=null;scroll=0;scrollTotal=0;
            if(terminal!=null&&resize!=null)resize.resized(rows,columns);
        }
        refresh();
    }
    public void refresh(){
        if(terminal!=null){
            TerminalPty.Frame latest=terminal.frame(scroll);
            if(latest!=null&&scroll>0&&latest.scrollTotal>scrollTotal){scroll=Math.min(latest.history,scroll+latest.scrollTotal-scrollTotal);latest=terminal.frame(scroll);}
            frame=latest;if(frame!=null)scrollTotal=frame.scrollTotal;
        }
        invalidate();
    }
    private void dimensions(){
        if(cellWidth<=0||lineHeight<=0||getWidth()==0||getHeight()==0)return;
        int newColumns=Math.max(2,(int)((getWidth()-getPaddingLeft()-getPaddingRight())/cellWidth));
        int newRows=Math.max(2,(int)((getHeight()-getPaddingTop()-getPaddingBottom())/lineHeight));
        if(newColumns!=columns||newRows!=rows){
            columns=newColumns;rows=newRows;
            // 2026-11-11 修：先 resize 自己绑定的 PTY，再通知外部。
            //
            // 原来只调 resize.resized(rows,columns)，而那个回调是
            // runtime::resize —— 它内部用 engine.current() 找 PTY，
            // 不是本 View 绑定的那个。切过会话后 current() 和 bound 不一致，
            // resize 就打到了错误的 PTY 上，本 PTY 的 columns 还是旧值。
            //
            // 后果（真机实测）：PTY 的 columns 比屏幕宽 → 渲染时
            // col*cellWidth 超出右边界 → 右侧被裁（出现 < 符号），
            // 滚动/换行时左侧丢字符（echo → s、color → olor）。
            if(terminal!=null&&terminal.isAlive()){
                try{terminal.resize(rows,columns);}catch(Throwable ignored){}
            }
            if(resize!=null)resize.resized(rows,columns);
        }
    }
    @Override protected void onSizeChanged(int w,int h,int oldw,int oldh){super.onSizeChanged(w,h,oldw,oldh);dimensions();}
    @Override public boolean onTouchEvent(MotionEvent event){return gestures.onTouchEvent(event);}
    @Override protected void onDraw(Canvas canvas){
        super.onDraw(canvas);TerminalPty.Frame visible=frame;if(visible==null)return;
        int save=canvas.save();canvas.clipRect(getPaddingLeft(),getPaddingTop(),getWidth()-getPaddingRight(),getHeight()-getPaddingBottom());
        for(int row=0;row<visible.rows;row++)for(int col=0;col<visible.columns;col++){
            int at=8+(row*visible.columns+col)*10;int flags=visible.cells[at+8],width=visible.cells[at+9];
            if(visible.cells[at]==-1||width==0)continue;
            float x=getPaddingLeft()+col*cellWidth,y=getPaddingTop()+row*lineHeight;
            int foreground=visible.cells[at+6],background=visible.cells[at+7];boolean reverse=(flags&16)!=0;
            if(reverse){int temp=foreground;foreground=background;background=temp;}
            if((flags&64)==0||reverse){paint.setColor(background);canvas.drawRect(x,y,x+Math.max(1,width)*cellWidth,y+lineHeight,paint);}
            if((flags&128)!=0||visible.cells[at]<=0)continue;
            StringBuilder text=new StringBuilder();for(int i=0;i<6&&visible.cells[at+i]>0;i++)text.appendCodePoint(TerminalPty.scalar(visible.cells[at+i]));
            paint.setColor(foreground);paint.setFakeBoldText((flags&1)!=0);paint.setTextSkewX((flags&2)!=0?-.18f:0);
            canvas.drawText(text.toString(),x,y+baseline,paint);paint.setFakeBoldText(false);paint.setTextSkewX(0);
            if((flags&4)!=0)canvas.drawRect(x,y+baseline+dp(1),x+width*cellWidth,y+baseline+dp(2),paint);
            if((flags&8)!=0)canvas.drawRect(x,y+lineHeight*.5f,x+width*cellWidth,y+lineHeight*.5f+dp(1),paint);
        }
        if(scroll==0&&visible.cursorVisible){
            float x=getPaddingLeft()+visible.cursorColumn*cellWidth,y=getPaddingTop()+visible.cursorRow*lineHeight;
            paint.setColor(0xFFC8EF9B);canvas.drawRect(x,y+lineHeight-dp(2),x+cellWidth,y+lineHeight,paint);
            if(!composing.isEmpty()){paint.setColor(0xFFBFC5CD);canvas.drawText(composing,x,y+baseline,paint);}
        }
        canvas.restoreToCount(save);
    }
    public void showKeyboard(){requestFocus();InputMethodManager ime=(InputMethodManager)getContext().getSystemService(Context.INPUT_METHOD_SERVICE);if(ime!=null)ime.showSoftInput(this,InputMethodManager.SHOW_IMPLICIT);}
    /** The parent calls this after visibility and keyboard ownership are settled. */
    public void restartInput(){InputMethodManager ime=(InputMethodManager)getContext().getSystemService(Context.INPUT_METHOD_SERVICE);if(ime!=null&&hasFocus())ime.restartInput(this);}
    private void invalidateInput(){inputEpoch++;if(inputConnection!=null)inputConnection.invalidateConnection();inputConnection=null;composing="";}
    @Override protected void onDetachedFromWindow(){invalidateInput();super.onDetachedFromWindow();}
    public void toBottom(){scroll=0;refresh();}
    private boolean passwordMode;
    public void setPasswordMode(boolean on){if(passwordMode==on)return;passwordMode=on;restartInput();}
    public boolean isPasswordMode(){return passwordMode;}
    @Override public boolean onCheckIsTextEditor(){return true;}
    @Override public InputConnection onCreateInputConnection(EditorInfo info){
        if(inputConnection!=null)inputConnection.invalidateConnection();
        // Q2=A：常规终端输入使用非密码无联想文本，避免在 HyperOS 常规敲命令时强拉系统 SECURE 安全键盘；
        // 仅在点击「密码模式」且开启系统安全键盘请求时附加密码输入变体。
        int type=InputType.TYPE_CLASS_TEXT|InputType.TYPE_TEXT_FLAG_NO_SUGGESTIONS;
        if(passwordMode&&org.telegram.ox.OxMode.isSecureKeyboardEnabled()){
            type|=InputType.TYPE_TEXT_VARIATION_PASSWORD;
        }
        info.inputType=type;
        // M2.12：把实际提交给 IME 的输入类型与安全键盘开关写进日志，
        // 便于核对（日志只记类型位与布尔，不含输入内容）。
        try {
            org.telegram.ox.OxLog.i("OxTerminalScreen", "ime inputType=0x"
                    + Integer.toHexString(type) + " passwordMode=" + passwordMode
                    + " secureKeyboard=" + org.telegram.ox.OxMode.isSecureKeyboardEnabled());
        } catch (Throwable ignored) { }
        info.imeOptions=EditorInfo.IME_ACTION_NONE|EditorInfo.IME_FLAG_NO_EXTRACT_UI|EditorInfo.IME_FLAG_NO_FULLSCREEN;
        info.initialSelStart=info.initialSelEnd=0;
        inputConnection=new TerminalConnection();return inputConnection;
    }
    private final class TerminalConnection extends BaseInputConnection {
            final TerminalPty target=terminal;
            final int epoch=inputEpoch;
            final Editable editable=new SpannableStringBuilder();
            boolean closed;
            TerminalConnection(){super(OxTerminalScreen.this,true);Selection.setSelection(editable,0);}
            private boolean current(){return !closed&&epoch==inputEpoch&&target!=null&&target==terminal&&target.isAlive();}
            void invalidateConnection(){closed=true;editable.clear();Selection.setSelection(editable,0);}
            @Override public void closeConnection(){invalidateConnection();super.closeConnection();}
            public Editable getEditable(){return editable;}
            private void flush(){if(current()&&editable.length()>0){target.text(editable.toString());editable.clear();Selection.setSelection(editable,0);toBottom();}composing="";invalidate();}
            public boolean setComposingText(CharSequence text,int position){if(!current())return false;boolean result=super.setComposingText(text,position);composing=editable.toString();invalidate();return result;}
            public boolean commitText(CharSequence text,int position){if(!current())return false;super.commitText(text,position);flush();return true;}
            public boolean finishComposingText(){if(!current())return false;super.finishComposingText();flush();return true;}
            public boolean deleteSurroundingText(int before,int after){
                if(!current())return false;
                // 2026-11-12 修（UI-18 删除键失灵）：
                //
                // 原来：editable 非空就走 super.deleteSurroundingText，
                // 但 super 只改 editable，**不 flush 到终端**——删掉的字符
                // 还留在屏幕上，用户看到的是「删除键没反应」。
                //
                // 而且 IME 可能发 before=0/after=0（某些输入法在
                // composing 状态下这么发），super 什么都不做，但也没
                // 转发到终端。
                //
                // 现在：先让 super 处理本地 editable，然后：
                //   - 如果 editable 变空了但之前有内容 → flush 掉（把删除
                //     同步到终端）
                //   - 如果 editable 本来就是空 → 直接往终端发 DEL
                int had = editable.length();
                boolean handled = false;
                if (had > 0) {
                    handled = super.deleteSurroundingText(before, after);
                    // super 删完后如果 editable 空了，说明用户把本地缓冲
                    // 删光了——这时要把「删除」这个动作同步到终端。
                    if (editable.length() == 0 && had > 0) {
                        // 本地缓冲是「还没提交的输入」，删光等于取消输入，
                        // 不需要往终端发 DEL（终端那边本来就没收到这些字符）。
                        // 但要把 composing 状态清掉，否则输入法会一直显示候选。
                        composing = "";
                        invalidate();
                    }
                    return handled;
                }
                // editable 为空：删除键直接作用于终端
                if (target != null) {
                    for (int i = 0; i < Math.min(1000, before); i++) target.key(3, 0, false);
                    for (int i = 0; i < Math.min(1000, after); i++) target.key(10, 0, false);
                }
                toBottom();
                return true;
            }
            public boolean performEditorAction(int action){if(!current())return false;flush();target.key(1,0,false);toBottom();return true;}
            public boolean sendKeyEvent(KeyEvent event){return current()&&key(target,event);}
    }
    private int special(int key){
        switch(key){
            case KeyEvent.KEYCODE_ENTER:return 1;case KeyEvent.KEYCODE_TAB:return 2;case KeyEvent.KEYCODE_DEL:return 3;
            case KeyEvent.KEYCODE_ESCAPE:return 4;case KeyEvent.KEYCODE_DPAD_UP:return 5;case KeyEvent.KEYCODE_DPAD_DOWN:return 6;
            case KeyEvent.KEYCODE_DPAD_LEFT:return 7;case KeyEvent.KEYCODE_DPAD_RIGHT:return 8;case KeyEvent.KEYCODE_INSERT:return 9;
            case KeyEvent.KEYCODE_FORWARD_DEL:return 10;case KeyEvent.KEYCODE_MOVE_HOME:return 11;case KeyEvent.KEYCODE_MOVE_END:return 12;
            case KeyEvent.KEYCODE_PAGE_UP:return 13;case KeyEvent.KEYCODE_PAGE_DOWN:return 14;
            default:return key>=KeyEvent.KEYCODE_F1&&key<=KeyEvent.KEYCODE_F12?257+key-KeyEvent.KEYCODE_F1:0;
        }
    }
    private boolean key(TerminalPty target,KeyEvent event){
        int special=special(event.getKeyCode());
        int unicode=event.getUnicodeChar(event.getMetaState()&~(KeyEvent.META_CTRL_MASK|KeyEvent.META_ALT_MASK));
        if(target==null||special==0&&unicode==0)return false;
        if(event.getAction()==KeyEvent.ACTION_DOWN){
            int modifiers=(event.isShiftPressed()?1:0)|(event.isAltPressed()?2:0)|(event.isCtrlPressed()?4:0);
            if(special!=0)target.key(special,modifiers,false);else target.key(unicode,modifiers,true);toBottom();
        }
        return true;
    }
    @Override public boolean onKeyDown(int key,KeyEvent event){return key(terminal,event)||super.onKeyDown(key,event);}
    @Override public boolean onKeyUp(int key,KeyEvent event){return key(terminal,event)||super.onKeyUp(key,event);}
    @Override public boolean onKeyPreIme(int code,KeyEvent event){
        // Physical keys belong to the focused terminal, before an IME can relay
        // them through an older asynchronous connection. Soft text stays on IME.
        if((event.getFlags()&KeyEvent.FLAG_SOFT_KEYBOARD)==0&&key(terminal,event))return true;
        return super.onKeyPreIme(code,event);
    }
    @Override public void onInitializeAccessibilityNodeInfo(AccessibilityNodeInfo info){
        super.onInitializeAccessibilityNodeInfo(info);info.setClassName("android.widget.TextView");if(frame!=null)info.setText(frame.text());
    }
    private int dp(float value){return Math.round(value*getResources().getDisplayMetrics().density);}
}
