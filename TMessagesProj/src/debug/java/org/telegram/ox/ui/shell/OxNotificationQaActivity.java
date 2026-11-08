package org.telegram.ox.ui.shell;

import android.content.Intent;
import android.os.Bundle;
import android.widget.FrameLayout;
import android.widget.TextView;

/** Debug-only notification comparison; never controls Shizuku or a terminal. */
public final class OxNotificationQaActivity extends OxMaterialActivity {
    @Override public void onCreate(Bundle state) {
        super.onCreate(state);
        OxMaterialScene scene=new OxMaterialScene(this,"terminal");
        TextView close=new TextView(this);close.setText("关闭通知验收");close.setTextSize(18);close.setGravity(17);
        scene.addView(close,new FrameLayout.LayoutParams(-1,160,17));setContentView(scene);OxInsets.applyBoth(scene);
        close.setOnClickListener(v->startService(new Intent(this,OxNotificationQaService.class).setAction("stop")));
        Intent service=new Intent(this,OxNotificationQaService.class);
        service.putExtra("case",getIntent().getStringExtra("case"));
        service.putExtra("nonce",getIntent().getStringExtra("nonce"));
        if(android.os.Build.VERSION.SDK_INT>=26)startForegroundService(service);else startService(service);
    }
}
