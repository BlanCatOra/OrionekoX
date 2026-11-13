package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import android.content.Context;
import android.content.SharedPreferences;


// Agent-only mode: use OrionekoX without a Telegram account. The chat/dialog system is
// skipped entirely; the app home becomes the local/cloud agent list. Telegram tg_* tools
// are hidden from agents while no account is signed in (they would only error out).
public class OxMode {

    private static final String PREFS = "orioneko_config";

    public static final int MODE_UNSET = -1;
    public static final int MODE_OX = 0;
    public static final int MODE_LOGIN = 1;
    public static final String THEME_SYSTEM = "system";
    public static final String THEME_LIGHT = "light";
    public static final String THEME_DARK = "dark";

    /** Local terminal secret for the one-tap key. Stored in plain prefs and
     *  deliberately excluded from the exported skin JSON. */
    public static String getTermSecret() {
        try {
            Context ctx = OxRuntime.app();
            if (ctx == null) return "";
            return ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                    .getString("term_secret", "");
        } catch (Exception e) {
            return "";
        }
    }

    public static void setTermSecret(String value) {
        saveTermSecret(value);
    }

    /** Call off the UI thread. A successful return is the persistence barrier. */
    public static boolean saveTermSecret(String value) {
        try {
            Context ctx = OxRuntime.app();
            if (ctx == null) return false;
            return ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
                    .edit().putString("term_secret", value == null ? "" : value).commit();
        } catch (Exception t) {
            return false;
        }
    }

    public static final int PENDING_NONE = 0;
    public static final int PENDING_LOGIN = 1;
    public static final int PENDING_OX = 2;

    public static boolean isAgentOnly() {
        try {
            Context ctx = OxRuntime.app();
            if (ctx == null) return false;
            SharedPreferences p = ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
            return p.getBoolean("agent_only", false);
        } catch (Exception e) {
            return false;
        }
    }

    // ---------- UI 风格 ----------

    /** 用 OxUI（新的那套界面）。 */
    public static final int UI_OX = 0;
    /** 用 Telegram UI（原来那套）。 */
    public static final int UI_TELEGRAM = 1;

    /**
     * 当前用哪套 UI。
     *
     * <p>默认 {@link #UI_OX}：OxUI 是这个 app 的默认界面，
     * Telegram UI 保留为可选项，方便对照和回退。
     */
    public static int getUiStyle() {
        try {
            return prefs().getInt("ui_style", UI_OX);
        } catch (Exception e) {
            return UI_OX;
        }
    }

    public static void setUiStyle(int value) {
        try {
            prefs().edit().putInt("ui_style", value).apply();
        } catch (Exception t) {
        org.telegram.ox.OxLog.e("OxMode", "读写配置失败", t);
        }
    }

    /** 是否用 OxUI。 */
    public static boolean isOxUi() {
        return getUiStyle() == UI_OX;
    }

    /**
     * 开屏页「今日不再展示」记录的日期。
     *
     * <p>格式 yyyy-MM-dd。空串表示没勾过。
     */
    public static String getSplashSkipDate() {
        return prefs().getString("splash_skip_date", "");
    }

    public static void setSplashSkipDate(String ymd) {
        // Compatibility setter. User-facing save paths use the checked result below.
        saveSplashSkipDate(ymd);
    }

    /** Call off the UI thread. True means the choice has reached persistent storage. */
    public static synchronized boolean saveSplashSkipDate(String ymd) {
        if (!OxStartupPolicy.validDateOrEmpty(ymd)) return false;
        try {
            SharedPreferences preferences = prefs();
            String before = preferences.getString("splash_skip_date", "");
            boolean saved = preferences.edit().putString("splash_skip_date", ymd == null ? "" : ymd).commit();
            // SharedPreferences changes its in-memory value even when commit fails.
            if (!saved) preferences.edit().putString("splash_skip_date", before).commit();
            return saved;
        } catch (Exception e) {
            return false;
        }
    }

    public static boolean isSplashEnabled() {
        return prefs().getBoolean("splash_enabled", true);
    }

    /** Call off the UI thread; disabling the page preserves its date preference. */
    public static synchronized boolean saveSplashEnabled(boolean enabled) {
        try {
            SharedPreferences preferences = prefs();
            boolean before = preferences.getBoolean("splash_enabled", true);
            boolean saved = preferences.edit().putBoolean("splash_enabled", enabled).commit();
            if (!saved) preferences.edit().putBoolean("splash_enabled", before).commit();
            return saved;
        }
        catch (Exception e) { return false; }
    }

    /** 当前显示政策（每次都显示 / 仅今日 / 7 天 / 30 天 / 永久）。 */
    @NonNull
    public static String getSplashPolicy() {
        String policy = prefs().getString("splash_policy", "");
        if (OxStartupPolicy.isValidPolicy(policy)) return policy;
        // 老版本只存了「今日不再展示」的日期：迁移成 today，不丢用户选择。
        //
        // 注意：这里必须直接查日期，不能调 isSplashSuppressedToday()——
        // 那个方法反过来会调 getSplashPolicy()，没有 policy 时会无限递归。
        return OxStartupPolicy.suppressedToday(getSplashSkipDate(),
                System.currentTimeMillis(), java.util.TimeZone.getDefault())
                ? OxStartupPolicy.POLICY_TODAY : OxStartupPolicy.POLICY_ON;
    }

    /** 测试用：清掉政策，回到「老版本只存日期」的状态，验证迁移分支。 */
    static void clearSplashPolicyForTest() {
        prefs().edit().remove("splash_policy").remove("splash_skip_until").apply();
    }

    /** 7/30 天模式的截止日期（含当天）；其它模式空串。 */
    @NonNull
    public static String getSplashSkipUntil() {
        return prefs().getString("splash_skip_until", "");
    }

    /**
     * 保存显示政策。7/30 天按今天起算写入截止日期；永久只记政策本身。
     *
     * <p>调用方在 IO 线程；失败回滚，避免「看起来保存了」。
     */
    public static synchronized boolean saveSplashPolicy(@NonNull String policy) {
        if (!OxStartupPolicy.isValidPolicy(policy)) return false;
        long now = System.currentTimeMillis();
        java.util.TimeZone tz = java.util.TimeZone.getDefault();
        String today = OxStartupPolicy.localDate(now, tz);
        String until = "";
        String skipDate = "";
        if (OxStartupPolicy.POLICY_TODAY.equals(policy)) {
            skipDate = today;
        } else if (OxStartupPolicy.POLICY_7D.equals(policy)) {
            until = OxStartupPolicy.untilDate(7, now, tz);
        } else if (OxStartupPolicy.POLICY_30D.equals(policy)) {
            until = OxStartupPolicy.untilDate(30, now, tz);
        }
        try {
            SharedPreferences p = prefs();
            String beforePolicy = p.getString("splash_policy", "");
            String beforeSkip = p.getString("splash_skip_date", "");
            String beforeUntil = p.getString("splash_skip_until", "");
            boolean saved = p.edit()
                    .putString("splash_policy", policy)
                    .putString("splash_skip_date", skipDate)
                    .putString("splash_skip_until", until)
                    .commit();
            if (!saved) {
                p.edit().putString("splash_policy", beforePolicy)
                        .putString("splash_skip_date", beforeSkip)
                        .putString("splash_skip_until", beforeUntil).commit();
            }
            return saved;
        } catch (Exception e) {
            return false;
        }
    }

    /** 按当前政策判断现在是否应该跳过欢迎页。 */
    public static boolean isSplashSuppressedToday() {
        return OxStartupPolicy.suppressed(getSplashPolicy(), getSplashSkipDate(),
                getSplashSkipUntil(), System.currentTimeMillis(),
                java.util.TimeZone.getDefault());
    }

    /** 现在是否该跳过开屏页（关闭欢迎页或处于不展示期）。 */
    public static boolean shouldSkipSplash() {
        return !isSplashEnabled() || isSplashSuppressedToday();
    }

    /** 兼容旧调用名。 */
    public static boolean shouldSkipSplashToday() {
        return shouldSkipSplash();
    }

    /** 今天的 yyyy-MM-dd。 */
    @NonNull
    public static String todayYmd() {
        return OxStartupPolicy.localDate(System.currentTimeMillis(), java.util.TimeZone.getDefault());
    }

    public static boolean isOnboardingDone() {
        return prefs().getBoolean("onboarding_done", false);
    }

    public static void setOnboardingDone(boolean value) {
        prefs().edit().putBoolean("onboarding_done", value).apply();
    }

    /** Local "premium": unlocks Telegram's premium UI locally, with no subscription or server call. */
    // ---------- 设置页要读的当前值 ----------

    /** 昵称。用户在设置里改过就用改过的，没改过用默认。 */
    @NonNull
    public static String getNickname() {
        try {
            String n = prefs().getString("nickname", "");
            return (n == null || n.isEmpty()) ? "Cheng" : n;
        } catch (Exception e) {
            return "Cheng";
        }
    }

    public static void setNickname(@Nullable String value) {
        String next = value == null ? "" : value.trim();
        String before = getNickname();
        try {
            prefs().edit().putString("nickname", next).apply();
        } catch (Exception t) {
            org.telegram.ox.OxLog.e("OxMode", "读写配置失败", t);
            return;
        }
        // 改名要通知所有正在显示的页面：首页卡片、聊天页标题、设置页
        // 账户栏都读同一个值，只刷设置页会让其它地方停在旧名字上。
        if (!before.equals(next)) {
            notifyNicknameChanged();
            org.telegram.ox.OxIdentityEvents.publishUser();
        }
    }

    /**
     * 头像图片路径。
     *
     * <p>空串表示没设过，界面用昵称首字当头像。设过就返回本地文件绝对路径，
     * 由调用方自己解码——这里不缓存 bitmap，避免内存里留一份大图。
     */
    @NonNull
    public static String getAvatarPath() {
        try {
            String p = prefs().getString("avatar_path", "");
            return p == null ? "" : p;
        } catch (Exception e) {
            return "";
        }
    }

    /**
     * 设置头像路径。
     *
     * <p>传空串表示清除头像，回到昵称首字。文件本身由调用方负责复制到
     * 应用私有目录——这里只存路径，不做 IO。
     */
    public static void setAvatarPath(@Nullable String path) {
        try {
            prefs().edit().putString("avatar_path", path == null ? "" : path).apply();
        } catch (Exception t) {
            org.telegram.ox.OxLog.e("OxMode", "读写头像路径失败", t);
            return;
        }
        notifyNicknameChanged();
        org.telegram.ox.OxIdentityEvents.publishUser();
        org.telegram.ox.OxAvatar.invalidate(org.telegram.ox.OxMode.getAvatarPath());
    }

    /** 昵称变化监听。 */
    public interface NicknameListener {
        void onNicknameChanged(@NonNull String nickname);
    }

    private static final java.util.List<java.lang.ref.WeakReference<NicknameListener>>
            nicknameListeners = new java.util.concurrent.CopyOnWriteArrayList<>();

    /** 注册监听；调用方负责在销毁时 {@link #removeNicknameListener}。 */
    public static void addNicknameListener(@NonNull NicknameListener listener) {
        nicknameListeners.add(new java.lang.ref.WeakReference<>(listener));
    }

    /** 注销监听。 */
    public static void removeNicknameListener(@NonNull NicknameListener listener) {
        // 同 OxIdentityEvents：COW + desugaring 下不能用 removeIf。
        OxSafeRemove.removeIf(nicknameListeners,
                ref -> ref.get() == null || ref.get() == listener);
    }

    private static void notifyNicknameChanged() {
        // getNickname 在 Context 未就绪时会抛。通知本身不该因此失败：
        // 拿不到值就传空串，让监听者自己再读。
        String current;
        try {
            current = getNickname();
        } catch (Throwable t) {
            current = "";
        }
        for (java.lang.ref.WeakReference<NicknameListener> ref : nicknameListeners) {
            NicknameListener listener = ref.get();
            if (listener == null) {
                nicknameListeners.remove(ref);
                continue;
            }
            try {
                listener.onNicknameChanged(current);
            } catch (Throwable t) {
                // 日志本身也可能失败（例如 Context 未就绪），不能再抛出去，
                // 否则一个监听者的异常会打断其余监听者。
                try {
                    org.telegram.ox.OxLog.w("OxMode", "昵称监听回调失败", t);
                } catch (Throwable ignored) {
                }
            }
        }
    }

    /** 当前模型档位。没设过返回「默认」。 */
    @NonNull
    public static String getModelLabel() {
        try {
            String m = prefs().getString("model_label", "");
            return (m == null || m.isEmpty()) ? "\u9ed8\u8ba4" : m;
        } catch (Exception e) {
            return "\u9ed8\u8ba4";
        }
    }

    /** 记忆总开关。默认开。 */
    public static boolean isMemoryOn() {
        try {
            return prefs().getBoolean("memory_on", true);
        } catch (Exception e) {
            return true;
        }
    }

    public static void setMemoryOn(boolean value) {
        try {
            prefs().edit().putBoolean("memory_on", value).apply();
        } catch (Exception t) {
        org.telegram.ox.OxLog.e("OxMode", "读写配置失败", t);
        }
    }

    /** 版本名，从应用的 versionName 读。读不到返回短横线。 */
    @NonNull
    public static String versionName() {
        try {
            android.content.Context c = OxRuntime.app();
            if (c == null) return "\u2014";
            return c.getPackageManager()
                    .getPackageInfo(c.getPackageName(), 0).versionName;
        } catch (Exception e) {
            return "\u2014";
        }
    }

    /** 版本号（versionCode），从应用读。读不到返回 -1。 */
    public static int versionCode() {
        try {
            android.content.Context c = OxRuntime.app();
            if (c == null) return -1;
            return c.getPackageManager()
                    .getPackageInfo(c.getPackageName(), 0).versionCode;
        } catch (Exception e) {
            return -1;
        }
    }

    public static boolean isLocalPremium() {
        try {
            return prefs().getBoolean("local_premium", false);
        } catch (Exception e) {
            return false;
        }
    }

    public static void setLocalPremium(boolean value) {
        try {
            prefs().edit().putBoolean("local_premium", value).apply();
        } catch (Exception t) {
        org.telegram.ox.OxLog.e("OxMode", "读写配置失败", t);
        }
    }

    public static String getContainerMirror() {
        return prefs().getString("container_mirror", "official");
    }

    public static void setContainerMirror(String v) {
        prefs().edit().putString("container_mirror", v).apply();
    }

    /**
     * 容器勾选的组件（逗号分隔的 apt 包名）。
     *
     * <p>这是用户的「意图」，不代表已经装上。实际是否装上看容器里的
     * dpkg 状态（J05）。
     */
    public static String getContainerPackages() {
        try {
            String v = prefs().getString("container_packages", "");
            return v == null ? "" : v;
        } catch (Exception e) {
            return "";
        }
    }

    public static void setContainerPackages(String v) {
        try {
            prefs().edit().putString("container_packages", v == null ? "" : v).apply();
        } catch (Exception t) {
            org.telegram.ox.OxLog.e("OxMode", "读写容器组件失败", t);
        }
    }

    public static String getContainerVersion() {
        return prefs().getString("container_version", "22.04");
    }

    public static void setContainerVersion(String v) {
        prefs().edit().putString("container_version", v).apply();
    }

    public static String getContainerComponents() {
        return prefs().getString("container_components", "nodejs,python3,git,curl");
    }

    public static void setContainerComponents(String csv) {
        prefs().edit().putString("container_components", csv).apply();
    }

    /** 单元测试用的内存兜底：没有 Android 上下文时读写都不落盘。 */
    private static volatile SharedPreferences memoryPrefs;

    private static SharedPreferences prefs() {
        android.content.Context ctx = OxRuntime.appOrNull();
        if (ctx != null) {
            return ctx.getSharedPreferences(PREFS, Context.MODE_PRIVATE);
        }
        // JVM 单元测试走这条：返回一份内存实现，读拿到默认值，写只改内存。
        // 这样 OxMaterial 那类纯计算逻辑在测试里能跑，不必上 Robolectric。
        SharedPreferences m = memoryPrefs;
        if (m == null) {
            synchronized (OxMode.class) {
                m = memoryPrefs;
                if (m == null) m = memoryPrefs = new MemoryPrefs();
            }
        }
        return m;
    }

    /** 极小的内存 SharedPreferences。只实现 OxMode 用得到的几个方法。 */
    private static final class MemoryPrefs implements SharedPreferences {
        private final java.util.Map<String, Object> map = new java.util.HashMap<>();

        @Override public java.util.Map<String, ?> getAll() { return new java.util.HashMap<>(map); }
        @Override public String getString(String k, String d) {
            Object v = map.get(k); return v instanceof String ? (String) v : d; }
        @Override public java.util.Set<String> getStringSet(String k, java.util.Set<String> d) {
            Object v = map.get(k); return v instanceof java.util.Set ? (java.util.Set<String>) v : d; }
        @Override public int getInt(String k, int d) {
            Object v = map.get(k); return v instanceof Integer ? (Integer) v : d; }
        @Override public long getLong(String k, long d) {
            Object v = map.get(k); return v instanceof Long ? (Long) v : d; }
        @Override public float getFloat(String k, float d) {
            Object v = map.get(k); return v instanceof Float ? (Float) v : d; }
        @Override public boolean getBoolean(String k, boolean d) {
            Object v = map.get(k); return v instanceof Boolean ? (Boolean) v : d; }
        @Override public boolean contains(String k) { return map.containsKey(k); }
        @Override public Editor edit() { return new MemoryEditor(); }
        @Override public void registerOnSharedPreferenceChangeListener(OnSharedPreferenceChangeListener l) {}
        @Override public void unregisterOnSharedPreferenceChangeListener(OnSharedPreferenceChangeListener l) {}

        private final class MemoryEditor implements Editor {
            private final java.util.Map<String, Object> pending = new java.util.HashMap<>();
            private final java.util.Set<String> removed = new java.util.HashSet<>();
            private boolean clear;

            @Override public Editor putString(String k, String v) { pending.put(k, v); return this; }
            @Override public Editor putStringSet(String k, java.util.Set<String> v) { pending.put(k, v); return this; }
            @Override public Editor putInt(String k, int v) { pending.put(k, v); return this; }
            @Override public Editor putLong(String k, long v) { pending.put(k, v); return this; }
            @Override public Editor putFloat(String k, float v) { pending.put(k, v); return this; }
            @Override public Editor putBoolean(String k, boolean v) { pending.put(k, v); return this; }
            @Override public Editor remove(String k) { removed.add(k); return this; }
            @Override public Editor clear() { clear = true; return this; }
            @Override public boolean commit() { apply(); return true; }
            @Override public void apply() {
                if (clear) map.clear();
                for (String k : removed) map.remove(k);
                map.putAll(pending);
                pending.clear();
                removed.clear();
                clear = false;
            }
        }
    }

    public static void setAgentOnly(boolean value) {
        try {
            prefs().edit().putBoolean("agent_only", value).apply();
        } catch (Exception t) {
        org.telegram.ox.OxLog.e("OxMode", "读写配置失败", t);
        }
    }

    /** Mode selected on the onboarding "start mode" step. */
    public static int getOnboardingMode() {
        return prefs().getInt("onboarding_mode", MODE_UNSET);
    }

    public static void setOnboardingMode(int value) {
        prefs().edit().putInt("onboarding_mode", value).apply();
    }

    public static boolean isLegalAccepted() {
        return prefs().getBoolean("legal_accepted", false);
    }

    public static void setLegalAccepted(boolean value) {
        prefs().edit().putBoolean("legal_accepted", value).apply();
    }

    public static boolean isContainerEnabled() {
        return prefs().getBoolean("container_enabled", false);
    }

    /**
     * 是否已经切到 TeleUI 版引导。
     *
     * <p>用户在 OxUI 引导的「选择界面」里选了 Telegram UI 之后置 true，
     * LaunchActivity 看到这个标记就跳过 OxUI 引导，直接走 TeleUI 引导。
     * 引导做完之后清掉。
     */
    public static boolean isOnboardingTeleUi() {
        try {
            return prefs().getBoolean("onboarding_teleui", false);
        } catch (Exception e) {
            return false;
        }
    }

    public static void setOnboardingTeleUi(boolean value) {
        try {
            prefs().edit().putBoolean("onboarding_teleui", value).apply();
        } catch (Exception t) {
        org.telegram.ox.OxLog.e("OxMode", "读写配置失败", t);
        }
    }

    /**
     * TeleUI 引导从第几页开始。
     *
     * <p>用户在 OxUI 引导的「选择界面」里选了 Telegram UI 时，
     * 前面三步（开源、法律、使用方式）已经答过了，不重复问。
     * 这里记下接着走的那一页，TeleUI 引导读它当起始页。
     * 0 表示从头开始。
     */
    public static int getOnboardingTeleUiStart() {
        try {
            return prefs().getInt("onboarding_teleui_start", 0);
        } catch (Exception e) {
            return 0;
        }
    }

    public static void setOnboardingTeleUiStart(int page) {
        try {
            prefs().edit().putInt("onboarding_teleui_start", Math.max(0, page)).apply();
        } catch (Exception t) {
        org.telegram.ox.OxLog.e("OxMode", "读写配置失败", t);
        }
    }

    /** 容器组件是否勾选。默认全开。 */
    public static boolean isComponentOn(@NonNull String key) {
        try {
            return prefs().getBoolean("container_comp_" + key, true);
        } catch (Exception e) {
            return true;
        }
    }

    public static void setComponentOn(@NonNull String key, boolean value) {
        try {
            prefs().edit().putBoolean("container_comp_" + key, value).apply();
        } catch (Exception t) {
        org.telegram.ox.OxLog.e("OxMode", "读写配置失败", t);
        }
    }

    public static void setContainerEnabled(boolean value) {
        prefs().edit().putBoolean("container_enabled", value).apply();
    }

    /**
     * A logout is asynchronous: LaunchActivity consumes this right after appDidLogout and
     * replaces the intro screen with the requested root (LoginActivity or local MainTabs).
     */
    public static int getPendingMode() {
        return prefs().getInt("pending_mode", PENDING_NONE);
    }

    public static void setPendingMode(int value) {
        prefs().edit().putInt("pending_mode", value).apply();
    }

    public static int consumePendingMode() {
        int v = getPendingMode();
        if (v != PENDING_NONE) {
            prefs().edit().putInt("pending_mode", PENDING_NONE).apply();
        }
        return v;
    }

    // ══════════════════════════════════════════════════════
    // 终端设置
    // ══════════════════════════════════════════════════════

    /** 默认 Shell。 */
    @NonNull
    public static String getTermShell() {
        return prefs().getString("term_shell", "/system/bin/sh");
    }

    public static void setTermShell(@NonNull String v) {
        prefs().edit().putString("term_shell", v).apply();
    }

    /** 滚动缓冲行数。 */
    public static int getTermBuffer() {
        return prefs().getInt("term_buffer", 5000);
    }

    /** R13：用户是否显式改过滚动缓冲行数（没改过则跟随性能档位预算）。 */
    public static boolean hasTermBufferOverride() {
        return prefs().contains("term_buffer");
    }

    /** R13：实际生效的滚动缓冲行数——显式设置优先，否则用档位/设备预算。 */
    public static int resolveTermBuffer() {
        return org.telegram.ox.perf.OxPerfBudget.forTerminalRows(getTermBuffer());
    }

    public static void setTermBuffer(int v) {
        prefs().edit().putInt("term_buffer", Math.max(500, Math.min(50000, v))).apply();
    }

    /** R13：清掉显式设置，重新跟随性能档位预算。 */
    public static void clearTermBufferOverride() {
        prefs().edit().remove("term_buffer").apply();
    }

    /** 终端字号。 */
    public static int getTermFontSize() {
        return prefs().getInt("term_font_size", 13);
    }

    public static void setTermFontSize(int v) {
        prefs().edit().putInt("term_font_size", Math.max(9, Math.min(24, v))).apply();
    }

    // ══════════════════════════════════════════════════════
    // 记忆设置
    // ══════════════════════════════════════════════════════

    /** 自动总结开关。 */
    public static boolean isAutoSummaryOn() {
        return prefs().getBoolean("mem_auto_summary", true);
    }

    public static void setAutoSummaryOn(boolean v) {
        prefs().edit().putBoolean("mem_auto_summary", v).apply();
    }

    /** 记忆存储位置：本地 / 云端。 */
    @NonNull
    public static String getMemoryStorage() {
        return prefs().getString("mem_storage", "\u672c\u5730");
    }

    public static void setMemoryStorage(@NonNull String v) {
        prefs().edit().putString("mem_storage", v).apply();
    }

    /** 向量辅助记忆开关。 */
    public static boolean isVectorMemoryOn() {
        return prefs().getBoolean("mem_vector", false);
    }

    public static void setVectorMemoryOn(boolean v) {
        prefs().edit().putBoolean("mem_vector", v).apply();
    }

    /** 召回条数。 */
    public static int getMemoryRecall() {
        return prefs().getInt("mem_recall", 6);
    }

    /** R13：用户是否显式改过召回条数（没改过则跟随性能档位预算）。 */
    public static boolean hasMemoryRecallOverride() {
        return prefs().contains("mem_recall");
    }

    /** R13：清掉显式设置，重新跟随性能档位预算。 */
    public static void clearMemoryRecallOverride() {
        prefs().edit().remove("mem_recall").apply();
    }

    public static void setMemoryRecall(int v) {
        prefs().edit().putInt("mem_recall", Math.max(1, Math.min(50, v))).apply();
    }

    // ══════════════════════════════════════════════════════
    // 对话设置
    // ══════════════════════════════════════════════════════

    /** 默认模型名。 */
    public static void setModelLabel(@NonNull String v) {
        prefs().edit().putString("model_label", v).apply();
    }

    /**
     * 实验性：向量辅助记忆库。
     *
     * <p>打开后 {@code OxMemoryStore.recall} 走向量检索而不是关键词。
     */
    /**
     * 输入框材质（2026-11-12，UI-14 缺口之一）。
     *
     * <p>0 = 跟随皮肤（用 composer 组件的 background / borderColor），
     * 1 = 玻璃（半透明 + 描边），2 = 实色（不透明，无描边），
     * 3 = 描边（透明底 + 明显描边）。
     *
     * <p>之前输入框材质只能跟着全局 material_study 走，用户没法单独调。
     */
    /**
     * 消息形态（2026-11-12，UI-14 缺口之一）。
     *
     * <p>0 = 竖线（3-7 布局，无气泡底），1 = 气泡（用户消息带底和圆角）。
     */
    public static int getBubbleForm() {
        int v = prefs().getInt("ox.ui.bubbleForm", 0);
        return Math.max(0, Math.min(1, v));
    }

    /** 设消息形态（0–1）。 */
    public static void setBubbleForm(int v) {
        prefs().edit().putInt("ox.ui.bubbleForm",
                Math.max(0, Math.min(1, v))).apply();
    }

    /** 消息形态名。 */
    @NonNull
    public static String bubbleFormName() {
        return getBubbleForm() == 1 ? "\u6c14\u6ce1" : "\u7ad6\u7ebf";
    }

    public static int getComposerMaterial() {
        int v = prefs().getInt("ox.ui.composerMaterial", 0);
        return Math.max(0, Math.min(3, v));
    }

    /** 设输入框材质（0–3）。 */
    public static void setComposerMaterial(int v) {
        prefs().edit().putInt("ox.ui.composerMaterial",
                Math.max(0, Math.min(3, v))).apply();
    }

    /** 输入框材质名。 */
    @NonNull
    public static String composerMaterialName() {
        switch (getComposerMaterial()) {
            case 1: return "\u73bb\u7483";
            case 2: return "\u5b9e\u8272";
            case 3: return "\u63cf\u8fb9";
            default: return "\u8ddf\u968f\u76ae\u80a4";
        }
    }

    public static int getGlobalOpacity() {
        int v = prefs().getInt("ox.ui.globalOpacity", 100);
        return Math.max(0, Math.min(100, v));
    }

    /** 2026-11-12：设全局透明度（0–100）。 */
    public static void setGlobalOpacity(int percent) {
        prefs().edit().putInt("ox.ui.globalOpacity",
                Math.max(0, Math.min(100, percent))).apply();
    }

    /**
     * 2026-11-12：头像形状（UI-05/06/14 缺口之一）。
     *
     * <p>三档：{@code circle}（默认，圆形）/ {@code rounded}（圆角方形）/
     * {@code square}（方形）。
     */
    @androidx.annotation.NonNull
    public static String getAvatarShape() {
        String v = prefs().getString("ox.ui.avatarShape", "");
        if (v == null || v.isEmpty()) return "circle";
        if ("rounded".equals(v) || "square".equals(v)) return v;
        return "circle";
    }

    /** 2026-11-12：设头像形状。非法值忽略。 */
    public static void setAvatarShape(@androidx.annotation.Nullable String shape) {
        if (!"circle".equals(shape) && !"rounded".equals(shape) && !"square".equals(shape)) return;
        prefs().edit().putString("ox.ui.avatarShape", shape).apply();
    }

    @androidx.annotation.NonNull
    public static String getHomeLayout() {
        String v = prefs().getString("ox.home.layout", "");
        if (v == null || v.isEmpty()) return "waterfall";
        if ("list".equals(v) || "compact".equals(v)) return v;
        return "waterfall";
    }

    /** 2026-11-12：设首页布局模式。非法值忽略。 */
    public static void setHomeLayout(@androidx.annotation.Nullable String mode) {
        if (!"waterfall".equals(mode) && !"list".equals(mode) && !"compact".equals(mode)) return;
        prefs().edit().putString("ox.home.layout", mode).apply();
    }

    public static boolean isSecureKeyboardEnabled() {
        return prefs().getBoolean("ox.privacy.secureKeyboard", false);
    }

    /** 2026-11-11：设安全键盘开关。 */
    public static void setSecureKeyboardEnabled(boolean v) {
        prefs().edit().putBoolean("ox.privacy.secureKeyboard", v).apply();
    }

    /**
     * 2026-11-11：日志级别。
     *
     * <p>三档：{@code 仅错误} / {@code 标准} / {@code 详细}。默认 {@code 标准}。
     */
    @androidx.annotation.NonNull
    public static String getLogLevel() {
        String v = prefs().getString("ox.privacy.logLevel", "");
        if (v == null || v.isEmpty()) return "标准";
        if ("仅错误".equals(v) || "详细".equals(v)) return v;
        return "标准";
    }

    /** 2026-11-11：设日志级别。非法值忽略。 */
    public static void setLogLevel(@androidx.annotation.Nullable String level) {
        if (!"仅错误".equals(level) && !"标准".equals(level) && !"详细".equals(level)) return;
        prefs().edit().putString("ox.privacy.logLevel", level).apply();
    }

    /**
     * 2026-11-11：清搜索历史。
     *
     * <p>只清搜索框的历史记录，不动对话和记忆。
     *
     * @return 清了几条
     */
    /** 最多保留的搜索历史条数。 */
    public static final int SEARCH_HISTORY_MAX = 8;

    /** 记录一次搜索关键词（去重、最近的排最前、最多 8 条）。 */
    public static void addSearchHistory(@NonNull String query) {
        String q = query == null ? "" : query.trim();
        if (q.isEmpty()) return;
        java.util.List<String> list = new java.util.ArrayList<>(searchHistory());
        list.remove(q);
        list.add(0, q);
        while (list.size() > SEARCH_HISTORY_MAX) list.remove(list.size() - 1);
        StringBuilder sb = new StringBuilder();
        for (int i = 0; i < list.size(); i++) {
            if (i > 0) sb.append('\n');
            sb.append(list.get(i));
        }
        prefs().edit().putString("ox.search.history", sb.toString()).apply();
    }

    /** 当前搜索历史（最近的在前）。 */
    @NonNull
    public static java.util.List<String> searchHistory() {
        java.util.List<String> out = new java.util.ArrayList<>();
        try {
            String raw = prefs().getString("ox.search.history", "");
            if (raw == null || raw.trim().isEmpty()) return out;
            for (String line : raw.split("\n")) {
                String s = line.trim();
                if (!s.isEmpty()) out.add(s);
            }
        } catch (Throwable ignored) {
        }
        return out;
    }

    public static int clearSearchHistory() {
        try {
            String raw = prefs().getString("ox.search.history", "");
            if (raw == null || raw.isEmpty()) return 0;
            int n = raw.split("\n").length;
            prefs().edit().remove("ox.search.history").apply();
            return n;
        } catch (Throwable t) {
            return 0;
        }
    }

    /**
     * P7：当前性能档位。
     *
     * <p>默认 {@code balanced}（均衡）。四档：saver / balanced / performance / extreme。
     */
    @androidx.annotation.NonNull
    public static String perfTier() {
        String v = prefs().getString("ox.perf.tier", "");
        if (v == null || v.isEmpty()) {
            return org.telegram.ox.perf.OxPerformanceProfile.DEFAULT_TIER;
        }
        return org.telegram.ox.perf.OxPerformanceProfile.isValidTier(v)
                ? v : org.telegram.ox.perf.OxPerformanceProfile.DEFAULT_TIER;
    }

    /** P7：设性能档位。非法值忽略。 */
    public static void setPerfTier(@androidx.annotation.Nullable String tier) {
        if (!org.telegram.ox.perf.OxPerformanceProfile.isValidTier(tier)) return;
        prefs().edit().putString("ox.perf.tier", tier).apply();
    }

    /**
     * P7：用户锁定的档位。
     *
     * <p>空串表示没锁——自动降档可以改。非空表示用户手动锁了，自动调度不覆盖。
     */
    @androidx.annotation.NonNull
    public static String perfTierLocked() {
        String v = prefs().getString("ox.perf.tier.locked", "");
        return v == null ? "" : v;
    }

    /** P7：锁定 / 解锁档位。传空串解锁。 */
    public static void setPerfTierLocked(@androidx.annotation.Nullable String tier) {
        if (tier == null || tier.isEmpty()) {
            prefs().edit().remove("ox.perf.tier.locked").apply();
            return;
        }
        if (!org.telegram.ox.perf.OxPerformanceProfile.isValidTier(tier)) return;
        prefs().edit().putString("ox.perf.tier.locked", tier).apply();
    }

    /**
     * P5：Dreaming 开着吗。
     *
     * <p>默认关——Dreaming 会跑六步整理记忆，耗电且改数据，
     * 用户没主动开就不该动。
     */
    public static boolean isDreamingEnabled() {
        return prefs().getBoolean("ox.dreaming", false);
    }

    /** P5：设 Dreaming 开关。 */
    public static void setDreamingEnabled(boolean v) {
        prefs().edit().putBoolean("ox.dreaming", v).apply();
    }

    /**
     * M-08：Smart Switching 开着吗。
     *
     * <p>根据对话内容自动切换人设模块的组合。默认关——用户没主动开就不该动。
     */
    public static boolean isSmartSwitching() {
        return prefs().getBoolean("ox.smartSwitching", false);
    }

    /** M-08：设 Smart Switching。 */
    public static void setSmartSwitching(boolean v) {
        prefs().edit().putBoolean("ox.smartSwitching", v).apply();
    }

    public static boolean isVectorMemoryEnabled() {
        return prefs().getBoolean("exp_vector_memory", false);
    }

    public static void setVectorMemoryEnabled(boolean v) {
        prefs().edit().putBoolean("exp_vector_memory", v).apply();
    }

    /**
     * 实验性：现代材质。
     *
     * <p>默认开启背景散射与独立的玻璃控件；保留用户手动关闭状态。
     */
    public static boolean isModernMaterialEnabled() {
        return prefs().getBoolean("exp_modern_material", true);
    }

    public static void setModernMaterialEnabled(boolean v) {
        prefs().edit().putBoolean("exp_modern_material", v).apply();
    }

    @NonNull
    public static org.telegram.ox.ui.shell.OxMaterial.Study getMaterialStudy() {
        String v = prefs().getString("material_study", "B");
        if (v == null) return org.telegram.ox.ui.shell.OxMaterial.Study.B;
        switch (v) {
            case "A": return org.telegram.ox.ui.shell.OxMaterial.Study.A;
            case "C": return org.telegram.ox.ui.shell.OxMaterial.Study.C;
            case "B":
            default: return org.telegram.ox.ui.shell.OxMaterial.Study.B;
        }
    }

    public static void setMaterialStudy(@NonNull String v) {
        prefs().edit().putString("material_study", v).apply();
    }

    private static boolean visualFlag(String key){
        return prefs().getBoolean(key, false);
    }
    public static boolean isHighQualityOptics(){return visualFlag("material_high_quality");}
    public static void setHighQualityOptics(boolean value){prefs().edit().putBoolean("material_high_quality",value).apply();}
    public static boolean isReducedTransparency(){return visualFlag("material_reduce_transparency");}
    public static void setReducedTransparency(boolean value){prefs().edit().putBoolean("material_reduce_transparency",value).apply();}
    public static boolean isIncreasedContrast(){return visualFlag("material_increase_contrast");}
    public static void setIncreasedContrast(boolean value){prefs().edit().putBoolean("material_increase_contrast",value).apply();}
    /**
     * 某个可选特效是否开启。
     *
     * <p>默认关闭：装饰不是默认体验。键名带前缀，避免和普通设置撞名。
     */
    public static boolean isEffectEnabled(@NonNull String id) {
        try {
            return prefs().getBoolean("effect." + id, false);
        } catch (Throwable t) {
            return false;
        }
    }

    /** 设置某个可选特效的开关。 */
    public static void setEffectEnabled(@NonNull String id, boolean on) {
        try {
            prefs().edit().putBoolean("effect." + id, on).apply();
        } catch (Throwable t) {
            org.telegram.ox.OxLog.e("OxMode", "读写特效开关失败", t);
        }
    }

    /**
     * 正文字体族。
     *
     * <p>只列项目里真有字形的字体：regular / medium / serif / mono。
     * 不提供「系统字体」选项——Q03 明确要求不跳到系统字体页代替。
     */
    public static String getBodyFont() {
        try {
            String v = prefs().getString("body_font", "regular");
            return v == null ? "regular" : v;
        } catch (Throwable t) {
            return "regular";
        }
    }

    /** 设置正文字体族。只接受已知值。 */
    public static void setBodyFont(String v) {
        String id = v == null ? "regular" : v;
        if (!"regular".equals(id) && !"medium".equals(id)
                && !"serif".equals(id) && !"mono".equals(id)) {
            id = "regular";
        }
        try {
            prefs().edit().putString("body_font", id).apply();
        } catch (Throwable t) {
            org.telegram.ox.OxLog.e("OxMode", "读写正文字体失败", t);
        }
    }

    /**
     * 正文字号缩放。
     *
     * <p>0.85 / 1.0 / 1.15 / 1.3 四档，存成浮点。夹在 0.8–1.4：
     * 再小看不清，再大排版会崩。
     */
    public static float getBodyScale() {
        try {
            float v = prefs().getFloat("body_scale", 1f);
            return Math.max(0.8f, Math.min(1.4f, v));
        } catch (Throwable t) {
            return 1f;
        }
    }

    public static void setBodyScale(float v) {
        float s = Math.max(0.8f, Math.min(1.4f, v));
        try {
            prefs().edit().putFloat("body_scale", s).apply();
        } catch (Throwable t) {
            org.telegram.ox.OxLog.e("OxMode", "读写正文字号失败", t);
        }
    }

    /**
     * 触感强度档位。
     *
     * <p>-1 = 跟随系统，0 = 关闭，1 = 轻，2 = 中，3 = 强。
     * 默认跟随系统：用户没表态时按系统设置走，不擅自替他决定。
     */
    public static int getHapticLevel() {
        try {
            return prefs().getInt("haptic_level", -1);
        } catch (Throwable t) {
            return -1;
        }
    }

    /** 设置触感强度。越界夹到 -1..3。 */
    public static void setHapticLevel(int level) {
        int v = Math.max(-1, Math.min(3, level));
        try {
            prefs().edit().putInt("haptic_level", v).apply();
        } catch (Throwable t) {
            org.telegram.ox.OxLog.e("OxMode", "读写触感强度失败", t);
        }
    }

    public static boolean isReducedMotion(){return visualFlag("material_reduce_motion");}
    public static void setReducedMotion(boolean value){prefs().edit().putBoolean("material_reduce_motion",value).apply();}

    public static boolean isMaterialRefractionEnabled() {
        return prefs().getBoolean("material_refraction", true);
    }

    public static void setMaterialRefractionEnabled(boolean enabled) {
        prefs().edit().putBoolean("material_refraction", enabled).apply();
    }

    @NonNull public static String getWallpaperId() {
        String id = prefs().getString("wallpaper_id", "rain");
        return id == null ? "rain" : id;
    }

    public static void setWallpaperId(String id) {
        prefs().edit().putString("wallpaper_id", id).apply();
    }

    /** Independent wallpaper visibility; changing glass presets preserves these values. */
    public static int getWallpaperStrength(@NonNull String scene) {
        return org.telegram.ox.ui.shell.OxMaterial.clampWallpaperStrength(prefs().getInt(
                "wallpaper_strength_" + scene,
                org.telegram.ox.ui.shell.OxMaterial.defaultWallpaperStrength(scene)));
    }

    public static void setWallpaperStrength(@NonNull String scene, int value) {
        prefs().edit().putInt("wallpaper_strength_" + scene,
                org.telegram.ox.ui.shell.OxMaterial.clampWallpaperStrength(value)).apply();
    }

    public static void resetWallpaperStrengths() {
        SharedPreferences.Editor editor = prefs().edit();
        for (String scene : org.telegram.ox.ui.shell.OxMaterialPages.KEYS) {
            editor.remove("wallpaper_strength_" + scene);
        }
        editor.apply();
    }

    /**
     * 切句模式。
     *
     * <p>{@code off} 不切，整段发；{@code short} 念头式连发；{@code longform} 一行一句。
     */
    @NonNull
    public static String getSplitMode() {
        return prefs().getString("chat_split_mode", "off");
    }

    public static void setSplitMode(@NonNull String v) {
        prefs().edit().putString("chat_split_mode", v).apply();
    }

    /** 默认温度。 */
    public static float getTemperature() {
        return prefs().getFloat("chat_temperature", 0.7f);
    }

    public static void setTemperature(float v) {
        prefs().edit().putFloat("chat_temperature",
                Math.max(0f, Math.min(2f, v))).apply();
    }

    // ══════════════════════════════════════════════════════
    // 全局 Provider 与当前活跃 Agent（Q1=A / LIVE01 / LIVE08）
    // ══════════════════════════════════════════════════════

    /** 当前默认打开/对话的活跃 Agent ID。空串表示尚未显式指定。 */
    @NonNull
    public static String getActiveAgentId() {
        try {
            String v = prefs().getString("ox.active_agent_id", "");
            return v == null ? "" : v.trim();
        } catch (Throwable t) {
            return "";
        }
    }

    public static void setActiveAgentId(@Nullable String agentId) {
        try {
            prefs().edit().putString("ox.active_agent_id",
                    agentId == null ? "" : agentId.trim()).apply();
        } catch (Throwable t) {
            org.telegram.ox.OxLog.e("OxMode", "读写活跃 Agent 失败", t);
        }
    }

    /** 全局默认 Provider 预设 ID（Q1=A 默认 deepseek）。 */
    @NonNull
    public static String getGlobalProviderId() {
        try {
            String v = prefs().getString("ox.provider.id", "deepseek");
            return (v == null || v.trim().isEmpty()) ? "deepseek" : v.trim();
        } catch (Throwable t) {
            return "deepseek";
        }
    }

    public static void setGlobalProviderId(@Nullable String providerId) {
        try {
            String next = (providerId == null || providerId.trim().isEmpty())
                    ? "deepseek" : providerId.trim();
            prefs().edit().putString("ox.provider.id", next).apply();
        } catch (Throwable t) {
            org.telegram.ox.OxLog.e("OxMode", "读写全局 Provider 失败", t);
        }
    }

    /** 全局默认 Base URL。空串表示未配置全局接入。 */
    @NonNull
    public static String getGlobalBaseUrl() {
        try {
            String v = prefs().getString("ox.provider.base_url", "");
            return v == null ? "" : v.trim();
        } catch (Throwable t) {
            return "";
        }
    }

    public static void setGlobalBaseUrl(@Nullable String baseUrl) {
        try {
            prefs().edit().putString("ox.provider.base_url",
                    baseUrl == null ? "" : baseUrl.trim()).apply();
        } catch (Throwable t) {
            org.telegram.ox.OxLog.e("OxMode", "读写全局 Base URL 失败", t);
        }
    }

    /** 全局默认 API Key（经 OxVault 封装落盘，不在明文配置里裸存）。 */
    @NonNull
    public static String getGlobalApiKey() {
        try {
            String raw = prefs().getString("ox.provider.api_key", "");
            if (raw == null || raw.isEmpty()) return "";
            String unwrapped = OxVault.unwrap(raw);
            return unwrapped == null ? "" : unwrapped.trim();
        } catch (Throwable t) {
            return "";
        }
    }

    public static void setGlobalApiKey(@Nullable String apiKey) {
        try {
            String clean = apiKey == null ? "" : apiKey.trim();
            String stored = clean;
            if (!clean.isEmpty() && !OxVault.isWrapped(clean)) {
                String wrapped = OxVault.wrap(clean);
                if (wrapped != null) stored = wrapped;
            }
            prefs().edit().putString("ox.provider.api_key", stored).apply();
        } catch (Throwable t) {
            org.telegram.ox.OxLog.e("OxMode", "读写全局 API Key 失败", t);
        }
    }

    /** 全局默认模型 ID。 */
    @NonNull
    public static String getGlobalModel() {
        try {
            String v = prefs().getString("ox.provider.model", "");
            if (v != null && !v.trim().isEmpty()) return v.trim();
            String legacy = prefs().getString("model_label", "");
            if (legacy != null && !legacy.trim().isEmpty() && !"默认".equals(legacy.trim())) {
                return legacy.trim();
            }
            return "";
        } catch (Throwable t) {
            return "";
        }
    }

    public static void setGlobalModel(@Nullable String model) {
        try {
            String clean = model == null ? "" : model.trim();
            SharedPreferences.Editor ed = prefs().edit().putString("ox.provider.model", clean);
            if (!clean.isEmpty()) ed.putString("model_label", clean);
            ed.apply();
        } catch (Throwable t) {
            org.telegram.ox.OxLog.e("OxMode", "读写全局模型失败", t);
        }
    }

    /** 一次性原子更新全局 Provider 四元组。 */
    public static boolean saveGlobalProvider(@Nullable String providerId,
                                             @Nullable String baseUrl,
                                             @Nullable String apiKey,
                                             @Nullable String model) {
        try {
            String pId = (providerId == null || providerId.trim().isEmpty())
                    ? "deepseek" : providerId.trim();
            String url = baseUrl == null ? "" : baseUrl.trim();
            String cleanKey = apiKey == null ? "" : apiKey.trim();
            String storedKey = cleanKey;
            if (!cleanKey.isEmpty() && !OxVault.isWrapped(cleanKey)) {
                String wrapped = OxVault.wrap(cleanKey);
                if (wrapped != null) storedKey = wrapped;
            }
            String mdl = model == null ? "" : model.trim();
            SharedPreferences.Editor ed = prefs().edit()
                    .putString("ox.provider.id", pId)
                    .putString("ox.provider.base_url", url)
                    .putString("ox.provider.api_key", storedKey)
                    .putString("ox.provider.model", mdl);
            if (!mdl.isEmpty()) ed.putString("model_label", mdl);
            return ed.commit();
        } catch (Throwable t) {
            org.telegram.ox.OxLog.e("OxMode", "保存全局 Provider 失败", t);
            return false;
        }
    }

    /**
     * 全局思考强度（LB28 / LIVE08）。
     *
     * <p>auto / low / medium / high / xhigh / max。Agent 自己配了就用 Agent 的，
     * 没配（auto）就继承这里。
     */
    @NonNull
    public static String getReasoningEffort() {
        String v = prefs().getString("reasoning_effort", "auto");
        if (v == null) return "auto";
        switch (v) {
            case "low":
            case "medium":
            case "high":
            case "xhigh":
            case "max":
                return v;
            default:
                return "auto";
        }
    }

    public static void setReasoningEffort(@NonNull String v) {
        String next = v;
        switch (v) {
            case "low":
            case "medium":
            case "high":
            case "xhigh":
            case "max":
                break;
            default:
                next = "auto";
        }
        prefs().edit().putString("reasoning_effort", next).apply();
    }

    /** 思考展示是否展开。 */
    public static boolean isShowThinking() {
        return prefs().getBoolean("chat_show_thinking", false);
    }

    public static void setShowThinking(boolean v) {
        prefs().edit().putBoolean("chat_show_thinking", v).apply();
    }

    /** 工具调用是否展开。 */
    public static boolean isShowTools() {
        return prefs().getBoolean("chat_show_tools", false);
    }

    public static void setShowTools(boolean v) {
        prefs().edit().putBoolean("chat_show_tools", v).apply();
    }

    /** 消息引导线是否显示。 */
    public static boolean isShowRail() {
        return prefs().getBoolean("chat_show_rail", true);
    }

    public static void setShowRail(boolean v) {
        prefs().edit().putBoolean("chat_show_rail", v).apply();
    }

    // ══════════════════════════════════════════════════════
    // 自动唤醒与夜间/频次政策（M6.6 / M6.7 / Q10=A）
    // ══════════════════════════════════════════════════════

    /** 自动唤醒总开关：严格默认关闭（Q10=A）。 */
    public static boolean isAutoWakeEnabled() {
        return prefs().getBoolean("ox.autowake.enabled", false);
    }

    public static void setAutoWakeEnabled(boolean on) {
        prefs().edit().putBoolean("ox.autowake.enabled", on).apply();
    }

    public static int getAutoWakeQuietStart() {
        return OxPersonaDefaults.clampHour(
                prefs().getInt("ox.autowake.quiet_start", OxPersonaDefaults.QUIET_START_HOUR));
    }

    public static void setAutoWakeQuietStart(int hour) {
        prefs().edit().putInt("ox.autowake.quiet_start",
                OxPersonaDefaults.clampHour(hour)).apply();
    }

    public static int getAutoWakeQuietEnd() {
        return OxPersonaDefaults.clampHour(
                prefs().getInt("ox.autowake.quiet_end", OxPersonaDefaults.QUIET_END_HOUR));
    }

    public static void setAutoWakeQuietEnd(int hour) {
        prefs().edit().putInt("ox.autowake.quiet_end",
                OxPersonaDefaults.clampHour(hour)).apply();
    }

    public static int getAutoWakeDailyCap() {
        return OxPersonaDefaults.clampDailyCap(
                prefs().getInt("ox.autowake.daily_cap", OxPersonaDefaults.DAILY_CAP));
    }

    public static void setAutoWakeDailyCap(int cap) {
        prefs().edit().putInt("ox.autowake.daily_cap",
                OxPersonaDefaults.clampDailyCap(cap)).apply();
    }

    public static int getAutoWakeMinIntervalHours() {
        return OxPersonaDefaults.clampMinInterval(
                prefs().getInt("ox.autowake.min_interval_h", OxPersonaDefaults.MIN_INTERVAL_HOURS));
    }

    public static void setAutoWakeMinIntervalHours(int hours) {
        prefs().edit().putInt("ox.autowake.min_interval_h",
                OxPersonaDefaults.clampMinInterval(hours)).apply();
    }

    public static int getAutoWakeUnansweredLimit() {
        return Math.max(1, Math.min(20,
                prefs().getInt("ox.autowake.unanswered_limit", OxPersonaDefaults.UNANSWERED_LIMIT)));
    }

    public static void setAutoWakeUnansweredLimit(int limit) {
        prefs().edit().putInt("ox.autowake.unanswered_limit",
                Math.max(1, Math.min(20, limit))).apply();
    }

    /** 单次自动唤醒预估/约束 token 预算（成本可见）。 */
    public static int getAutoWakeTokenBudget() {
        return Math.max(512, Math.min(32000,
                prefs().getInt("ox.autowake.token_budget", 4000)));
    }

    public static void setAutoWakeTokenBudget(int tokens) {
        prefs().edit().putInt("ox.autowake.token_budget",
                Math.max(512, Math.min(32000, tokens))).apply();
    }

    /** 分项授权：是否允许后台唤醒生成带 [自动草稿] 标记的应用内信件草稿。 */
    public static boolean isAutoWakeAllowDrafts() {
        return prefs().getBoolean("ox.autowake.allow_drafts", true);
    }

    public static void setAutoWakeAllowDrafts(boolean allow) {
        prefs().edit().putBoolean("ox.autowake.allow_drafts", allow).apply();
    }

    /** 分项授权：是否允许后台唤醒直接落会话消息并发本地通知。 */
    public static boolean isAutoWakeAllowChatMessage() {
        return prefs().getBoolean("ox.autowake.allow_chat", true);
    }

    public static void setAutoWakeAllowChatMessage(boolean allow) {
        prefs().edit().putBoolean("ox.autowake.allow_chat", allow).apply();
    }

    @NonNull
    public static String getAutoWakeSentTimestampsCsv(@NonNull String agentId) {
        String v = prefs().getString("ox.autowake.sent." + agentId, "");
        return v == null ? "" : v;
    }

    public static int getAutoWakeUnanswered(@NonNull String agentId) {
        return Math.max(0, prefs().getInt("ox.autowake.unans." + agentId, 0));
    }

    public static void setAutoWakeState(@NonNull String agentId,
                                        @NonNull String sentCsv,
                                        int unanswered) {
        prefs().edit()
                .putString("ox.autowake.sent." + agentId, sentCsv)
                .putInt("ox.autowake.unans." + agentId, Math.max(0, unanswered))
                .apply();
    }
}
