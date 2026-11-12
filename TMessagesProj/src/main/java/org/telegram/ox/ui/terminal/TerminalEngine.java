package org.telegram.ox.ui.terminal;

import org.telegram.ox.terminalnative.TerminalPty;
import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import org.json.JSONArray;
import org.json.JSONException;
import org.json.JSONObject;
import java.util.ArrayList;
import java.util.HashSet;
import java.util.List;
import java.util.UUID;
import java.util.concurrent.CopyOnWriteArrayList;

/** Stable session identities and bounded scrollback, independent of a page's lifetime. */
public final class TerminalEngine {
    public interface Stopper { boolean stop(); }
    public enum Environment { HOST, CONTAINER }
    public static final class Session {
        public final String id;
        public int index;
        @NonNull public String name;
        @NonNull public final List<String> lines=new ArrayList<>();
        @Nullable public String assignedAgent;
        public volatile boolean running,interrupted;
        @Nullable public Environment environment;
        @NonNull public String shell="", directory="";
        public volatile int pid=-1;
        public volatile boolean finished, stoppedByUser;
        public boolean interruptible=true;
        @Nullable public Object process,processIn;
        /** A stopped PTY may still be draining its final output. Never persisted. */
        @Nullable private Object closingProcess;
        private int closingGeneration;
        public int generation;
        @Nullable public Stopper stopper;
        /** In-memory input only: unsubmitted terminal input is not written to disk. */
        public String draft="";
        Session(int index,String name){this(UUID.randomUUID().toString(),index,name);}
        Session(String id,int index,String name){this.id=id;this.index=index;this.name=name;}
        @NonNull public String ownerLabel(){return assignedAgent==null||assignedAgent.isEmpty()?"本地":assignedAgent;}
    }
    public interface Listener {
        void onOutput(int sessionIndex,@NonNull String line);
        void onSessionChanged(int sessionIndex);
    }
    private static final int MAX_LINE_CHARS=16384,MAX_SESSIONS=64;
    /** 硬上限：设置再大也不超过这个，防止一份记录撑爆内存。 */
    private static final int MAX_LINES_CAP=50000;

    /**
     * 当前滚动缓冲行数。
     *
     * <p>原来写死 20000，设置页的「滚动缓冲行数」只改了 PTY 和 HISTSIZE，
     * 引擎自己的裁剪阈值没变——用户设 1000 行，内存里仍留 20000 行。
     * 现在读同一个设置，并夹到 [200, 50000]。
     */
    private static int maxLines(){
        int configured=org.telegram.ox.OxMode.resolveTermBuffer();
        return Math.max(200,Math.min(MAX_LINES_CAP,configured));
    }
    private final List<Session> sessions=new ArrayList<>();
    private final CopyOnWriteArrayList<Listener> listeners=new CopyOnWriteArrayList<>();
    private int current,nextNumber;
    public TerminalEngine(int sessionCount){
        for(int i=0;i<Math.max(1,Math.min(MAX_SESSIONS,sessionCount));i++)
            sessions.add(new Session(i,"TTY "+(++nextNumber)));
    }
    public synchronized int count(){return sessions.size();}
    public synchronized int currentIndex(){return current;}
    @NonNull public synchronized Session current(){return sessions.get(current);}
    @NonNull public synchronized Session get(int index){return sessions.get(Math.max(0,Math.min(sessions.size()-1,index)));}
    public synchronized boolean contains(Session session){return sessions.contains(session);}
    public synchronized void switchTo(int index){
        if(index<0||index>=sessions.size()||index==current)return;current=index;notifyChanged(index);
    }
    @NonNull public synchronized Session newSession(@Nullable String name){
        if(sessions.size()>=MAX_SESSIONS)throw new IllegalStateException("最多同时保留 64 个会话");
        Session s=new Session(sessions.size(),name==null||name.trim().isEmpty()?"TTY "+(++nextNumber):name.trim());
        sessions.add(s);current=s.index;notifyChanged(current);return s;
    }
    public synchronized boolean closeSession(int index){
        if(sessions.size()<=1||index<0||index>=sessions.size())return false;
        Session removed=sessions.get(index);if(!stopProcess(removed))return false;sessions.remove(index);
        for(int i=0;i<sessions.size();i++)sessions.get(i).index=i;
        if(current>index)current--;else if(current==index)current=Math.min(index,sessions.size()-1);
        notifyChanged(current);return true;
    }
    public synchronized void rename(int index,@NonNull String name){
        if(index<0||index>=sessions.size())return;
        sessions.get(index).name=name;notifyChanged(index);
    }
    public synchronized void assignToAgent(int index,@Nullable String agentId){
        if(index<0||index>=sessions.size())return;sessions.get(index).assignedAgent=agentId;notifyChanged(index);
    }
    public synchronized void clear(int index){
        if(index<0||index>=sessions.size())return;sessions.get(index).lines.clear();notifyChanged(index);
    }
    public synchronized void restart(int index){
        if(index<0||index>=sessions.size())return;
        Session s=sessions.get(index);if(!stopProcess(s))return;s.lines.clear();s.interrupted=false;s.lines.add("[会话已重置]");notifyChanged(index);
    }
    private boolean stopProcess(Session s){
        if (s.running && !s.interruptible) {
            append(s,"[当前任务不支持可靠停止，会话与输出已保留]");return false;
        }
        if(s.stopper!=null&&!s.stopper.stop()){
            append(s,"[未能停止当前任务，会话与输出已保留]");return false;
        }
        if(s.process!=null){s.closingProcess=s.process;s.closingGeneration=s.generation;}
        s.stopper=null;
        s.generation++;s.running=false;s.interrupted=false;s.pid=-1;
        if(s.process instanceof Process)((Process)s.process).destroy();
        if(s.processIn instanceof java.io.Closeable)try{((java.io.Closeable)s.processIn).close();}catch(Exception ignored){}
        s.process=null;s.processIn=null;return true;
    }
    /** Reserve before dispatch so queued work cannot follow a changed tab index. */
    public synchronized int beginCommand(Session s) {
        return beginCommand(s, Environment.HOST, true);
    }
    public synchronized int beginCommand(Session s, Environment environment, boolean interruptible) {
        if (!sessions.contains(s) || s.running) return -1;
        s.environment=environment;s.interruptible=interruptible;s.finished=false;s.stoppedByUser=false;
        s.closingProcess=null;
        s.running = true;
        s.interrupted = false;
        s.generation++;
        notifyChanged(s.index);
        return s.generation;
    }
    public synchronized boolean bindProcess(Session s, int generation, Process process, Stopper stopper) {
        if (!isGeneration(s, generation) || !s.running) return false;
        s.process = process;
        s.stopper = stopper;
        s.processIn = process.getOutputStream();
        notifyChanged(s.index);
        return true;
    }
    public synchronized void interrupt(Session s) {
        if (!sessions.contains(s) || !s.running) return;
        if (!stopProcess(s)) return;
        append(s, "[命令已中断]");
        notifyChanged(s.index);
    }
    public synchronized void attachProcess(int index,@Nullable Object process,@Nullable Object input){
        if(index<0||index>=sessions.size())return;attachProcess(sessions.get(index),process,input);
    }
    public synchronized int attachProcess(Session s,@Nullable Object process,@Nullable Object input){
        if(!sessions.contains(s))return -1;s.process=process;s.processIn=input;s.running=process!=null;s.interrupted=false;
        s.closingProcess=null;
        s.generation++;notifyChanged(s.index);return s.generation;
    }
    public synchronized boolean isGeneration(Session s,int generation){return sessions.contains(s)&&s.generation==generation;}
    public synchronized void finishProcess(Session s,int generation){
        if(!isGeneration(s,generation))return;s.running=false;s.pid=-1;s.finished=true;s.process=null;s.processIn=null;s.stopper=null;s.closingProcess=null;notifyChanged(s.index);
    }
    /** Reject a delayed disk/status reader, even if it acquired the old PTY before a restart. */
    public synchronized boolean captureProcess(Session s,int generation,Object process,String directory,String text){
        if(!isGeneration(s,generation)||!s.running||s.process!=process)return false;
        if(text!=null)history(s,generation,text);
        if(directory!=null&&!directory.equals(s.directory)){s.directory=directory;notifyChanged(s.index);}
        return true;
    }
    /** Commit final output and the terminal state as one transaction, before a possible reopen. */
    public synchronized boolean completeProcess(Session s,int generation,Object process,String directory,String text,int status){
        if(!sessions.contains(s))return false;
        boolean active=s.generation==generation&&s.running&&s.process==process;
        boolean stopped=s.closingProcess==process&&s.closingGeneration==generation
                &&s.generation==generation+1&&!s.running&&s.stoppedByUser;
        if(!active&&!stopped)return false;
        history(s,s.generation,text);
        if(directory!=null)s.directory=directory;
        s.running=false;s.pid=-1;s.finished=true;s.process=null;s.processIn=null;s.stopper=null;s.closingProcess=null;
        append(s,stopped?"[终端已停止]":"[终端已退出，状态 "+status+"]");
        notifyChanged(s.index);return true;
    }
    public synchronized boolean bindPty(Session s, int generation, TerminalPty pty) {
        if (!isGeneration(s,generation) || !s.running) return false;
        s.process=pty;s.pid=pty.pid;s.stopper=pty::stop;
        notifyChanged(s.index);return true;
    }
    public synchronized boolean stopSession(Session s) {
        if (!sessions.contains(s) || !stopProcess(s)) return false;
        s.finished=true;s.stoppedByUser=true;append(s,"[终端已停止]");notifyChanged(s.index);return true;
    }
    public synchronized void history(Session s, int generation, String text) {
        if (!isGeneration(s,generation)) return;
        s.lines.clear();String[] lines=text.split("\\n",-1);
        int cap=maxLines();for(int i=Math.max(0,lines.length-cap);i<lines.length;i++)
            s.lines.add(lines[i].length()>MAX_LINE_CHARS?lines[i].substring(0,MAX_LINE_CHARS)+"…":lines[i]);
    }
    public synchronized void workingDirectory(Session s, int generation, String directory) {
        if(!isGeneration(s,generation) || directory==null || directory.equals(s.directory))return;
        s.directory=directory;notifyChanged(s.index);
    }
    @Nullable public synchronized Object processOf(int index){return index<0||index>=sessions.size()?null:sessions.get(index).process;}
    public synchronized int generationOf(int index){return index<0||index>=sessions.size()?0:sessions.get(index).generation;}
    public synchronized void append(int index,@NonNull String line){
        if(index>=0&&index<sessions.size())append(sessions.get(index),line);
    }
    public synchronized boolean append(Session s, int generation, @NonNull String line) {
        if (!isGeneration(s, generation)) return false;
        append(s, line);
        return true;
    }
    public synchronized void append(Session s,@NonNull String line){
        if(!sessions.contains(s))return;
        s.lines.add(line.length()>MAX_LINE_CHARS?line.substring(0,MAX_LINE_CHARS)+"…":line);
        int cap=maxLines();while(s.lines.size()>cap)s.lines.remove(0);
        for(Listener l:listeners)l.onOutput(s.index,line);
    }
    @NonNull public synchronized String dump(int index){
        if(index<0||index>=sessions.size())return "";StringBuilder b=new StringBuilder();
        for(String line:sessions.get(index).lines)b.append(line).append('\n');return b.toString();
    }
    public void addListener(@NonNull Listener l){listeners.addIfAbsent(l);}
    public void removeListener(@NonNull Listener l){listeners.remove(l);}
    private void notifyChanged(int index){for(Listener l:listeners)l.onSessionChanged(index);}

    /** Process objects and drafts are deliberately transient. */
    public synchronized JSONObject snapshot() throws JSONException {
        JSONObject root=new JSONObject();root.put("schema",2);root.put("current",current().id);root.put("next",nextNumber);
        JSONArray list=new JSONArray();
        for(Session s:sessions){JSONObject item=new JSONObject();item.put("id",s.id);item.put("name",s.name);
            item.put("environment",s.environment==null?JSONObject.NULL:s.environment.name());
            item.put("shell",s.shell);item.put("directory",s.directory);
            item.put("finished",s.finished);item.put("stoppedByUser",s.stoppedByUser);
            item.put("owner",s.assignedAgent);item.put("wasRunning",s.running||s.interrupted);
            item.put("lines",new JSONArray(s.lines));list.put(item);}
        root.put("sessions",list);return root;
    }
    public static TerminalEngine restore(JSONObject root) throws JSONException {
        if(root.getInt("schema")!=1 && root.getInt("schema")!=2)throw new JSONException("Unsupported terminal snapshot");
        JSONArray list=root.getJSONArray("sessions");
        if(list.length()<1||list.length()>MAX_SESSIONS)throw new JSONException("Invalid terminal session count");
        TerminalEngine engine=new TerminalEngine(1);engine.sessions.clear();HashSet<String> ids=new HashSet<>();
        for(int i=0;i<list.length();i++){
            JSONObject item=list.getJSONObject(i);String id=item.getString("id"),name=item.getString("name");
            if(id.isEmpty()||name.isEmpty()||!ids.add(id))throw new JSONException("Invalid terminal identity");
            Session s=new Session(id,i,name);s.assignedAgent=item.isNull("owner")?null:item.optString("owner",null);
            String environment=item.optString("environment","");
            if(!environment.isEmpty()&&!environment.equals("null"))try{s.environment=Environment.valueOf(environment);}catch(IllegalArgumentException error){throw new JSONException("Invalid terminal environment");}
            s.shell=item.optString("shell","");s.directory=item.optString("directory","");
            s.finished=item.optBoolean("finished",false);s.stoppedByUser=item.optBoolean("stoppedByUser",false);
            s.interrupted=item.optBoolean("wasRunning",false);JSONArray lines=item.getJSONArray("lines");
            int cap=maxLines();for(int j=Math.max(0,lines.length()-cap);j<lines.length();j++){
                String line=lines.getString(j);s.lines.add(line.length()>MAX_LINE_CHARS?line.substring(0,MAX_LINE_CHARS)+"…":line);}
            engine.sessions.add(s);if(id.equals(root.optString("current")))engine.current=i;
        }
        engine.nextNumber=Math.max(list.length(),root.optInt("next",list.length()));return engine;
    }
}
