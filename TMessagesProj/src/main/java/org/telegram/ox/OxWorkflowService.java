package org.telegram.ox;

import android.app.Notification;
import android.app.NotificationManager;
import android.app.Service;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.os.Build;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.PowerManager;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import androidx.core.app.ServiceCompat;

import org.telegram.ox.R;

import java.util.ArrayDeque;
import java.util.Collections;
import java.util.HashSet;
import java.util.List;
import java.util.UUID;
import java.util.Set;

/**
 * Runs workflow turns one at a time: injects the prompt as a user message into the
 * agent chat, waits for the reply to be persisted, then posts a result notification.
 * Runs are queued because Android keeps a single Service instance per process.
 */
public class OxWorkflowService extends Service {

    private static final String TAG = "OxWorkflowService";
    private static final long POLL_MS = 2000L;
    private static final long TIMEOUT_MS = 5 * 60 * 1000L;
    private static final Set<String> active = Collections.synchronizedSet(new HashSet<>());
    private static final Set<String> manualRuns = Collections.synchronizedSet(new HashSet<>());

    private final ArrayDeque<String> queue = new ArrayDeque<>();
    private Handler handler;
    private PowerManager.WakeLock wakeLock;
    private boolean processing;

    private String currentId;
    private OxWorkflow current;
    private boolean currentManualTrigger;
    private long startedAt;
    private long deadline;

    /**
     * 超时兜底。正常路径由本轮持久回执收尾，超时只取消自己的请求。
     */
    private final Runnable poller = new Runnable() {
        @Override
        public void run() {
            if (current == null) return;
            if (System.currentTimeMillis() <= deadline) {
                handler.postDelayed(this, POLL_MS);
                return;
            }
            finishRun("", false, true);
        }
    };

    /** Service owns an observer and an exact request ID, never a second model runtime. */
    @Nullable private OxChatSession session;
    @Nullable private OxChatSession.Observer sessionObserver;
    private String currentTurnId;
    private boolean destroyed;
    private final java.util.concurrent.ExecutorService storage=java.util.concurrent.Executors.newSingleThreadExecutor();
    protected long timeoutMillis(){return TIMEOUT_MS;}

    @Override
    public void onCreate() {
        super.onCreate();
        if (!OxRuntime.ready()) OxRuntime.install(this);
        handler = new Handler(Looper.getMainLooper());
        processing=true;
        storage.execute(()->{
            reconcileInterruptedRuns();
            OxRuntime.runOnUi(()->{if(destroyed)return;processing=false;if(!queue.isEmpty()){processing=true;handler.post(this::next);}else stopIfIdle();});
        });
    }

    @Override
    public int onStartCommand(Intent intent, int flags, int startId) {
        String id = intent == null ? null : intent.getStringExtra(OxWorkflowScheduler.EXTRA_ID);
        if (id == null || id.isEmpty()) {
            stopIfIdle();
            return START_NOT_STICKY;
        }
        if (!active.add(id)) {
            // Already queued or running.
            stopIfIdle();
            return START_NOT_STICKY;
        }
        if (intent.getBooleanExtra("manual_run", false)) {
            manualRuns.add(id);
        }
        synchronized (queue) {
            queue.add(id);
        }
        if (!processing) {
            processing = true;
            handler.post(this::next);
        }
        return START_NOT_STICKY;
    }

    private void next() {
        String id;
        synchronized (queue) {
            id = queue.poll();
        }
        if (id == null) {
            processing = false;
            closeService();
            return;
        }
        // 顺手推进已到期的本地待寄信件（纯本地原子状态变更，零模型开销）
        OxLetterBox.promoteDueQueuedLetters(System.currentTimeMillis());

        currentId = id;
        boolean manual = manualRuns.remove(id);
        current = OxWorkflowStore.get(id);
        if (current == null) {
            active.remove(id);
            handler.post(this::next);
            return;
        }
        // M6.6 / M6.7 / Q10=A：执行前检查自动唤醒总开关与 OxRhythm（23:00–08:00 静默、日限 5 次、最小间隔 2h、连续未回暂停）
        long nowMs = System.currentTimeMillis();
        OxRhythm.Decision gate = OxAutoWakePolicy.evaluate(current.agentId, nowMs, manual);
        if (!gate.allowed) {
            current.lastResult = "已按唤醒政策跳过：" + gate.reason;
            if (current.isScheduled()) {
                current.nextRunMs = Math.max(
                        OxWorkflowScheduler.computeNextRun(current, nowMs),
                        OxAutoWakePolicy.nextTimeAfterQuietHours(nowMs));
            }
            OxWorkflowStore.save(current);
            if (OxMode.isAutoWakeEnabled() && current.isScheduled()) {
                OxWorkflowScheduler.rearmSaved(current.id);
            }
            active.remove(id);
            current = null;
            currentId = null;
            handler.post(this::next);
            return;
        }
        this.currentManualTrigger = manual;
        if (!startForegroundNotification(current)) {
            active.remove(id);
            handler.post(this::next);
            return;
        }
        acquireWakeLock();
        begin(current);
    }

    private boolean startForegroundNotification(OxWorkflow w) {
        try {
            Notification n = OxWorkflowNotifier.running(this, w);
            ServiceCompat.startForeground(this, OxWorkflowNotifier.notificationId(w.id), n,
                    Build.VERSION.SDK_INT >= 29 ? ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC : 0);
            return true;
        } catch (Throwable t) {
            OxRuntime.e(TAG + " startForeground failed", t);
            postFallback(w);
            return false;
        }
    }

    private void postFallback(OxWorkflow w) {
        try {
            NotificationManager nm = (NotificationManager) getSystemService(NOTIFICATION_SERVICE);
            if (nm != null) {
                nm.notify(OxWorkflowNotifier.notificationId(w.id), OxWorkflowNotifier.due(this, w));
            }
        } catch (Throwable t) {
            OxRuntime.e(TAG + " fallback notification failed", t);
        }
    }

    /** Workflow prompts share the Agent queue; this service observes its own durable receipt. */
    private void begin(OxWorkflow workflow) {
        OxAgent agent=OxAgentStore.loadAgent(workflow.agentId);
        if(agent==null){finishRun(OxRuntime.str(R.string.OxWorkflowAgentMissing),true,false);return;}
        startedAt=System.currentTimeMillis();deadline=startedAt+timeoutMillis();
        final String turn=UUID.randomUUID().toString();currentTurnId=turn;
        if(!OxWorkflowStore.beginRunChecked(workflow.id,turn,agent.id)){finishRun("无法保存工作流运行状态，未发送请求。",true,false);return;}
        session=OxChatSession.open(agent);
        sessionObserver=state->{
            if(!turn.equals(currentTurnId)||destroyed)return;
            OxChatSession.Receipt receipt=state.receipts.get(turn);
            if(receipt!=null&&receipt.terminal()){
                if("complete".equals(receipt.delivery))finishRun(receipt.raw,false,false);
                else finishRun(receipt.error.isEmpty()?"发送已取消或中断（"+receipt.delivery+"）":receipt.error,true,false);
            }
        };
        session.observe(sessionObserver);
        OxChatEntry entry=new OxChatEntry("user",workflow.prompt,startedAt);entry.id=turn;entry.origin="workflow:"+workflow.id;entry.unattended=true;
        session.enqueueAsync(entry,saved->{if(turn.equals(currentTurnId)&&!saved)finishRun("发送记录保存失败，未继续工作流。",true,false);});
        handler.postDelayed(poller,POLL_MS);
    }

    /** A stopped process leaves a receipt, never an implicit permission to rerun tools. */
    private void reconcileInterruptedRuns(){
        for(OxWorkflow workflow:OxWorkflowStore.list()){
            if(workflow.activeRunId==null||workflow.activeRunId.isEmpty())continue;
            String id=workflow.activeRunId,body="上次工作流已中断，未自动重发。";boolean complete=false;
            try{
                String owner=workflow.activeAgentId.isEmpty()?workflow.agentId:workflow.activeAgentId;
                List<OxChatEntry> rows=OxAgentStore.loadChatChecked(owner);
                for(OxChatEntry row:rows)if(id.equals(row.turnId)&&row.contextMessage!=null){
                    org.json.JSONObject wire=new org.json.JSONObject(row.contextMessage);
                    if("assistant".equals(wire.optString("role"))&&!wire.has("tool_calls")){complete=true;body=wire.optString("content","");}
                }
                if(!complete)OxAgentStore.mutateChatChecked(owner,entries->{for(OxChatEntry entry:entries)if(id.equals(entry.id)&&("queued".equals(entry.delivery)||"sending".equals(entry.delivery))){entry.delivery="interrupted";entry.deliveryError="工作流进程已结束，未自动重发";}});
                OxWorkflow updated=OxWorkflowStore.finishRunChecked(workflow.id,id,body,complete,System.currentTimeMillis());
                if(updated!=null)OxWorkflowScheduler.rearmSaved(updated.id);
            }catch(Exception failure){OxRuntime.e(TAG+" recovery",failure);}
        }
    }

    private void releaseSession(boolean cancel){
        OxChatSession previous=session;OxChatSession.Observer observer=sessionObserver;String turn=currentTurnId;
        session=null;sessionObserver=null;currentTurnId=null;
        if(previous!=null){if(observer!=null)previous.detach(observer);if(cancel&&turn!=null)previous.cancel(turn);previous.releaseOwner();}
    }

    private void finishRun(String text, boolean error, boolean timedOut) {
        if(current==null)return;
        handler.removeCallbacks(poller);
        OxWorkflow w=null;
        String finishedTurn=currentTurnId;
        String result=timedOut?OxRuntime.str(R.string.OxWorkflowTimeout):(text==null?"":text);
        releaseSession(error||timedOut);
        String snippet;
        if (error) {
            snippet = text == null ? "" : text;
        } else if (timedOut) {
            snippet = OxRuntime.str(R.string.OxWorkflowTimeout);
        } else {
            snippet = OxWorkflowNotifier.snippet(text);
        }
        try{
            boolean okRun = !error && !timedOut;
            w=OxWorkflowStore.finishRunChecked(current.id,finishedTurn,result,okRun,System.currentTimeMillis());
            if (okRun && !currentManualTrigger && current.agentId != null) {
                OxAutoWakePolicy.recordAutoWakeSent(current.agentId, System.currentTimeMillis());
            }
            if(w!=null && OxMode.isAutoWakeEnabled())OxWorkflowScheduler.rearmSaved(w.id);
        }catch(Exception failure){
            OxRuntime.e(TAG+" result persistence",failure);w=current;snippet="回复记录已保留，但工作流结果保存失败。";
        }
        stopForegroundCompat();
        try {
            NotificationManager nm = (NotificationManager) getSystemService(NOTIFICATION_SERVICE);
            if (nm != null && w != null && (currentManualTrigger || OxMode.isAutoWakeAllowChatMessage())) {
                stopForegroundCompat();
                nm.notify(OxWorkflowNotifier.notificationId(w.id),
                        OxWorkflowNotifier.result(this, w, snippet));
            }
        } catch (Throwable t) {
            OxRuntime.e(TAG + " result notification failed", t);
        }
        releaseWakeLock();
        if (currentId != null) active.remove(currentId);
        currentId = null;
        current = null;
        if(!destroyed)handler.post(this::next);
    }

    private void acquireWakeLock() {
        try {
            PowerManager pm = (PowerManager) getSystemService(POWER_SERVICE);
            if (pm == null) return;
            wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "OrionekoX:workflow");
            wakeLock.setReferenceCounted(false);
            wakeLock.acquire(timeoutMillis() + 60_000L);
        } catch (Throwable t) {
            OxRuntime.e(TAG + " wake lock failed", t);
        }
    }

    private void releaseWakeLock() {
        try {
            if (wakeLock != null && wakeLock.isHeld()) wakeLock.release();
        } catch (Throwable t) {
        org.telegram.ox.OxLog.ignorable("OxWorkflowService", "释放资源失败不影响主流程", t);
        }
        wakeLock = null;
    }

    private void stopForegroundCompat() {
        try {
            if (Build.VERSION.SDK_INT >= 24) {
                stopForeground(STOP_FOREGROUND_REMOVE);
            } else {
                stopForeground(true);
            }
        } catch (Throwable t) {
        org.telegram.ox.OxLog.ignorable("OxWorkflowService", "释放资源失败不影响主流程", t);
        }
    }

    private void closeService() {
        synchronized (queue) {
            queue.clear();
        }
        active.clear();
        stopForegroundCompat();
        stopSelf();
    }

    private void stopIfIdle() {
        boolean idle;
        synchronized (queue) {
            idle = queue.isEmpty();
        }
        if (idle && !processing) stopSelf();
    }

    @Override
    public void onDestroy() {
        destroyed=true;
        if(current!=null)finishRun("工作流服务已停止，未完成的发送已取消。",true,false);
        releaseSession(true);
        handler.removeCallbacksAndMessages(null);
        storage.shutdown();
        releaseWakeLock();
        // Queued ids would otherwise block future runs in the same process.
        active.clear();
        synchronized (queue) {
            queue.clear();
        }
        super.onDestroy();
    }

    @Override
    public IBinder onBind(Intent intent) {
        return null;
    }
}
