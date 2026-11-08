package org.telegram.ox.ui.terminal;

import android.app.Notification;
import android.app.NotificationChannel;
import android.app.NotificationManager;
import android.app.PendingIntent;
import android.app.Service;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;

/** User-controlled terminal sessions only; system restart never replays shell commands. */
public final class TerminalSessionService extends Service {
    private static final String CHANNEL="ox_terminal_sessions",STOP="org.telegram.ox.terminal.STOP_ALL";
    private static final int NOTIFICATION=0x4f5854;
    private TerminalRuntime runtime;
    private final Handler main=new Handler(Looper.getMainLooper());
    private int previous=-1,lastStartId;
    private boolean previousPending,previousReopen;
    private final Runnable refresh=()->update(false);
    private final Runnable observer=()->{main.removeCallbacks(refresh);main.postDelayed(refresh,100);};
    @Override public void onCreate(){super.onCreate();runtime=TerminalRuntime.get(this);runtime.observe(observer);runtime.serviceStarted(this);update(true);}
    @Override public int onStartCommand(Intent intent,int flags,int startId){
        lastStartId=startId;
        if(intent!=null&&STOP.equals(intent.getAction())){runtime.stopAll();stopSelfResult(startId);}
        else {runtime.serviceStarted(this);previous=-1;update(false);}
        return START_NOT_STICKY;
    }
    private void update(boolean first){
        final int count;final boolean pending,reopen;
        synchronized(runtime.engine){count=runtime.activeCount();pending=runtime.hasPendingStart();reopen=runtime.hasPendingReopen();}
        if(!first&&count==0&&!pending){if(lastStartId>0)stopSelfResult(lastStartId);else stopSelf();return;}
        if(!first&&count==previous&&pending==previousPending&&reopen==previousReopen)return;
        previous=count;previousPending=pending;previousReopen=reopen;
        NotificationManager manager=(NotificationManager)getSystemService(NOTIFICATION_SERVICE);
        if(Build.VERSION.SDK_INT>=26){NotificationChannel channel=new NotificationChannel(CHANNEL,"终端会话",NotificationManager.IMPORTANCE_LOW);channel.setDescription("显示正在运行的终端并提供停止入口");manager.createNotificationChannel(channel);}
        Intent open=new Intent(this,OxTerminalActivity.class).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP|Intent.FLAG_ACTIVITY_SINGLE_TOP);
        PendingIntent content=PendingIntent.getActivity(this,NOTIFICATION,open,PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);
        PendingIntent stop=PendingIntent.getService(this,NOTIFICATION,new Intent(this,TerminalSessionService.class).setAction(STOP),PendingIntent.FLAG_UPDATE_CURRENT|PendingIntent.FLAG_IMMUTABLE);
        Notification.Builder builder=Build.VERSION.SDK_INT>=26?new Notification.Builder(this,CHANNEL):new Notification.Builder(this);
        String progress=reopen?"正在重新打开终端…":"正在启动终端…";
        String description=count>0?count+" 个终端正在运行"+(pending?" · "+progress:""):progress;
        builder.setSmallIcon(org.telegram.ox.R.drawable.notification).setContentTitle("OrionekoX 终端")
                .setContentText(description).setOngoing(true).setOnlyAlertOnce(true)
                .setContentIntent(content).setVisibility(Notification.VISIBILITY_PRIVATE).setCategory(Notification.CATEGORY_SERVICE);
        if(Build.VERSION.SDK_INT>=24)TerminalNotification.controls(this,builder,description,"停止全部",stop);
        else builder.setStyle(new Notification.BigTextStyle().bigText(description))
                .addAction(new Notification.Action.Builder(android.R.drawable.ic_menu_close_clear_cancel,"停止全部",stop).build());
        if(Build.VERSION.SDK_INT>=34)startForeground(NOTIFICATION,builder.build(),ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE);
        else startForeground(NOTIFICATION,builder.build());
    }
    @Override public void onDestroy(){
        runtime.unobserve(observer);main.removeCallbacksAndMessages(null);
        // Explicit Stop owns process termination. A retiring/OS-destroyed service
        // must not terminate PTYs started by a later user request or service.
        runtime.serviceStopped(this);super.onDestroy();
    }
    @Override public IBinder onBind(Intent intent){return null;}
}
