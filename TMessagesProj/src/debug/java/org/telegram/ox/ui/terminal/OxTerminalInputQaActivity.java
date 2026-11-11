package org.telegram.ox.ui.terminal;

import org.telegram.ox.terminalnative.TerminalPty;
import android.os.Bundle;
import android.os.Handler;
import android.os.Looper;
import android.os.SystemClock;
import android.view.KeyEvent;
import android.view.inputmethod.EditorInfo;
import android.view.inputmethod.InputConnection;
import android.widget.FrameLayout;
import android.widget.TextView;
import org.json.JSONArray;
import org.json.JSONObject;
import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.util.HashMap;
import java.util.Map;

/** Debug-only integration probe: two isolated real PTYs, no business/session store. */
public final class OxTerminalInputQaActivity extends org.telegram.ox.ui.shell.OxMaterialActivity {
    private final Handler main=new Handler(Looper.getMainLooper());
    private final JSONArray checks=new JSONArray();
    private TerminalPty first,second;
    private OxTerminalScreen screen;
    private TextView status;
    private File folder;
    private boolean done;
    @Override public void onCreate(Bundle state){
        super.onCreate(state);
        folder=new File(getFilesDir(),"ox-input-qa");
        try{
            if(!folder.isDirectory()&&!folder.mkdirs())throw new java.io.IOException("Cannot create probe directory");
            org.telegram.ox.ui.shell.OxMaterialScene scene=new org.telegram.ox.ui.shell.OxMaterialScene(this,"terminal");
            screen=new OxTerminalScreen(this);scene.addView(screen,new FrameLayout.LayoutParams(-1,-1));
            status=new TextView(this);status.setText("正在验证终端输入");status.setTextColor(0xffc8ef9b);
            FrameLayout.LayoutParams lp=new FrameLayout.LayoutParams(-1,-2,android.view.Gravity.BOTTOM);scene.addView(status,lp);
            setContentView(scene);org.telegram.ox.ui.shell.OxInsets.applyBoth(scene);
            first=launch();second=launch();first.start();second.start();
            waitFor(()->first.transcript().trim().endsWith("$")&&second.transcript().trim().endsWith("$"),this::staleConnection,0);
        }catch(Exception error){check("probe startup",false);finishReport();}
    }
    private TerminalPty launch() throws java.io.IOException{
        Map<String,String> env=new HashMap<>(System.getenv());env.put("TERM","xterm-256color");env.put("LANG","C.UTF-8");env.put("HOME",folder.getAbsolutePath());env.put("ENV","/dev/null");env.put("PS1","$ ");
        return new TerminalPty(new TerminalPty.Launch("/system/bin/sh",folder.getAbsolutePath(),new String[]{"/system/bin/sh","-i"},env),24,60,500,"",new TerminalPty.Listener(){
            public void changed(){}public void exited(int value){}public void failed(String message){}
        });
    }
    private void staleConnection(){
        screen.bind(first);InputConnection previous=screen.onCreateInputConnection(new EditorInfo());previous.setComposingText("echo QA_STALE_COMPOSING",1);
        screen.bind(second);InputConnection current=screen.onCreateInputConnection(new EditorInfo());
        boolean rejected=!previous.finishComposingText()&&!previous.commitText("echo QA_STALE_COMMIT\r",1)
                &&!previous.sendKeyEvent(new KeyEvent(KeyEvent.ACTION_DOWN,KeyEvent.KEYCODE_E))
                &&!previous.deleteSurroundingText(1,0)&&!previous.performEditorAction(0);
        check("stale callbacks rejected",rejected);
        current.commitText("echo QA_CURRENT_INPUT\r",1);
        waitFor(()->hasLine(second,"QA_CURRENT_INPUT"),()->{
            check("current IME executes in selected PTY",hasLine(second,"QA_CURRENT_INPUT"));
            check("stale composition never enters either PTY",!first.transcript().contains("QA_STALE")&&!second.transcript().contains("QA_STALE"));
            current.setComposingText("echo QA_CLOSE_PENDING",1);current.closeConnection();
            main.postDelayed(()->{
                check("connection close cancels pending composition",!second.transcript().contains("QA_CLOSE_PENDING"));
                physicalKeys();
            },200);
        },0);
    }
    private void physicalKeys(){
        InputConnection current=screen.onCreateInputConnection(new EditorInfo());current.commitText("echo QA_HW_",1);
        boolean down=screen.onKeyPreIme(KeyEvent.KEYCODE_A,event(KeyEvent.ACTION_DOWN,KeyEvent.KEYCODE_A,0));
        boolean up=screen.onKeyPreIme(KeyEvent.KEYCODE_A,event(KeyEvent.ACTION_UP,KeyEvent.KEYCODE_A,0));
        screen.onKeyPreIme(KeyEvent.KEYCODE_ENTER,event(KeyEvent.ACTION_DOWN,KeyEvent.KEYCODE_ENTER,0));screen.onKeyPreIme(KeyEvent.KEYCODE_ENTER,event(KeyEvent.ACTION_UP,KeyEvent.KEYCODE_ENTER,0));
        check("physical key down and up consumed before IME",down&&up);
        waitFor(()->hasLine(second,"QA_HW_a"),()->{
            check("physical key pair produces exactly one character",hasLine(second,"QA_HW_a")&&!hasLine(second,"QA_HW_aa"));
            InputConnection soft=screen.onCreateInputConnection(new EditorInfo());soft.commitText("echo QA_SOFT_",1);
            boolean bypass=!screen.onKeyPreIme(KeyEvent.KEYCODE_B,event(KeyEvent.ACTION_DOWN,KeyEvent.KEYCODE_B,KeyEvent.FLAG_SOFT_KEYBOARD));
            soft.sendKeyEvent(event(KeyEvent.ACTION_DOWN,KeyEvent.KEYCODE_B,KeyEvent.FLAG_SOFT_KEYBOARD));soft.sendKeyEvent(event(KeyEvent.ACTION_UP,KeyEvent.KEYCODE_B,KeyEvent.FLAG_SOFT_KEYBOARD));soft.performEditorAction(0);
            check("soft IME key keeps connection route",bypass);
            waitFor(()->hasLine(second,"QA_SOFT_b"),()->{
                check("soft IME key executes once",hasLine(second,"QA_SOFT_b"));
                InputConnection unicode=screen.onCreateInputConnection(new EditorInfo());
                // Android mksh's interactive line editor only supports BMP. Its read builtin
                // bypasses that editor, so this checks IME/PTY transport independently.
                unicode.commitText("stty -echo; IFS= read -r QA_UNICODE; stty echo; printf 'QA_IME_%s\\n' \"$QA_UNICODE\"\r",1);
                waitFor(()->!second.echoEnabled(),()->{
                    unicode.setComposingText("中文🐈",1);unicode.commitText("中文🐈\r",1);
                    waitFor(()->hasLine(second,"QA_IME_中文🐈"),()->{check("Unicode composition reaches raw stdin intact",hasLine(second,"QA_IME_中文🐈"));screen.bind(second);finishReport();},0);
                },0);
            },0);
        },0);
    }
    private KeyEvent event(int action,int key,int flags){long now=SystemClock.uptimeMillis();return new KeyEvent(now,now,action,key,0,0,-1,0,flags);}
    private boolean hasLine(TerminalPty terminal,String value){for(String line:terminal.transcript().split("\n"))if(line.trim().equals(value))return true;return false;}
    private void waitFor(java.util.concurrent.Callable<Boolean> condition,Runnable next,int count){
        if(done||isDestroyed())return;
        try{if(condition.call()){next.run();return;}}catch(Exception ignored){}
        if(count>=100){check("PTY result timeout",false);finishReport();return;}
        main.postDelayed(()->waitFor(condition,next,count+1),50);
    }
    private void check(String name,boolean passed){try{checks.put(new JSONObject().put("name",name).put("pass",passed));}catch(Exception ignored){}}
    private void finishReport(){
        if(done)return;done=true;
        try{
            int passed=0;for(int i=0;i<checks.length();i++)if(checks.getJSONObject(i).getBoolean("pass"))passed++;
            JSONObject value=new JSONObject().put("checks",checks).put("pass",passed).put("total",checks.length());
            try(FileOutputStream stream=new FileOutputStream(new File(folder,"result.json"))){stream.write(value.toString(2).getBytes(StandardCharsets.UTF_8));stream.getFD().sync();}
            status.setText("终端输入验收 "+passed+" / "+checks.length());screen.refresh();
        }catch(Exception ignored){status.setText("验收结果写入失败");}
    }
    @Override protected void onDestroy(){main.removeCallbacksAndMessages(null);if(first!=null)first.close();if(second!=null)second.close();super.onDestroy();}
}
