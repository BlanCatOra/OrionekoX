package org.telegram.ox.ui.shell;

import android.app.*;
import org.telegram.ox.ui.terminal.TerminalNotification;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.os.*;
import java.io.*;
import java.nio.charset.StandardCharsets;
import org.json.JSONObject;

/** Isolates channel importance and ongoing flags on the same real foreground service. */
public final class OxNotificationQaService extends Service {
    private static final int ID=0x4f5851;
    private String currentCase,nonce;
    @Override public int onStartCommand(Intent intent,int flags,int startId){
        if(intent!=null&&"stop".equals(intent.getAction())){
            receipt();stopForeground(true);stopSelfResult(startId);return START_NOT_STICKY;
        }
        currentCase=intent==null?"low_pin":intent.getStringExtra("case");
        nonce=intent==null?"":intent.getStringExtra("nonce");
        if(currentCase==null)currentCase="low_pin";
        int importance=currentCase.startsWith("high")?NotificationManager.IMPORTANCE_HIGH:
                currentCase.startsWith("default")?NotificationManager.IMPORTANCE_DEFAULT:NotificationManager.IMPORTANCE_LOW;
        String channelId="ox_notice_qa_"+importance;
        NotificationManager manager=getSystemService(NotificationManager.class);
        if(Build.VERSION.SDK_INT>=26){
            NotificationChannel channel=new NotificationChannel(channelId,"独立通知验收 "+importance,importance);
            channel.setSound(null,null);channel.enableVibration(false);channel.setShowBadge(false);
            if(Build.VERSION.SDK_INT>=29)channel.setAllowBubbles(false);
            manager.createNotificationChannel(channel);
        }
        PendingIntent stop=PendingIntent.getService(this,ID,new Intent(this,OxNotificationQaService.class).setAction("stop"),(currentCase.contains("reply")&&Build.VERSION.SDK_INT>=31?PendingIntent.FLAG_MUTABLE:PendingIntent.FLAG_IMMUTABLE)|PendingIntent.FLAG_UPDATE_CURRENT);
        Notification.Builder builder=Build.VERSION.SDK_INT>=26?new Notification.Builder(this,channelId):new Notification.Builder(this);
        builder.setSmallIcon(org.telegram.ox.R.drawable.notification).setColor(0xffc8ef6a)
                .setContentTitle("Ox · 通知验收 · "+currentCase).setContentText("独立显示测试，不执行终端命令")
                .setShowWhen(false).setOnlyAlertOnce(true).setOngoing(currentCase.endsWith("pin"));
        if(currentCase.contains("custom"))TerminalNotification.controls(this,builder,"独立控件验收","验收操作",stop);
        else {
            Notification.Action.Builder action=new Notification.Action.Builder(null,"验收操作",stop);
            if(currentCase.contains("reply"))action.addRemoteInput(new RemoteInput.Builder("qa_input").setLabel("输入本地验收值").build());
            builder.addAction(action.build());
        }
        if(!currentCase.endsWith("shizuku"))builder.setCategory(Notification.CATEGORY_SERVICE);
        if(Build.VERSION.SDK_INT>=31)builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE);
        if(Build.VERSION.SDK_INT>=34)startForeground(ID,builder.build(),ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE);
        else startForeground(ID,builder.build());
        return START_NOT_STICKY;
    }
    private void receipt(){
        try{
            File dir=new File(getFilesDir(),"ox-notice-qa");if(!dir.isDirectory()&&!dir.mkdirs())throw new IOException("probe directory");
            JSONObject value=new JSONObject().put("case",currentCase).put("nonce",nonce).put("action","stop");
            try(FileOutputStream stream=new FileOutputStream(new File(dir,"action.json"))){stream.write(value.toString().getBytes(StandardCharsets.UTF_8));stream.getFD().sync();}
        }catch(Exception ignored){}
    }
    @Override public IBinder onBind(Intent intent){return null;}
}
