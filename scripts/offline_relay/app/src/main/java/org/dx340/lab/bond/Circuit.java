package org.dx340.lab.bond;
import android.app.*;
import android.content.Intent;
import android.content.pm.ServiceInfo;
import android.os.*;
import android.provider.Settings;
import com.chaquo.python.Python;
import com.chaquo.python.android.AndroidPlatform;

/** Short, single emulator session. No network, backup or Bluetooth permissions. */
public final class Circuit extends Service {
    private boolean running;
    @Override public IBinder onBind(Intent job){return null;}
    private boolean offline() {
        return Build.HARDWARE.startsWith("ranchu") && Build.VERSION.SDK_INT==35 &&
            Settings.Global.getInt(getContentResolver(), Settings.Global.AIRPLANE_MODE_ON,0)==1;
    }
    @Override public int onStartCommand(Intent job,int flags,int id) {
        if(running || job==null || !offline()) { stopSelf(); return START_NOT_STICKY; }
        running=true;
        String channel="short_lab";
        getSystemService(NotificationManager.class).createNotificationChannel(
            new NotificationChannel(channel,"Offline relay",NotificationManager.IMPORTANCE_LOW));
        Notification info=new Notification.Builder(this,channel)
            .setContentTitle("Offline relay test").setSmallIcon(android.R.drawable.ic_dialog_info)
            .setContentText("Opening exchange only. No permission to control music.")
            .setOngoing(true).build();
        startForeground(14,info,ServiceInfo.FOREGROUND_SERVICE_TYPE_SHORT_SERVICE);
        new Thread(()->{
            try {
                if (!Python.isStarted()) Python.start(new AndroidPlatform(getApplicationContext()));
                if(offline()) Python.getInstance().getModule("circuit").callAttr("run",getNoBackupFilesDir().getAbsolutePath(),
                      job.getStringExtra("channel"),job.getStringExtra("target"),job.getStringExtra("guest"),job.getStringExtra("mode"));
            } catch(Throwable t) {
                android.util.Log.e("OfflineCircuit","Lab ended "+t.getClass().getSimpleName());
            } finally {
                stopForeground(STOP_FOREGROUND_REMOVE);
                stopSelf();
            }
        },"lab-circuit").start();
        return START_NOT_STICKY;
    }
    @Override public void onTimeout(int id) {stopSelf();}
    @Override public void onTimeout(int id,int type) {stopSelf();}
}
