package org.telegram.ox.ui.chat;

import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Matrix;
import androidx.exifinterface.media.ExifInterface;
import java.io.File;
import java.io.IOException;

/** Bounded display bitmap. Neither EXIF nor encoded source bytes are rewritten. */
final class OxAttachmentImages {
    private OxAttachmentImages() { }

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
                rotation = exif.getRotationDegrees(); flipped = exif.isFlipped();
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
