package org.dx340.lab.bond;

import android.app.Activity;
import android.os.*;
import android.view.*;
import android.widget.*;
import android.provider.Settings;
import com.chaquo.python.Python;
import com.chaquo.python.android.AndroidPlatform;
import java.util.concurrent.atomic.AtomicInteger;

/** One Android user-space LE peripheral, exclusively in our isolated emulator. */
public final class Bond extends Activity {
    private TextView name, state, code;
    private Button accept, reject;
    private final AtomicInteger choice = new AtomicInteger(0);
    private volatile boolean stopped;
    private TextView label(LinearLayout owner, int size, String text) {
        TextView v = new TextView(this);
        v.setTextSize(size);
        v.setTextColor(0xff143234);
        v.setGravity(Gravity.CENTER);
        v.setPadding(10,20,10,20);
        v.setText(text);
        owner.addView(v, new LinearLayout.LayoutParams(-1,-2));
        return v;
    }
    @Override public void onCreate(Bundle saved) {
        super.onCreate(saved);
        getWindow().addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON | WindowManager.LayoutParams.FLAG_SECURE);
        LinearLayout body = new LinearLayout(this);
        body.setOrientation(LinearLayout.VERTICAL);
        body.setGravity(Gravity.CENTER);
        body.setPadding(26,40,26,40);
        body.setBackgroundColor(0xfff6f9f6);
        label(body,15,"OFFLINE BLUETOOTH TEST");
        name = label(body,24,"Virtual Android phone");
        state = label(body,17,"Starting");
        code = label(body,32,"");
        accept = new Button(this); reject = new Button(this);
        accept.setText("Numbers match");
        reject.setText("Cancel");
        accept.setAllCaps(false); reject.setAllCaps(false);
        accept.setVisibility(View.GONE); reject.setVisibility(View.GONE);
        body.addView(accept,new LinearLayout.LayoutParams(-1,-2));
        body.addView(reject,new LinearLayout.LayoutParams(-1,-2));
        accept.setOnClickListener(v->choose(1));
        reject.setOnClickListener(v->choose(-1));
        label(body,14,"Only the saved bond can reach the player. The virtual relay has its own test pairing.");
        setContentView(body);
        String channel=getIntent().getStringExtra("channel");
        String target=getIntent().getStringExtra("target");
        if (!Build.HARDWARE.startsWith("ranchu") || Build.VERSION.SDK_INT!=35 ||
            Settings.Global.getInt(getContentResolver(),Settings.Global.AIRPLANE_MODE_ON,0)!=1 ||
            target==null || !target.matches("[0-9a-f]{64}") || channel==null || !channel.matches("[0-9a-f]{32}")) {
            status("","Offline emulator required");
            return;
        }
        String mode=getIntent().getStringExtra("mode");
        if ("local".equals(mode) || "loop".equals(mode) || "relay".equals(mode)) {
            String guest=getIntent().getStringExtra("guest");
            if (guest==null || !guest.matches("[0-9a-f]{64}") || guest.equals(target)) {
                status("","Offline emulator required");
                return;
            }
            android.content.Intent job = new android.content.Intent(this,Circuit.class);
            job.putExtra("target",target).putExtra("guest",guest).putExtra("mode",mode).putExtra("channel",channel);
            startForegroundService(job);
            status("","Ready for local lab");
            return;
        }
        new Thread(()-> {
            try {
                if (!Python.isStarted()) Python.start(new AndroidPlatform(getApplicationContext()));
                Python.getInstance().getModule("returning").callAttr("start",this,getNoBackupFilesDir().getAbsolutePath(),channel,target,getIntent().getStringExtra("mode"));
            } catch (Throwable t) {
                status("","Runtime stopped "+t.getClass().getSimpleName());
            }
        },"lab-ble").start();
    }
    private void hide() {
        code.setText("");
        accept.setVisibility(View.GONE); reject.setVisibility(View.GONE);
    }
    private void choose(int value) {
        if (choice.compareAndSet(0,value)) {
            hide(); state.setText(value==1?"Confirming secure pairing":"Cancelled");
        }
    }
    public void status(String title,String message) {
        runOnUiThread(()->{ hide(); if(!title.isEmpty()) name.setText(title); state.setText(message); });
    }
    public void compare(String digits) {
        choice.set(0);
        runOnUiThread(()->{
            if (stopped || !digits.matches("[0-9]{6}")) {choose(-1);return;}
            state.setText("Compare with the player");
            code.setText(digits);
            accept.setVisibility(View.VISIBLE); reject.setVisibility(View.VISIBLE);
        });
    }
    public int selection(){ return stopped ? -1 : choice.get(); }
    @Override public void onStop(){ stopped=true; choose(-1); super.onStop(); }
}
