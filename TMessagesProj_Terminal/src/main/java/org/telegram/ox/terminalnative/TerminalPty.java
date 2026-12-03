package org.telegram.ox.terminalnative;

import android.os.ParcelFileDescriptor;
import android.system.ErrnoException;
import android.system.Os;
import java.io.Closeable;
import java.io.File;
import java.io.IOException;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.util.Map;
import java.util.concurrent.ExecutorService;
import java.util.concurrent.Executors;
import java.util.concurrent.RejectedExecutionException;

/** A real controlling PTY plus libvterm. No command is reconstructed from display text. */
public final class TerminalPty implements Closeable {
    static { System.loadLibrary("oxterminal"); }
    public interface Listener {
        void changed();
        void exited(int status);
        void failed(String message);
    }
    public static final class Launch {
        public final String executable, directory;
        public final String[] arguments, environment;
        public Launch(String executable, String directory, String[] arguments, Map<String,String> environment) {
            this.executable=executable;this.directory=directory;this.arguments=arguments.clone();
            this.environment=new String[environment.size()];int i=0;
            for(Map.Entry<String,String> entry:environment.entrySet())this.environment[i++]=entry.getKey()+"="+entry.getValue();
        }
    }
    public static final class Frame {
        public final int rows, columns, cursorRow, cursorColumn, history, scrollTotal;
        public final boolean cursorVisible, alternate;
        public final int[] cells;
        Frame(int[] data) {
            cells=data;rows=data[0];columns=data[1];cursorRow=data[2];cursorColumn=data[3];
            cursorVisible=data[4]!=0;history=data[5];scrollTotal=data[6];alternate=data[7]!=0;
        }
        public String text() {
            StringBuilder text=new StringBuilder();
            for(int row=0;row<rows;row++){
                StringBuilder line=new StringBuilder();
                for(int col=0;col<columns;col++){
                    int at=8+(row*columns+col)*10;
                    if(cells[at]==-1)continue;
                    if(cells[at]==0)line.append(' ');
                    else for(int i=0;i<6&&cells[at+i]>0;i++)line.appendCodePoint(scalar(cells[at+i]));
                }
                while(line.length()>0&&line.charAt(line.length()-1)==' ')line.setLength(line.length()-1);
                text.append(line).append('\n');
            }
            return text.toString();
        }
    }
    /** 把码点规整到合法范围（跨包调用，需要 public）。 */
    public static int scalar(int cp){return cp>0x10ffff||cp>=0xd800&&cp<=0xdfff?0xfffd:cp;}
    public final int pid;
    private final ParcelFileDescriptor master;
    private final ParcelFileDescriptor readDescriptor;
    private final OutputStream output;
    private final Object screenLock=new Object();
    private final Object fdLock=new Object();
    private final ExecutorService writes=Executors.newSingleThreadExecutor(r->new Thread(r,"ox-pty-write"));
    private final Listener listener;
    private long screen;
    private volatile boolean stopped,exited,disposed;
    private Thread reader;
    private boolean started;
    private int rows,columns;

    public TerminalPty(Launch launch, int rows, int columns, int history, String previous, Listener listener) throws IOException {
        this.listener=listener;this.rows=boundRows(rows);this.columns=boundColumns(columns);
        screen=createScreenNative(this.rows,this.columns,Math.max(500,Math.min(50000,history)));
        if(screen==0)throw new IOException("终端缓冲区创建失败");
        if(!previous.isEmpty()){
            byte[] saved=previous.replace("\r", "").replace("\n","\r\n").getBytes(StandardCharsets.UTF_8);
            feedNative(screen,saved,saved.length); // Display history only. Discard any protocol replies.
        }
        ParcelFileDescriptor owned=null,read=null;OutputStream write=null;
        int[] process=null;
        try {
            process=spawnNative(launch.executable,launch.directory,launch.arguments,launch.environment,this.rows,this.columns);
            owned=ParcelFileDescriptor.adoptFd(process[0]);
            read=ParcelFileDescriptor.dup(owned.getFileDescriptor());
            write=new ParcelFileDescriptor.AutoCloseOutputStream(ParcelFileDescriptor.dup(owned.getFileDescriptor()));
        }catch(IOException|RuntimeException error){
            if(process!=null){stopNative(process[0],process[1]);waitNative(process[1]);}
            if(read!=null)try{read.close();}catch(IOException ignored){}
            if(write!=null)try{write.close();}catch(IOException ignored){}
            if(owned!=null)try{owned.close();}catch(IOException ignored){}
            freeScreenNative(screen);screen=0;throw error;
        }
        master=owned;readDescriptor=read;output=write;pid=process[1];
    }
    public synchronized void start() {
        if(started)return;started=true;
        reader=new Thread(()->{
            byte[] buffer=new byte[8192];
            try{
                while(!disposed){
                    int n=readNative(readDescriptor.getFd(),buffer);
                    if(n<0)break;
                    if(n==0){if(exited||stopped)break;continue;}
                    byte[] reply;
                    synchronized(screenLock){if(screen==0)break;reply=feedNative(screen,buffer,n);}
                    if(reply.length>0)write(reply);
                    listener.changed();
                }
            }catch(IOException error){
                if(!stopped&&!exited&&!disposed)
                    listener.failed("终端读取失败："+error.getMessage());
            }finally{
                try{readDescriptor.close();}catch(IOException ignored){}
            }
        },"ox-pty-read-"+pid);reader.start();
        new Thread(()->{
            int status=waitNative(pid);exited=true;
            // Shell exit also closes any surviving jobs in its owned session.
            stop();
            try{reader.join();}catch(InterruptedException ignored){Thread.currentThread().interrupt();}
            listener.exited(status);
        },"ox-pty-wait-"+pid).start();
    }
    public void write(byte[] bytes) {
        if(stopped||exited||disposed||bytes.length==0)return;
        byte[] copy=bytes.clone();
        try{writes.execute(()->{
            if(stopped||exited||disposed)return;
            try{output.write(copy);output.flush();}
            catch(IOException error){if(!stopped&&!exited)listener.failed("终端输入失败："+error.getMessage());}
        });}catch(RejectedExecutionException ignored){}
    }
    public void text(String text) { write(text.replace("\r\n","\r").replace('\n','\r').getBytes(StandardCharsets.UTF_8)); }
    public void key(int key,int modifiers,boolean unicode) {
        byte[] bytes;synchronized(screenLock){if(screen==0)return;bytes=keyNative(screen,key,modifiers,unicode);}write(bytes);
    }
    public void paste(String text) {
        if (text.length() > 262144) {
            listener.failed("粘贴内容过长，请分段粘贴。");
            return;
        }
        byte[] bytes;synchronized(screenLock){if(screen==0)return;bytes=pasteNative(screen,text.replace("\r\n","\r").replace('\n','\r').getBytes(StandardCharsets.UTF_8));}write(bytes);
    }
    public Frame frame(int scroll) { synchronized(screenLock){return screen==0?null:new Frame(frameNative(screen,scroll));} }
    public String transcript() { synchronized(screenLock){return screen==0?"":new String(textNative(screen),StandardCharsets.UTF_8);} }
    public String historyText() {
        synchronized (screenLock) {
            return screen == 0 ? "" : new String(historyNative(screen, 24000), StandardCharsets.UTF_8);
        }
    }
    public static final class HistoryArchive {
        public final String output;
        public final boolean truncated;

        private HistoryArchive(String output, boolean truncated) {
            this.output = output;
            this.truncated = truncated;
        }
    }
    public HistoryArchive historyArchive() {
        synchronized (screenLock) {
            if (screen == 0) return new HistoryArchive("", false);
            // The first byte is the truncation flag, followed by the UTF-8 output.
            byte[] archive = historyArchiveNative(screen, 24000);
            return new HistoryArchive(
                new String(archive, 1, archive.length - 1, StandardCharsets.UTF_8),
                archive[0] != 0);
        }
    }
    public void resize(int rows,int columns) {
        rows=boundRows(rows);columns=boundColumns(columns);
        synchronized(fdLock){
            if(stopped||exited||disposed||this.rows==rows&&this.columns==columns)return;
            try{
                synchronized(screenLock){if(screen==0)return;resizeScreenNative(screen,rows,columns);}
                sizeNative(master.getFd(),rows,columns);this.rows=rows;this.columns=columns;
            }catch(IOException error){listener.failed("终端尺寸更新失败："+error.getMessage());}
        }
    }
    public boolean isAlive(){return !stopped&&!exited&&!disposed;}
    public int foregroundPid(){synchronized(fdLock){return isAlive()?foregroundNative(master.getFd()):-1;}}
    public boolean echoEnabled() throws IOException {synchronized(fdLock){if(!isAlive())throw new IOException("终端已退出");return echoNative(master.getFd());}}
    public String directory(){try{return Os.readlink("/proc/"+pid+"/cwd");}catch(ErrnoException error){return null;}}
    /** User close/notification Stop terminates the whole known descendant tree; Ctrl+C is input. */
    public boolean stop(){
        synchronized(fdLock){
            if(stopped||disposed)return true;
            if(!stopNative(master.getFd(),pid))return false;
            stopped=true;
        }
        return true;
    }
    @Override public synchronized void close(){
        if(disposed)return;
        if(!stop()){listener.failed("终端未能关闭，当前任务仍保留。");return;}
        disposed=true;writes.shutdownNow();
        if(!started){started=true;try{readDescriptor.close();}catch(IOException ignored){}new Thread(()->waitNative(pid),"ox-pty-reap").start();}
        synchronized(fdLock){try{output.close();}catch(IOException ignored){}try{master.close();}catch(IOException ignored){}}
        synchronized(screenLock){if(screen!=0){freeScreenNative(screen);screen=0;}}
    }
    private static int boundRows(int value){return Math.max(2,Math.min(300,value));}
    private static int boundColumns(int value){return Math.max(2,Math.min(512,value));}
    private static native int[] spawnNative(String executable,String cwd,String[] argv,String[] environment,int rows,int columns) throws IOException;
    private static native int waitNative(int pid);
    private static native int readNative(int fd,byte[] buffer) throws IOException;
    private static native void sizeNative(int fd,int rows,int columns) throws IOException;
    private static native int foregroundNative(int fd);
    private static native boolean echoNative(int fd) throws IOException;
    private static native boolean stopNative(int fd,int pid);
    private static native long createScreenNative(int rows,int columns,int history);
    private static native void freeScreenNative(long handle);
    private static native byte[] feedNative(long handle,byte[] bytes,int count);
    private static native void resizeScreenNative(long handle,int rows,int columns);
    private static native byte[] keyNative(long handle,int key,int modifiers,boolean unicode);
    private static native byte[] pasteNative(long handle,byte[] bytes);
    private static native int[] frameNative(long handle,int scroll);
    private static native byte[] textNative(long handle);
    private static native byte[] historyNative(long handle, int maxBytes);
    private static native byte[] historyArchiveNative(long handle, int maxBytes);
}
