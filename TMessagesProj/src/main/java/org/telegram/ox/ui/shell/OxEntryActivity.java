package org.telegram.ox.ui.shell;

import android.app.Activity;
import android.content.Intent;
import android.os.Bundle;

import androidx.annotation.Nullable;

import org.telegram.ox.OxMode;
import org.telegram.ox.OxRuntime;
import org.telegram.ox.ui.home.OxHomeActivity;
import org.telegram.ox.ui.onboarding.OxOnboardingOxActivity;

/**
 * 桌面图标的入口页。
 *
 * <p>Manifest 里 6 个 launcher 别名（DefaultIcon / VintageIcon / AquaIcon /
 * PremiumIcon / TurboIcon / NoxIcon）全部指向这里。
 *
 * <p>只做两件事：
 * <ol>
 *   <li>没走完引导 → 引导页</li>
 *   <li>走完了 → 开屏页（它会自己决定跳主页）</li>
 * </ol>
 *
 * <p>L3 之前这里还有第三条分支：走完引导但选了 Telegram UI 时，用反射把
 * 活交给 {@code org.telegram.ui.LaunchActivity}。P6 把那个类删了，反射必然
 * 失败，代码只会落到兜底分支 —— 留着等于每次冷启动多做一次
 * {@code Class.forName} 的失败尝试，还让「org.telegram.ui」这个字符串
 * 留在 P9-2 的移除验证里。所以直接删掉。
 */
public class OxEntryActivity extends Activity {

    @Override
    protected void onCreate(@Nullable Bundle state) {
        super.onCreate(state);
        if (!OxRuntime.ready()) OxRuntime.install(getApplicationContext());

        try {
            // 1) 没走完引导
            if (!OxMode.isOnboardingDone()) {
                route(OxOnboardingOxActivity.class);
                return;
            }

            // 2) 走完了：开屏页。开屏页自己决定跳主页还是终端。
            //
            // 但「今日不再展示此页面」这条开关必须在这里生效：
            // 原来 OxMode.shouldSkipSplashToday() 写好了却零调用，
            // 开屏页的勾选框只把日期写进 prefs，冷启动照旧进开屏页 ——
            // 用户勾了等于没勾。这里补上判定。
            // 注意不能把逻辑塞进 OxSplashActivity.onCreate 里
            // （那样开屏页已经画出来了才跳，会闪一下）。
            if (OxMode.shouldSkipSplashToday()) {
                route(OxHomeActivity.class);
                return;
            }
            route(OxSplashActivity.class);
        } catch (Throwable t) {
            OxRuntime.e("OxEntryActivity route failed", t);
            // 路由本身出错时别留白屏
            try {
                route(OxSplashActivity.class);
            } catch (Throwable ignore) {
                finish();
            }
        }
    }

    private void route(@androidx.annotation.NonNull Class<?> target) {
        Intent i = new Intent(this, target);
        i.setFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TASK);
        // 把原始 intent 的 extras 带过去（深链、ox_open_terminal 之类）
        Intent from = getIntent();
        if (from != null && from.getExtras() != null) {
            i.putExtras(from.getExtras());
        }
        if (from != null && from.getData() != null) {
            i.setData(from.getData());
        }
        startActivity(i);
        finish();
    }
}
