package dev.relaydrop.relay

import android.app.*
import android.content.Intent
import android.os.Build
import android.os.IBinder
import io.flutter.plugin.common.MethodChannel

class TransferService : Service() {
    companion object {
        var bridge: MethodChannel? = null
        const val CHANNEL = "relay_transfer"
    }
    override fun onBind(intent: Intent?): IBinder? = null
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent == null || bridge == null) { stopSelf(); return START_NOT_STICKY }
        if (intent.action == "pause" || intent.action == "cancel") {
            bridge?.invokeMethod(intent.action!!, null)
            if (intent.action == "cancel") stopSelf()
            return START_NOT_STICKY
        }
        val manager = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 26) {
            manager.createNotificationChannel(NotificationChannel(CHANNEL,"Active transfers",NotificationManager.IMPORTANCE_LOW))
        }
        val paused = intent.getBooleanExtra("paused",false)
        val percent = intent.getIntExtra("percent",0).coerceIn(0,100)
        fun command(name:String,id:Int) = PendingIntent.getService(this,id,
            Intent(this,TransferService::class.java).setAction(name),PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
        val open = PendingIntent.getActivity(this,0,Intent(this,MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),PendingIntent.FLAG_IMMUTABLE)
        val builder = if(Build.VERSION.SDK_INT>=26) Notification.Builder(this,CHANNEL) else Notification.Builder(this)
        startForeground(42,builder.setSmallIcon(android.R.drawable.stat_sys_upload)
            .setContentTitle(if(paused)"Relay · Paused" else "Relay · Transferring")
            .setContentText("$percent% complete").setProgress(100,percent,false).setContentIntent(open)
            .setOngoing(true).setOnlyAlertOnce(true)
            .addAction(android.R.drawable.ic_media_pause,if(paused)"Resume" else "Pause",command("pause",1))
            .addAction(android.R.drawable.ic_delete,"Cancel",command("cancel",2)).build())
        return START_NOT_STICKY
    }
    override fun onTimeout(startId: Int, fgsType: Int) {
        bridge?.invokeMethod("cancel",null)
        stopSelf()
    }
}
