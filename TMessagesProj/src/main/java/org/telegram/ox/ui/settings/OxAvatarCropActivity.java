package org.telegram.ox.ui.settings;

import android.content.Intent;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Canvas;
import android.graphics.Color;
import android.graphics.Matrix;
import android.graphics.Paint;
import android.graphics.RectF;
import android.net.Uri;
import android.os.Bundle;
import android.view.Gravity;
import android.view.MotionEvent;
import android.view.ScaleGestureDetector;
import android.view.View;
import android.widget.FrameLayout;
import android.widget.ImageView;
import android.widget.LinearLayout;
import android.widget.TextView;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;
import androidx.exifinterface.media.ExifInterface;

import org.telegram.ox.OxLog;
import org.telegram.ox.OxMode;
import org.telegram.ox.OxRuntime;
import org.telegram.ox.ui.component.OxDialog;
import org.telegram.ox.ui.font.OxFonts;
import org.telegram.ox.ui.icon.OxIconDrawable;
import org.telegram.ox.ui.icon.OxIcons;
import org.telegram.ox.ui.motion.OxMotion;
import org.telegram.ox.ui.shell.OxAction;
import org.telegram.ox.ui.shell.OxInsets;
import org.telegram.ox.ui.shell.OxMaterial;
import org.telegram.ox.ui.shell.OxMaterialActivity;
import org.telegram.ox.ui.shell.OxMaterialScene;
import org.telegram.ox.ui.skin.SkinEngine;

import java.io.File;
import java.io.FileOutputStream;
import java.io.InputStream;

/**
 * M3.4：头像裁剪。
 *
 * <p>约定：
 * <ul>
 *   <li>裁剪框固定 1:1，图片本身可捏合缩放、单指拖动；</li>
 *   <li>输入统一走 {@link Uri} + {@code ContentResolver}，不调用相机 CROP 隐式协议；</li>
 *   <li>先按 EXIF 方向摆正，再按最长边降采样，最终输出 1024×1024 落盘；</li>
 *   <li>圆形只在显示层做，落盘文件保持正方形。</li>
 * </ul>
 */
public final class OxAvatarCropActivity extends OxMaterialActivity {
    @Override protected boolean handlesBackItself(){return true;}


    public static final String EXTRA_URI = "uri";
    /** 输出边长上限。 */
    public static final int MAX_OUTPUT = 1024;
    /** 解码时最长边上限，避免大图把内存打满。 */
    private static final int MAX_DECODE = 2048;

    private OxMaterialScene scene;
    private CropView crop;
    private TextView hint;
    private Bitmap bitmap;
    private boolean saving;

    @Override protected void onCreate(@Nullable Bundle state) {
        super.onCreate(state);
        String raw = getIntent() == null ? null : getIntent().getStringExtra(EXTRA_URI);
        if (raw == null || raw.isEmpty()) {
            finish();
            return;
        }
        final Uri uri = Uri.parse(raw);
        scene = new OxMaterialScene(this, "settings");
        LinearLayout root = new LinearLayout(this);
        root.setOrientation(LinearLayout.VERTICAL);
        root.addView(header(), new LinearLayout.LayoutParams(-1, dp(56)));

        FrameLayout holder = new FrameLayout(this);
        holder.setPadding(dp(24), dp(8), dp(24), dp(8));
        crop = new CropView(this);
        holder.addView(crop, new FrameLayout.LayoutParams(-1, -1));
        root.addView(holder, new LinearLayout.LayoutParams(-1, 0, 1f));

        hint = new TextView(this);
        hint.setText("双指缩放，单指拖动");
        hint.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 12);
        hint.setTypeface(OxFonts.regular(this));
        hint.setIncludeFontPadding(false);
        hint.setGravity(Gravity.CENTER);
        hint.setPadding(0, dp(4), 0, dp(18));
        root.addView(hint, new LinearLayout.LayoutParams(-1, -2));

        scene.addView(root, new FrameLayout.LayoutParams(-1, -1));
        setContentView(scene);
        OxInsets.edgeToEdge(this);
        OxInsets.applyTop(scene);
        OxInsets.applyBottom(root);
        applyColors();
        OxMotion.fadeSlideInX(root, OxMotion.PAGE_ENTER_DX);

        OxRuntime.io().execute(() -> {
            Bitmap decoded = decode(uri);
            runOnUiThread(() -> {
                if (isFinishing() || isDestroyed()) {
                    if (decoded != null) decoded.recycle();
                    return;
                }
                if (decoded == null) {
                    OxDialog.toast(this, "读不到这张图片");
                    finish();
                    return;
                }
                bitmap = decoded;
                crop.setBitmap(decoded);
            });
        });
    }

    private View header() {
        LinearLayout header = new LinearLayout(this);
        header.setGravity(Gravity.CENTER_VERTICAL);
        header.setPadding(dp(12), 0, dp(12), 0);
        TextView cancel = new TextView(this);
        cancel.setText("取消");
        cancel.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 15);
        cancel.setTypeface(OxFonts.regular(this));
        cancel.setIncludeFontPadding(false);
        cancel.setGravity(Gravity.CENTER_VERTICAL);
        cancel.setPadding(dp(10), 0, dp(10), 0);
        cancel.setMinHeight(dp(44));
        cancel.setClickable(true);
        cancel.setFocusable(true);
        cancel.setContentDescription("取消");
        cancel.setOnClickListener(v -> cancel());
        header.addView(cancel, new LinearLayout.LayoutParams(-2, dp(44)));

        TextView title = new TextView(this);
        title.setText("调整头像");
        title.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 18);
        title.setTypeface(OxFonts.medium(this));
        title.setIncludeFontPadding(false);
        title.setGravity(Gravity.CENTER);
        header.addView(title, new LinearLayout.LayoutParams(0, -2, 1));

        TextView done = new TextView(this);
        done.setText("完成");
        done.setTextSize(android.util.TypedValue.COMPLEX_UNIT_SP, 15);
        done.setTypeface(OxFonts.medium(this));
        done.setIncludeFontPadding(false);
        done.setGravity(Gravity.CENTER_VERTICAL);
        done.setPadding(dp(10), 0, dp(10), 0);
        done.setMinHeight(dp(44));
        done.setClickable(true);
        done.setFocusable(true);
        done.setContentDescription("完成");
        done.setOnClickListener(v -> save());
        header.addView(done, new LinearLayout.LayoutParams(-2, dp(44)));
        return header;
    }

    private void applyColors() {
        boolean dark = SkinEngine.isDark();
        if (!OxMaterial.enabled()) {
            scene.setBackgroundColor(SkinEngine.resolve("page", null, SkinEngine.STATE_DEFAULT, null)
                    .color("background", dark ? 0xFF111315 : 0xFFF5F5F7));
        } else {
            scene.setBackground(null);
        }
        hint.setTextColor(OxMaterial.muted(dark));
        OxMaterialScene.styleSystemBars(this, dark);
    }

    /** 取消：不写任何文件，原头像保持不变。 */
    private void cancel() {
        if (saving) return;
        setResult(RESULT_CANCELED);
        finish();
    }

    @Override public void onBackPressed() {
        cancel();
    }

    private void save() {
        if (saving || bitmap == null || crop == null) return;
        saving = true;
        final File out = new File(new File(getFilesDir(), "oxavatar"), "avatar.jpg");
        final Bitmap result = crop.render(MAX_OUTPUT);
        OxRuntime.io().execute(() -> {
            boolean ok = false;
            try {
                File dir = out.getParentFile();
                if (dir != null && !dir.exists()) dir.mkdirs();
                try (FileOutputStream fos = new FileOutputStream(out)) {
                    ok = result.compress(Bitmap.CompressFormat.JPEG, 92, fos);
                }
            } catch (Throwable t) {
                OxLog.w("OxAvatarCrop", "保存失败", t);
                ok = false;
            }
            final boolean saved = ok;
            runOnUiThread(() -> {
                saving = false;
                if (isFinishing() || isDestroyed()) return;
                if (!saved) {
                    OxDialog.toast(this, "保存失败，请重试");
                    return;
                }
                // 同名旧 PNG 不再被引用，删掉避免目录里留两份。
                File stale = new File(out.getParentFile(), "avatar.png");
                if (stale.exists()) stale.delete();
                OxMode.setAvatarPath(out.getAbsolutePath());
                setResult(RESULT_OK, new Intent().putExtra(EXTRA_URI, out.getAbsolutePath()));
                finish();
            });
        });
    }

    @Override protected void onDestroy() {
        if (bitmap != null && !bitmap.isRecycled()) bitmap.recycle();
        bitmap = null;
        super.onDestroy();
    }

    /**
     * 读取内容 Uri：先落一份缓存文件（EXIF 需要随机访问），再按方向摆正、按上限降采样。
     */
    @Nullable
    private Bitmap decode(@NonNull Uri uri) {
        File tmp = new File(getCacheDir(), "avatar-src");
        try (InputStream in = getContentResolver().openInputStream(uri);
             FileOutputStream fos = new FileOutputStream(tmp)) {
            if (in == null) return null;
            byte[] buf = new byte[16 * 1024];
            int n;
            while ((n = in.read(buf)) > 0) fos.write(buf, 0, n);
        } catch (Throwable t) {
            OxLog.w("OxAvatarCrop", "复制失败", t);
            return null;
        }
        try {
            BitmapFactory.Options bounds = new BitmapFactory.Options();
            bounds.inJustDecodeBounds = true;
            BitmapFactory.decodeFile(tmp.getAbsolutePath(), bounds);
            if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null;
            BitmapFactory.Options opts = new BitmapFactory.Options();
            opts.inSampleSize = sampleSize(bounds.outWidth, bounds.outHeight, MAX_DECODE);
            Bitmap decoded = BitmapFactory.decodeFile(tmp.getAbsolutePath(), opts);
            if (decoded == null) return null;
            int rotation = rotationOf(tmp);
            if (rotation % 360 == 0) return decoded;
            Matrix m = new Matrix();
            m.postRotate(rotation);
            Bitmap rotated = Bitmap.createBitmap(decoded, 0, 0, decoded.getWidth(),
                    decoded.getHeight(), m, true);
            if (rotated != decoded) decoded.recycle();
            return rotated;
        } catch (Throwable t) {
            OxLog.w("OxAvatarCrop", "解码失败", t);
            return null;
        } finally {
            tmp.delete();
        }
    }

    /** 保证解码后的最长边不超过 {@code max}（向下取 2 的幂，接近但不超出）。 */
    static int sampleSize(int width, int height, int max) {
        int longest = Math.max(width, height);
        int sample = 1;
        while (longest / sample > max) sample *= 2;
        return sample;
    }

    private int rotationOf(@NonNull File file) {
        try {
            ExifInterface exif = new ExifInterface(file.getAbsolutePath());
            int orientation = exif.getAttributeInt(ExifInterface.TAG_ORIENTATION,
                    ExifInterface.ORIENTATION_NORMAL);
            switch (orientation) {
                case ExifInterface.ORIENTATION_ROTATE_90: return 90;
                case ExifInterface.ORIENTATION_ROTATE_180: return 180;
                case ExifInterface.ORIENTATION_ROTATE_270: return 270;
                default: return 0;
            }
        } catch (Throwable t) {
            return 0;
        }
    }

    private int dp(float value) {
        return Math.round(value * getResources().getDisplayMetrics().density);
    }

    /**
     * 1:1 裁剪视口：图片始终铺满正方形，捏合围绕手指缩放，拖动被夹在边界内。
     */
    private static final class CropView extends View {
        private final Matrix matrix = new Matrix();
        private final RectF frame = new RectF();
        private final Paint paint = new Paint(Paint.FILTER_BITMAP_FLAG | Paint.ANTI_ALIAS_FLAG);
        @Nullable private Bitmap source;
        private float scale = 1f;
        private float minScale = 1f;
        private float dx, dy;
        private float lastX, lastY;
        private boolean dragging;
        private ScaleGestureDetector scaleDetector;

        CropView(@NonNull android.content.Context context) {
            super(context);
            setLayerType(LAYER_TYPE_SOFTWARE, null);
        }

        void setBitmap(@NonNull Bitmap bmp) {
            source = bmp;
            reset();
            invalidate();
        }

        @Override protected void onSizeChanged(int w, int h, int oldw, int oldh) {
            super.onSizeChanged(w, h, oldw, oldh);
            reset();
        }

        private void reset() {
            if (source == null) return;
            float side = Math.min(getWidth(), getHeight());
            if (side <= 0) return;
            frame.set((getWidth() - side) / 2f, (getHeight() - side) / 2f,
                    (getWidth() + side) / 2f, (getHeight() + side) / 2f);
            minScale = side / Math.min(source.getWidth(), source.getHeight());
            scale = minScale;
            dx = frame.centerX() - source.getWidth() * scale / 2f;
            dy = frame.centerY() - source.getHeight() * scale / 2f;
            clamp();
            applyMatrix();
        }

        private void clamp() {
            if (source == null) return;
            float w = source.getWidth() * scale;
            float h = source.getHeight() * scale;
            if (w <= frame.width()) dx = frame.centerX() - w / 2f;
            else dx = Math.max(frame.right - w, Math.min(frame.left, dx));
            if (h <= frame.height()) dy = frame.centerY() - h / 2f;
            else dy = Math.max(frame.bottom - h, Math.min(frame.top, dy));
        }

        private void applyMatrix() {
            matrix.setScale(scale, scale);
            matrix.postTranslate(dx, dy);
        }

        @Override protected void onDraw(@NonNull Canvas canvas) {
            super.onDraw(canvas);
            // 框外压暗，明确 1:1 范围。
            Paint dim = new Paint();
            dim.setColor(0xCC000000);
            if (frame.width() > 0) {
                canvas.drawRect(0, 0, getWidth(), frame.top, dim);
                canvas.drawRect(0, frame.bottom, getWidth(), getHeight(), dim);
                canvas.drawRect(0, frame.top, frame.left, frame.bottom, dim);
                canvas.drawRect(frame.right, frame.top, getWidth(), frame.bottom, dim);
            }
            if (source == null) return;
            canvas.save();
            canvas.clipRect(frame);
            canvas.drawBitmap(source, matrix, paint);
            canvas.restore();
            Paint stroke = new Paint(Paint.ANTI_ALIAS_FLAG);
            stroke.setStyle(Paint.Style.STROKE);
            stroke.setStrokeWidth(2f);
            stroke.setColor(0x88FFFFFF);
            canvas.drawRect(frame, stroke);
        }

        @Override public boolean onTouchEvent(@NonNull MotionEvent event) {
            if (source == null) return false;
            if (scaleDetector == null) {
                scaleDetector = new ScaleGestureDetector(getContext(),
                        new ScaleGestureDetector.SimpleOnScaleGestureListener() {
                            @Override public boolean onScale(@NonNull ScaleGestureDetector detector) {
                                float next = Math.max(minScale,
                                        Math.min(minScale * 4f, scale * detector.getScaleFactor()));
                                float k = next / scale;
                                float fx = detector.getFocusX();
                                float fy = detector.getFocusY();
                                dx = fx - (fx - dx) * k;
                                dy = fy - (fy - dy) * k;
                                scale = next;
                                clamp();
                                applyMatrix();
                                invalidate();
                                return true;
                            }
                        });
            }
            scaleDetector.onTouchEvent(event);
            switch (event.getActionMasked()) {
                case MotionEvent.ACTION_DOWN:
                    lastX = event.getX();
                    lastY = event.getY();
                    dragging = true;
                    return true;
                case MotionEvent.ACTION_MOVE:
                    if (dragging && !scaleDetector.isInProgress()) {
                        dx += event.getX() - lastX;
                        dy += event.getY() - lastY;
                        lastX = event.getX();
                        lastY = event.getY();
                        clamp();
                        applyMatrix();
                        invalidate();
                    }
                    return true;
                case MotionEvent.ACTION_UP:
                case MotionEvent.ACTION_CANCEL:
                    dragging = false;
                    return true;
                default:
                    return true;
            }
        }

        /** 按当前变换输出边长 {@code size} 的正方形。 */
        @NonNull
        Bitmap render(int size) {
            Bitmap out = Bitmap.createBitmap(size, size, Bitmap.Config.ARGB_8888);
            if (source == null) return out;
            Canvas canvas = new Canvas(out);
            canvas.drawColor(Color.WHITE);
            float k = size / Math.max(1f, frame.width());
            Matrix m = new Matrix();
            m.setScale(scale * k, scale * k);
            m.postTranslate((dx - frame.left) * k, (dy - frame.top) * k);
            canvas.drawBitmap(source, m, paint);
            return out;
        }
    }
}
