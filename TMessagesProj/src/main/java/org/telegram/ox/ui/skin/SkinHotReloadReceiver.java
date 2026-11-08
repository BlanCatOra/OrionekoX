package org.telegram.ox.ui.skin;

import android.content.BroadcastReceiver;
import android.content.Context;
import android.content.Intent;
import android.util.Log;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.io.File;

/**
 * debug 热加载：推文件 + 广播，界面即时重绘，不重启进程。
 *
 * <p><b>只在 debug 构建注册</b>（见 {@code AndroidManifest.xml} 的 {@code oxui_debug} 段）。
 *
 * <p><b>用法</b>：
 * <pre>
 * # 1. 把改好的皮肤文档推进应用私有目录
 * adb push my-skin.json /data/local/tmp/my-skin.json
 * adb shell run-as io.github.blancatora.orionekox.debug \
 *     cp /data/local/tmp/my-skin.json files/oxskin/hotload.json
 *
 * # 2. 发广播触发重载
 * adb shell am broadcast -a org.telegram.ox.ui.skin.HOT_RELOAD \
 *     -n io.github.blancatora.orionekox.debug/org.telegram.ox.ui.skin.SkinHotReloadReceiver
 * </pre>
 *
 * <p><b>约定路径</b>：{@code filesDir/oxskin/hotload.json}
 * <p><b>action</b>：{@code org.telegram.ox.ui.skin.HOT_RELOAD}
 */
public class SkinHotReloadReceiver extends BroadcastReceiver {

    private static final String TAG = "OxSkinHotReload";

    /** 广播 action。 */
    public static final String ACTION_HOT_RELOAD = "org.telegram.ox.ui.skin.HOT_RELOAD";

    /** 热加载文件的相对路径（相对 filesDir）。 */
    public static final String HOTLOAD_RELATIVE_PATH = "oxskin/hotload.json";

    @Override
    public void onReceive(@Nullable Context context, @Nullable Intent intent) {
        if (context == null) return;
        if (intent == null || !ACTION_HOT_RELOAD.equals(intent.getAction())) return;

        try {
            File filesDir = context.getFilesDir();
            File hot = new File(filesDir, HOTLOAD_RELATIVE_PATH);
            if (!hot.exists()) {
                Log.w(TAG, "热加载文件不存在: " + hot.getAbsolutePath());
                return;
            }

            String raw = readFile(hot);
            if (raw == null || raw.isEmpty()) {
                Log.w(TAG, "热加载文件为空");
                return;
            }

            JSONObject json = new JSONObject(raw);
            SkinDocument doc = SkinDocument.fromJson(json);

            // 令牌树：文档自带的 tokens，或退回当前引擎里的
            JSONObject tokens = doc.tokens;
            if (tokens == null || tokens.length() == 0) {
                SkinDocument cur = SkinEngine.document();
                tokens = cur == null ? new JSONObject() : cur.tokens;
            }

            boolean dark = doc.isDark();
            SkinEngine.setDocument(doc, tokens, dark);

            Log.i(TAG, "热加载成功: " + doc.id() + " rev=" + SkinEngine.revision()
                    + " cache=" + SkinEngine.cacheSize());
        } catch (Throwable t) {
            // 热加载失败不能崩，记日志即可
            Log.e(TAG, "热加载失败", t);
        }
    }

    @Nullable
    private static String readFile(@NonNull File f) {
        try {
            byte[] buf = new byte[(int) f.length()];
            java.io.FileInputStream in = new java.io.FileInputStream(f);
            int read = 0;
            while (read < buf.length) {
                int n = in.read(buf, read, buf.length - read);
                if (n < 0) break;
                read += n;
            }
            in.close();
            return new String(buf, 0, read, "UTF-8");
        } catch (Exception e) {
            return null;
        }
    }
}
