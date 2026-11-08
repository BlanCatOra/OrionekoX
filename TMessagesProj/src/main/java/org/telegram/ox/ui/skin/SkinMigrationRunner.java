package org.telegram.ox.ui.skin;

import android.content.Context;
import android.content.SharedPreferences;
import android.util.Log;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.io.File;
import java.util.List;

/**
 * 迁移入口：把三处旧皮肤数据迁成一份 {@link SkinDocument}，落盘并写对照报告。
 *
 * <p>由 debug 广播触发，也可由 C3 的设置页「从旧版迁移」按钮调用。
 *
 * <p><b>幂等</b>：跑两次结果一样。第二次会读到已存在的 {@code oxskin/oxui.json}，
 * 但因为迁移只依赖旧 prefs，产出内容相同。
 *
 * <p><b>不删旧数据</b>：只读旧 prefs，留到 G5。
 */
public final class SkinMigrationRunner {

    private static final String TAG = "OxSkinMigration";

    /** 迁移报告的落盘文件名（相对 filesDir）。 */
    public static final String REPORT_RELATIVE_PATH = "oxskin/migration-report.json";

    private SkinMigrationRunner() {
    }

    /**
     * 执行迁移。
     *
     * @return 迁移报告；失败返回 null
     */
    @Nullable
    public static JSONObject run(@NonNull Context context) {
        try {
            SharedPreferences orion = context.getSharedPreferences(
                    SkinMigrator.PREFS_ORION, Context.MODE_PRIVATE);
            SharedPreferences chatTheme = context.getSharedPreferences(
                    SkinMigrator.PREFS_CHAT_THEME, Context.MODE_PRIVATE);
            SharedPreferences theme = context.getSharedPreferences(
                    SkinMigrator.PREFS_THEME, Context.MODE_PRIVATE);

            List<String> sources = SkinMigrator.detectSources(orion, chatTheme, theme);

            SkinDocument doc = SkinMigrator.migrate(orion, chatTheme, theme);

            // 落盘
            SkinStore store = new SkinStore(context.getFilesDir());
            boolean saved = store.saveCurrent(doc);

            // 装进引擎
            JSONObject tokens = doc.tokens;
            SkinEngine.setDocument(doc, tokens, doc.isDark());

            // 报告
            JSONObject report = SkinMigrator.report(doc);
            report.put("sources", new org.json.JSONArray(sources));
            report.put("saved", saved);
            report.put("revision", SkinEngine.revision());
            report.put("outputPath", store.rootDir().getAbsolutePath());

            writeReport(context, report);

            Log.i(TAG, "迁移完成: sources=" + sources + " saved=" + saved
                    + " rev=" + SkinEngine.revision());
            return report;
        } catch (Throwable t) {
            Log.e(TAG, "迁移失败", t);
            return null;
        }
    }

    /** 只做迁移不落盘，用于对照测试。 */
    @NonNull
    public static SkinDocument migrateOnly(@NonNull Context context) {
        SharedPreferences orion = context.getSharedPreferences(
                SkinMigrator.PREFS_ORION, Context.MODE_PRIVATE);
        SharedPreferences chatTheme = context.getSharedPreferences(
                SkinMigrator.PREFS_CHAT_THEME, Context.MODE_PRIVATE);
        SharedPreferences theme = context.getSharedPreferences(
                SkinMigrator.PREFS_THEME, Context.MODE_PRIVATE);
        return SkinMigrator.migrate(orion, chatTheme, theme);
    }

    private static void writeReport(@NonNull Context context, @NonNull JSONObject report) {
        try {
            File f = new File(context.getFilesDir(), REPORT_RELATIVE_PATH);
            File parent = f.getParentFile();
            if (parent != null && !parent.exists()) parent.mkdirs();
            java.io.FileOutputStream fos = new java.io.FileOutputStream(f);
            fos.write(report.toString(2).getBytes("UTF-8"));
            fos.close();
        } catch (Exception t) {
        org.telegram.ox.OxLog.ignorable("SkinMigrationRunner", "关闭资源失败不影响主流程", t);
        }
    }
}
