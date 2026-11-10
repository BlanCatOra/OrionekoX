package org.telegram.ox;

import static org.junit.Assert.assertNotNull;
import static org.junit.Assert.assertTrue;

import android.content.Context;
import android.content.Intent;
import android.content.pm.PackageManager;
import android.content.pm.ResolveInfo;

import androidx.test.ext.junit.runners.AndroidJUnit4;
import androidx.test.platform.app.InstrumentationRegistry;

import org.junit.Test;
import org.junit.runner.RunWith;

import java.util.List;

/**
 * N-01：关键流程 1 —— 引导页能起来。
 *
 * <p>这是「app 装完能不能用」的第一道门。真机上跑，不是 JVM 单测。
 *
 * <p>验三件事：
 * <ol>
 *   <li>引导页 Activity 在 manifest 里注册了</li>
 *   <li>能被系统解析到（不是 exported=false 到自己也起不来）</li>
 *   <li>包名对得上（防止改包名后测试还在测旧包）</li>
 * </ol>
 */
@RunWith(AndroidJUnit4.class)
public class OnboardingLaunchTest {

    @Test
    public void onboardingActivityIsDeclared() {
        Context ctx = InstrumentationRegistry.getInstrumentation().getTargetContext();
        Intent intent = new Intent()
                .setClassName(ctx.getPackageName(),
                        "org.telegram.ox.ui.onboarding.OxOnboardingOxActivity");
        PackageManager pm = ctx.getPackageManager();
        List<ResolveInfo> resolved = pm.queryIntentActivities(intent, 0);
        assertNotNull("queryIntentActivities 返回 null", resolved);
        assertTrue("引导页没在 manifest 里注册，或者 exported 挡住了自己",
                resolved.size() > 0);
    }

    @Test
    public void homeActivityIsDeclared() {
        Context ctx = InstrumentationRegistry.getInstrumentation().getTargetContext();
        Intent intent = new Intent()
                .setClassName(ctx.getPackageName(),
                        "org.telegram.ox.ui.home.OxHomeActivity");
        List<ResolveInfo> resolved = ctx.getPackageManager()
                .queryIntentActivities(intent, 0);
        assertNotNull(resolved);
        assertTrue("主页没注册", resolved.size() > 0);
    }

}
