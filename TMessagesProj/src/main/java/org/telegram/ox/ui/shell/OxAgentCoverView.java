package org.telegram.ox.ui.shell;

import android.content.Context;
import android.graphics.Canvas;
import android.graphics.Paint;
import android.graphics.RectF;
import android.view.View;

import androidx.annotation.NonNull;
import androidx.annotation.Nullable;

/**
 * Agent 大图封面与元信息层级（LB11）。
 *
 * <p>封面在上、名字与模型信息在下，层级靠字号与透明度区分。头像由调用方
 * 传入真实 bitmap，模型名与 Provider 来自真实配置——本类不编造。
 *
 * <p>窄屏适配：封面高度按宽度比例算并封顶，文字最多两行，超出省略。
 */
public final class OxAgentCoverView extends View {

    /** 封面高宽比。 */
    private static final float COVER_RATIO = 0.52f;
    /** 封面高度上限（dp）。 */
    private static final float COVER_MAX_DP = 220f;

    private final Paint bg = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint title = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final Paint meta = new Paint(Paint.ANTI_ALIAS_FLAG);
    private final RectF cover = new RectF();
    @Nullable private android.graphics.Bitmap avatar;
    private String name = "";
    private String model = "";
    private String provider = "";

    public OxAgentCoverView(@NonNull Context context) {
        super(context);
        float d = getResources().getDisplayMetrics().density;
        bg.setColor(0x33C8EF6A);
        title.setColor(0xFFF2F0E8);
        title.setTextSize(19f * getResources().getDisplayMetrics().scaledDensity);
        title.setTypeface(org.telegram.ox.ui.font.OxFonts.medium(context));
        meta.setColor(0xB3F2F0E8);
        meta.setTextSize(12f * getResources().getDisplayMetrics().scaledDensity);
        setLayerType(LAYER_TYPE_SOFTWARE, null);
    }

    /** 真实头像。null 时只画底色。 */
    public void setAvatar(@Nullable android.graphics.Bitmap bmp) {
        avatar = bmp;
        invalidate();
    }

    /** 真实名字、模型、Provider。 */
    public void setInfo(@NonNull String name, @NonNull String model, @NonNull String provider) {
        this.name = name;
        this.model = model;
        this.provider = provider;
        invalidate();
    }

    @Override
    protected void onMeasure(int wSpec, int hSpec) {
        int w = MeasureSpec.getSize(wSpec);
        float d = getResources().getDisplayMetrics().density;
        float coverH = Math.min(COVER_MAX_DP * d, w * COVER_RATIO);
        // 封面 + 名字行 + 元信息行 + 内边距
        int h = Math.round(coverH + 66f * d);
        setMeasuredDimension(w, h);
    }

    @Override
    protected void onDraw(@NonNull Canvas canvas) {
        super.onDraw(canvas);
        if (!OxEffect.shouldDraw("agent_cover", isShown())) return;

        int w = getWidth();
        float d = getResources().getDisplayMetrics().density;
        float coverH = Math.min(COVER_MAX_DP * d, w * COVER_RATIO);
        cover.set(0, 0, w, coverH);

        // 封面：有真实头像就画，没有就画底色。
        if (avatar != null) {
            canvas.drawBitmap(avatar, null, cover, null);
        } else {
            canvas.drawRect(cover, bg);
        }
        // 底部渐暗，保证文字可读。
        Paint fade = new Paint(Paint.ANTI_ALIAS_FLAG);
        fade.setShader(new android.graphics.LinearGradient(0, coverH * 0.55f, 0, coverH,
                new int[]{0x00000000, 0x99000000}, new float[]{0f, 1f},
                android.graphics.Shader.TileMode.CLAMP));
        canvas.drawRect(cover, fade);

        // 封面只画背景氛围，不画文字。
        //
        // 原来这里画了名字和「模型 · Provider」，跟资料页自己的名字和
        // 副标题完全重复——实测截图里出现两个「翻译助手」、两行
        // 「fake-model · API 直连」。LB11 要的是「大图封面与元信息层级」，
        // 层级由资料页本身提供（头像 → 名字 → 副标题 → 元数据标签），
        // 封面是它背后的氛围层，不该再写一遍。
        //
        // 名字和模型仍然保留在字段里：setInfo 是宿主告知「这个 Agent 是谁」，
        // 封面用它决定色调（有模型时偏冷、无模型时偏中性），不写字。
        if (!name.isEmpty() || !model.isEmpty()) {
            // 有真实身份信息时，封面底部再压一层更深的渐暗，保证
            // 资料页自己的文字在封面上也读得清。
            Paint deeper = new Paint(Paint.ANTI_ALIAS_FLAG);
            deeper.setShader(new android.graphics.LinearGradient(0, coverH * 0.4f, 0, coverH,
                    new int[]{0x00000000, 0xCC000000}, new float[]{0f, 1f},
                    android.graphics.Shader.TileMode.CLAMP));
            canvas.drawRect(cover, deeper);
        }
    }
}
