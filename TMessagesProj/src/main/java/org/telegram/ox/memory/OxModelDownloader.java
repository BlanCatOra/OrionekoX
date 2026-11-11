package org.telegram.ox.memory;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.io.File;
import java.io.FileInputStream;
import java.io.FileOutputStream;
import java.io.InputStream;
import java.io.RandomAccessFile;
import java.net.HttpURLConnection;
import java.net.URL;
import java.security.MessageDigest;
import java.util.Locale;

/**
 * P2-2：模型下载器——按需下载 + SHA256 校验 + 断点续传 + 失败回退。
 *
 * <p><b>断点续传</b>：下到一半杀进程，重启后从已有字节数继续（HTTP Range）。
 * 临时文件 {@code .part} 保留已下部分，校验通过才改名成正式文件。
 *
 * <p><b>校验</b>：下载完算 SHA256，与清单比对。不匹配就删掉重下。
 *
 * <p><b>回退</b>：下载失败（网络 / 校验 / 磁盘）时，沿清单的
 * {@code fallbackTo} 链找下一个模型。
 */
public final class OxModelDownloader {

    private OxModelDownloader() {}

    /** 下载结果。 */
    public static final class Result {
        /** 成功了吗。 */
        public final boolean ok;
        /** 最终用的模型 id（可能因回退而变）。 */
        @NonNull public final String modelId;
        /** 失败原因；成功时为空。 */
        @NonNull public final String error;
        /** 下载了多少字节。 */
        public final long bytes;
        /** 耗时毫秒。 */
        public final long elapsedMs;
        /** 是否用了断点续传。 */
        public final boolean resumed;
        /** 是否发生了回退。 */
        public final boolean fellBack;

        Result(boolean ok, @NonNull String modelId, @NonNull String error,
               long bytes, long elapsedMs, boolean resumed, boolean fellBack) {
            this.ok = ok;
            this.modelId = modelId;
            this.error = error;
            this.bytes = bytes;
            this.elapsedMs = elapsedMs;
            this.resumed = resumed;
            this.fellBack = fellBack;
        }

        static Result success(@NonNull String modelId, long bytes, long elapsedMs,
                              boolean resumed, boolean fellBack) {
            return new Result(true, modelId, "", bytes, elapsedMs, resumed, fellBack);
        }

        static Result failure(@NonNull String modelId, @NonNull String error,
                              long bytes, long elapsedMs) {
            return new Result(false, modelId, error, bytes, elapsedMs, false, false);
        }

        @NonNull
        public String toLogLine() {
            if (ok) {
                return "model=" + modelId + " bytes=" + bytes + " ms=" + elapsedMs
                        + (resumed ? " resumed" : "") + (fellBack ? " fellback" : "");
            }
            return "model=" + modelId + " FAILED: " + error + " ms=" + elapsedMs;
        }
    }

    /** 下载接口（测试可注入假实现）。 */
    public interface Transport {
        /**
         * 打开一个下载流。
         *
         * @param url          下载地址
         * @param fromByte     从第几个字节开始（0 = 从头）
         * @return 流 + 总长度 + 是否支持 Range；失败返回 null
         */
        @Nullable
        Stream open(@NonNull String url, long fromByte) throws Exception;
    }

    /** 一个下载流。 */
    public static final class Stream implements AutoCloseable {
        @NonNull public final InputStream body;
        /** 总字节数；-1 表示未知。 */
        public final long totalBytes;
        /** 服务端是否接受了 Range 请求。 */
        public final boolean rangeAccepted;

        public Stream(@NonNull InputStream body, long totalBytes, boolean rangeAccepted) {
            this.body = body;
            this.totalBytes = totalBytes;
            this.rangeAccepted = rangeAccepted;
        }

        @Override
        public void close() throws Exception {
            body.close();
        }
    }

    /** 默认 HTTP 传输。 */
    @NonNull
    public static Transport httpTransport() {
        return (url, fromByte) -> {
            HttpURLConnection conn = (HttpURLConnection) new URL(url).openConnection();
            conn.setConnectTimeout(20_000);
            conn.setReadTimeout(60_000);
            conn.setRequestProperty("Accept-Encoding", "identity");
            if (fromByte > 0) {
                conn.setRequestProperty("Range", "bytes=" + fromByte + "-");
            }
            int code = conn.getResponseCode();
            boolean rangeOk = code == 206;
            if (code != 200 && code != 206) {
                conn.disconnect();
                throw new java.io.IOException("HTTP " + code + " for " + url);
            }
            // minSdk 23：getContentLengthLong() 要 API 24，用 int 版 + 转换。
            // 模型文件 < 2 GB，int 够用。
            int len = conn.getContentLength();
            long total = len < 0 ? -1L : (long) len;
            if (rangeOk && total > 0) total += fromByte;
            return new Stream(conn.getInputStream(), total, rangeOk);
        };
    }

    /**
     * 下载一个模型到目标文件。
     *
     * <p>断点续传：如果 {@code target.part} 已存在，从它的长度继续。
     *
     * @param info      模型元数据
     * @param target    最终文件路径
     * @param transport 传输层
     * @return 结果
     */
    @NonNull
    public static Result download(@NonNull OxModelManifest.ModelInfo info,
                                  @NonNull File target,
                                  @NonNull Transport transport) {
        long started = System.currentTimeMillis();
        File part = new File(target.getAbsolutePath() + ".part");
        long existing = part.exists() ? part.length() : 0L;
        boolean resumed = existing > 0;

        try {
            File parent = target.getParentFile();
            if (parent != null && !parent.isDirectory() && !parent.mkdirs()) {
                return Result.failure(info.id, "无法创建目录 " + parent, 0,
                        System.currentTimeMillis() - started);
            }

            Stream stream = transport.open(info.url, existing);
            if (stream == null) {
                return Result.failure(info.id, "打开下载流失败", existing,
                        System.currentTimeMillis() - started);
            }

            long written = existing;
            try (FileOutputStream out = new FileOutputStream(part, existing > 0)) {
                byte[] buf = new byte[65536];
                int n;
                while ((n = stream.body.read(buf)) > 0) {
                    out.write(buf, 0, n);
                    written += n;
                }
                out.flush();
            } finally {
                stream.close();
            }

            // 大小校验（清单有 sizeBytes 时）
            if (info.sizeBytes > 0 && written != info.sizeBytes) {
                part.delete();
                return Result.failure(info.id,
                        "大小不符：期望 " + info.sizeBytes + "，实际 " + written,
                        written, System.currentTimeMillis() - started);
            }

            // SHA256 校验
            if (info.hasChecksum()) {
                String actual = sha256(part);
                if (!info.sha256.equalsIgnoreCase(actual)) {
                    part.delete();
                    return Result.failure(info.id,
                            "SHA256 不符：期望 " + info.sha256 + "，实际 " + actual,
                            written, System.currentTimeMillis() - started);
                }
            }

            // 校验通过，改名成正式文件
            if (target.exists() && !target.delete()) {
                part.delete();
                return Result.failure(info.id, "无法覆盖旧文件", written,
                        System.currentTimeMillis() - started);
            }
            if (!part.renameTo(target)) {
                return Result.failure(info.id, "改名失败", written,
                        System.currentTimeMillis() - started);
            }

            return Result.success(info.id, written,
                    System.currentTimeMillis() - started, resumed, false);

        } catch (Throwable t) {
            String msg = t.getMessage() == null ? t.getClass().getSimpleName() : t.getMessage();
            return Result.failure(info.id, msg, existing,
                    System.currentTimeMillis() - started);
        }
    }

    /**
     * 沿回退链下载：失败就换下一个模型。
     *
     * @param manifest  清单
     * @param startId   起始模型
     * @param dir       模型目录
     * @param transport 传输层
     * @return 最终结果（含是否回退）
     */
    @NonNull
    public static Result downloadWithFallback(@NonNull OxModelManifest.Manifest manifest,
                                              @NonNull String startId,
                                              @NonNull File dir,
                                              @NonNull Transport transport) {
        String id = startId;
        boolean fellBack = false;
        Result last = null;
        for (int step = 0; step < 5; step++) {
            OxModelManifest.ModelInfo info = manifest.get(id);
            if (info == null) break;
            if (!info.needsDownload()) {
                // 本地模型，不需要下载
                return Result.success(info.id, 0L, 0L, false, fellBack);
            }
            File target = new File(dir, info.id + ".onnx");
            Result r = download(info, target, transport);
            if (r.ok) {
                return fellBack
                        ? Result.success(r.modelId, r.bytes, r.elapsedMs, r.resumed, true)
                        : r;
            }
            last = r;
            if (!info.hasFallback()) break;
            id = info.fallbackTo;
            fellBack = true;
        }
        if (last != null) return last;
        return Result.failure(startId, "清单里找不到模型 " + startId, 0, 0);
    }

    /** 算文件的 SHA256（小写十六进制）。 */
    @NonNull
    public static String sha256(@NonNull File f) throws Exception {
        MessageDigest md = MessageDigest.getInstance("SHA-256");
        try (FileInputStream in = new FileInputStream(f)) {
            byte[] buf = new byte[65536];
            int n;
            while ((n = in.read(buf)) > 0) md.update(buf, 0, n);
        }
        StringBuilder sb = new StringBuilder(64);
        for (byte b : md.digest()) sb.append(String.format(Locale.US, "%02x", b));
        return sb.toString();
    }

    /** 清理残留的 .part 文件。 */
    public static int cleanPartials(@NonNull File dir) {
        File[] files = dir.listFiles();
        if (files == null) return 0;
        int n = 0;
        for (File f : files) {
            if (f.getName().endsWith(".part") && f.delete()) n++;
        }
        return n;
    }

    /** 模型文件路径。 */
    @NonNull
    public static File fileFor(@NonNull File dir, @NonNull String modelId) {
        return new File(dir, modelId + ".onnx");
    }

    /** 模型已下载且大小对吗。 */
    public static boolean isReady(@NonNull File dir, @NonNull OxModelManifest.ModelInfo info) {
        if (!info.needsDownload()) return true;  // 本地模型
        File f = fileFor(dir, info.id);
        if (!f.isFile()) return false;
        return info.sizeBytes <= 0 || f.length() == info.sizeBytes;
    }
}
