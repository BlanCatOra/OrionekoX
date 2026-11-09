package org.telegram.ox;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import org.json.JSONObject;

import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;
import java.text.SimpleDateFormat;
import java.util.Date;
import java.util.Locale;

/**
 * 本地诊断导出。
 *
 * <p>只收集本机事实：版本、设备、Agent 数量、工具注册表、皮肤、容器状态、
 * 最近的错误日志。全部过 {@link OxRedact}，凭据与个人路径不进文件。
 *
 * <p>不自动上传，不联网。用户预览后自己决定要不要导出。
 */
public final class OxDiagnostics {

    /** 单条日志最多保留多少字符。 */
    private static final int MAX_LOG_CHARS = 200_000;

    private OxDiagnostics() {
    }

    /**
     * 生成诊断文本。
     *
     * @param logTail 调用方从 logcat 或内存缓冲取到的日志尾巴，可为空
     */
    @NonNull
    public static String build(@Nullable String logTail) {
        StringBuilder sb = new StringBuilder();
        sb.append("# OrionekoX 诊断报告\n\n");

        sb.append("## 版本\n\n");
        sb.append("- app: ").append(versionName()).append('\n');
        sb.append("- versionCode: ").append(versionCode()).append('\n');
        sb.append("- debug: ").append(OxLog.isDebug()).append('\n');
        sb.append("- sdk: ").append(android.os.Build.VERSION.SDK_INT).append('\n');
        sb.append("- 时间: ").append(now()).append("\n\n");

        sb.append("## 设备\n\n");
        sb.append("- model: ").append(android.os.Build.MANUFACTURER).append(' ')
                .append(android.os.Build.MODEL).append('\n');
        sb.append("- android: ").append(android.os.Build.VERSION.RELEASE).append('\n');
        sb.append("- abi: ").append(android.os.Build.SUPPORTED_ABIS.length > 0
                ? android.os.Build.SUPPORTED_ABIS[0] : "unknown").append('\n');
        sb.append("- locale: ").append(Locale.getDefault()).append("\n\n");

        sb.append("## 运行状态\n\n");
        sb.append("- 工具注册表: ").append(OxBuiltinTools.ALL.size()).append(" 个\n");
        sb.append("- 皮肤: ").append(skinCount()).append(" 套\n");
        sb.append("- 容器: ").append(containerState()).append('\n');
        sb.append("- 现代材质: ").append(OxMode.isModernMaterialEnabled()).append('\n');
        sb.append("- 减少透明度: ").append(OxMode.isReducedTransparency()).append('\n');
        sb.append("- 增强对比度: ").append(OxMode.isIncreasedContrast()).append("\n\n");

        sb.append("## Agent\n\n");
        sb.append(agentSummary()).append("\n\n");

        sb.append("## 日志\n\n");
        sb.append("```\n");
        sb.append(OxRedact.text(logTail, MAX_LOG_CHARS));
        sb.append("\n```\n");

        // 整段再过一次：前面的结构化字段里也可能带路径。
        return OxRedact.text(sb.toString());
    }

    /** 写到 {@code target}，返回字节数。 */
    public static int write(@NonNull File target, @Nullable String logTail) throws Exception {
        byte[] data = build(logTail).getBytes(StandardCharsets.UTF_8);
        File parent = target.getParentFile();
        if (parent != null) parent.mkdirs();
        try (FileOutputStream out = new FileOutputStream(target)) {
            out.write(data);
        }
        return data.length;
    }

    @NonNull
    private static String versionName() {
        try {
            return OxRuntime.app().getPackageManager()
                    .getPackageInfo(OxRuntime.app().getPackageName(), 0).versionName;
        } catch (Throwable t) {
            return "unknown";
        }
    }

    private static long versionCode() {
        try {
            android.content.pm.PackageInfo info = OxRuntime.app().getPackageManager()
                    .getPackageInfo(OxRuntime.app().getPackageName(), 0);
            return android.os.Build.VERSION.SDK_INT >= 28 ? info.getLongVersionCode() : info.versionCode;
        } catch (Throwable t) {
            return -1;
        }
    }

    private static int skinCount() {
        try {
            java.io.InputStream in = OxRuntime.app().getAssets().open("oxskin/all-skins.json");
            byte[] buf = new byte[(int) Math.min(in.available(), 1 << 20)];
            int off = 0, n;
            while (off < buf.length && (n = in.read(buf, off, buf.length - off)) > 0) off += n;
            in.close();
            return new JSONObject(new String(buf, 0, off, StandardCharsets.UTF_8)).length();
        } catch (Throwable t) {
            return -1;
        }
    }

    @NonNull
    private static String containerState() {
        try {
            int st = OxContainerManager.getStateOnDisk();
            if (st == OxContainerManager.STATE_READY) return "ready";
            if (st == OxContainerManager.STATE_INSTALLING) return "installing";
            if (st == OxContainerManager.STATE_ERROR) return "error";
            return "not installed";
        } catch (Throwable t) {
            return "unknown";
        }
    }

    @NonNull
    private static String agentSummary() {
        try {
            java.util.List<OxAgent> agents = OxAgentStore.listAgents();
            StringBuilder sb = new StringBuilder();
            sb.append("- 数量: ").append(agents.size()).append('\n');
            for (OxAgent a : agents) {
                if (a == null) continue;
                sb.append("- ").append(a.id)
                        .append(" | provider=").append(a.providerId == null ? "" : a.providerId)
                        .append(" | harness=").append(a.harness == null ? "" : a.harness)
                        .append(" | baseUrl=").append(a.baseUrl == null || a.baseUrl.isEmpty()
                                ? "(空)" : "(已配置)")
                        .append('\n');
            }
            return sb.toString().trim();
        } catch (Throwable t) {
            return "- 读取失败: " + t.getClass().getSimpleName();
        }
    }

    @NonNull
    private static String now() {
        return new SimpleDateFormat("yyyy-MM-dd HH:mm:ss", Locale.US).format(new Date());
    }
}
