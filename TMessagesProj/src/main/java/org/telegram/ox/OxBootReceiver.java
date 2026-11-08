package org.telegram.ox;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;

/**
 * 开机后把定时工作流重新排进系统闹钟。
 *
 * <p>为什么必须有：{@code AlarmManager} 的排程存在系统进程里，
 * 关机就没了。原来 {@code OxWorkflowScheduler.schedule()} 只在新建/编辑
 * 工作流时排一次，重启后所有工作流静默失效 —— 用户看到的是
 * 「设了定时但一次都没跑」。
 *
 * <p>{@link OxWorkflowScheduler#rescheduleAll(Context)} 早就写好了，
 * 一直没人调。这个 receiver 就是它的调用点。
 *
 * <p>同时处理 {@code MY_PACKAGE_REPLACED}：应用更新后闹钟也会被系统清掉
 * （部分 ROM 会保留，不能依赖），一并重排。
 */
public class OxBootReceiver extends BroadcastReceiver {

    @Override
    public void onReceive(Context context, Intent intent) {
        if (intent == null) return;
        String action = intent.getAction();
        if (!Intent.ACTION_BOOT_COMPLETED.equals(action)
                && !Intent.ACTION_MY_PACKAGE_REPLACED.equals(action)
                && !"android.intent.action.QUICKBOOT_POWERON".equals(action)
                && !"com.htc.intent.action.QUICKBOOT_POWERON".equals(action)) {
            return;
        }
        try {
            if (!OxRuntime.ready()) OxRuntime.install(context);
            OxWorkflowScheduler.rescheduleAll(context);
            OxRuntime.d("OxBootReceiver: 重排完成（" + action + "）");
        } catch (Throwable t) {
            OxRuntime.e("OxBootReceiver: 重排失败", t);
        }
    }
}
