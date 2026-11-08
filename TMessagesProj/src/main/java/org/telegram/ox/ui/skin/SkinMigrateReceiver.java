package org.telegram.ox.ui.skin;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.util.Log;

import androidx.annotation.Nullable;

import org.json.JSONObject;

/**
 * debug 迁移触发器：发广播就跑一次旧数据迁移。
 *
 * <p><b>用法</b>：
 * <pre>
 * adb shell am broadcast -a org.telegram.ox.ui.skin.MIGRATE \
 *     -n io.github.blancatora.orionekox.debug/org.telegram.ox.ui.skin.SkinMigrateReceiver
 * </pre>
 *
 * <p>结果写 {@code files/oxskin/migration-report.json}，同时打日志。
 */
public class SkinMigrateReceiver extends BroadcastReceiver {

    private static final String TAG = "OxSkinMigrate";

    /** 广播 action。 */
    public static final String ACTION_MIGRATE = "org.telegram.ox.ui.skin.MIGRATE";

    @Override
    public void onReceive(@Nullable Context context, @Nullable Intent intent) {
        if (context == null) return;
        if (intent == null || !ACTION_MIGRATE.equals(intent.getAction())) return;

        JSONObject report = SkinMigrationRunner.run(context);
        if (report == null) {
            Log.e(TAG, "迁移失败，报告为 null");
        } else {
            Log.i(TAG, "迁移报告: " + report.toString());
        }
    }
}
