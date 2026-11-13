package org.telegram.ox.ui.terminal;

import org.telegram.ox.terminalnative.TerminalPty;
import android.content.Context;
import android.content.Intent;
import android.os.Build;
import android.util.AtomicFile;
import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.util.Arrays;
import java.util.HashMap;
import java.util.Map;
import java.util.concurrent.ConcurrentHashMap;
import java.util.concurrent.CopyOnWriteArrayList;
import java.util.concurrent.Executors;
import java.util.concurrent.ScheduledExecutorService;
import java.util.concurrent.ScheduledFuture;
import java.util.concurrent.TimeUnit;

/** App-owned PTYs. Pages observe; the foreground service represents active sessions. */
public final class TerminalRuntime {
    private static TerminalRuntime instance;
    public final TerminalEngine engine;
    private final Context context;
    private final File directory;
    private final AtomicFile file;
    private final ScheduledExecutorService jobs=Executors.newScheduledThreadPool(2);
    private final ScheduledExecutorService disk=Executors.newSingleThreadScheduledExecutor();
    private final ConcurrentHashMap<String,TerminalPty> terminals=new ConcurrentHashMap<>();
    private final ConcurrentHashMap<String,String> errors=new ConcurrentHashMap<>();
    /** Guarded by engine. A reopen waits until the stopped PTY has drained its output. */
    private final Map<String,PendingStart> pendingStarts=new HashMap<>();
    private static final class PendingStart {
        final int generation;final boolean currentSettings;
        PendingStart(int generation,boolean currentSettings){this.generation=generation;this.currentSettings=currentSettings;}
    }
    private final CopyOnWriteArrayList<Runnable> observers=new CopyOnWriteArrayList<>();
    private ScheduledFuture<?> pending;
    private volatile String error;
    private volatile String serviceError;
    /** A retiring service must not clear a later instance's state. Guarded by engine. */
    private Object serviceOwner;
    private volatile boolean saving;
    private boolean readOnly;
    private long saveRevision;
    /** R13：同一会话只排一次自动重连，避免 failed 回调重复触发。 */
    private final java.util.Set<String> restartScheduled=java.util.concurrent.ConcurrentHashMap.newKeySet();
    private static final class CpuSample { int pid; long ticks,wall; double percent=Double.NaN; }
    private final ConcurrentHashMap<String,CpuSample> cpuSamples=new ConcurrentHashMap<>();
    public double cpu(TerminalEngine.Session session){CpuSample value=cpuSamples.get(session.id);return value==null?Double.NaN:value.percent;}
    private int rows=24,columns=48;
    public static synchronized TerminalRuntime get(Context context){
        if(instance==null)instance=new TerminalRuntime(context.getApplicationContext());return instance;
    }
    private TerminalRuntime(Context context){
        this.context=context;directory=context.getFilesDir();File path=new File(directory,"ox_terminal_sessions.json");file=new AtomicFile(path);
        TerminalEngine loaded=null;
        if(path.exists()||new File(path+".bak").exists())try{
            if(Math.max(path.length(),new File(path+".bak").length())>8*1024*1024)throw new IOException("终端记录过大");
            byte[] bytes=file.readFully();if(bytes.length>8*1024*1024)throw new IOException("终端记录过大");
            loaded=TerminalEngine.restore(new org.json.JSONObject(new String(bytes,StandardCharsets.UTF_8)));
        }catch(Exception e){error="终端记录读取失败，原文件已保留。本次会话暂未保存。";readOnly=true;}
        engine=loaded==null?new TerminalEngine(3):loaded;
        engine.addListener(new TerminalEngine.Listener(){
            public void onOutput(int index,String line){scheduleSave();changed();}
            public void onSessionChanged(int index){scheduleSave();changed();}
        });
        jobs.scheduleWithFixedDelay(this::sampleDirectories,1,1,TimeUnit.SECONDS);
    }
    public TerminalPty terminal(TerminalEngine.Session session){return terminals.get(session.id);}
    public String sessionError(TerminalEngine.Session session){return errors.get(session.id);}
    public void openInitial(TerminalEngine.Session session){
        if(!session.running&&!session.interrupted&&!session.finished&&!session.stoppedByUser&&session.environment==null)start(session,false);
    }
    public void start(TerminalEngine.Session session,boolean useCurrentSettings){
        synchronized(engine){
            if(!engine.contains(session)||session.running)return;
            if(terminals.containsKey(session.id)){
                pendingStarts.put(session.id,new PendingStart(session.generation,useCurrentSettings));return;
            }
            if(occupiedCount()>=8){errors.put(session.id,"已有 8 个运行或正在启动的终端，请先关闭一个终端。");changed();return;}
            TerminalEngine.Environment environment=useCurrentSettings||session.environment==null
                    ?(org.telegram.ox.OxMode.isContainerEnabled()?TerminalEngine.Environment.CONTAINER:TerminalEngine.Environment.HOST):session.environment;
            // 容器开关开着但 rootfs 不在（卸载/换机/清数据后）时退回本机 Shell，
            // 而不是让每一新会话都撞在「容器尚未安装」上——那样终端等于不可用。
            boolean fallbackToHost = environment == TerminalEngine.Environment.CONTAINER
                    && !org.telegram.ox.OxContainerManager.isRootfsReady();
            final TerminalEngine.Environment resolvedEnvironment = fallbackToHost
                    ? TerminalEngine.Environment.HOST : environment;
            String shell=useCurrentSettings||session.shell.isEmpty()?org.telegram.ox.OxMode.getTermShell():session.shell;
            String cwd=session.environment==environment?session.directory:"";
            final String previous=engine.dump(session.index)
                    +(fallbackToHost?"[容器未安装，本次按本机 Shell 启动]\n":"")
                    +(session.interrupted?"[上次终端已中断，未自动重跑命令]\n":"");
            int generation=engine.beginCommand(session,resolvedEnvironment,true);if(generation<0)return;
            session.shell=shell;errors.remove(session.id);
            try{
                Intent intent=new Intent(context,TerminalSessionService.class);
                if(Build.VERSION.SDK_INT>=26)context.startForegroundService(intent);else context.startService(intent);
            }catch(RuntimeException failure){
                engine.finishProcess(session,generation);
                terminalFailure(session,"系统未允许启动终端后台服务："+failure.getClass().getSimpleName());
                return;
            }
            jobs.execute(()->{
                TerminalPty pty=null;
                try{
                    TerminalPty.Launch launch=launch(resolvedEnvironment,shell,cwd,session.id);
                    final TerminalPty[] owner=new TerminalPty[1];
                    pty=new TerminalPty(launch,rows,columns,org.telegram.ox.OxMode.resolveTermBuffer(),previous,new TerminalPty.Listener(){
                        public void changed(){if(engine.isGeneration(session,generation)){scheduleSave();TerminalRuntime.this.changed();}}
                        public void failed(String message){if(engine.isGeneration(session,generation)){terminalFailure(session,message);}}
                        public void exited(int status){finish(session,generation,owner[0],status);}
                    });
                    owner[0]=pty;
                    synchronized(engine){
                        if(!engine.bindPty(session,generation,pty)){pty.close();return;}
                        session.directory=resolvedEnvironment==TerminalEngine.Environment.HOST?launch.directory:(cwd.isEmpty()?"/root":cwd);
                        terminals.put(session.id,pty);pty.start();
                    }
                    try{org.telegram.ox.perf.OxProcessStore.healthy("terminal:"+session.id);}catch(Throwable ignored){}
                    changed();
                }catch(Exception|LinkageError failure){
                synchronized(engine){
                    if(engine.isGeneration(session,generation)){
                        if(pty==null)engine.finishProcess(session,generation);
                    }
                    }
                // Also remove a partially published PTY and consume/cancel its pending
                // reopen; a failed reader startup may never deliver an exit callback.
                if(pty!=null)finish(session,generation,pty,-1);
                terminalFailure(session,"终端启动失败："+(failure.getMessage()==null?failure.getClass().getSimpleName():failure.getMessage()));
                }
            });
        }
    }
    private TerminalPty.Launch launch(TerminalEngine.Environment environment,String shell,String cwd,String id) throws IOException {
        Map<String,String> env=new HashMap<>(System.getenv());
        env.put("TERM","xterm-256color");env.put("COLORTERM","truecolor");env.put("LANG","C.UTF-8");env.put("PS1","$ ");
        if(environment==TerminalEngine.Environment.CONTAINER){
            String[] argv=org.telegram.ox.OxContainerManager.terminalArguments(shell,cwd);
            String nativePath=context.getApplicationInfo().nativeLibraryDir;
            env.put("PROOT_TMP_DIR",new File(directory,"proot-tmp").getAbsolutePath());env.put("PROOT_NO_SECCOMP","1");
            // PROOT_LOADER 必须指真正的 loader（静态 ELF），不能指 proot 自己 ——
            // 指错会 execve 成功但子进程立刻 SIGSEGV，只留一句
            // "proot info: vpid 1: terminated with signal 11"。
            String loader=org.telegram.ox.OxContainerManager.prootLoaderPath();
            env.put("PROOT_LOADER",loader);env.put("PROOT_LOADER_32",loader);env.put("LD_LIBRARY_PATH",nativePath);
            env.put("HOME","/root");env.put("PATH","/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin");
            return new TerminalPty.Launch(argv[0],directory.getAbsolutePath(),argv,env);
        }
        File home=new File(directory,"oxterm-home");if(!home.isDirectory()&&!home.mkdirs())throw new IOException("无法创建终端目录。");
        File work=cwd.isEmpty()?home:new File(cwd);
        if(!work.isDirectory())throw new IOException("保存的工作目录不存在："+cwd);
        if(!shell.startsWith("/")||!new File(shell).canExecute())throw new IOException("所选 Shell 不可执行："+shell);
        String safeId=id.replaceAll("[^a-zA-Z0-9-]","_");
        File rc=new File(home,safeId+".rc");
        try(FileOutputStream stream=new FileOutputStream(rc)){
            String setup="PS1='$ '\nexport PS1\nHISTFILE='"+new File(home,safeId+".history").getAbsolutePath().replace("'","'\\''")+"'\nHISTSIZE="+org.telegram.ox.OxMode.resolveTermBuffer()+"\n";
            stream.write(setup.getBytes(StandardCharsets.UTF_8));
        }
        env.put("HOME",home.getAbsolutePath());env.put("ENV",rc.getAbsolutePath());env.put("TMPDIR",context.getCacheDir().getAbsolutePath());
        env.put("PATH","/system/bin:/system/xbin:/vendor/bin");
        // 注入终端环境变量——否则 ls --color 不上色。
        //
        // 为什么需要这一步：2026-11-11 真机跑 `ls --color=always /etc` 发现
        // 输出全白。根因：Android toybox 的 `ls --color` 默认 =always，
        // 但需要 LS_COLORS 才知道用什么颜色。实测 `echo "[$LS_COLORS]"` → `[]`。
        //
        // 注意：这条路径是 TerminalPty（真 PTY，native 解析 ANSI），
        // 不是 TerminalShell（一次性命令）。两处都要设。
        env.put("LS_COLORS",org.telegram.ox.ui.terminal.TerminalShell.DEFAULT_LS_COLORS);
        env.put("TERM","xterm-256color");
        env.put("CLICOLOR","1");
        env.put("CLICOLOR_FORCE","1");
        env.put("COLORTERM","truecolor");
        return new TerminalPty.Launch(shell,work.getAbsolutePath(),new String[]{shell,"-i"},env);
    }
    private void finish(TerminalEngine.Session session,int generation,TerminalPty pty,int status){
        if(pty!=null){
            String text=pty.transcript();
            String cwd=session.environment==TerminalEngine.Environment.HOST?pty.directory():null;
            boolean removed;
            synchronized(engine){
                engine.completeProcess(session,generation,pty,cwd,text,status);
                removed=terminals.remove(session.id,pty);
                if(removed)cpuSamples.remove(session.id);
            }
            pty.close();
            if(removed)synchronized(engine){
                PendingStart requested=pendingStarts.remove(session.id);
                if(requested!=null&&engine.isGeneration(session,requested.generation))start(session,requested.currentSettings);
            }
        }
        scheduleSave();changed();
    }
    public void resize(int rows,int columns){
        this.rows=rows;this.columns=columns;
        TerminalPty pty=terminal(engine.current());if(pty!=null)pty.resize(rows,columns);
    }
    /** Capture the actual cwd immediately, then let the exit callback commit drained output. */
    public boolean stopSession(TerminalEngine.Session session){
        synchronized(engine){
            if(!engine.contains(session))return false;
            pendingStarts.remove(session.id);
            if(!session.running)return true;
            capture(session,terminal(session),true);
            return engine.stopSession(session);
        }
    }
    public boolean restartSession(TerminalEngine.Session session,boolean useCurrentSettings){
        synchronized(engine){
            // R13：手动重开视为用户决定再试一次——清空自动重连计数与放弃状态。
            try{org.telegram.ox.perf.OxProcessStore.reset("terminal:"+session.id);}catch(Throwable ignored){}
            restartScheduled.remove(session.id);
            if(!stopSession(session))return false;
            start(session,useCurrentSettings);return true;
        }
    }

    /**
     * R13：终端启动/运行失败 → 记进程表并按上限自动重连。
     *
     * <p>崩溃计数与「已放弃」状态落盘（{@link org.telegram.ox.perf.OxProcessStore}），
     * 重启 App 不会重新猛试同一个坏配置；手动「重开」会清零计数。
     */
    private void terminalFailure(TerminalEngine.Session session,String message){
        String pid="terminal:"+session.id;
        org.telegram.ox.perf.OxProcessManager.CrashEvent event;
        try{
            event=org.telegram.ox.perf.OxProcessStore.crash(
                    pid,org.telegram.ox.perf.OxProcessManager.TYPE_TERMINAL,message);
        }catch(Throwable ignored){
            errors.put(session.id,message);changed();return;
        }
        if(!event.willRestart){
            errors.put(session.id,message+"（已连续失败，停止自动重连；可点重开或检查 Shell / 容器设置）");
            changed();return;
        }
        errors.put(session.id,message+"（正在自动重连…）");
        changed();
        if(!restartScheduled.add(session.id))return;
        jobs.schedule(()->{
            restartScheduled.remove(session.id);
            synchronized(engine){
                if(!engine.contains(session))return;
                if(session.running&&!stopSession(session))return;
                if(!session.running)start(session,false);
            }
        },org.telegram.ox.perf.OxProcessManager.RESTART_BACKOFF_MS,java.util.concurrent.TimeUnit.MILLISECONDS);
    }
    public boolean closeSession(TerminalEngine.Session session){
        synchronized(engine){
            if(!engine.contains(session))return false;
            capture(session,terminal(session),true);
            if(!engine.closeSession(session.index))return false;
            pendingStarts.remove(session.id);return true;
        }
    }
    public void stopAll(){
        synchronized(engine){
            for(int i=0;i<engine.count();i++){
                TerminalEngine.Session session=engine.get(i);if(!session.running)continue;
                stopSession(session);
            }
            pendingStarts.clear();
        }
        changed();
    }
    /** Actual live PTYs only; reservations/reopens have their own presentation. */
    public int activeCount(){synchronized(engine){
        int count=0;for(int i=0;i<engine.count();i++){
            TerminalEngine.Session session=engine.get(i);TerminalPty pty=terminal(session);
            if(session.running&&session.process==pty&&pty!=null&&pty.isAlive())count++;
        }
        return count;
    }}
    private int occupiedCount(){
        int count=0;for(int i=0;i<engine.count();i++)if(engine.get(i).running)count++;return count;
    }
    public boolean hasPendingStart(){synchronized(engine){
        if(!pendingStarts.isEmpty())return true;
        for(int i=0;i<engine.count();i++){
            TerminalEngine.Session session=engine.get(i);if(session.running&&session.process==null)return true;
        }
        return false;
    }}
    public boolean hasPendingReopen(){synchronized(engine){return !pendingStarts.isEmpty();}}
    public void serviceStarted(Object owner){
        synchronized(engine){serviceOwner=owner;serviceError=null;}
        changed();
    }
    public void serviceStopped(Object owner){
        synchronized(engine){
            if(serviceOwner!=owner)return;
            serviceOwner=null;
            if(activeCount()>0||hasPendingStart())serviceError="终端后台服务已结束；重新进入终端可恢复后台通知。";
        }
        changed();
    }
    /** Called from a resumed page, including a return from notification settings. */
    public void refreshNotification(){
        synchronized(engine){if(activeCount()==0&&!hasPendingStart())return;}
        try{
            Intent intent=new Intent(context,TerminalSessionService.class);
            if(Build.VERSION.SDK_INT>=26)context.startForegroundService(intent);else context.startService(intent);
        }catch(RuntimeException failure){
            serviceError="后台通知更新失败，请重新打开终端页面。";changed();
        }
    }
    public void observe(Runnable observer){observers.addIfAbsent(observer);}
    public void unobserve(Runnable observer){observers.remove(observer);}
    public String error(){return error!=null?error:serviceError;}
    public boolean isSaving(){return saving;}
    private void changed(){for(Runnable observer:observers)observer.run();}
    private void sampleDirectories(){
        try{
            for(int i=0;i<engine.count();i++){
                TerminalEngine.Session session=engine.get(i);TerminalPty pty=terminal(session);
                if(pty!=null&&pty.isAlive()){
                    capture(session,pty,false);
                    sampleCpu(session,pty);
                }
                else cpuSamples.remove(session.id);
            }
        }catch(RuntimeException failure){org.telegram.ox.OxLog.w("OxTerminal","终端状态更新失败",failure);}
    }
    private void sampleCpu(TerminalEngine.Session session,TerminalPty pty){
        int pid=pty.pid;
        CpuSample value=new CpuSample();value.pid=pid;value.wall=android.os.SystemClock.elapsedRealtime();
        try(java.io.BufferedReader reader=new java.io.BufferedReader(new java.io.FileReader("/proc/"+pid+"/stat"))){
            String text=reader.readLine();String[] parts=text.substring(text.lastIndexOf(')')+2).split(" +");
            value.ticks=Long.parseLong(parts[11])+Long.parseLong(parts[12]);
            long hz=android.system.Os.sysconf(android.system.OsConstants._SC_CLK_TCK);
            CpuSample previous=cpuSamples.get(session.id);
            if(previous!=null&&previous.pid==pid&&hz>0&&value.wall>previous.wall)
                value.percent=Math.max(0,100000.0*(value.ticks-previous.ticks)/(hz*(value.wall-previous.wall)));
        }catch(Exception ignored){}
        synchronized(engine){
            if(!engine.contains(session)||!session.running||session.process!=pty)return;
            cpuSamples.put(session.id,value);
        }
        changed();
    }
    private synchronized void scheduleSave(){
        if(readOnly)return;
        saving=true;saveRevision++;
        if(pending!=null&&!pending.isDone())return;
        pending=disk.schedule(this::save,500,TimeUnit.MILLISECONDS);
    }
    private void capture(TerminalEngine.Session session,TerminalPty pty,boolean history){
        if(pty==null)return;
        final int generation;final boolean host;
        synchronized(engine){
            if(!engine.contains(session)||!session.running||session.process!=pty)return;
            generation=session.generation;host=session.environment==TerminalEngine.Environment.HOST;
        }
        engine.captureProcess(session,generation,pty,host?pty.directory():null,history?pty.transcript():null);
    }
    private void save(){
        final long revision;synchronized(this){revision=saveRevision;}
        FileOutputStream stream=null;
        try{
            for(int i=0;i<engine.count();i++){
                TerminalEngine.Session session=engine.get(i);TerminalPty pty=terminal(session);
                if(pty!=null&&pty.isAlive()){
                    capture(session,pty,true);
                }
            }
            byte[] bytes=engine.snapshot().toString().getBytes(StandardCharsets.UTF_8);
            if(bytes.length>8*1024*1024)throw new IOException("终端记录过大");
            stream=file.startWrite();stream.write(bytes);file.finishWrite(stream);stream=null;
            if(!Arrays.equals(bytes,file.readFully()))throw new IOException("终端记录写入校验失败");error=null;
        }catch(Exception failure){if(stream!=null)file.failWrite(stream);error="终端记录保存失败，当前会话仍保留，请稍后重试。";}
        finally{synchronized(this){saving=false;pending=null;if(revision!=saveRevision)scheduleSave();}changed();}
    }
}
