package org.telegram.ox;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

import java.io.File;
import java.io.FileOutputStream;
import java.io.IOException;

/**
 * 图片解码预算：把任意尺寸的图片压到模型能接收的大小。
 *
 * <p>模型侧的图片有两道硬限制：单边像素和总字节。直接读原图会 OOM，
 * 也会让请求体过大被后端拒绝。这里按「先算采样率、再按需缩放」的顺序
 * 处理，全程有上限。
 *
 * <p>不猜 MIME：调用方给扩展名，这里只认几种确定的图片格式。
 */
public final class OxImageBudget {

    /** 单边最大像素。超过就按比例缩。 */
    public static final int MAX_EDGE = 1568;

    /** 编码后最大字节。 */
    public static final int MAX_BYTES = 1_500_000;

    /** JPEG 质量。模型看图不需要无损。 */
    private static final int QUALITY = 85;

    private OxImageBudget() {
    }

    /** 解码结果。 */
    public static final class Result {
        @NonNull public final File file;
        public final int width;
        public final int height;
        public final int bytes;
        @NonNull public final String mime;

        Result(@NonNull File file, int width, int height, int bytes, @NonNull String mime) {
            this.file = file;
            this.width = width;
            this.height = height;
            this.bytes = bytes;
            this.mime = mime;
        }
    }

    /** 按扩展名判断 MIME；不认识返回 null。 */
    @Nullable
    public static String mimeOf(@Nullable String name) {
        if (name == null) return null;
        String lower = name.toLowerCase(java.util.Locale.ROOT);
        if (lower.endsWith(".png")) return "image/png";
        if (lower.endsWith(".jpg") || lower.endsWith(".jpeg")) return "image/jpeg";
        if (lower.endsWith(".webp")) return "image/webp";
        return null;
    }

    /**
     * 把 {@code source} 处理成模型可接收的图片，写到 {@code target}。
     *
     * <p>先只读边界算采样率，避免把整张原图读进内存；再按需缩放到
     * {@link #MAX_EDGE} 以内；最后编码并检查字节上限。
     */
    @NonNull
    public static Result prepare(@NonNull File source, @NonNull File target) throws IOException {
        if (!source.exists() || !source.isFile()) throw new IOException("not found");
        String mime = mimeOf(source.getName());
        if (mime == null) throw new IOException("unsupported image type: " + source.getName());

        BitmapFactory.Options bounds = new BitmapFactory.Options();
        bounds.inJustDecodeBounds = true;
        BitmapFactory.decodeFile(source.getPath(), bounds);
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) {
            throw new IOException("cannot decode image: " + source.getName());
        }

        int sample = 1;
        int longest = Math.max(bounds.outWidth, bounds.outHeight);
        while (longest / sample > MAX_EDGE * 2) sample *= 2;

        BitmapFactory.Options options = new BitmapFactory.Options();
        options.inSampleSize = sample;
        Bitmap bitmap = BitmapFactory.decodeFile(source.getPath(), options);
        if (bitmap == null) throw new IOException("cannot decode image: " + source.getName());

        try {
            bitmap = scaleDown(bitmap);
            File parent = target.getParentFile();
            if (parent != null) parent.mkdirs();
            // 统一编码成 JPEG：PNG 截图带 alpha，模型侧不需要，体积还大。
            try (FileOutputStream out = new FileOutputStream(target)) {
                if (!bitmap.compress(Bitmap.CompressFormat.JPEG, QUALITY, out)) {
                    throw new IOException("cannot encode image");
                }
            }
            long bytes = target.length();
            if (bytes > MAX_BYTES) {
                // 一次降质重试；还超就明确失败，不静默传超大图。
                try (FileOutputStream out = new FileOutputStream(target)) {
                    if (!bitmap.compress(Bitmap.CompressFormat.JPEG, 60, out)) {
                        throw new IOException("cannot encode image");
                    }
                }
                bytes = target.length();
                if (bytes > MAX_BYTES) {
                    throw new IOException("image is still larger than " + MAX_BYTES
                            + " bytes after re-encoding");
                }
            }
            return new Result(target, bitmap.getWidth(), bitmap.getHeight(), (int) bytes, "image/jpeg");
        } finally {
            bitmap.recycle();
        }
    }

    /** 长边超过 {@link #MAX_EDGE} 就等比缩小。 */
    @NonNull
    private static Bitmap scaleDown(@NonNull Bitmap source) {
        int width = source.getWidth();
        int height = source.getHeight();
        int longest = Math.max(width, height);
        if (longest <= MAX_EDGE) return source;
        float ratio = (float) MAX_EDGE / longest;
        int targetW = Math.max(1, Math.round(width * ratio));
        int targetH = Math.max(1, Math.round(height * ratio));
        Bitmap scaled = Bitmap.createScaledBitmap(source, targetW, targetH, true);
        if (scaled != source) source.recycle();
        return scaled;
    }
}
