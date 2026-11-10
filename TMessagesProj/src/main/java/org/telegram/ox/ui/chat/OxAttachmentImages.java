package org.telegram.ox.ui.chat;

import android.graphics.Bitmap;
import androidx.annotation.NonNull;
import android.graphics.BitmapFactory;
import android.graphics.Matrix;
import androidx.exifinterface.media.ExifInterface;
import java.io.File;
import java.io.IOException;

/** Bounded display bitmap. Neither EXIF nor encoded source bytes are rewritten. */
final class OxAttachmentImages {
    private OxAttachmentImages() { }

    /**
     * EXIF orientation → 旋转角度与是否翻转（D04.4）。
     *
     * <p>抽成纯函数是为了能单测：{@code ExifInterface.getRotationDegrees()}
     * 和 {@code isFlipped()} 的映射藏在 androidx 里，8 种方向对不对只能靠
     * 这个表钉住。
     *
     * <p>注意 5 和 7：翻转先做，旋转是在翻转后的坐标系里算的，所以
     * 5 是 270°、7 是 90°，跟「不看翻转时的标准表」相反。用矩阵验过
     * 与手写 {@code setRotate(90)+postScale(-1,1)} 等价。
     *
     * @return 长度为 2 的数组：[0] 旋转角度，[1] 1 表示翻转、0 表示不翻
     */
    @NonNull
    static int[] exifTransform(int orientation) {
        switch (orientation) {
            case 2: return new int[]{0, 1};      // 水平镜像
            case 3: return new int[]{180, 0};    // 旋转 180
            case 4: return new int[]{180, 1};    // 垂直镜像
            case 5: return new int[]{270, 1};    // 转置
            case 6: return new int[]{90, 0};     // 顺时针 90
            case 7: return new int[]{90, 1};     // transverse
            case 8: return new int[]{270, 0};    // 逆时针 90
            default: return new int[]{0, 0};     // 1 或非法值
        }
    }

    static Bitmap decode(File file, int maxEdge) throws IOException {
        BitmapFactory.Options options = new BitmapFactory.Options();
        options.inJustDecodeBounds = true;
        BitmapFactory.decodeFile(file.getPath(), options);
        if (options.outWidth <= 0 || options.outHeight <= 0) throw new IOException("这不是可读取的图片");
        int edge = Math.max(1, Math.min(2048, maxEdge));
        options.inSampleSize = 1;
        while (options.inSampleSize < (1 << 30) &&
                (Math.max(options.outWidth, options.outHeight) + (long) options.inSampleSize - 1) / options.inSampleSize > edge)
            options.inSampleSize *= 2;
        options.inJustDecodeBounds = false;
        Bitmap decoded = BitmapFactory.decodeFile(file.getPath(), options);
        if (decoded == null) throw new IOException("无法生成图片预览");
        try {
            int rotation = 0; boolean flipped = false;
            try {
                ExifInterface exif = new ExifInterface(file);
                int[] t = exifTransform(exif.getAttributeInt(
                        ExifInterface.TAG_ORIENTATION, ExifInterface.ORIENTATION_NORMAL));
                rotation = t[0]; flipped = t[1] != 0;
            } catch (IOException ignored) { /* Decodable formats may carry no readable EXIF. */ }
            if (rotation == 0 && !flipped) return decoded;
            Matrix transform = new Matrix();
            // ExifInterface defines rotation after a horizontal flip.
            if (flipped) transform.setScale(-1, 1);
            transform.postRotate(rotation);
            Bitmap oriented = Bitmap.createBitmap(decoded, 0, 0, decoded.getWidth(), decoded.getHeight(), transform, true);
            if (oriented != decoded) decoded.recycle();
            return oriented;
        } catch (RuntimeException | OutOfMemoryError error) {
            decoded.recycle(); throw error;
        }
    }
}
